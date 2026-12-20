import SwiftUI
import Foundation

// AI Tech Update — watchOS app (v1)
// Headlines with honesty labels, tap a story for a short summary.
// Reads the same live content feed as the iPhone app and the website.

// MARK: - Feed wire format (matches the shared content.json)

struct WatchFeedItem: Decodable, Identifiable {
    let id: String
    let title: String
    let date: String
    let category: String
    let type: String
    let summary: String?
    let label: String?

    /// The honesty label to show: the feed's own label when it carries one.
    /// A missing label is Rumour only for the rumours category; otherwise
    /// it is Reported, because Confirmed means the company announced it.
    var honestyLabel: String {
        if let label, !label.isEmpty { return label }
        return category == "rumours" || category == "rumors" ? "Rumour" : "Reported"
    }
}

private struct WatchFeedEnvelope: Decodable {
    let stories: [WatchFeedItem]?
    let items: [WatchFeedItem]?
    var all: [WatchFeedItem] { stories ?? items ?? [] }
}

enum WatchFeed {
    static let url = URL(string: "https://basxgjldmehvfoduhhfy.supabase.co/storage/v1/object/public/feed/content.json")!

    static func decode(_ data: Data) -> [WatchFeedItem] {
        let decoder = JSONDecoder()
        if let items = try? decoder.decode([WatchFeedItem].self, from: data) { return items }
        if let envelope = try? decoder.decode(WatchFeedEnvelope.self, from: data) { return envelope.all }
        return []
    }
}

@MainActor
final class WatchFeedStore: ObservableObject {
    @Published var stories: [WatchFeedItem] = []
    @Published var loadFailed = false

    func load() async {
        do {
            let (data, _) = try await URLSession.shared.data(from: WatchFeed.url)
            stories = WatchFeed.decode(data)
            loadFailed = stories.isEmpty
        } catch {
            loadFailed = true
        }
    }
}

// MARK: - Label chip

func labelColor(_ label: String) -> Color {
    switch label.lowercased() {
    case "confirmed": return Color(red: 0.639, green: 0.902, blue: 0.208) // lime #A3E635
    case "rumour", "rumor": return Color(red: 0.961, green: 0.620, blue: 0.043) // amber #F59E0B
    default: return .gray
    }
}

struct LabelChip: View {
    let text: String
    var body: some View {
        Text(text.uppercased())
            .font(.system(size: 9, weight: .bold))
            .foregroundStyle(labelColor(text))
    }
}

// MARK: - Views

struct WatchHomeView: View {
    @StateObject private var store = WatchFeedStore()

    var body: some View {
        NavigationStack {
            Group {
                if store.stories.isEmpty {
                    Text(store.loadFailed ? "Couldn't load stories. Open the iPhone app to check your connection." : "Loading…")
                        .font(.footnote)
                        .multilineTextAlignment(.center)
                } else {
                    List(store.stories) { story in
                        NavigationLink {
                            WatchStoryView(story: story)
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                LabelChip(text: story.honestyLabel)
                                Text(story.title)
                                    .font(.system(size: 14, weight: .semibold))
                                    .lineLimit(3)
                                Text(story.date)
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .navigationTitle("AI Tech Update")
        }
        .task { await store.load() }
    }
}

struct WatchStoryView: View {
    let story: WatchFeedItem

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                LabelChip(text: story.honestyLabel)
                Text(story.title)
                    .font(.system(size: 15, weight: .bold))
                Text(story.date)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                if let summary = story.summary, !summary.isEmpty {
                    Text(summary)
                        .font(.system(size: 13))
                }
                Text("Open on iPhone for the full story.")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color(red: 0.639, green: 0.902, blue: 0.208))
                    .padding(.top, 4)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

// MARK: - App entry

@main
struct AITechUpdateWatchApp: App {
    var body: some Scene {
        WindowGroup {
            WatchHomeView()
        }
    }
}
