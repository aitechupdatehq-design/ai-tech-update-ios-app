import SwiftUI
import WebKit

// MARK: - YouTube embed player

/// The in-app player: a WKWebView hosting YouTube's embed (the same
/// approach as the original build — playback is YouTube's, not reinvented).
struct YouTubePlayerView: UIViewRepresentable {
    let url: URL

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.load(URLRequest(url: url))
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}
}

// MARK: - Video detail

struct VideoDetailView: View {
    @EnvironmentObject private var store: ContentStore
    let video: Video

    /// The written article for this video, when the story has one.
    private var matchingArticle: Article? {
        store.articles.first { $0.videoID == video.id }
    }

    /// Other videos sharing a category (or the same feed bucket), newest first.
    private var moreLikeThis: [Video] {
        Array(store.videos.filter { other in
            other.id != video.id
                && (!Set(other.categories).isDisjoint(with: Set(video.categories))
                    || (other.feedBucket != nil && other.feedBucket == video.feedBucket))
        }.prefix(6))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                YouTubePlayerView(url: video.embedURL)
                    .aspectRatio(16 / 9, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .accessibilityLabel("Video player: \(video.title)")
                Text(video.title)
                    .font(.title3)
                    .fontWeight(.bold)
                    .foregroundColor(.white)
                HStack(spacing: 6) {
                    Text(video.publishedAt)
                    if video.durationSeconds > 0 {
                        Text("·")
                        Text(video.durationText)
                    }
                    if video.isShort {
                        Text("·")
                        Text("Short")
                            .foregroundColor(Color.brandGold)
                    }
                }
                .font(.subheadline)
                .foregroundColor(.gray)
                HStack {
                    ForEach(video.categories) { category in
                        Text(category.rawValue)
                            .font(.caption)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Color.brandNavyLight)
                            .foregroundColor(Color.brandLime)
                            .clipShape(Capsule())
                    }
                }
                if let article = matchingArticle {
                    VStack(alignment: .leading, spacing: 8) {
                        LabelBadgeView(label: article.label)
                        Text(article.excerpt)
                            .font(.subheadline)
                            .foregroundColor(.gray)
                            .lineLimit(3)
                        NavigationLink(value: article) {
                            Label("Read the full article", systemImage: "doc.text")
                                .font(.headline)
                                .foregroundColor(Color.brandLime)
                        }
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .cardStyle()
                }
                Link(destination: video.watchURL) {
                    Label("Watch on YouTube", systemImage: "play.rectangle.fill")
                        .font(.headline)
                        .foregroundColor(Color.brandLime)
                }
                .accessibilityLabel("Watch on YouTube")
                if !moreLikeThis.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        SectionHeaderView(title: "More Like This")
                        LazyVStack(spacing: 12) {
                            ForEach(moreLikeThis) { other in
                                NavigationLink(value: other) {
                                    VideoCardView(video: other)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                Spacer()
            }
            .padding()
        }
        .background(Color.brandNavy)
        .navigationTitle("Watch")
        .navigationBarTitleDisplayMode(.inline)
    }
}
