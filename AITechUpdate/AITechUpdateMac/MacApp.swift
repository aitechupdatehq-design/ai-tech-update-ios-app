import SwiftUI
import Foundation
import Combine
import StoreKit

// AI Tech Update — native macOS app (v1)
// The story feed in a Mac window: a sidebar list of stories beside a
// reading pane. Video is handed off to YouTube in the default browser —
// the Mac app does not embed a player.
// Reads the same live content feed as the iPhone app, the website and
// the visionOS app. SwiftUI + Foundation only: no UIKit, no WebKit.
//
// App Review fix (same Guideline 2.1(b) issue the visionOS review
// flagged): the Mac app had no AI Tech Update Plus surface at all. The
// Mac target shares the iOS app's bundle ID, so the same product
// applies. This file now carries a self-contained StoreKit 2 membership
// store (MacMembershipStore, the iOS MembershipStore's logic) and a Plus
// screen reachable from a "Plus" button in the main window's toolbar,
// beside Refresh (MacPlusView).

// MARK: - Feed wire format (matches the shared content.json)

struct MacFeedItem: Decodable, Identifiable {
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

    /// The watch page for this story's video, opened in the default
    /// browser when the reader taps "Watch on YouTube".
    var youtubeURL: URL? {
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

private struct MacFeedEnvelope: Decodable {
    let stories: [MacFeedItem]?
    let items: [MacFeedItem]?
    var all: [MacFeedItem] { stories ?? items ?? [] }
}

enum MacFeed {
    static let url = URL(string: "https://basxgjldmehvfoduhhfy.supabase.co/storage/v1/object/public/feed/content.json")!

    static func decode(_ data: Data) -> [MacFeedItem] {
        let decoder = JSONDecoder()
        if let items = try? decoder.decode([MacFeedItem].self, from: data) { return items }
        if let envelope = try? decoder.decode(MacFeedEnvelope.self, from: data) { return envelope.all }
        return []
    }
}

@MainActor
final class MacFeedStore: ObservableObject {
    @Published var stories: [MacFeedItem] = []
    @Published var loadFailed = false
    @Published var isLoading = false

    func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            let (data, _) = try await URLSession.shared.data(from: MacFeed.url)
            stories = MacFeed.decode(data)
            loadFailed = stories.isEmpty
        } catch {
            loadFailed = true
        }
    }
}

// MARK: - Membership (StoreKit 2)

/// AI Tech Update Plus on macOS — the same supporter subscription the
/// iPhone app sells. The Mac target shares the iOS app's bundle ID
/// (com.aitechupdate.app), so the product created in App Store Connect
/// (com.aitechupdate.app.plus.monthly) is the same product here. This is
/// the iOS MembershipStore's logic, kept in this file so the Mac app
/// stays self-contained like the rest of it: it loads the product, tracks
/// whether the supporter entitlement is active, and handles buying and
/// restoring.
@MainActor
final class MacMembershipStore: ObservableObject {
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

    func purchase() async {
        guard let product else { return }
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

func macLabelColor(_ label: String) -> Color {
    switch label.lowercased() {
    case "confirmed": return Brand.lime
    case "rumour", "rumor": return Brand.amber
    default: return .secondary
    }
}

struct MacLabelChip: View {
    let text: String
    var body: some View {
        Text(text.uppercased())
            .font(.caption.weight(.bold))
            .foregroundStyle(macLabelColor(text))
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .overlay(
                Capsule().stroke(macLabelColor(text), lineWidth: 1)
            )
    }
}

// MARK: - Views

struct MacHomeView: View {
    @StateObject private var store = MacFeedStore()
    @StateObject private var membership = MacMembershipStore()
    @State private var showingPlus = false
    @State private var selection: MacFeedItem.ID?

    private var selectedStory: MacFeedItem? {
        store.stories.first { $0.id == selection }
    }

    var body: some View {
        NavigationSplitView {
            sidebar
        } detail: {
            detail
        }
        .navigationTitle("AI Tech Update — no hype, no fluff")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    showingPlus = true
                } label: {
                    Label("Plus", systemImage: "crown.fill")
                }
                .help("AI Tech Update Plus")
            }
            ToolbarItem(placement: .primaryAction) {
                Button {
                    Task { await store.load() }
                } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }
                .keyboardShortcut("r", modifiers: .command)
                .disabled(store.isLoading)
                .help("Reload the story feed")
            }
        }
        .sheet(isPresented: $showingPlus) {
            MacPlusView(store: membership)
        }
        .task { await store.load() }
    }

    private var sidebar: some View {
        List(store.stories, selection: $selection) { story in
            MacStoryRow(story: story)
                .tag(story.id)
        }
        .listStyle(.sidebar)
        .navigationSplitViewColumnWidth(min: 260, ideal: 320, max: 420)
    }

    @ViewBuilder
    private var detail: some View {
        if let story = selectedStory {
            MacStoryView(story: story)
        } else if store.stories.isEmpty {
            ContentUnavailableView {
                Label("AI Tech Update", systemImage: "newspaper")
            } description: {
                Text(store.loadFailed
                     ? "Couldn't load stories. Check your connection and press Refresh (⌘R)."
                     : "Loading the latest stories…")
            }
        } else {
            ContentUnavailableView {
                Label("Select a Story", systemImage: "sidebar.leading")
            } description: {
                Text("Pick a story from the sidebar to read it here.")
            }
        }
    }
}

struct MacStoryRow: View {
    let story: MacFeedItem

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                MacLabelChip(text: story.honestyLabel)
                Text(story.categoryTitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Text(story.date)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Text(story.title)
                .font(.headline)
                .lineLimit(2)
            if let summary = story.summary, !summary.isEmpty {
                Text(summary)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
        }
        .padding(.vertical, 4)
    }
}

struct MacStoryView: View {
    let story: MacFeedItem
    @Environment(\.openURL) private var openURL

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 12) {
                    MacLabelChip(text: story.honestyLabel)
                    Text(story.categoryTitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Text(story.date)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Text(story.title)
                    .font(.largeTitle.weight(.bold))
                if let youtubeURL = story.youtubeURL {
                    Button {
                        openURL(youtubeURL)
                    } label: {
                        Label("Watch on YouTube", systemImage: "play.rectangle.fill")
                    }
                    .buttonStyle(.bordered)
                    .help("Open this story's video in your browser")
                }
                if let article = story.article, !article.isEmpty {
                    Text(article)
                        .font(.body)
                        .lineSpacing(5)
                        .textSelection(.enabled)
                } else if let summary = story.summary, !summary.isEmpty {
                    Text(summary)
                        .font(.body)
                        .lineSpacing(5)
                        .textSelection(.enabled)
                }
            }
            .padding(28)
            .frame(maxWidth: 760, alignment: .leading)
        }
        .navigationTitle("Story")
    }
}

/// The Plus screen: where AI Tech Update Plus lives in the Mac app.
/// Reached from the "Plus" button in the main window's toolbar (beside
/// Refresh). Shows the membership price, Subscribe and Restore
/// Purchases, and — for existing supporters — the active state and a
/// manage-subscription link. Copy matches the iPhone app's Support
/// screen so the offer reads the same on every platform.
struct MacPlusView: View {
    @ObservedObject var store: MacMembershipStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                Text("AI Tech Update Plus")
                    .font(.title.weight(.bold))
                if store.isSupporter {
                    MacLabelChip(text: "Supporter")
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
                    Task { await store.purchase() }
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
        .padding(32)
        .frame(width: 560)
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
struct AITechUpdateMacApp: App {
    var body: some Scene {
        WindowGroup {
            MacHomeView()
        }
        .defaultSize(width: 1080, height: 700)
    }
}
