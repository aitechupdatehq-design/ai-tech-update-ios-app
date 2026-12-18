import Foundation
import Combine

// MARK: - Remote feature flags (3.1)
//
// Features roll out in phases (Andrew, Dec 3, 2026): a small flags file
// lives beside content.json in the same public feed bucket, and the app
// reads it at launch and whenever it returns to the foreground. A feature
// can be switched on gradually — or off instantly — without an App Store
// review cycle.
//
// Safety rules, matching the feed's own design:
//   - Every flag defaults to OFF in code, so a brand-new feature ships
//     dark and is lit up remotely only when it is ready.
//   - The last successfully fetched flags are cached in UserDefaults; a
//     failed or malformed fetch keeps the cache (and, on first launch,
//     the all-off defaults). The app never blocks on this fetch.

enum FeatureFlagConfig {
    static let flagsURL = URL(string: "https://basxgjldmehvfoduhhfy.supabase.co/storage/v1/object/public/feed/flags.json")!
    static let fetchTimeout: TimeInterval = 10
    static let cacheKey = "featureFlagsCache"
}

/// The wire format of flags.json. All fields optional so a partial file
/// still decodes; anything absent reads as off.
struct FeatureFlagSet: Codable {
    var verdictTracker: Bool?
    var kickstarterCard: Bool?
    var audioMode: Bool?
    var ipadLayout: Bool?
    var frenchStories: Bool?
    var shop: Bool?
    var readAloud: Bool?

    static let allOff = FeatureFlagSet()
}

@MainActor
final class FeatureFlags: ObservableObject {
    @Published private(set) var current: FeatureFlagSet

    init() {
        if let data = UserDefaults.standard.data(forKey: FeatureFlagConfig.cacheKey),
           let cached = try? JSONDecoder().decode(FeatureFlagSet.self, from: data) {
            current = cached
        } else {
            current = .allOff
        }
    }

    var verdictTracker: Bool { current.verdictTracker ?? false }
    var kickstarterCard: Bool { current.kickstarterCard ?? false }
    var audioMode: Bool { current.audioMode ?? false }
    var ipadLayout: Bool { current.ipadLayout ?? false }
    var frenchStories: Bool { current.frenchStories ?? false }
    var shop: Bool { current.shop ?? false }
    var readAloud: Bool { current.readAloud ?? false }

    /// Fetch the latest flags; keep the current values on any failure.
    func refresh() async {
        var request = URLRequest(url: FeatureFlagConfig.flagsURL)
        request.timeoutInterval = FeatureFlagConfig.fetchTimeout
        request.cachePolicy = .reloadIgnoringLocalCacheData
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let decoded = try? JSONDecoder().decode(FeatureFlagSet.self, from: data)
        else { return }
        current = decoded
        if let encoded = try? JSONEncoder().encode(decoded) {
            UserDefaults.standard.set(encoded, forKey: FeatureFlagConfig.cacheKey)
        }
    }
}
