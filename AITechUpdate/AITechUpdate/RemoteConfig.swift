import Foundation

import Combine

import SwiftUI


// MARK: - Remote config (3.2)
//
// Day-to-day copy changes ship by publishing a file, not a build
// (Andrew, Dec 21, 2026): a small config file lives beside content.json
// and flags.json in the same public feed bucket, and the app reads it at
// launch and whenever it returns to the foreground. It carries the More
// tab's "Coming soon" section, the channel's links, the support copy,
// an optional announcement banner, and the minimum-version gate.
//
// Safety rules, matching the feed's and the flags' own design:
//   - The bundled copy (remote-config.json in the app bundle — the same
//     file that seeds the bucket) is the fallback, so the app works
//     offline and on first run before any fetch lands.
//   - The last successfully fetched config is cached in UserDefaults; a
//     failed fetch keeps the cache (and, on first launch, the bundled
//     copy). The app never blocks on this fetch.
//   - A fetched file is validated as a whole before it replaces
//     anything: a malformed or half-broken file is rejected outright,
//     so a bad publish can never leave the More tab half-configured.
//   - Links are only ever used after passing the feed's own HTTPS
//     validator (FeedLinkValidator, FeedService.swift), the same check
//     feed-supplied links already go through.
//   - The minimum-version gate can only ever be armed deliberately:
//     `minimumVersion` ships as "3.1", which every 3.1+ install passes.
//     Raising it in the published file is what turns the gate on.


enum RemoteConfigConfig {

    static let configURL = URL(string: "https://basxgjldmehvfoduhhfy.supabase.co/storage/v1/object/public/feed/remote-config.json")!

    static let fetchTimeout: TimeInterval = 10

    static let cacheKey = "remoteConfigCache"

    /// The UserDefaults key holding the id of the banner the user last
    /// dismissed; a banner only reappears when its id changes.
    static let dismissedBannerKey = "remoteConfigDismissedBannerID"

    /// The config schema this build understands. A published file
    /// declaring a newer schema is rejected (the cache / bundled copy
    /// stays), so a future format change can never break older builds.
    static let supportedSchemaVersion = 1

}


// MARK: - Wire format

/// The wire format of remote-config.json. All fields optional so a
/// partial file still decodes; `validated()` then decides whether the
/// file is complete and sane enough to use at all.
struct RemoteConfigSet: Codable {

    var schemaVersion: Int?

    var minimumVersion: String?

    var updateMessage: String?

    var appStoreURL: String?

    var comingSoon: ComingSoon?

    var links: Links?

    var support: Support?

    var banner: Banner?

    /// 3.3: the Plus knobs — the early-access window (also the app-side
    /// kill switch: 0 turns early access off), the free archive cap,
    /// and whether the Plus screen may show the free-trial wording
    /// (only once the introductory offer exists in App Store Connect).
    var plus: Plus?


    struct ComingSoon: Codable {

        var title: String?

        var rows: [Row]?

    }


    struct Row: Codable, Identifiable {

        var id: String?

        /// SF Symbol name, e.g. "applewatch".
        var symbol: String?

        var title: String?

        var subtitle: String?

    }


    struct Links: Codable {

        var website: String?

        var support: String?

        var privacy: String?

        var terms: String?

        var channel: String?

        var subscribe: String?

        var donatePayPal: String?

        var donateCard: String?

        var merchStore: String?

    }


    struct Support: Codable {

        var intro: String?

        var donateSubtitle: String?

        var helpSubtitle: String?

        var merchTrackingNote: String?

        var supportEmail: String?

    }


    struct Banner: Codable {

        var enabled: Bool?

        /// Changes whenever a new banner is published; dismissal is
        /// remembered per id.
        var id: String?

        var text: String?

        var linkURL: String?

    }


    struct Plus: Codable {

        /// Hours a new story stays Plus-only. The publish pipeline
        /// reads this when stamping `plusEarlyUntil`; the app reads
        /// it only as an on/off switch (0 = early access off).
        var earlyAccessHours: Double?

        /// How many recent stories free installs see; supporters get
        /// the full archive. 0 or absent = no cap.
        var freeArchiveLimit: Int?

        /// Whether the Plus screen may use the free-trial wording.
        /// Stays false until the trial actually exists in App Store
        /// Connect (see plus-package/PLUS-PACKAGE.md).
        var showTrialCopy: Bool?

    }

}


// MARK: - Validation

extension RemoteConfigSet {

    /// True when a dotted-numeric version string ("3", "3.1", "3.2.1")
    /// parses cleanly. Anything else is not a version the gate may use.
    static func isValidVersion(_ string: String) -> Bool {

        let parts = string.split(separator: ".", omittingEmptySubsequences: false)

        return !parts.isEmpty && parts.allSatisfy { part in

            !part.isEmpty && part.allSatisfy(\.isNumber)

        }

    }


    /// Dotted-numeric comparison: negative when `lhs` is the older
    /// version, zero when equal, positive when newer. Missing trailing
    /// components count as zero ("3.1" == "3.1.0").
    static func compareVersions(_ lhs: String, _ rhs: String) -> Int {

        let a = lhs.split(separator: ".").map { Int($0) ?? 0 }

        let b = rhs.split(separator: ".").map { Int($0) ?? 0 }

        for index in 0..<max(a.count, b.count) {

            let x = index < a.count ? a[index] : 0

            let y = index < b.count ? b[index] : 0

            if x != y { return x < y ? -1 : 1 }

        }

        return 0

    }


    /// Whole-file validation. A fetched config is used only when every
    /// section it carries is complete and every link it carries is a
    /// valid HTTPS URL; otherwise the caller keeps whatever it already
    /// had. (Sections may be absent entirely — accessors fall back to
    /// the bundled values per section — but a present section must be
    /// whole.)
    func validated() -> RemoteConfigSet? {

        guard let schemaVersion, schemaVersion <= RemoteConfigConfig.supportedSchemaVersion else { return nil }

        guard let minimumVersion, Self.isValidVersion(minimumVersion) else { return nil }

        guard let appStoreURL,
              FeedLinkValidator.sanitizedHTTPSURLString(appStoreURL) != nil else { return nil }

        if let comingSoon {

            guard let title = comingSoon.title, !title.isEmpty,
                  let rows = comingSoon.rows else { return nil }

            for row in rows {

                guard let id = row.id, !id.isEmpty,
                      let symbol = row.symbol, !symbol.isEmpty,
                      let title = row.title, !title.isEmpty,
                      let subtitle = row.subtitle, !subtitle.isEmpty
                else { return nil }

            }

        }

        if let links {

            let all = [links.website, links.support, links.privacy, links.terms,
                       links.channel, links.subscribe, links.donatePayPal,
                       links.donateCard, links.merchStore]

            guard all.allSatisfy({ $0 != nil && FeedLinkValidator.sanitizedHTTPSURLString($0!) != nil })
            else { return nil }

        }

        if let support {

            guard support.intro?.isEmpty == false,
                  support.donateSubtitle?.isEmpty == false,
                  support.helpSubtitle?.isEmpty == false,
                  support.merchTrackingNote?.isEmpty == false,
                  support.supportEmail?.isEmpty == false
            else { return nil }

        }

        if let banner, banner.enabled == true {

            guard banner.id?.isEmpty == false, banner.text?.isEmpty == false else { return nil }

            if let link = banner.linkURL,
               FeedLinkValidator.sanitizedHTTPSURLString(link) == nil { return nil }

        }

        if let plus {

            // The Plus section's fields are independent switches; the
            // only way it can be *wrong* is a negative number, which
            // has no meaning for either knob.
            if let hours = plus.earlyAccessHours, hours < 0 { return nil }

            if let limit = plus.freeArchiveLimit, limit < 0 { return nil }

        }

        return self

    }

}


// MARK: - Bundled fallback

extension RemoteConfigSet {

    /// The bundled copy of remote-config.json, decoded from the app
    /// bundle. This is the same file that seeds the storage bucket, so
    /// the fallback can never drift from the published starting point.
    /// Nil only if the resource is missing or unreadable — the store
    /// then falls back to `hardcodedDefault`.
    static func loadBundled() -> RemoteConfigSet? {

        guard let url = Bundle.main.url(forResource: "remote-config", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode(RemoteConfigSet.self, from: data)
        else { return nil }

        return decoded.validated()

    }


    /// Last-resort values, used only if the bundled resource itself is
    /// missing. Mirrors the seeded remote-config.json exactly; kept so
    /// the app still has working links and a disarmed gate no matter
    /// what.
    static let hardcodedDefault = RemoteConfigSet(
        schemaVersion: 1,
        minimumVersion: "3.1",
        updateMessage: "A newer version of AI Tech Update is available. Please update to keep reading and watching — this version is no longer supported.",
        appStoreURL: "https://apps.apple.com/ca/app/id6837821162",
        comingSoon: ComingSoon(
            title: "Coming soon in 3.1",
            rows: [
                Row(id: "watch", symbol: "applewatch", title: "Apple Watch app", subtitle: "Headlines and summaries on your wrist"),
                Row(id: "vision", symbol: "visionpro", title: "Vision Pro app", subtitle: "The feed in a big spatial window"),
                Row(id: "tv", symbol: "tv", title: "Apple TV app", subtitle: "The feed on your big screen"),
                Row(id: "mac", symbol: "desktopcomputer", title: "Mac app", subtitle: "The feed in a window on your Mac")
            ]
        ),
        links: Links(
            website: "https://aitechupdate.ca",
            support: "https://aitechupdate.ca/contact.html",
            privacy: "https://aitechupdate.ca/#privacy",
            terms: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula",
            channel: "https://www.youtube.com/@AITechUpdateHQ",
            subscribe: "https://www.youtube.com/@AITechUpdateHQ?sub_confirmation=1",
            donatePayPal: "https://www.paypal.com/paypalme/AITechUpdateHQ",
            donateCard: "https://donate.stripe.com/4gMbJ28AGb6e3Y8996dMI06",
            merchStore: "https://aitechupdate-merch.netlify.app"
        ),
        support: Support(
            intro: "The channel is free for everyone, and it stays that way. If it has helped you, a membership or a one-time donation helps keep it going — no hype, no pressure.",
            donateSubtitle: "One-time support, handled securely on the web",
            helpSubtitle: "Reports and feedback go straight to the team",
            merchTrackingNote: "Shopping in the merch store? Every order includes tracking — when your order ships, we'll email you the tracking link.",
            supportEmail: "aitechupdatehq@gmail.com"
        ),
        banner: Banner(enabled: false, id: "", text: "", linkURL: nil),
        plus: Plus(earlyAccessHours: 24, freeArchiveLimit: 20, showTrialCopy: false)
    )

}


// MARK: - Store

@MainActor
final class RemoteConfig: ObservableObject {

    @Published private(set) var current: RemoteConfigSet


    init() {

        // Cache first (last known-good published config), then the
        // bundled copy, then the hardcoded mirror — in that order, so
        // the app opens with the best values it already has and never
        // waits on the network.

        if let data = UserDefaults.standard.data(forKey: RemoteConfigConfig.cacheKey),
           let cached = try? JSONDecoder().decode(RemoteConfigSet.self, from: data),
           let valid = cached.validated() {

            current = valid

        } else if let bundled = RemoteConfigSet.loadBundled() {

            current = bundled

        } else {

            current = .hardcodedDefault

        }

    }


    /// Fetch the latest config; keep the current values on any failure
    /// or on a file that fails validation.
    func refresh() async {

        var request = URLRequest(url: RemoteConfigConfig.configURL)

        request.timeoutInterval = RemoteConfigConfig.fetchTimeout

        request.cachePolicy = .reloadIgnoringLocalCacheData

        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let decoded = try? JSONDecoder().decode(RemoteConfigSet.self, from: data),
              let valid = decoded.validated()
        else { return }

        current = valid

        if let encoded = try? JSONEncoder().encode(valid) {

            UserDefaults.standard.set(encoded, forKey: RemoteConfigConfig.cacheKey)

        }

    }


    // MARK: Minimum-version gate

    /// The version of the running app, as the App Store knows it.
    var appVersion: String {

        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"

    }


    /// True when the published minimum version is newer than the
    /// running app — the app then shows the "please update" screen
    /// instead of the tabs. Equal versions pass.
    var updateRequired: Bool {

        guard let minimum = current.minimumVersion,
              RemoteConfigSet.isValidVersion(minimum) else { return false }

        return RemoteConfigSet.compareVersions(appVersion, minimum) < 0

    }


    /// The App Store page the update screen sends people to. Falls
    /// back to the app's known listing if the config value is somehow
    /// unusable (validation should already have caught that).
    var appStoreURL: URL {

        if let string = current.appStoreURL,
           let sanitized = FeedLinkValidator.sanitizedHTTPSURLString(string),
           let url = URL(string: sanitized) {

            return url

        }

        return URL(string: "https://apps.apple.com/ca/app/id6837821162")!

    }


    var updateMessage: String {

        current.updateMessage ?? RemoteConfigSet.hardcodedDefault.updateMessage ?? ""

    }


    // MARK: Coming soon (More tab)

    var comingSoonTitle: String {

        current.comingSoon?.title ?? RemoteConfigSet.hardcodedDefault.comingSoon?.title ?? ""

    }


    var comingSoonRows: [RemoteConfigSet.Row] {

        current.comingSoon?.rows ?? RemoteConfigSet.hardcodedDefault.comingSoon?.rows ?? []

    }


    // MARK: Links

    /// A config link as a URL, validated the same way feed links are;
    /// nil when the config carries no usable value, so callers can
    /// fall back to the compiled-in `Channel` constants.
    func link(_ keyPath: KeyPath<RemoteConfigSet.Links, String?>) -> URL? {

        guard let string = current.links?[keyPath: keyPath],
              let sanitized = FeedLinkValidator.sanitizedHTTPSURLString(string)
        else { return nil }

        return URL(string: sanitized)

    }


    var websiteURL: URL { link(\.website) ?? Channel.websiteURL }

    var supportURL: URL? { link(\.support) }

    var privacyURL: URL { link(\.privacy) ?? URL(string: "https://aitechupdate.ca/#privacy")! }

    var termsURL: URL { link(\.terms) ?? URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula")! }

    var channelURL: URL { link(\.channel) ?? Channel.channelURL }

    var subscribeURL: URL { link(\.subscribe) ?? Channel.subscribeURL }

    var donatePayPalURL: URL { link(\.donatePayPal) ?? Channel.donateURL }

    var donateCardURL: URL? { link(\.donateCard) ?? Channel.donateCardURL }

    var merchStoreURL: URL? { link(\.merchStore) }


    // MARK: Support copy

    var supportIntro: String {

        current.support?.intro ?? RemoteConfigSet.hardcodedDefault.support?.intro ?? ""

    }


    var donateSubtitle: String {

        current.support?.donateSubtitle ?? RemoteConfigSet.hardcodedDefault.support?.donateSubtitle ?? ""

    }


    var helpSubtitle: String {

        current.support?.helpSubtitle ?? RemoteConfigSet.hardcodedDefault.support?.helpSubtitle ?? ""

    }


    var merchTrackingNote: String {

        current.support?.merchTrackingNote ?? RemoteConfigSet.hardcodedDefault.support?.merchTrackingNote ?? ""

    }


    var supportEmail: String {

        current.support?.supportEmail ?? RemoteConfigSet.hardcodedDefault.support?.supportEmail ?? ""

    }


    // MARK: Banner

    /// The banner to show, if one is published, enabled, and not
    /// already dismissed under its current id.
    var activeBanner: RemoteConfigSet.Banner? {

        guard let banner = current.banner,
              banner.enabled == true,
              let id = banner.id, !id.isEmpty,
              let text = banner.text, !text.isEmpty,
              UserDefaults.standard.string(forKey: RemoteConfigConfig.dismissedBannerKey) != id
        else { return nil }

        return banner

    }


    func dismissBanner() {

        guard let id = current.banner?.id else { return }

        UserDefaults.standard.set(id, forKey: RemoteConfigConfig.dismissedBannerKey)

    }


    var bannerLinkURL: URL? {

        guard let string = current.banner?.linkURL,
              let sanitized = FeedLinkValidator.sanitizedHTTPSURLString(string)
        else { return nil }

        return URL(string: sanitized)

    }


    // MARK: Plus (3.3)

    /// Early access is on unless the published config zeroes the
    /// window. The stamps in the feed are absolute, so this value is
    /// the kill switch, not the clock (see PlusFeed in FeedService).
    var plusEarlyAccessEnabled: Bool {

        (current.plus?.earlyAccessHours
            ?? RemoteConfigSet.hardcodedDefault.plus?.earlyAccessHours
            ?? 24) > 0

    }


    /// How many recent stories a free install sees; nil = no cap.
    var plusFreeArchiveLimit: Int? {

        guard let limit = current.plus?.freeArchiveLimit
            ?? RemoteConfigSet.hardcodedDefault.plus?.freeArchiveLimit,
              limit > 0 else { return nil }

        return limit

    }


    /// Whether the Plus screen may show the free-trial wording. The
    /// screen ALSO checks the offer really exists on the product, so
    /// the copy can never promise a trial that isn't there.
    var plusShowTrialCopy: Bool {

        current.plus?.showTrialCopy ?? false

    }

}


// MARK: - Update-required screen

/// The minimum-version gate's screen: shown instead of the tabs when
/// the published config says this build is too old. Deliberately
/// plain — the one job is to get the person to the App Store page.
struct UpdateRequiredView: View {

    let message: String

    let appStoreURL: URL


    var body: some View {

        ZStack {

            BrandBackground()

            VStack(spacing: 16) {

                Image(systemName: "arrow.down.app.fill")

                    .font(.system(size: 44, weight: .semibold))

                    .foregroundColor(.accentText)

                Text(L("Please update"))

                    .font(.title3)

                    .fontWeight(.bold)

                    .foregroundColor(.primaryText)

                Text(message)

                    .font(.subheadline)

                    .foregroundColor(.secondaryText)

                    .multilineTextAlignment(.center)

                Link(destination: appStoreURL) {

                    Label(L("Update on the App Store"), systemImage: "arrow.down.app")

                        .frame(maxWidth: .infinity)

                }

                .glassButton(prominent: true)

                .tint(Color.brandLime)

                .foregroundColor(Color.brandNavy)

                .padding(.top, 8)

            }

            .padding(24)

            .frame(maxWidth: 480)

        }

    }

}
