import Foundation
import Combine
import AuthenticationServices
import CryptoKit
import Security
#if canImport(UIKit)
import UIKit
#endif
#if canImport(AppKit)
import AppKit
#endif

// MARK: - Profile model

/// One row of public.profiles — the signed-in user's public identity.
/// Every field except the user id is optional in the schema; the app
/// prompts for a display name and handle right after first sign-in
/// and treats the rest as fill-in-when-you-like.
struct UserProfile: Codable, Equatable {
    var userID: String
    var displayName: String?
    var handle: String?
    var bio: String?
    var avatarURL: String?
    var coverURL: String?
    var location: String?
    var links: [String: String]
    var favouriteTopics: [String]

    enum CodingKeys: String, CodingKey {
        case userID = "user_id"
        case displayName = "display_name"
        case handle
        case bio
        case avatarURL = "avatar_url"
        case coverURL = "cover_url"
        case location
        case links
        case favouriteTopics = "favourite_topics"
    }

    init(userID: String, displayName: String? = nil, handle: String? = nil,
         bio: String? = nil, avatarURL: String? = nil, coverURL: String? = nil,
         location: String? = nil, links: [String: String] = [:],
         favouriteTopics: [String] = []) {
        self.userID = userID
        self.displayName = displayName
        self.handle = handle
        self.bio = bio
        self.avatarURL = avatarURL
        self.coverURL = coverURL
        self.location = location
        self.links = links
        self.favouriteTopics = favouriteTopics
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        userID = try container.decode(String.self, forKey: .userID)
        displayName = try container.decodeIfPresent(String.self, forKey: .displayName)
        handle = try container.decodeIfPresent(String.self, forKey: .handle)
        bio = try container.decodeIfPresent(String.self, forKey: .bio)
        avatarURL = try container.decodeIfPresent(String.self, forKey: .avatarURL)
        coverURL = try container.decodeIfPresent(String.self, forKey: .coverURL)
        location = try container.decodeIfPresent(String.self, forKey: .location)
        links = (try? container.decodeIfPresent([String: String].self, forKey: .links)) ?? [:]
        favouriteTopics = (try? container.decodeIfPresent([String].self, forKey: .favouriteTopics)) ?? []
    }
}

// MARK: - Auth store

/// The account layer for 2.0: email + password sign-up / sign-in
/// against Supabase Auth, Sign in with Apple and Google sign-in (both
/// feed the same session machinery), the user's profile row,
/// saved-items sync, and account deletion. Follows the house store
/// pattern — an ObservableObject created in ContentView and injected
/// as an environment object, @MainActor throughout.
///
/// The social flows need their server side configured before they can
/// succeed (Apple Services ID + secret, Google OAuth clients, the
/// redirect allowlist) — see fixes-2026-12-02/ACCOUNT-PROVIDERS.md.
/// Until then the buttons are present but the providers reject the
/// exchange, and the error surfaces here like any other sign-in error.
@MainActor
final class AuthStore: ObservableObject {
    @Published private(set) var session: SupabaseSession?
    @Published private(set) var profile: UserProfile?
    /// Set after a sign-up that needs email confirmation: the address
    /// to tell the user to check. Cleared on sign-in.
    @Published private(set) var pendingConfirmationEmail: String?
    /// A display name a social provider handed over at sign-in
    /// (Apple sends it only on the FIRST authorization; Google's user
    /// record carries one too). Profile setup pre-fills from it.
    /// Persisted at capture (SocialNameStore) so it survives a
    /// relaunch that happens before profile setup is finished —
    /// without that, a first Apple authorization's name would be
    /// lost for good, because Apple never sends it again.
    @Published private(set) var pendingSocialDisplayName: String?
    /// True when the user is signed in but has no profile row yet —
    /// the account UI shows the profile-setup form in that state.
    @Published private(set) var needsProfileSetup = false
    @Published var lastError: String?
    @Published private(set) var isBusy = false

    var isSignedIn: Bool { session != nil }

    /// The bookmarks store saved-items sync talks to. Set once from
    /// ContentView via attach(bookmarks:) — the two stores are peers
    /// created side by side there.
    private weak var bookmarks: BookmarksStore?

    // MARK: Session lifecycle

    /// Restores any saved session at launch, refreshing it first when
    /// the access token has expired. A session that can no longer be
    /// refreshed is dropped quietly — the user just signs in again.
    func restoreSession() async {
        guard let saved = SessionVault.load() else { return }
        if saved.needsRefresh {
            if let refreshed = try? await refresh(saved) {
                session = refreshed
            } else {
                SessionVault.clear()
                return
            }
        } else {
            session = saved
        }
        await loadProfile()
        restorePendingSocialDisplayName()
        await syncSavedItems()
        PushRegistrar.registerCurrentToken()
    }

    /// Wires saved-items sync to the bookmarks store: an initial merge
    /// when already signed in, and a reconcile after every toggle.
    func attach(bookmarks: BookmarksStore) {
        self.bookmarks = bookmarks
        bookmarks.onToggle = { [weak self] in
            Task { await self?.syncSavedItems() }
        }
        if isSignedIn {
            Task { await syncSavedItems() }
        }
    }

    // MARK: Sign up / in / out

    /// The wire shape of an Auth token-endpoint response. Tokens are
    /// absent when sign-up requires email confirmation first.
    private struct AuthResponse: Decodable {
        let accessToken: String?
        let refreshToken: String?
        let expiresIn: Int?
        let user: UserPart

        struct UserPart: Decodable {
            let id: String
            let email: String?
        }

        enum CodingKeys: String, CodingKey {
            case accessToken = "access_token"
            case refreshToken = "refresh_token"
            case expiresIn = "expires_in"
            case user
        }

        var session: SupabaseSession? {
            guard let accessToken, let refreshToken else { return nil }
            return SupabaseSession(
                accessToken: accessToken,
                refreshToken: refreshToken,
                expiresAt: Date().addingTimeInterval(TimeInterval(expiresIn ?? 3600)),
                userID: user.id,
                email: user.email
            )
        }
    }

    func signUp(email: String, password: String) async {
        await run {
            let url = SupabaseConfig.authURL.appendingPathComponent("signup")
            var request = SupabaseHTTP.request(url: url, method: "POST", accessToken: nil)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: [
                "email": email, "password": password,
            ])
            let (data, response) = try await URLSession.shared.data(for: request)
            try SupabaseHTTP.ensureSuccess(response, data: data)
            let auth = try JSONDecoder().decode(AuthResponse.self, from: data)
            if let newSession = auth.session {
                self.adopt(newSession)
                await self.loadProfile()
            } else {
                // Email confirmation is on: no session until the user
                // taps the link in the confirmation email. Say so —
                // never pretend the account is signed in.
                self.pendingConfirmationEmail = email
            }
        }
    }

    func signIn(email: String, password: String) async {
        await run {
            var components = URLComponents(
                url: SupabaseConfig.authURL.appendingPathComponent("token"),
                resolvingAgainstBaseURL: false)!
            components.queryItems = [URLQueryItem(name: "grant_type", value: "password")]
            var request = SupabaseHTTP.request(url: components.url!, method: "POST", accessToken: nil)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: [
                "email": email, "password": password,
            ])
            let (data, response) = try await URLSession.shared.data(for: request)
            try SupabaseHTTP.ensureSuccess(response, data: data)
            let auth = try JSONDecoder().decode(AuthResponse.self, from: data)
            guard let newSession = auth.session else {
                throw NSError(domain: "Supabase", code: 0, userInfo: [
                    NSLocalizedDescriptionKey: "Sign-in did not return a session. If you just signed up, confirm your email first, then sign in.",
                ])
            }
            self.pendingConfirmationEmail = nil
            self.adopt(newSession)
            await self.loadProfile()
            await self.syncSavedItems()
            PushRegistrar.registerCurrentToken()
        }
    }

    func signOut() async {
        if let token = session?.accessToken {
            let url = SupabaseConfig.authURL.appendingPathComponent("logout")
            var request = SupabaseHTTP.request(url: url, method: "POST", accessToken: token)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            _ = try? await URLSession.shared.data(for: request)
        }
        session = nil
        profile = nil
        needsProfileSetup = false
        pendingSocialDisplayName = nil
        SocialNameStore.clear()
        SessionVault.clear()
        // Re-register the device token signed-out, so registrations
        // from now on carry no account link (register-token leaves an
        // existing link in place when no JWT is sent — the function's
        // documented behaviour).
        PushRegistrar.registerCurrentToken()
    }

    // MARK: Social sign-in (Apple / Google)

    /// Completes a Sign in with Apple flow started by the account
    /// screen's SignInWithAppleButton. The view generated the nonce
    /// pair at request time (the SHA-256 hash went to Apple; the raw
    /// value arrives here) and passes the authorization result in.
    /// The identity token is exchanged at Supabase's id_token grant —
    /// the same endpoint family as password sign-in — and the session
    /// lands in exactly the same adopt/profile/sync path.
    ///
    /// Cancelling the Apple sheet is not an error and shows nothing.
    func completeAppleSignIn(result: Result<ASAuthorization, Error>, rawNonce: String) async {
        switch result {
        case .failure(let error):
            if (error as? ASAuthorizationError)?.code == .canceled {
                return
            }
            lastError = "Apple sign-in didn't complete. Please try again."
        case .success(let authorization):
            guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
                  let tokenData = credential.identityToken,
                  let idToken = String(data: tokenData, encoding: .utf8) else {
                lastError = "Apple sign-in did not return a token. Please try again."
                return
            }
            // Apple sends the user's name ONLY on the first
            // authorization for this app — capture it now or lose it.
            if let fullName = credential.fullName {
                let formatted = PersonNameComponentsFormatter().string(from: fullName)
                if !formatted.isEmpty {
                    pendingSocialDisplayName = formatted
                }
            }
            await run {
                var components = URLComponents(
                    url: SupabaseConfig.authURL.appendingPathComponent("token"),
                    resolvingAgainstBaseURL: false)!
                components.queryItems = [URLQueryItem(name: "grant_type", value: "id_token")]
                var request = SupabaseHTTP.request(url: components.url!, method: "POST", accessToken: nil)
                request.setValue("application/json", forHTTPHeaderField: "Content-Type")
                request.httpBody = try JSONSerialization.data(withJSONObject: [
                    "provider": "apple", "id_token": idToken, "nonce": rawNonce,
                ])
                let (data, response) = try await URLSession.shared.data(for: request)
                try SupabaseHTTP.ensureSuccess(response, data: data)
                let auth = try JSONDecoder().decode(AuthResponse.self, from: data)
                guard let newSession = auth.session else {
                    throw NSError(domain: "Supabase", code: 0, userInfo: [
                        NSLocalizedDescriptionKey: "Apple sign-in did not return a session. Please try again.",
                    ])
                }
                self.pendingConfirmationEmail = nil
                self.adopt(newSession)
                self.persistPendingSocialDisplayName(forUserID: newSession.userID)
                await self.loadProfile()
                await self.syncSavedItems()
                PushRegistrar.registerCurrentToken()
            }
        }
    }

    /// Google sign-in through Supabase's hosted authorize page in an
    /// ASWebAuthenticationSession (the Supabase mobile pattern — no
    /// Google SDK, no new dependencies). We send no PKCE challenge,
    /// so Supabase answers on the redirect with the session tokens in
    /// the URL fragment; sessionFromOAuthCallback turns that into the
    /// same SupabaseSession every other flow uses.
    ///
    /// Closing the browser sheet is not an error and shows nothing.
    func signInWithGoogle() async {
        await run {
            var components = URLComponents(
                url: SupabaseConfig.authURL.appendingPathComponent("authorize"),
                resolvingAgainstBaseURL: false)!
            components.queryItems = [
                URLQueryItem(name: "provider", value: "google"),
                URLQueryItem(name: "redirect_to", value: SupabaseConfig.oauthRedirectURL.absoluteString),
            ]
            let callbackURL: URL
            do {
                callbackURL = try await self.webAuthenticate(url: components.url!)
            } catch let error as ASWebAuthenticationSessionError where error.code == .canceledLogin {
                return
            }
            let newSession = try await self.sessionFromOAuthCallback(callbackURL)
            self.pendingConfirmationEmail = nil
            self.adopt(newSession)
            self.persistPendingSocialDisplayName(forUserID: newSession.userID)
            await self.loadProfile()
            await self.syncSavedItems()
            PushRegistrar.registerCurrentToken()
        }
    }

    /// The live web-auth session and its presentation coordinator,
    /// retained for exactly the duration of one Google sign-in.
    private var webAuthSession: ASWebAuthenticationSession?
    private var webAuthCoordinator: WebAuthPresentationCoordinator?

    private func webAuthenticate(url: URL) async throws -> URL {
        try await withCheckedThrowingContinuation { continuation in
            let coordinator = WebAuthPresentationCoordinator()
            webAuthCoordinator = coordinator
            let session = ASWebAuthenticationSession(
                url: url, callbackURLScheme: SupabaseConfig.oauthRedirectScheme
            ) { [weak self] callbackURL, error in
                self?.webAuthSession = nil
                self?.webAuthCoordinator = nil
                if let callbackURL {
                    continuation.resume(returning: callbackURL)
                } else {
                    continuation.resume(throwing: error ?? URLError(.userCancelledAuthentication))
                }
            }
            session.presentationContextProvider = coordinator
            // Deliberately NOT ephemeral: the user should get the
            // browser's existing Google session if there is one.
            session.prefersEphemeralWebBrowserSession = false
            webAuthSession = session
            if !session.start() {
                webAuthSession = nil
                webAuthCoordinator = nil
                continuation.resume(throwing: URLError(.cannotLoadFromNetwork))
            }
        }
    }

    /// Builds a session from the OAuth callback URL. Tokens arrive in
    /// the fragment (an `error` may arrive in the query instead). The
    /// fragment carries no user record, so the user is fetched from
    /// /auth/v1/user with the fresh access token — and a Google user's
    /// display name comes along in their metadata.
    private func sessionFromOAuthCallback(_ url: URL) async throws -> SupabaseSession {
        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        var params: [String: String] = [:]
        for item in components?.queryItems ?? [] {
            params[item.name] = item.value ?? ""
        }
        if let fragment = components?.fragment {
            for pair in fragment.split(separator: "&") {
                let kv = pair.split(separator: "=", maxSplits: 1)
                if kv.count == 2 {
                    let value = String(kv[1]).removingPercentEncoding ?? String(kv[1])
                    params[String(kv[0])] = value
                }
            }
        }
        if let problem = params["error_description"] ?? params["error"] {
            throw NSError(domain: "Supabase", code: 0, userInfo: [
                NSLocalizedDescriptionKey: problem.replacingOccurrences(of: "+", with: " "),
            ])
        }
        guard let accessToken = params["access_token"],
              let refreshToken = params["refresh_token"] else {
            throw NSError(domain: "Supabase", code: 0, userInfo: [
                NSLocalizedDescriptionKey: "Google sign-in did not return a session. Please try again.",
            ])
        }
        let expiresIn = Int(params["expires_in"] ?? "") ?? 3600

        let userRequest = SupabaseHTTP.request(
            url: SupabaseConfig.authURL.appendingPathComponent("user"),
            method: "GET", accessToken: accessToken)
        let (data, response) = try await URLSession.shared.data(for: userRequest)
        try SupabaseHTTP.ensureSuccess(response, data: data)
        struct OAuthUser: Decodable {
            let id: String
            let email: String?
            let metadata: Metadata?

            struct Metadata: Decodable {
                let fullName: String?
                let name: String?

                enum CodingKeys: String, CodingKey {
                    case fullName = "full_name"
                    case name
                }
            }

            enum CodingKeys: String, CodingKey {
                case id, email
                case metadata = "user_metadata"
            }
        }
        let user = try JSONDecoder().decode(OAuthUser.self, from: data)
        if pendingSocialDisplayName == nil,
           let name = user.metadata?.fullName ?? user.metadata?.name, !name.isEmpty {
            pendingSocialDisplayName = name
        }
        return SupabaseSession(
            accessToken: accessToken,
            refreshToken: refreshToken,
            expiresAt: Date().addingTimeInterval(TimeInterval(expiresIn)),
            userID: user.id,
            email: user.email
        )
    }

    /// Writes the captured social display name to disk, keyed to the
    /// user it belongs to, so it survives until profile setup is
    /// finished — see SocialNameStore for why this has to happen at
    /// sign-in time rather than when the setup form appears.
    private func persistPendingSocialDisplayName(forUserID userID: String) {
        guard let name = pendingSocialDisplayName, !name.isEmpty else { return }
        SocialNameStore.save(userID: userID, name: name)
    }

    /// Reads the persisted capture back after a session restore, so
    /// a user who signed in socially and left before finishing
    /// profile setup still gets their provider name pre-filled (and
    /// shown in the account header) on the next launch. Only applies
    /// when it belongs to the signed-in user and the profile row has
    /// no display name of its own yet.
    private func restorePendingSocialDisplayName() {
        guard pendingSocialDisplayName == nil,
              let userID = session?.userID,
              profile?.displayName == nil,
              let saved = SocialNameStore.load(),
              saved.userID == userID else { return }
        pendingSocialDisplayName = saved.name
    }

    private func adopt(_ newSession: SupabaseSession) {
        session = newSession
        SessionVault.save(newSession)
    }

    private func refresh(_ old: SupabaseSession) async throws -> SupabaseSession {
        var components = URLComponents(
            url: SupabaseConfig.authURL.appendingPathComponent("token"),
            resolvingAgainstBaseURL: false)!
        components.queryItems = [URLQueryItem(name: "grant_type", value: "refresh_token")]
        var request = SupabaseHTTP.request(url: components.url!, method: "POST", accessToken: nil)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "refresh_token": old.refreshToken,
        ])
        let (data, response) = try await URLSession.shared.data(for: request)
        try SupabaseHTTP.ensureSuccess(response, data: data)
        let auth = try JSONDecoder().decode(AuthResponse.self, from: data)
        guard let newSession = auth.session else { throw URLError(.userAuthenticationRequired) }
        SessionVault.save(newSession)
        return newSession
    }

    /// A currently-valid access token, refreshing first if needed.
    /// Returns nil when there is no session or the refresh failed:
    /// handing callers the expired token instead would guarantee a
    /// 401 from the server and make their failure silent, while nil
    /// is a state every caller already handles by simply doing
    /// nothing (the next launch's restore settles the session).
    private func validToken() async -> String? {
        guard let current = session else { return nil }
        if !current.needsRefresh { return current.accessToken }
        if let refreshed = try? await refresh(current) {
            session = refreshed
            return refreshed.accessToken
        }
        return nil
    }

    /// The token the standalone form views (Feedback, Report an Issue)
    /// should send: refreshed when stale, nil when signed out — they
    /// must not read `session.accessToken` directly, because an
    /// expired JWT is rejected by PostgREST outright (401) instead of
    /// falling back to the anonymous role their insert policies allow,
    /// so a signed-in user with an aged token could not submit at all
    /// while a signed-out user could.
    func freshAccessToken() async -> String? {
        await validToken()
    }

    // MARK: Profile

    func loadProfile() async {
        guard let token = await validToken(), let userID = session?.userID else { return }
        var components = URLComponents(
            url: SupabaseConfig.restURL.appendingPathComponent("profiles"),
            resolvingAgainstBaseURL: false)!
        components.queryItems = [
            URLQueryItem(name: "select", value: "*"),
            URLQueryItem(name: "user_id", value: "eq.\(userID)"),
        ]
        let request = SupabaseHTTP.request(url: components.url!, method: "GET", accessToken: token)
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              let http = response as? HTTPURLResponse, http.statusCode == 200,
              let rows = try? JSONDecoder().decode([UserProfile].self, from: data) else {
            return
        }
        profile = rows.first
        needsProfileSetup = rows.isEmpty
    }

    /// Creates the profile row (first sign-in) or updates it. Handle
    /// uniqueness and lowercase rules live in the database; a clash
    /// comes back as an error the UI shows next to the handle field.
    func saveProfile(_ draft: UserProfile) async -> Bool {
        guard let token = await validToken() else { return false }
        var succeeded = false
        await run {
            var components = URLComponents(
                url: SupabaseConfig.restURL.appendingPathComponent("profiles"),
                resolvingAgainstBaseURL: false)!
            let isNew = self.profile == nil
            if !isNew {
                components.queryItems = [URLQueryItem(name: "user_id", value: "eq.\(draft.userID)")]
            }
            var request = SupabaseHTTP.request(
                url: components.url!, method: isNew ? "POST" : "PATCH", accessToken: token)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.setValue("return=representation", forHTTPHeaderField: "Prefer")
            request.httpBody = try JSONEncoder().encode(draft)
            let (data, response) = try await URLSession.shared.data(for: request)
            do {
                try SupabaseHTTP.ensureSuccess(response, data: data)
            } catch {
                if (error as NSError).code == 409 {
                    throw NSError(domain: "Supabase", code: 409, userInfo: [
                        NSLocalizedDescriptionKey: "That handle is already taken — try another.",
                    ])
                }
                throw error
            }
            if let rows = try? JSONDecoder().decode([UserProfile].self, from: data), let saved = rows.first {
                self.profile = saved
            } else {
                self.profile = draft
            }
            self.needsProfileSetup = false
            // The name a provider handed over now lives in the
            // profile row (or the user replaced it with their own) —
            // the persisted capture has done its job.
            SocialNameStore.clear()
            succeeded = true
        }
        return succeeded
    }

    // MARK: Avatar upload

    /// Uploads a JPEG profile picture to the avatars bucket under the
    /// user's own folder (the bucket's policies require exactly that)
    /// and returns its public URL.
    func uploadAvatar(jpegData: Data) async -> String? {
        guard let token = await validToken(), let userID = session?.userID else { return nil }
        let path = "\(userID)/avatar.jpg"
        let url = SupabaseConfig.storageURL
            .appendingPathComponent("object/avatars/\(path)")
        var request = SupabaseHTTP.request(url: url, method: "PUT", accessToken: token)
        request.setValue("image/jpeg", forHTTPHeaderField: "Content-Type")
        request.setValue("true", forHTTPHeaderField: "x-upsert")
        request.httpBody = jpegData
        guard let (_, response) = try? await URLSession.shared.data(for: request),
              let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            return nil
        }
        return SupabaseConfig.baseURL
            .appendingPathComponent("storage/v1/object/public/avatars/\(path)")
            .absoluteString
    }

    // MARK: Saved items sync

    private struct SavedItemRow: Codable {
        let itemID: String
        let itemType: String

        enum CodingKeys: String, CodingKey {
            case itemID = "item_id"
            case itemType = "item_type"
        }
    }

    /// Two-way merge between the on-device bookmarks and the account's
    /// saved_items rows. Local saves are never wiped: remote items are
    /// unioned in first, then the merged local set is written back, so
    /// signing in on a new device keeps everything from both sides.
    /// Only the types the app owns ('video', 'article') are managed —
    /// rows of other types (saved on the website) are left untouched.
    ///
    /// Re-entrancy control: every bookmark toggle fires a sync, and
    /// two overlapping runs working from different server snapshots
    /// can interleave their writes, so overlapping calls coalesce
    /// into one follow-up run instead.
    private var syncInFlight = false
    private var syncPending = false

    func syncSavedItems() async {
        if syncInFlight {
            syncPending = true
            return
        }
        syncInFlight = true
        defer { syncInFlight = false }
        repeat {
            syncPending = false
            await performSyncSavedItems()
        } while syncPending
    }

    private func performSyncSavedItems() async {
        guard let token = await validToken(), let userID = session?.userID,
              let bookmarks else { return }

        // 1. Fetch remote rows.
        var components = URLComponents(
            url: SupabaseConfig.restURL.appendingPathComponent("saved_items"),
            resolvingAgainstBaseURL: false)!
        components.queryItems = [
            URLQueryItem(name: "select", value: "item_id,item_type"),
            URLQueryItem(name: "user_id", value: "eq.\(userID)"),
        ]
        let getRequest = SupabaseHTTP.request(url: components.url!, method: "GET", accessToken: token)
        guard let (data, response) = try? await URLSession.shared.data(for: getRequest),
              let http = response as? HTTPURLResponse, http.statusCode == 200,
              let rows = try? JSONDecoder().decode([SavedItemRow].self, from: data) else {
            return
        }
        let remoteVideos = Set(rows.filter { $0.itemType == "video" }.map { $0.itemID })
        let remoteArticles = Set(rows.filter { $0.itemType == "article" }.map { $0.itemID })

        // 2. Union remote into local (never removes a local save).
        bookmarks.applyRemoteSaved(videoIDs: remoteVideos, articleIDs: remoteArticles)

        // 3. Write the merged local state back: insert what's missing,
        //    delete managed rows that are no longer saved locally.
        let localVideos = bookmarks.savedVideoIDs
        let localArticles = bookmarks.savedArticleIDs
        var toInsert: [SavedItemRow] = []
        for id in localVideos.subtracting(remoteVideos) {
            toInsert.append(SavedItemRow(itemID: id, itemType: "video"))
        }
        for id in localArticles.subtracting(remoteArticles) {
            toInsert.append(SavedItemRow(itemID: id, itemType: "article"))
        }
        if !toInsert.isEmpty {
            var insertRequest = SupabaseHTTP.request(
                url: SupabaseConfig.restURL.appendingPathComponent("saved_items"),
                method: "POST", accessToken: token)
            insertRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
            insertRequest.setValue("resolution=ignore-duplicates", forHTTPHeaderField: "Prefer")
            struct InsertRow: Encodable {
                let user_id: String
                let item_id: String
                let item_type: String
            }
            let body = toInsert.map { InsertRow(user_id: userID, item_id: $0.itemID, item_type: $0.itemType) }
            insertRequest.httpBody = try? JSONEncoder().encode(body)
            _ = try? await URLSession.shared.data(for: insertRequest)
        }
        for id in remoteVideos.subtracting(localVideos) {
            await deleteSavedItem(id: id, token: token, userID: userID)
        }
        for id in remoteArticles.subtracting(localArticles) {
            await deleteSavedItem(id: id, token: token, userID: userID)
        }

        // 4. Tombstones whose rows are gone from the server (they were
        //    deleted in step 3, or were never pushed) have done their
        //    job; clear them so the sets can't grow without bound.
        bookmarks.clearTombstones(
            videoIDs: bookmarks.removedVideoIDs.subtracting(remoteVideos),
            articleIDs: bookmarks.removedArticleIDs.subtracting(remoteArticles))
    }

    private func deleteSavedItem(id: String, token: String, userID: String) async {
        var components = URLComponents(
            url: SupabaseConfig.restURL.appendingPathComponent("saved_items"),
            resolvingAgainstBaseURL: false)!
        components.queryItems = [
            URLQueryItem(name: "user_id", value: "eq.\(userID)"),
            URLQueryItem(name: "item_id", value: "eq.\(id)"),
        ]
        let request = SupabaseHTTP.request(url: components.url!, method: "DELETE", accessToken: token)
        _ = try? await URLSession.shared.data(for: request)
    }

    // MARK: Account deletion

    /// Calls the delete-account Edge Function, which removes the
    /// profile, the account's saved items (via cascade), its linked
    /// device tokens, and finally the auth user itself. It does NOT
    /// cancel any Plus subscription — the deletion screen says so
    /// before the user ever reaches this call. On success the local
    /// session is cleared; the user is gone, so there is nothing to
    /// sign out of.
    func deleteAccount() async -> Bool {
        guard let token = await validToken() else { return false }
        var succeeded = false
        await run {
            let url = SupabaseConfig.functionsURL.appendingPathComponent("delete-account")
            let request = SupabaseHTTP.request(url: url, method: "POST", accessToken: token)
            let (data, response) = try await URLSession.shared.data(for: request)
            try SupabaseHTTP.ensureSuccess(response, data: data)
            self.session = nil
            self.profile = nil
            self.needsProfileSetup = false
            self.pendingSocialDisplayName = nil
            SocialNameStore.clear()
            SessionVault.clear()
            succeeded = true
        }
        return succeeded
    }

    // MARK: Plumbing

    /// Runs an async throwing operation with the shared busy / error
    /// state the account UI binds to.
    private func run(_ operation: () async throws -> Void) async {
        isBusy = true
        lastError = nil
        do {
            try await operation()
        } catch {
            lastError = (error as NSError).localizedDescription
        }
        isBusy = false
    }
}

// MARK: - OAuth helpers

/// The nonce pair for Sign in with Apple: Apple receives the SHA-256
/// hash on the authorization request, Supabase receives the raw value
/// with the identity token and hashes it the same way to verify the
/// token was minted for this sign-in attempt. Pure functions — the
/// account view calls them from the Apple button's request closure
/// and keeps the raw value in its own state.
enum OAuthNonce {
    static func makeRaw() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        let status = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        precondition(status == errSecSuccess, "SecRandomCopyBytes failed")
        return bytes.map { String(format: "%02x", $0) }.joined()
    }

    static func sha256Hex(_ raw: String) -> String {
        SHA256.hash(data: Data(raw.utf8))
            .map { String(format: "%02x", $0) }.joined()
    }
}

/// Persists the display name a social provider handed over at
/// sign-in, keyed to the user it belongs to. This exists because
/// Apple returns the name ONLY on the first authorization: if the
/// user leaves before finishing profile setup, the in-memory copy
/// dies with that app run and the name is unrecoverable — so the
/// captured name is written to disk at sign-in and read back on the
/// next launch's session restore. A display name is not a
/// credential, so it lives in UserDefaults rather than the Keychain
/// (which is reserved for the session tokens). Cleared when the
/// profile is saved — the name lives in the profile row from then
/// on — and on sign-out and account deletion.
private enum SocialNameStore {
    private static let key = "socialDisplayName.v1"

    private struct Record: Codable {
        let userID: String
        let name: String
    }

    static func save(userID: String, name: String) {
        guard let data = try? JSONEncoder().encode(Record(userID: userID, name: name)) else { return }
        UserDefaults.standard.set(data, forKey: key)
    }

    static func load() -> (userID: String, name: String)? {
        guard let data = UserDefaults.standard.data(forKey: key),
              let record = try? JSONDecoder().decode(Record.self, from: data) else {
            return nil
        }
        return (userID: record.userID, name: record.name)
    }

    static func clear() {
        UserDefaults.standard.removeObject(forKey: key)
    }
}

/// Presentation anchor for the Google ASWebAuthenticationSession:
/// the key window on iOS, the key/main window on macOS.
private final class WebAuthPresentationCoordinator: NSObject, ASWebAuthenticationPresentationContextProviding {
    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        #if canImport(UIKit)
        for scene in UIApplication.shared.connectedScenes {
            guard let windowScene = scene as? UIWindowScene else { continue }
            if let keyWindow = windowScene.windows.first(where: { $0.isKeyWindow }) {
                return keyWindow
            }
            if let firstWindow = windowScene.windows.first {
                return firstWindow
            }
        }
        return ASPresentationAnchor()
        #elseif canImport(AppKit)
        return NSApplication.shared.keyWindow
            ?? NSApplication.shared.mainWindow
            ?? NSApplication.shared.windows.first
            ?? ASPresentationAnchor()
        #else
        return ASPresentationAnchor()
        #endif
    }
}
