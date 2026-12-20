import SwiftUI
import Foundation
import WebKit

// AI Tech Update — visionOS app (v1)
// The story feed as a spacious window: large cards, the article reader at a
// comfortable size, and video in a large floating window.
// Reads the same live content feed as the iPhone app and the website.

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
                                    VisionStoryView(story: story)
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
}

// MARK: - App entry

@main
struct AITechUpdateVisionApp: App {
    var body: some Scene {
        WindowGroup {
            VisionHomeView()
        }
    }
}
