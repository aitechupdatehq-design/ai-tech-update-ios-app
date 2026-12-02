import Foundation
import Combine

// MARK: - Feed configuration

/// The single shared content feed that the website and this app both read,
/// so stories stay in sync across platforms.
///
/// This is the live content feed URL (hosting switched on Nov 21, 2026).
/// The app is built to degrade gracefully: if the fetch fails, times out,
/// or returns nothing usable, the bundled data (VideoData / ArticleData)
/// is used instead, so the app always works — including offline.
enum FeedConfig {
    static let contentFeedURL = URL(string: "https://basxgjldmehvfoduhhfy.supabase.co/storage/v1/object/public/feed/content.json")!
    /// How long to wait before giving up and keeping the current data.
    static let fetchTimeout: TimeInterval = 10
}

// MARK: - Feed wire format

/// One story in content.json, exactly as published by the feed builder.
/// Only the identity fields are required; everything else is optional so a
/// partially-filled feed still decodes instead of failing the whole fetch.
struct FeedItem: Decodable {
    let id: String
    let title: String
    let date: String
    let category: String // "apple" | "ai" | "rumours" | "shorts"
    let type: String     // "video" | "short" | "article"
    let youtubeId: String?
    let url: String?
    let image: String?
    let imageAlt: String?
    let summary: String?
    let article: String?
    /// The channel's honesty label, when the feed carries one. Optional so
    /// today's feed (which has no label field) still decodes; when it is
    /// absent the label is derived from the category, as before.
    let label: String?
}

/// The feed file may be a bare array of stories or an object wrapping them;
/// both shapes are accepted.
private struct FeedEnvelope: Decodable {
    let stories: [FeedItem]?
    let items: [FeedItem]?
    let content: [FeedItem]?

    var all: [FeedItem] {
        stories ?? items ?? content ?? []
    }
}

enum FeedDecoder {
    static func decode(_ data: Data) -> [FeedItem] {
        let decoder = JSONDecoder()
        if let items = try? decoder.decode([FeedItem].self, from: data) {
            return items
        }
        if let envelope = try? decoder.decode(FeedEnvelope.self, from: data) {
            return envelope.all
        }
        return []
    }
}

// MARK: - Feed → app model mapping

enum FeedMapping {
    static func bucket(for category: String) -> RecentFilter {
        switch category.lowercased() {
        case "ai": return .ai
        case "rumours", "rumors": return .rumours
        case "shorts", "short": return .shorts
        default: return .apple
        }
    }

    /// Display categories for feed content. The feed's vocabulary is coarse,
    /// so these are intentionally simple; filtering uses `feedBucket`.
    static func categories(for category: String) -> [Category] {
        switch category.lowercased() {
        case "ai": return [.ai]
        case "rumours", "rumors": return [.rumours]
        default: return [.news]
        }
    }

    static func videos(from items: [FeedItem]) -> [Video] {
        var seen = Set<String>()
        return items.compactMap { item in
            guard item.type == "video" || item.type == "short",
                  let youtubeID = item.youtubeId, !youtubeID.isEmpty,
                  seen.insert(youtubeID).inserted else { return nil }
            let isShort = item.type == "short" || bucket(for: item.category) == .shorts
            let thumbnail: String
            if let image = item.image, !image.isEmpty {
                thumbnail = image
            } else {
                thumbnail = "https://i.ytimg.com/vi/\(youtubeID)/hqdefault.jpg"
            }
            return Video(
                id: youtubeID,
                title: item.title,
                publishedAt: item.date,
                thumbnailURL: thumbnail,
                durationSeconds: 0, // The feed carries no durations.
                categories: categories(for: item.category),
                isShort: isShort,
                feedBucket: bucket(for: item.category)
            )
        }
    }

    static func articles(from items: [FeedItem]) -> [Article] {
        var seen = Set<String>()
        return items.compactMap { item in
            guard item.type == "article", seen.insert(item.id).inserted else { return nil }
            let byline = "AI Tech Update — \(item.date)"
            var paragraphs: [String] = []
            if let body = item.article, !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                paragraphs.append(byline)
                paragraphs += body
                    .components(separatedBy: "\n\n")
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty }
            } else if let summary = item.summary, !summary.isEmpty {
                paragraphs.append(summary)
            } else {
                paragraphs.append(item.title)
            }
            let resolvedLabel: String
            if let feedLabel = item.label, !feedLabel.isEmpty {
                resolvedLabel = feedLabel
            } else {
                resolvedLabel = bucket(for: item.category) == .rumours ? "Rumour" : "Confirmed"
            }
            return Article(
                id: item.id,
                title: item.title,
                byline: byline,
                label: resolvedLabel,
                categories: categories(for: item.category),
                videoID: (item.youtubeId?.isEmpty == false) ? item.youtubeId : nil,
                paragraphs: paragraphs,
                feedBucket: bucket(for: item.category)
            )
        }
    }
}

// MARK: - Content store

/// Owns the content the UI shows. Starts from the bundled data, upgrades to
/// the on-device cache if one exists, then refreshes from the feed — in that
/// order — so the app is never empty and always works offline. If the feed
/// fetch fails or yields nothing usable, whatever is already shown stays.
@MainActor
final class ContentStore: ObservableObject {
    @Published private(set) var videos: [Video]
    @Published private(set) var articles: [Article]
    /// True once feed or cached-feed content is on screen (vs. bundled data).
    @Published private(set) var isUsingFeed = false
    /// When the live feed last loaded successfully (nil if it never has).
    @Published private(set) var lastRefreshed: Date?

    init() {
        videos = VideoData.videos
        articles = ArticleData.articles
        Task { await self.loadCache() }
        Task { await self.refreshOnLaunch() }
    }

    // MARK: Refresh

    /// Launch-time refresh, gated by the Settings toggle
    /// "Refresh stories on launch" (default on).
    func refreshOnLaunch() async {
        let enabled = UserDefaults.standard.object(forKey: "autoRefreshOnLaunch") as? Bool ?? true
        guard enabled else { return }
        await refresh()
    }

    // MARK: Auto-refresh (foreground return + periodic)

    /// The Settings toggle "Auto-refresh stories" (default on). Gates
    /// both the foreground refresh and the periodic loop below; the
    /// launch refresh keeps following its own toggle above.
    private var autoRefreshStoriesEnabled: Bool {
        UserDefaults.standard.object(forKey: "autoRefreshStories") as? Bool ?? true
    }

    /// Foreground refresh: when the app comes back to the foreground,
    /// refresh only if the last successful refresh is more than
    /// 5 minutes old, so a quick trip to another app doesn't refetch.
    /// Cold launch never reaches this — the launch refresh covers it.
    func refreshOnForeground() async {
        guard autoRefreshStoriesEnabled else { return }
        if let lastRefreshed, Date().timeIntervalSince(lastRefreshed) < 5 * 60 {
            return
        }
        await refresh()
    }

    /// The running periodic-refresh loop, if any (see below).
    private var autoRefreshTask: Task<Void, Never>?

    /// Starts the periodic refresh loop: every 15 minutes, refresh the
    /// feed. ContentView starts it when the scene becomes active (and
    /// on first appearance) and stops it when the scene leaves the
    /// foreground, so it only ever runs while the app is in use. Each
    /// pass re-checks the "Auto-refresh stories" toggle, so turning the
    /// toggle off in Settings stops future passes without a relaunch.
    func startAutoRefreshLoop() {
        autoRefreshTask?.cancel()
        autoRefreshTask = Task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(15 * 60))
                guard !Task.isCancelled else { return }
                guard self.autoRefreshStoriesEnabled else { continue }
                await self.refresh()
            }
        }
    }

    /// Stops the periodic refresh loop (app left the foreground).
    func stopAutoRefreshLoop() {
        autoRefreshTask?.cancel()
        autoRefreshTask = nil
    }

    /// Manual refresh — pull-to-refresh and the Settings button. Always runs.
    func refresh() async {
        var request = URLRequest(url: FeedConfig.contentFeedURL)
        request.timeoutInterval = FeedConfig.fetchTimeout
        request.cachePolicy = .reloadIgnoringLocalCacheData
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            return // Keep whatever is already shown (bundled or cached).
        }
        apply(feedData: data, saveToCache: true)
    }

    /// Decodes feed JSON and, if it produced usable content, swaps it in.
    private func apply(feedData data: Data, saveToCache: Bool) {
        let items = FeedDecoder.decode(data)
        // Mirror the newest story to the widget's shared data, and mark
        // it as seen so the background new-story check never alerts the
        // user about a story the app has already shown them.
        if let newest = items.first {
            SharedData.saveLatestStory(title: newest.title, date: newest.date)
            UserDefaults.standard.set(newest.id, forKey: NotificationsManager.lastSeenStoryIDKey)
        }
        // Mirror the newest video/short too, so the Siri "play latest
        // video" intent can resolve it from shared data without fetching.
        if let newestVideo = items.first(where: {
            ($0.type == "video" || $0.type == "short") && !($0.youtubeId ?? "").isEmpty
        }), let youtubeID = newestVideo.youtubeId {
            SharedData.saveLatestVideo(id: youtubeID, title: newestVideo.title)
        }
        let newVideos = FeedMapping.videos(from: items)
        let newArticles = FeedMapping.articles(from: items)
        guard !newVideos.isEmpty || !newArticles.isEmpty else { return }
        if !newVideos.isEmpty { videos = newVideos }
        if !newArticles.isEmpty { articles = newArticles }
        isUsingFeed = true
        if saveToCache {
            lastRefreshed = Date()
            Self.writeCache(data)
        }
    }

    // MARK: On-device cache (Application Support)

    private static var cacheFileURL: URL? {
        guard let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return nil
        }
        return support.appendingPathComponent("content-feed-cache.json")
    }

    private func loadCache() async {
        guard let url = Self.cacheFileURL else { return }
        // The cached feed is the full story JSON; reading it
        // synchronously on the main thread stalls the first frame at
        // launch, so the read happens off-main.
        let data = await Task.detached(priority: .utility) { () -> Data? in
            try? Data(contentsOf: url)
        }.value
        // A slow cache read must never overwrite fresher live data
        // the launch refresh may already have applied.
        guard let data, !isUsingFeed else { return }
        apply(feedData: data, saveToCache: false)
    }

    private static func writeCache(_ data: Data) {
        guard let url = cacheFileURL else { return }
        // Writing the full feed JSON on the main thread hitches the
        // UI during every refresh; the write is fire-and-forget, so
        // it moves off-main too.
        Task.detached(priority: .utility) {
            try? FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try? data.write(to: url, options: .atomic)
        }
    }
}
