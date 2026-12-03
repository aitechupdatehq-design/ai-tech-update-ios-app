import Foundation
import Security

// MARK: - Keychain storage for the account session

/// Minimal Keychain wrapper for one piece of data: the signed-in
/// user's Supabase session (access + refresh tokens). Tokens are
/// credentials, so they live in the Keychain — never in UserDefaults,
/// which is plain text on disk. Everything here is synchronous; the
/// session is tiny and read at most a few times per launch.
enum KeychainStore {
    private static let service = "com.aitechupdate.app.supabase"
    private static let account = "session"

    private static var baseQuery: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }

    static func save(_ data: Data) {
        SecItemDelete(baseQuery as CFDictionary)
        var attributes = baseQuery
        attributes[kSecValueData as String] = data
        // 3.1 (security item 2): ThisDeviceOnly — the session must not
        // ride along in an encrypted backup restored onto a different
        // device. Items saved by earlier builds keep their original
        // accessibility until the next save rewrites them with this
        // one; loading is unaffected either way.
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(attributes as CFDictionary, nil)
    }

    static func load() -> Data? {
        var query = baseQuery
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess else {
            return nil
        }
        return result as? Data
    }

    static func clear() {
        SecItemDelete(baseQuery as CFDictionary)
    }
}

// MARK: - Session model + vault

/// A Supabase Auth session, as returned by the token endpoints.
struct SupabaseSession: Codable, Equatable {
    let accessToken: String
    let refreshToken: String
    /// Absolute expiry of the access token, computed at decode time
    /// from the server's relative `expires_in`.
    let expiresAt: Date
    let userID: String
    let email: String?

    enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
        case refreshToken = "refresh_token"
        case expiresAt = "expires_at"
        case user
    }

    private struct UserPart: Codable {
        let id: String
        let email: String?
    }

    init(accessToken: String, refreshToken: String, expiresAt: Date,
         userID: String, email: String?) {
        self.accessToken = accessToken
        self.refreshToken = refreshToken
        self.expiresAt = expiresAt
        self.userID = userID
        self.email = email
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        accessToken = try container.decode(String.self, forKey: .accessToken)
        refreshToken = try container.decode(String.self, forKey: .refreshToken)
        if let absolute = try container.decodeIfPresent(Double.self, forKey: .expiresAt) {
            expiresAt = Date(timeIntervalSince1970: absolute)
        } else {
            // Auth responses carry expires_in (seconds from now) rather
            // than an absolute stamp in some shapes; SessionVault
            // re-stamps on save, so a short default here is only a
            // fallback for the first decode.
            expiresAt = Date().addingTimeInterval(3600)
        }
        let user = try container.decode(UserPart.self, forKey: .user)
        userID = user.id
        email = user.email
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(accessToken, forKey: .accessToken)
        try container.encode(refreshToken, forKey: .refreshToken)
        try container.encode(expiresAt.timeIntervalSince1970, forKey: .expiresAt)
        try container.encode(UserPart(id: userID, email: email), forKey: .user)
    }

    /// True when the access token is expired or close enough that a
    /// refresh should happen before the next call.
    var needsRefresh: Bool {
        Date().addingTimeInterval(60) >= expiresAt
    }
}

/// Reads and writes the persisted session. PushRegistrar uses this to
/// find the current access token without depending on AuthStore, so a
/// token delivered by the system delegate can be registered with the
/// right account link.
enum SessionVault {
    static func load() -> SupabaseSession? {
        guard let data = KeychainStore.load() else { return nil }
        return try? JSONDecoder().decode(SupabaseSession.self, from: data)
    }

    static func save(_ session: SupabaseSession) {
        if let data = try? JSONEncoder().encode(session) {
            KeychainStore.save(data)
        }
    }

    static func clear() {
        KeychainStore.clear()
    }

    static var currentAccessToken: String? {
        load()?.accessToken
    }
}
