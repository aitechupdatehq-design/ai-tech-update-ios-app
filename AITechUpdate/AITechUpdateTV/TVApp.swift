import SwiftUI
import Foundation
import CoreImage
import CoreImage.CIFilterBuiltins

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
                        Task { await store.load() }
                    } label: {
                        Label("Refresh", systemImage: "arrow.clockwise")
                    }
                    .disabled(store.isLoading)
                }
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

// MARK: - App entry

@main
struct AITechUpdateTVApp: App {
    var body: some Scene {
        WindowGroup {
            TVHomeView()
        }
    }
}
