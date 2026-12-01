import Foundation
import Combine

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
/// against Supabase Auth, the user's profile row, saved-items sync,
/// and account deletion. Follows the house store pattern — an
/// ObservableObject created in ContentView and injected as an
/// environment object, @MainActor throughout.
///
/// Sign in with Apple is deliberately NOT here yet: the Supabase
/// Apple provider still needs its Apple-side Services ID configured,
/// so a SIWA button could not complete. Email + password is the
/// working path for Build A; SIWA lands once the provider is set up.
@MainActor
final class AuthStore: ObservableObject {
    @Published private(set) var session: SupabaseSession?
    @Published private(set) var profile: UserProfile?
    /// Set after a sign-up that needs email confirmation: the address
    /// to tell the user to check. Cleared on sign-in.
    @Published private(set) var pendingConfirmationEmail: String?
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
        SessionVault.clear()
        // Re-register the device token signed-out, so registrations
        // from now on carry no account link (register-token leaves an
        // existing link in place when no JWT is sent — the function's
        // documented behaviour).
        PushRegistrar.registerCurrentToken()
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
    private func validToken() async -> String? {
        guard let current = session else { return nil }
        if !current.needsRefresh { return current.accessToken }
        if let refreshed = try? await refresh(current) {
            session = refreshed
            return refreshed.accessToken
        }
        return current.accessToken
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
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            _ = data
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
    func syncSavedItems() async {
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
        let remoteVideos = Set(rows.filter { $0.itemType == "video" }.map(\.itemID))
        let remoteArticles = Set(rows.filter { $0.itemType == "article" }.map(\.itemID))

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
