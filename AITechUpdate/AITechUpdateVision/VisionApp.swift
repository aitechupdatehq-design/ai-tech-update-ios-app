import SwiftUI
import Foundation
import WebKit
import Combine
import StoreKit

// AI Tech Update — visionOS app
// The story feed as a spacious window: large cards, the article reader at a
// comfortable size, and video in a large floating window.
// Reads the same live content feed as the iPhone app and the website.
//
// 3.2 changes (theatre mode — see VisionTheatre.swift):
//   * VisionFeedItem decodes two more feed fields: `videoUrl` (an optional
//     direct media URL for future feed entries) and `image` (thumbnail).
//   * VisionStoryView gains a "Watch in Theatre" button for video stories.
//   * The App declares the theatre ImmersiveSpace and the theatre window
//     alongside the main window, all sharing one VisionTheatreStore.
//
// App Review fix (Guideline 2.1(b), visionOS 3.1 (2) review): the reviewer
// could not locate the AI Tech Update Plus in-app purchase in the visionOS
// app — the app had no Plus surface at all. The Vision target shares the
// iOS app's bundle ID, so the same product applies. This file now carries
// a self-contained StoreKit 2 membership store (VisionMembershipStore,
// the iOS MembershipStore's logic) and a Plus screen reachable from a
// "Plus" toolbar button in the main window (VisionPlusView).

// MARK: - Feed wire format (matches the shared content.json)

struct VisionFeedItem: Decodable, Identifiable {
    let id: String
    let title: String
    let date: String
    let category: String
    let type: String
    let youtubeId: String?
    let summary: String?
    let article: String?
    let label: String?
    /// Optional direct media URL (MP4 / HLS) for stories whose video is
    /// hosted as a file rather than on YouTube. No current feed story
    /// carries one — the field is decoded so the immersive theatre can
    /// play it natively the moment the feed starts supplying it.
    let videoUrl: String?
    /// Thumbnail URL from the feed (YouTube artwork for video stories).
    let image: String?

    var honestyLabel: String {
        if let label, !label.isEmpty { return label }
        return category == "rumours" || category == "rumors" ? "Rumour" : "Reported"
    }

    /// The YouTube ID when it has the shape of a real one
    /// ([A-Za-z0-9_-]{6,20}, the iOS app's FeedLinkValidator rule);
    /// anything else from the feed is treated as "no video" rather
    /// than interpolated into the embed URL.
    var validYouTubeID: String? {
        guard let youtubeId, youtubeId.count >= 6, youtubeId.count <= 20,
              youtubeId.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") })
        else { return nil }
        return youtubeId
    }

    /// A playable direct-media URL, only when the feed supplied an
    /// https URL. Anything else is ignored rather than handed to
    /// AVPlayer.
    var directMediaURL: URL? {
        guard let videoUrl, let url = URL(string: videoUrl),
              url.scheme == "https" else { return nil }
        return url
    }

    var imageURL: URL? {
        guard let image, let url = URL(string: image),
              url.scheme == "https" else { return nil }
        return url
    }

    /// Stories the theatre can present: direct media, or a YouTube video.
    var hasTheatreContent: Bool {
        directMediaURL != nil || validYouTubeID != nil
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

private struct VisionFeedEnvelope: Decodable {
    let stories: [VisionFeedItem]?
    let items: [VisionFeedItem]?
    var all: [VisionFeedItem] { stories ?? items ?? [] }
}

enum VisionFeed {
    static let url = URL(string: "https://basxgjldmehvfoduhhfy.supabase.co/storage/v1/object/public/feed/content.json")!

    static func decode(_ data: Data) -> [VisionFeedItem] {
        let decoder = JSONDecoder()
        if let items = try? decoder.decode([VisionFeedItem].self, from: data) { return items }
        if let envelope = try? decoder.decode(VisionFeedEnvelope.self, from: data) { return envelope.all }
        return []
    }
}

@MainActor
final class VisionFeedStore: ObservableObject {
    @Published var stories: [VisionFeedItem] = []
    @Published var loadFailed = false

    func load() async {
        do {
            let (data, _) = try await URLSession.shared.data(from: VisionFeed.url)
            stories = VisionFeed.decode(data)
            loadFailed = stories.isEmpty
        } catch {
            loadFailed = true
        }
    }
}

// MARK: - Membership (StoreKit 2)

/// AI Tech Update Plus on visionOS — the same supporter subscription the
/// iPhone app sells. The Vision target shares the iOS app's bundle ID
/// (com.aitechupdate.app), so the product created in App Store Connect
/// (com.aitechupdate.app.plus.monthly) is the same product here. This is
/// the iOS MembershipStore's logic, kept in this file so the Vision app
/// stays self-contained like the rest of it: it loads the product, tracks
/// whether the supporter entitlement is active, and handles buying and
/// restoring.
@MainActor
final class VisionMembershipStore: ObservableObject {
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

    /// visionOS has no Product.purchase() — the compiler marks it
    /// unavailable there because the purchase sheet must be confirmed in
    /// the app's scene. The Plus view passes in SwiftUI's PurchaseAction
    /// environment value and the flow runs here, unchanged otherwise.
    func purchase(_ product: Product, using action: PurchaseAction) async {
        isWorking = true
        defer { isWorking = false }
        do {
            let result = try await action(product)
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

func visionLabelColor(_ label: String) -> Color {
    switch label.lowercased() {
    case "confirmed": return Brand.lime
    case "rumour", "rumor": return Brand.amber
    default: return .secondary
    }
}

struct VisionLabelChip: View {
    let text: String
    var body: some View {
        Text(text.uppercased())
            .font(.caption.weight(.bold))
            .foregroundStyle(visionLabelColor(text))
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .overlay(
                Capsule().stroke(visionLabelColor(text), lineWidth: 1)
            )
    }
}

// MARK: - Video (YouTube embed in a web view, same approach as iOS)

struct VisionVideoView: UIViewRepresentable {
    let youtubeId: String

    final class Coordinator {
        var loadedVideoID: String?
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> WKWebView {
        let view = WKWebView()
        view.backgroundColor = .black
        return view
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        // Load only when the video actually changes: SwiftUI calls
        // updateUIView for any state change, and reloading
        // unconditionally restarted the embed every time (the iOS
        // player guards the same way).
        //
        // A bare embed URL has no usable referer, and YouTube then
        // refuses playback (error 153). The iframe is served from the
        // channel website, the same arrangement the iPhone player uses.
        guard context.coordinator.loadedVideoID != youtubeId else { return }
        context.coordinator.loadedVideoID = youtubeId
        let html = """
        <!DOCTYPE html>
        <html>
        <head>
        <meta name="viewport" content="width=device-width, initial-scale=1.0, maximum-scale=1.0, user-scalable=no">
        <style>
          html, body { margin: 0; padding: 0; background: #000; height: 100%; }
          iframe { position: absolute; top: 0; left: 0; width: 100%; height: 100%; border: 0; }
        </style>
        </head>
        <body>
        <iframe src="https://www.youtube-nocookie.com/embed/\(youtubeId)?playsinline=1&rel=0&modestbranding=1"
                allow="accelerometer; autoplay; encrypted-media; gyroscope; picture-in-picture"
                allowfullscreen></iframe>
        </body>
        </html>
        """
        uiView.loadHTMLString(html, baseURL: URL(string: "https://aitechupdate.ca"))
    }
}

// MARK: - Views

struct VisionHomeView: View {
    @StateObject private var store = VisionFeedStore()
    @StateObject private var membership = VisionMembershipStore()
    @State private var showingPlus = false
    private let columns = [GridItem(.adaptive(minimum: 340), spacing: 24)]

    var body: some View {
        NavigationStack {
            Group {
                if store.stories.isEmpty {
                    VStack(spacing: 12) {
                        Text("AI Tech Update")
                            .font(.largeTitle.weight(.bold))
                        Text(store.loadFailed ? "Couldn't load stories. Check your connection and reopen the app." : "Loading the latest stories…")
                            .foregroundStyle(.secondary)
                    }
                } else {
                    ScrollView {
                        LazyVGrid(columns: columns, spacing: 24) {
                            ForEach(store.stories) { story in
                                NavigationLink {
                                    VisionStoryView(story: story, allStories: store.stories, membership: membership)
                                } label: {
                                    VisionCard(story: story)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(32)
                    }
                }
            }
            .navigationTitle("AI Tech Update — no hype, no fluff")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showingPlus = true
                    } label: {
                        Label("Plus", systemImage: "crown.fill")
                    }
                }
            }
            .sheet(isPresented: $showingPlus) {
                VisionPlusView(store: membership)
            }
        }
        .task { await store.load() }
    }
}

struct VisionCard: View {
    let story: VisionFeedItem

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VisionLabelChip(text: story.honestyLabel)
                Spacer()
                Text(story.categoryTitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Text(story.title)
                .font(.title3.weight(.semibold))
                .multilineTextAlignment(.leading)
                .lineLimit(3)
            if let summary = story.summary, !summary.isEmpty {
                Text(summary)
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.leading)
                    .lineLimit(3)
            }
            Text(story.date)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20))
    }
}

struct VisionStoryView: View {
    let story: VisionFeedItem
    /// The full feed, so the theatre can step to the next video story
    /// without the viewer coming back to this window.
    var allStories: [VisionFeedItem] = []
    /// The membership store, for the theatre's Plus gate (below) and
    /// the Plus sheet it presents instead.
    @ObservedObject var membership: VisionMembershipStore
    @State private var showingPlus = false

    @EnvironmentObject private var theatre: VisionTheatreStore
    @Environment(\.openImmersiveSpace) private var openImmersiveSpace
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 12) {
                    VisionLabelChip(text: story.honestyLabel)
                    Text(story.categoryTitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Text(story.date)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Text(story.title)
                    .font(.largeTitle.weight(.bold))
                if let youtubeId = story.validYouTubeID {
                    VisionVideoView(youtubeId: youtubeId)
                        .frame(height: 420)
                        .clipShape(RoundedRectangle(cornerRadius: 16))
                }
                if story.hasTheatreContent {
                    // 3.3 (scope item 2): the theatre is a Plus extra.
                    // Supporters enter as before; everyone else gets
                    // the Plus screen instead of the immersive space.
                    Button {
                        if membership.isSupporter {
                            enterTheatre()
                        } else {
                            showingPlus = true
                        }
                    } label: {
                        Label(membership.isSupporter ? "Watch in Theatre" : "Watch in Theatre — Plus",
                              systemImage: membership.isSupporter ? "visionpro" : "lock.fill")
                    }
                    .buttonStyle(.borderedProminent)
                }
                if let article = story.article, !article.isEmpty {
                    Text(article)
                        .font(.title3)
                        .lineSpacing(6)
                } else if let summary = story.summary, !summary.isEmpty {
                    Text(summary)
                        .font(.title3)
                        .lineSpacing(6)
                }
            }
            .padding(40)
            .frame(maxWidth: 900, alignment: .leading)
        }
        .navigationTitle("Story")
        .sheet(isPresented: $showingPlus) {
            VisionPlusView(store: membership)
        }
    }

    /// Hand the story to the theatre: stage it in the shared store,
    /// open the theatre window first when the video is a YouTube embed
    /// (so it is already up when the space darkens), then open the
    /// immersive space. If the space is already open, staging is enough —
    /// the theatre follows the store.
    private func enterTheatre() {
        let spaceAlreadyOpen = theatre.isSpaceOpen
        theatre.stage(story: story, among: allStories)
        Task {
            if theatre.surface == .youtubeWindow {
                openWindow(id: VisionTheatreWindowScene.id)
            }
            if !spaceAlreadyOpen {
                _ = await openImmersiveSpace(id: VisionTheatreSpace.id)
            }
        }
    }
}

/// The Plus screen: where AI Tech Update Plus lives in the visionOS app.
/// Reached from the "Plus" button in the main window's toolbar. Shows the
/// membership price, Subscribe and Restore Purchases, and — for existing
/// supporters — the active state and a manage-subscription link. Copy
/// matches the iPhone app's Support screen so the offer reads the same
/// on every platform.
struct VisionPlusView: View {
    @ObservedObject var store: VisionMembershipStore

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

    @Environment(\.dismiss) private var dismiss
    @Environment(\.purchase) private var purchaseAction

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 12) {
                Text("AI Tech Update Plus")
                    .font(.title.weight(.bold))
                if store.isSupporter {
                    VisionLabelChip(text: "Supporter")
                }
                Spacer()
            }
            Text("The channel is free for everyone, and it stays that way. Plus is for viewers who want to back the channel directly — and get more from the app while they're at it. No sponsors, no ads dressed as news: Plus is how this channel stays independent.")
                .font(.body)
                .foregroundStyle(.secondary)
            LazyVGrid(columns: [GridItem(.flexible(), alignment: .top), GridItem(.flexible(), alignment: .top)], alignment: .leading, spacing: 8) {
                ForEach(Self.benefits, id: \.self) { benefit in
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(Brand.lime)
                        Text(benefit)
                            .font(.callout)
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
                        Task { await store.purchase(monthly, using: purchaseAction) }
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
                        Task { await store.purchase(annual, using: purchaseAction) }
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
            HStack(spacing: 16) {
                Link("Terms of Use", destination: URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula")!)
                Link("Privacy Policy", destination: URL(string: "https://aitechupdate.ca/#privacy")!)
            }
            .font(.caption)
            Button("Done") { dismiss() }
                .buttonStyle(.bordered)
        }
        .padding(40)
        .frame(width: 640)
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
struct AITechUpdateVisionApp: App {
    @StateObject private var theatre = VisionTheatreStore()
    /// Progressive by default: the theatre darkens toward the screen
    /// while the real room stays visible at the edges; the viewer can
    /// turn the Digital Crown to full immersion.
    @State private var theatreImmersion: ImmersionStyle = ProgressiveImmersionStyle()

    var body: some Scene {
        WindowGroup {
            VisionHomeView()
                .environmentObject(theatre)
        }

        // Theatre window: the YouTube surface of the theatre (WKWebView
        // cannot live inside an immersive space).
        WindowGroup(id: VisionTheatreWindowScene.id) {
            VisionTheatreWindowView()
                .environmentObject(theatre)
        }
        .defaultSize(width: 1280, height: 820)

        // The immersive theatre itself.
        ImmersiveSpace(id: VisionTheatreSpace.id) {
            VisionTheatreView()
                .environmentObject(theatre)
        }
        .immersionStyle(selection: $theatreImmersion, in: ProgressiveImmersionStyle(), .full)
    }
}
