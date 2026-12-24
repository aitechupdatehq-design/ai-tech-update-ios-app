import SwiftUI
import Foundation
import CoreImage
import CoreImage.CIFilterBuiltins
import Combine
import StoreKit

// AI Tech Update — native tvOS app (v1)
// The story feed on the big screen: a focus-driven grid of story cards
// (Siri Remote) opening into a 10-foot reading view. Video is NOT played
// in the app: tvOS has no web view and no browser, so a story's video is
// handed off to the YouTube app on the Apple TV (youtube:// deep link),
// with a QR code of the watch URL on screen as the fallback so the reader
// can open it on a phone instead.
// Reads the same live content feed as the iPhone app, the website, the
// visionOS app and the Mac app. SwiftUI + Foundation (+ CoreImage for the
// QR hand-off): no UIKit, no WebKit.
//
// App Review fix (same Guideline 2.1(b) issue the visionOS review
// flagged): the tvOS app had no AI Tech Update Plus surface at all. The
// TV target shares the iOS app's bundle ID, so the same product applies.
// This file now carries a self-contained StoreKit 2 membership store
// (TVMembershipStore, the iOS MembershipStore's logic) and a Plus screen
// reachable from a "Plus" button in the main view's toolbar, beside
// Refresh (TVPlusView).

// MARK: - Feed wire format (matches the shared content.json)

struct TVFeedItem: Decodable, Identifiable, Hashable {
    let id: String
    let title: String
    let date: String
    let category: String
    let type: String
    let youtubeId: String?
    let summary: String?
    let article: String?
    let label: String?

    var honestyLabel: String {
        if let label, !label.isEmpty { return label }
        return category == "rumours" || category == "rumors" ? "Rumour" : "Reported"
    }

    /// The YouTube ID when it has the shape of a real one
    /// ([A-Za-z0-9_-]{6,20}, the iOS app's FeedLinkValidator rule);
    /// anything else from the feed is treated as "no video" rather
    /// than interpolated into a URL.
    var validYouTubeID: String? {
        guard let youtubeId, youtubeId.count >= 6, youtubeId.count <= 20,
              youtubeId.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") })
        else { return nil }
        return youtubeId
    }

    /// Deep link into the YouTube app on Apple TV. The scheme is
    /// undocumented by YouTube but is the established hand-off
    /// (youtube://watch?v=…); LSApplicationQueriesSchemes in Info.plist
    /// declares "youtube" so the system can route it.
    var youtubeDeepLink: URL? {
        validYouTubeID.map { URL(string: "youtube://watch?v=\($0)")! }
    }

    /// The plain watch URL, shown as text and encoded in the QR code
    /// for the phone hand-off when the YouTube app isn't on the TV.
    var youtubeWatchURL: URL? {
        validYouTubeID.map { URL(string: "https://www.youtube.com/watch?v=\($0)")! }
    }

    var categoryTitle: String {
        switch category {
        case "ai": return "AI"
        case "rumours": return "Rumours"
        case "shorts": return "Shorts"
        default: return "Apple"
        }
    }
}

private struct TVFeedEnvelope: Decodable {
    let stories: [TVFeedItem]?
    let items: [TVFeedItem]?
    var all: [TVFeedItem] { stories ?? items ?? [] }
}

enum TVFeed {
    static let url = URL(string: "https://basxgjldmehvfoduhhfy.supabase.co/storage/v1/object/public/feed/content.json")!

    static func decode(_ data: Data) -> [TVFeedItem] {
        let decoder = JSONDecoder()
        if let items = try? decoder.decode([TVFeedItem].self, from: data) { return items }
        if let envelope = try? decoder.decode(TVFeedEnvelope.self, from: data) { return envelope.all }
        return []
    }
}

@MainActor
final class TVFeedStore: ObservableObject {
    @Published var stories: [TVFeedItem] = []
    @Published var loadFailed = false
    @Published var isLoading = false

    func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            let (data, _) = try await URLSession.shared.data(from: TVFeed.url)
            stories = TVFeed.decode(data)
            loadFailed = stories.isEmpty
        } catch {
            loadFailed = true
        }
    }
}

// MARK: - Membership (StoreKit 2)

/// AI Tech Update Plus on tvOS — the same supporter subscription the
/// iPhone app sells. The TV target shares the iOS app's bundle ID
/// (com.aitechupdate.app), so the product created in App Store Connect
/// (com.aitechupdate.app.plus.monthly) is the same product here. This is
/// the iOS MembershipStore's logic, kept in this file so the TV app
/// stays self-contained like the rest of it: it loads the product, tracks
/// whether the supporter entitlement is active, and handles buying and
/// restoring.
@MainActor
final class TVMembershipStore: ObservableObject {
    static let monthlyProductID = "com.aitechupdate.app.plus.monthly"
    static let annualProductID = "com.aitechupdate.app.plus.annual"
    static let allProductIDs = [monthlyProductID, annualProductID]
    static let supporterProductIDs: Set<String> = [monthlyProductID, annualProductID]

    @Published private(set) var monthlyProduct: Product?
    @Published private(set) var annualProduct: Product?

    /// The monthly product, under its pre-3.3 name.
    var product: Product? { monthlyProduct }
    @Published private(set) var isSupporter = false
    @Published private(set) var isWorking = false
    @Published var message: String?

    private var updatesTask: Task<Void, Never>?

    init() {
        updatesTask = listenForTransactions()
        Task {
            await loadProduct()
            await refreshEntitlement()
        }
    }

    deinit {
        updatesTask?.cancel()
    }

    func loadProduct() async {
        do {
            let products = try await Product.products(for: Self.allProductIDs)
            monthlyProduct = products.first { $0.id == Self.monthlyProductID }
            annualProduct = products.first { $0.id == Self.annualProductID }
        } catch {
            monthlyProduct = nil
            annualProduct = nil
        }
    }

    /// The monthly plan's introductory offer, when App Store Connect
    /// has one (the 3.3 free trial, once created — see
    /// plus-package/PLUS-PACKAGE.md); nil until then.
    var monthlyIntroductoryOffer: Product.SubscriptionOffer? {
        monthlyProduct?.subscription?.introductoryOffer
    }

    /// True only when the monthly plan really carries a free-trial
    /// introductory offer right now — the Plus screen's trial lines
    /// key off this, never off copy alone. (This app has no remote
    /// config; StoreKit's own answer is the gate here.)
    var hasMonthlyFreeTrial: Bool {
        monthlyIntroductoryOffer?.paymentMode == .freeTrial
    }

    /// The entitlement is whatever Apple's current-entitlements stream
    /// says — never a local flag that could drift from reality.
    func refreshEntitlement() async {
        var active = false
        for await result in Transaction.currentEntitlements {
            if case .verified(let transaction) = result,
               Self.supporterProductIDs.contains(transaction.productID),
               transaction.revocationDate == nil {
                active = true
            }
        }
        isSupporter = active
    }

    /// Buys whichever plan the user tapped (monthly or annual).
    func purchase(_ product: Product) async {
        isWorking = true
        defer { isWorking = false }
        do {
            let result = try await product.purchase()
            switch result {
            case .success(let verification):
                if case .verified(let transaction) = verification {
                    await transaction.finish()
                    await refreshEntitlement()
                    message = "Thank you — you're now a supporter."
                } else {
                    message = "Apple couldn't verify that purchase. If you were charged, tap Restore Purchases."
                }
            case .userCancelled:
                break
            case .pending:
                message = "Your purchase is pending approval. It will activate here once Apple confirms it."
            @unknown default:
                break
            }
        } catch {
            message = "The purchase didn't go through. Nothing was charged — you can try again."
        }
    }

    /// The pre-3.3 entry point: buys the monthly plan.
    func purchase() async {
        guard let monthlyProduct else { return }
        await purchase(monthlyProduct)
    }

    func restore() async {
        isWorking = true
        defer { isWorking = false }
        try? await AppStore.sync()
        await refreshEntitlement()
        message = isSupporter ? "Your membership is active — thank you." : "No active membership was found for your Apple ID."
    }

    private func listenForTransactions() -> Task<Void, Never> {
        Task { [weak self] in
            for await result in Transaction.updates {
                if case .verified(let transaction) = result {
                    await transaction.finish()
                }
                await self?.refreshEntitlement()
            }
        }
    }
}

// MARK: - Brand

enum Brand {
    static let navy = Color(red: 0.027, green: 0.094, blue: 0.169) // #07182B
    static let lime = Color(red: 0.639, green: 0.902, blue: 0.208) // #A3E635
    static let amber = Color(red: 0.961, green: 0.620, blue: 0.043) // #F59E0B
}

func tvLabelColor(_ label: String) -> Color {
    switch label.lowercased() {
    case "confirmed": return Brand.lime
    case "rumour", "rumor": return Brand.amber
    default: return .secondary
    }
}

struct TVLabelChip: View {
    let text: String
    var body: some View {
        Text(text.uppercased())
            .font(.caption.weight(.bold))
            .foregroundStyle(tvLabelColor(text))
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .overlay(
                Capsule().stroke(tvLabelColor(text), lineWidth: 2)
            )
    }
}

// MARK: - QR hand-off (scan with a phone to open the video there)

struct TVQRCodeView: View {
    let url: URL

    private var qrImage: CGImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(url.absoluteString.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }
        let scaled = output.transformed(by: CGAffineTransform(scaleX: 10, y: 10))
        return CIContext().createCGImage(scaled, from: scaled.extent)
    }

    var body: some View {
        if let qrImage {
            Image(qrImage, scale: 1, label: Text("QR code for this story's video"))
                .interpolation(.none)
                .resizable()
                .frame(width: 220, height: 220)
                .background(Color.white)
                .clipShape(RoundedRectangle(cornerRadius: 12))
        }
    }
}

// MARK: - Views

struct TVHomeView: View {
    @StateObject private var store = TVFeedStore()
    @StateObject private var membership = TVMembershipStore()
    @State private var showingPlus = false

    private let columns = [
        GridItem(.adaptive(minimum: 520), spacing: 48)
    ]

    var body: some View {
        NavigationStack {
            Group {
                if store.stories.isEmpty {
                    ContentUnavailableView {
                        Label("AI Tech Update", systemImage: "newspaper")
                    } description: {
                        Text(store.loadFailed
                             ? "Couldn't load stories. Check the Apple TV's connection, then choose Refresh."
                             : "Loading the latest stories…")
                    }
                } else {
                    ScrollView {
                        LazyVGrid(columns: columns, spacing: 48) {
                            ForEach(store.stories) { story in
                                NavigationLink(value: story) {
                                    TVStoryCard(story: story)
                                }
                                .buttonStyle(.borderless)
                            }
                        }
                        .padding(64)
                    }
                }
            }
            .navigationTitle("AI Tech Update — no hype, no fluff")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        showingPlus = true
                    } label: {
                        Label("Plus", systemImage: "crown.fill")
                    }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        Task { await store.load() }
                    } label: {
                        Label("Refresh", systemImage: "arrow.clockwise")
                    }
                    .disabled(store.isLoading)
                }
            }
            .sheet(isPresented: $showingPlus) {
                TVPlusView(store: membership)
            }
            .navigationDestination(for: TVFeedItem.self) { story in
                TVStoryView(story: story)
            }
        }
        .task { await store.load() }
    }
}

struct TVStoryCard: View {
    let story: TVFeedItem

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                TVLabelChip(text: story.honestyLabel)
                Text(story.categoryTitle)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Spacer()
                Text(story.date)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Text(story.title)
                .font(.title3.weight(.bold))
                .lineLimit(2)
                .multilineTextAlignment(.leading)
            if let summary = story.summary, !summary.isEmpty {
                Text(summary)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
                    .multilineTextAlignment(.leading)
            }
            if story.validYouTubeID != nil {
                Label("Video in the YouTube app", systemImage: "play.rectangle.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Brand.lime)
            }
        }
        .padding(32)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Brand.navy, in: RoundedRectangle(cornerRadius: 20))
    }
}

struct TVStoryView: View {
    let story: TVFeedItem
    @Environment(\.openURL) private var openURL

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                HStack(spacing: 16) {
                    TVLabelChip(text: story.honestyLabel)
                    Text(story.categoryTitle)
                        .font(.title3)
                        .foregroundStyle(.secondary)
                    Text(story.date)
                        .font(.title3)
                        .foregroundStyle(.secondary)
                }
                Text(story.title)
                    .font(.largeTitle.weight(.bold))
                if let article = story.article, !article.isEmpty {
                    Text(article)
                        .font(.title3)
                        .lineSpacing(8)
                } else if let summary = story.summary, !summary.isEmpty {
                    Text(summary)
                        .font(.title3)
                        .lineSpacing(8)
                }
                if let deepLink = story.youtubeDeepLink, let watchURL = story.youtubeWatchURL {
                    Divider()
                    VStack(alignment: .leading, spacing: 20) {
                        Button {
                            openURL(deepLink)
                        } label: {
                            Label("Watch in the YouTube App", systemImage: "play.rectangle.fill")
                                .font(.title3.weight(.semibold))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(Brand.lime)
                        Text("If the YouTube app isn't on this Apple TV, scan this code with your phone to watch there instead:")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                        HStack(spacing: 28) {
                            TVQRCodeView(url: watchURL)
                            Text(watchURL.absoluteString)
                                .font(.callout)
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: 700, alignment: .leading)
                        }
                    }
                }
            }
            .padding(72)
            .frame(maxWidth: 1400, alignment: .leading)
        }
        .navigationTitle("Story")
    }
}

/// The Plus screen: where AI Tech Update Plus lives in the tvOS app.
/// Reached from the "Plus" button in the main view's toolbar (beside
/// Refresh) — both are standard focusable buttons, so on the Siri Remote
/// the reviewer moves focus up to the toolbar and selects "Plus". Shows
/// the membership price, Subscribe and Restore Purchases, and — for
/// existing supporters — the active state and a manage-subscription
/// link. Copy matches the iPhone app's Support screen so the offer reads
/// the same on every platform.
struct TVPlusView: View {
    @ObservedObject var store: TVMembershipStore
    @Environment(\.dismiss) private var dismiss

    /// What Plus includes — the approved 3.3 list, identical on every
    /// platform so the offer reads the same everywhere. Every line
    /// maps to a scope item (see ~/workspace/ai-tech-update-3.3/
    /// SCOPE.md); only list what actually exists.
    private static let benefits: [String] = [
        "Listen to every story — every article read aloud in the channel's own narration voice.",
        "See it here first — new videos and stories show up in the app for Plus members before they go up on YouTube.",
        "The full archive — every story in the app, not just the latest ones, with search across all of it.",
        "Read the transcript — full video transcripts, right in the app.",
        "Instant topic alerts — pick the topics you follow and get pinged the moment a matching story lands.",
        "Take it offline — save stories and their audio to read and listen with no connection. Your saved list follows you across your devices.",
        "Your feed, your way — mute the topics you don't care about and order the feed the way you like it.",
        "The Vision Pro theatre — the immersive theatre is a Plus extra on Vision Pro.",
        "A weekly deep-dive — one longer Plus-only briefing in the app, every week.",
        "Priority support — message us in the app and Plus questions get answered first.",
        "The Supporter badge — in the app, with our thanks.",
    ]


    var body: some View {
        VStack(alignment: .leading, spacing: 28) {
            HStack(spacing: 16) {
                Text("AI Tech Update Plus")
                    .font(.title.weight(.bold))
                if store.isSupporter {
                    TVLabelChip(text: "Supporter")
                }
                Spacer()
            }
            Text("The channel is free for everyone, and it stays that way. Plus is for viewers who want to back the channel directly — and get more from the app while they're at it. No sponsors, no ads dressed as news: Plus is how this channel stays independent.")
                .font(.body)
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Self.benefits, id: \.self) { benefit in
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(Brand.lime)
                        Text(benefit)
                            .font(.body)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            if store.isSupporter {
                Text("You're a supporter — thank you.")
                    .font(.headline)
                Link(destination: URL(string: "https://apps.apple.com/account/subscriptions")!) {
                    Label("Manage your subscription", systemImage: "gearshape")
                }
            } else if store.monthlyProduct != nil || store.annualProduct != nil {
                if let monthly = store.monthlyProduct {
                    Button {
                        Task { await store.purchase(monthly) }
                    } label: {
                        Label(store.hasMonthlyFreeTrial ? "Start free trial — then \(monthly.displayPrice)/month" : "Subscribe — \(monthly.displayPrice)/month", systemImage: "star.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Brand.lime)
                    .foregroundStyle(Brand.navy)
                    .disabled(store.isWorking)
                }
                if let annual = store.annualProduct {
                    Button {
                        Task { await store.purchase(annual) }
                    } label: {
                        Label("Subscribe — \(annual.displayPrice)/year", systemImage: "calendar")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .disabled(store.isWorking)
                    Text("Yearly works out to about four months on us next to paying monthly.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Button("Restore Purchases") {
                    Task { await store.restore() }
                }
                .disabled(store.isWorking)
            } else {
                Text("Membership isn't available right now — please check back soon.")
                    .font(.body)
                    .foregroundStyle(.secondary)
            }
            if let message = store.message {
                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(Brand.lime)
            }
            Text(store.hasMonthlyFreeTrial
                 ? "The free trial is for new subscribers. After the trial, and on the yearly plan, the subscription auto-renews at the price shown until cancelled. Cancel anytime in your Apple ID subscription settings. Payment is charged to your Apple ID."
                 : "The subscription auto-renews at the price shown until cancelled. Cancel anytime in your Apple ID subscription settings. Payment is charged to your Apple ID.")
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack(spacing: 20) {
                Link("Terms of Use", destination: URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula")!)
                Link("Privacy Policy", destination: URL(string: "https://aitechupdate.ca/#privacy")!)
            }
            .font(.caption)
            Button("Done") { dismiss() }
                .buttonStyle(.bordered)
        }
        .padding(64)
        .frame(maxWidth: 1200, alignment: .leading)
        .task {
            if store.monthlyProduct == nil && store.annualProduct == nil {
                await store.loadProduct()
            }
            await store.refreshEntitlement()
        }
    }
}

// MARK: - App entry

@main
struct AITechUpdateTVApp: App {
    var body: some Scene {
        WindowGroup {
            TVHomeView()
        }
    }
}
