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

    @Published private(set) var product: Product?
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
            let products = try await Product.products(for: [Self.monthlyProductID])
            product = products.first
        } catch {
            product = nil
        }
    }

    /// The entitlement is whatever Apple's current-entitlements stream
    /// says — never a local flag that could drift from reality.
    func refreshEntitlement() async {
        var active = false
        for await result in Transaction.currentEntitlements {
            if case .verified(let transaction) = result,
               transaction.productID == Self.monthlyProductID,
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
    func purchase(using action: PurchaseAction) async {
        guard let product else { return }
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
                                    VisionStoryView(story: story, allStories: store.stories)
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
                    Button {
                        enterTheatre()
                    } label: {
                        Label("Watch in Theatre", systemImage: "visionpro")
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
                if let product = store.product {
                    Text("\(product.displayPrice)/month")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(Brand.lime)
                }
            }
            Text("A supporter membership for viewers who want to back the channel directly. Today it carries the Supporter badge in the app and our thanks — more supporter extras will be added over time, and we'll only ever list ones that actually exist.")
                .font(.body)
                .foregroundStyle(.secondary)
            if store.isSupporter {
                Text("You're a supporter — thank you.")
                    .font(.headline)
                Link(destination: URL(string: "https://apps.apple.com/account/subscriptions")!) {
                    Label("Manage your subscription", systemImage: "gearshape")
                }
            } else if let product = store.product {
                Button {
                    Task { await store.purchase(using: purchaseAction) }
                } label: {
                    Label("Subscribe — \(product.displayPrice)/month", systemImage: "star.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(Brand.lime)
                .foregroundStyle(Brand.navy)
                .disabled(store.isWorking)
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
            Text("The subscription auto-renews monthly until cancelled. Cancel anytime in your Apple ID subscription settings. Payment is charged to your Apple ID.")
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
            if store.product == nil {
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
