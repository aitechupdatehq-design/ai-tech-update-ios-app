import SwiftUI
import Foundation

// AI Tech Update — native macOS app (v1)
// The story feed in a Mac window: a sidebar list of stories beside a
// reading pane. Video is handed off to YouTube in the default browser —
// the Mac app does not embed a player.
// Reads the same live content feed as the iPhone app, the website and
// the visionOS app. SwiftUI + Foundation only: no UIKit, no WebKit.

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
                    Task { await store.load() }
                } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }
                .keyboardShortcut("r", modifiers: .command)
                .disabled(store.isLoading)
                .help("Reload the story feed")
            }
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
