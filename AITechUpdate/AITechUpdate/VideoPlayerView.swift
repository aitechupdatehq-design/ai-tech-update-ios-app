import SwiftUI
import WebKit
import AVKit

// MARK: - YouTube embed player

/// The in-app player: a WKWebView hosting YouTube's official iframe embed.
///
/// Why an HTML iframe instead of loading the embed URL directly: YouTube
/// checks the embedding page's origin, and a bare embed URL loaded
/// straight into a web view arrives without a usable referer — YouTube
/// then refuses playback ("video unavailable" / error 153). Serving the
/// iframe from an HTML page based at the channel's own website URL is the
/// documented, working arrangement.
///
/// AirPlay: the configuration explicitly allows it, so the playing video
/// can be sent to an Apple TV from the player's own controls, and the
/// detail page adds a system AirPlay button (route picker) beside it.
struct YouTubePlayerView: UIViewRepresentable {
    let videoID: String
    @AppStorage("autoplayVideos") private var autoplayVideos = false

    /// The page origin the embed is served from — the channel website.
    private static var baseURL: URL { Channel.websiteURL }

    private var embedHTML: String {
        """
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
        <iframe src="https://www.youtube-nocookie.com/embed/\(videoID)?playsinline=1&rel=0&modestbranding=1\(autoplayVideos ? "&autoplay=1" : "")"
                allow="accelerometer; autoplay; encrypted-media; gyroscope; picture-in-picture"
                allowfullscreen></iframe>
        </body>
        </html>
        """
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        var loadedVideoID: String?

        // 3.1 (security item 5), corrected Dec 18, 2026: the player
        // WebView's MAIN frame may not wander — it may load only the
        // embed shell itself and YouTube's own hosts; any other
        // main-frame navigation (e.g. a link tap inside the player) is
        // handed to the system browser, so a compromised embed can
        // never walk the WebView somewhere arbitrary. Subframe
        // navigations are the player's own business and are allowed:
        // the embed runs helper frames on other Google hosts, and a
        // subframe cannot take the view anywhere.
        //
        // The original version of this guard broke playback outright
        // ("Videos won't play", Dec 15, 2026): it assumed the shell
        // loads as about:blank, but the shell is loaded with
        // baseURL = the channel website, so the shell's own main-frame
        // load (aitechupdate.ca) matched no allowed host and was
        // cancelled — the player never rendered at all. The shell's
        // origin is therefore allowed explicitly below.
        func webView(_ webView: WKWebView,
                     decidePolicyFor navigationAction: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            guard let url = navigationAction.request.url else {
                decisionHandler(.allow)
                return
            }
            if url.scheme == "about" {
                decisionHandler(.allow)
                return
            }
            let host = url.host?.lowercased() ?? ""
            let isYouTube = host == "youtube.com" || host.hasSuffix(".youtube.com")
                || host == "youtube-nocookie.com" || host.hasSuffix(".youtube-nocookie.com")
            // The embed shell page itself, served from the channel
            // website origin (see baseURL) — without this, the guard
            // cancels the very page that hosts the player.
            let isShellOrigin = host == Channel.websiteURL.host?.lowercased()
            if isYouTube || isShellOrigin {
                decisionHandler(.allow)
                return
            }
            // Subframes belong to the embed (player internals, Google
            // helper frames) — let them complete their navigations.
            if let targetFrame = navigationAction.targetFrame, !targetFrame.isMainFrame {
                decisionHandler(.allow)
                return
            }
            #if os(iOS)
            UIApplication.shared.open(url)
            #endif
            decisionHandler(.cancel)
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.allowsAirPlayForMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.scrollView.isScrollEnabled = false
        webView.isOpaque = false
        webView.backgroundColor = .black
        webView.navigationDelegate = context.coordinator
        context.coordinator.loadedVideoID = videoID
        webView.loadHTMLString(embedHTML, baseURL: Self.baseURL)
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        // Reload only when the video actually changes — navigating from one
        // video to another reuses this view, and the old build's empty
        // updateUIView left the previous video on screen.
        guard context.coordinator.loadedVideoID != videoID else { return }
        context.coordinator.loadedVideoID = videoID
        uiView.loadHTMLString(embedHTML, baseURL: Self.baseURL)
    }
}

// MARK: - AirPlay button

/// The system AirPlay route picker, so a playing video can be sent to an
/// Apple TV (or other AirPlay destination) from inside the app.
struct AirPlayButton: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let picker = AVRoutePickerView()
        picker.prioritizesVideoDevices = true
        picker.activeTintColor = UIColor(Color.accentText)
        // The picker sits on the app background (not on the player), so
        // its idle colour is the system label colour: white in dark
        // mode, navy in light mode.
        picker.tintColor = .label
        return picker
    }

    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {}
}

// MARK: - Landscape player (long-form videos)

/// Fullscreen landscape playback for long-form videos (3.2.1). Hosts
/// the same YouTubePlayerView as the detail page — the embed itself is
/// untouched — edge to edge on a black background, with a close button.
/// On appear it narrows the app-wide orientation mask to landscape
/// (see OrientationController in PushRegistrar.swift) and asks the
/// scene to rotate; on disappear it restores the default mask, so the
/// rest of the app keeps the free rotation it has always had. Shorts
/// never come here: they keep their portrait play screen inline.
struct LandscapePlayerView: View {
    let video: Video
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            Color.black
                .ignoresSafeArea()
            YouTubePlayerView(videoID: video.id)
                .aspectRatio(16 / 9, contentMode: .fit)
                .accessibilityLabel("Video player: \(video.title)")
            VStack {
                HStack {
                    Spacer()
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.title)
                            .symbolRenderingMode(.palette)
                            .foregroundStyle(.white, .black.opacity(0.6))
                    }
                    .accessibilityLabel("Close fullscreen player")
                }
                Spacer()
            }
            .padding()
        }
        .onAppear { OrientationController.lock(.landscape) }
        .onDisappear { OrientationController.unlock() }
    }
}

// MARK: - Video detail

struct VideoDetailView: View {
    @EnvironmentObject private var store: ContentStore
    // 3.3: "More Like This" follows the same Plus feed rules as the
    // lists it is reached from, and the transcript section gates on
    // the entitlement (see TranscriptSectionView in ReadView.swift).
    @EnvironmentObject private var membership: MembershipStore
    @EnvironmentObject private var remoteConfig: RemoteConfig
    @AppStorage("appLanguage") private var appLanguage = "system"
    @AppStorage(PlusFeed.mutedTopicsKey) private var mutedTopicsCSV = ""
    @AppStorage(PlusFeed.orderKey) private var feedOrder = "newest"
    let video: Video

    /// Long-form videos can be taken fullscreen in landscape (see
    /// LandscapePlayerView). While that cover is up, the inline
    /// player below is unloaded so the two web views never play the
    /// same video's audio at once.
    @State private var showLandscapePlayer = false

    /// The written article for this video, when the story has one.
    private var matchingArticle: Article? {
        store.articles.first { $0.videoID == video.id }
    }

    /// Other videos sharing a category (or the same feed bucket), newest first.
    private var moreLikeThis: [Video] {
        let presented = PlusFeed.videos(store.videos,
                                        isSupporter: membership.isSupporter,
                                        earlyAccessEnabled: remoteConfig.plusEarlyAccessEnabled,
                                        archiveLimit: remoteConfig.plusFreeArchiveLimit,
                                        mutedTopicsCSV: mutedTopicsCSV,
                                        order: feedOrder)
        return Array(presented.filter { other in
            other.id != video.id
                && (!Set(other.categories).isDisjoint(with: Set(video.categories))
                    || (other.feedBucket != nil && other.feedBucket == video.feedBucket))
        }.prefix(6))
    }

    /// The story's transcript, wherever the feed put it: this video's
    /// entry first, then the matching article's.
    private var transcriptSource: (text: String?, url: URL?) {
        if video.transcript != nil || video.transcriptURL != nil {
            return (video.transcript, video.transcriptURL)
        }
        if let article = matchingArticle {
            return (article.transcript, article.transcriptURL)
        }
        return (nil, nil)
    }

    private var hasTranscript: Bool {
        transcriptSource.text != nil || transcriptSource.url != nil
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                // 3.2.1: the frame follows the video's shape. A Short
                // is 9:16 — forcing it into the 16:9 frame pillarboxed
                // it (black bars down both sides); it now gets a
                // portrait frame and fills it. Long-form keeps the
                // 16:9 frame, and while its fullscreen landscape
                // cover is up the inline player is swapped for a
                // black placeholder so only one web view is ever live.
                Group {
                    if video.isShort {
                        YouTubePlayerView(videoID: video.id)
                            .aspectRatio(9 / 16, contentMode: .fit)
                            .frame(maxWidth: 420)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                            .frame(maxWidth: .infinity, alignment: .center)
                            .accessibilityLabel("Video player: \(video.title)")
                    } else if showLandscapePlayer {
                        Color.black
                            .aspectRatio(16 / 9, contentMode: .fit)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                    } else {
                        YouTubePlayerView(videoID: video.id)
                            .aspectRatio(16 / 9, contentMode: .fit)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                            .accessibilityLabel("Video player: \(video.title)")
                    }
                }
                HStack(spacing: 10) {
                    AirPlayButton()
                        .frame(width: 30, height: 30)
                    Text(L("Watch on Apple TV"))
                        .font(.subheadline)
                        .foregroundColor(.primaryText)
                    Spacer()
                    Text(L("Start the video, then tap the AirPlay icon"))
                        .font(.caption)
                        .foregroundColor(.secondaryText)
                        .multilineTextAlignment(.trailing)
                }
                .padding(.horizontal, 4)
                .accessibilityElement(children: .combine)
                .accessibilityLabel("Watch on Apple TV. Start the video, then tap the AirPlay icon to choose your Apple TV.")
                // 3.2.1: long-form videos get a real landscape
                // playback screen; Shorts stay on this portrait page.
                if !video.isShort {
                    Button {
                        showLandscapePlayer = true
                    } label: {
                        Label(L("Watch in landscape"), systemImage: "arrow.up.left.and.arrow.down.right")
                            .font(.subheadline)
                            .foregroundColor(Color.accentText)
                    }
                    .padding(.horizontal, 4)
                    .accessibilityLabel("Watch in landscape fullscreen")
                }
                Text(video.title)
                    .font(.title3)
                    .fontWeight(.bold)
                    .foregroundColor(.primaryText)
                HStack(spacing: 6) {
                    Text(video.publishedAt)
                    if video.durationSeconds > 0 {
                        Text("·")
                        Text(video.durationText)
                    }
                    if video.isShort {
                        Text("·")
                        Text(L("Short"))
                            .foregroundColor(Color.reportedText)
                    }
                }
                .font(.subheadline)
                .foregroundColor(.secondaryText)
                HStack {
                    ForEach(video.categories) { category in
                        Text(L(category.rawValue))
                            .font(.caption)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .foregroundColor(Color.accentText)
                            .modifier(PillStyle())
                    }
                }
                if let article = matchingArticle {
                    VStack(alignment: .leading, spacing: 8) {
                        LabelBadgeView(label: article.label)
                        Text(article.excerpt)
                            .font(.subheadline)
                            .foregroundColor(.secondaryText)
                            .lineLimit(3)
                        NavigationLink(value: article) {
                            Label(L("Read the full article"), systemImage: "doc.text")
                                .font(.headline)
                                .foregroundColor(Color.accentText)
                        }
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .cardStyle()
                }
                HStack(spacing: 20) {
                    Link(destination: video.watchURL) {
                        Label(L("Watch on YouTube"), systemImage: "play.rectangle.fill")
                            .font(.headline)
                            .foregroundColor(Color.accentText)
                    }
                    .accessibilityLabel("Watch on YouTube")
                    ShareLink(item: video.watchURL, subject: Text(video.title),
                              message: Text("\(video.title) — via AI Tech Update")) {
                        Label(L("Share"), systemImage: "square.and.arrow.up")
                            .font(.headline)
                            .foregroundColor(Color.accentText)
                    }
                    .accessibilityLabel("Share this video")
                    VideoBookmarkButton(video: video)
                }
                // 3.3 (Plus): the transcript, when the feed carries
                // one for this story — expandable for supporters, a
                // Plus row for everyone else.
                if hasTranscript {
                    TranscriptSectionView(inlineText: transcriptSource.text,
                                          remoteURL: transcriptSource.url)
                }
                // 3.1: report a playback problem without leaving the
                // video — the report opens on the "playback" category
                // and carries the story's id (the article's when the
                // story has one, the video's otherwise).
                NavigationLink {
                    ReportIssueView(storyID: matchingArticle?.id ?? video.id,
                                    initialCategory: "playback")
                } label: {
                    Label(L("Report a playback issue"), systemImage: "exclamationmark.bubble")
                        .font(.headline)
                        .foregroundColor(Color.accentText)
                }
                .accessibilityLabel("Report a playback issue")
                if !moreLikeThis.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        SectionHeaderView(title: L("More Like This"))
                        LazyVStack(spacing: 12) {
                            ForEach(moreLikeThis) { other in
                                NavigationLink(value: other) {
                                    VideoCardView(video: other)
                                }
                                .buttonStyle(PressableCardButtonStyle())
                            }
                        }
                    }
                }
                Spacer()
            }
            .padding()
            .frame(maxWidth: 900, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .center)
        }
        .background(BrandBackground())
        .navigationTitle(L("Watch"))
        .navigationBarTitleDisplayMode(.inline)
        .fullScreenCover(isPresented: $showLandscapePlayer) {
            LandscapePlayerView(video: video)
        }
    }
}
