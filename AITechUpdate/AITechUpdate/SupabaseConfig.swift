import Foundation

// MARK: - Supabase configuration (accounts backend, 2.0)

/// The app talks to the AI Tech Update Supabase project directly over
/// REST — Auth for accounts, PostgREST for the profiles / saved_items
/// tables, Storage for avatar uploads, and Edge Functions for token
/// registration and account deletion. No third-party SDK: the project
/// has no Swift Package dependencies, and everything the backend
/// exposes is a plain HTTPS call (see ai-tech-update-push/DEPLOY.md).
///
/// The publishable key is a public client key — it is designed to ship
/// inside apps and grants nothing on its own; Row Level Security on
/// the tables is what protects the data. It is NOT the service-role
/// key, which must never appear in the app.
enum SupabaseConfig {
    static let baseURL = URL(string: "https://basxgjldmehvfoduhhfy.supabase.co")!
    static let publishableKey = "sb_publishable_Pp__XNM_5IRsggE_YT5bMA_RhgXcTsH"

    static var authURL: URL { baseURL.appendingPathComponent("auth/v1") }
    static var restURL: URL { baseURL.appendingPathComponent("rest/v1") }
    static var functionsURL: URL { baseURL.appendingPathComponent("functions/v1") }
    static var storageURL: URL { baseURL.appendingPathComponent("storage/v1") }

    /// OAuth (Google) sign-in returns to the app through this custom
    /// URL scheme, registered in Info.plist under CFBundleURLTypes.
    /// The full redirect URL must also sit on the Supabase project's
    /// redirect allowlist (Authentication → URL Configuration) or the
    /// provider flow ends on an error page instead of in the app.
    static let oauthRedirectScheme = "aitechupdate"
    static var oauthRedirectURL: URL { URL(string: "\(oauthRedirectScheme)://auth-callback")! }

    /// The four push / profile topics, matching the CHECK constraints
    /// on profiles.favourite_topics and device_tokens topics.
    static let topics = ["apple", "ai", "rumours", "shorts"]

    static func topicLabel(_ topic: String) -> String {
        switch topic {
        case "apple": return "Apple"
        case "ai": return "AI"
        case "rumours": return "Rumours"
        case "shorts": return "Shorts"
        default: return topic
        }
    }
}

// MARK: - Shared request plumbing

/// Builds a URLRequest carrying the headers every Supabase call needs:
/// the publishable key as `apikey`, and — when a user is signed in —
/// their JWT as the bearer token. PostgREST and Storage act as that
/// user, so Row Level Security applies exactly as designed.
enum SupabaseHTTP {
    static func request(url: URL, method: String, accessToken: String?) -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = 15
        request.setValue(SupabaseConfig.publishableKey, forHTTPHeaderField: "apikey")
        if let accessToken {
            request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        }
        return request
    }

    /// The error shape PostgREST and Auth both return on failure.
    struct APIError: Decodable {
        let code: String?
        let message: String?
        let msg: String?
        let errorDescription: String?

        enum CodingKeys: String, CodingKey {
            case code, message, msg
            case errorDescription = "error_description"
        }

        var displayMessage: String {
            message ?? errorDescription ?? msg ?? "Something went wrong. Please try again."
        }
    }

    /// Throws a friendly NSError when the response is not 2xx, decoding
    /// the API error body when there is one.
    static func ensureSuccess(_ response: URLResponse, data: Data) throws {
        guard let http = response as? HTTPURLResponse else { return }
        guard (200..<300).contains(http.statusCode) else {
            if let apiError = try? JSONDecoder().decode(APIError.self, from: data) {
                throw NSError(domain: "Supabase", code: http.statusCode,
                              userInfo: [NSLocalizedDescriptionKey: apiError.displayMessage])
            }
            throw NSError(domain: "Supabase", code: http.statusCode,
                          userInfo: [NSLocalizedDescriptionKey: "Request failed (\(http.statusCode)). Please try again."])
        }
    }
}
