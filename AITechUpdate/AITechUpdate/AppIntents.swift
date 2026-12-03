import AppIntents
import Foundation

// MARK: - Siri / App Intents

/// Voice entry points into the app, built on App Intents (no separate
/// intents extension needed at this deployment target). Each intent
/// resolves what it can up front — from the App Group data the app
/// already maintains for the widget, falling back to one fetch of the
/// shared feed — then leaves a one-shot pending action in SharedData
/// and opens the app; ContentView consumes the action on activation and
/// lands the user on the right tab (see SharedData.PendingAction).

/// Feed access for the intents. Uses the app's one feed URL constant and
/// decoder (FeedService.swift) — never a second hard-coded copy.
private enum SiriFeed {
    static func fetchItems() async -> [FeedItem] {
        var request = URLRequest(url: FeedConfig.contentFeedURL)
        request.timeoutInterval = FeedConfig.fetchTimeout
        request.cachePolicy = .reloadIgnoringLocalCacheData
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            return []
        }
        return FeedDecoder.decode(data)
    }

    /// Newest story headline: shared data first (kept current by every
    /// feed refresh), then the live feed, newest first.
    static func latestStoryHeadline() async -> String? {
        if let shared = SharedData.latestStory() {
            return shared.title
        }
        return await fetchItems().first?.title
    }

    /// Newest video or short: shared data first, then the live feed's
    /// first video/short item that carries a YouTube ID.
    static func latestVideo() async -> (id: String, title: String)? {
        if let shared = SharedData.latestVideo() {
            return shared
        }
        let items = await fetchItems()
        // Same 3.1 validation the feed mapping applies: only a
        // well-formed YouTube ID may be saved as the pending action.
        guard let item = items.first(where: {
            ($0.type == "video" || $0.type == "short")
                && FeedLinkValidator.sanitizedYouTubeID($0.youtubeId) != nil
        }), let youtubeID = FeedLinkValidator.sanitizedYouTubeID(item.youtubeId) else {
            return nil
        }
        return (youtubeID, item.title)
    }
}

// MARK: - Latest story

struct LatestStoryIntent: AppIntent {
    static var title: LocalizedStringResource = "Latest Story"
    static var description = IntentDescription("Hear the newest AI Tech Update story headline and open the app.")
    static var openAppWhenRun: Bool = true

    func perform() async throws -> some IntentResult & ProvidesDialog {
        SharedData.savePendingAction(kind: SharedData.PendingAction.home)
        if let headline = await SiriFeed.latestStoryHeadline() {
            return .result(dialog: IntentDialog("The latest from AI Tech Update: \(headline)"))
        }
        return .result(dialog: IntentDialog("I couldn't load the latest story just now — opening the app so you can see what's new."))
    }
}

// MARK: - Search stories

struct SearchStoriesIntent: AppIntent {
    static var title: LocalizedStringResource = "Search Stories"
    static var description = IntentDescription("Search AI Tech Update videos and articles.")
    static var openAppWhenRun: Bool = true

    @Parameter(title: "Search")
    var query: String

    func perform() async throws -> some IntentResult & ProvidesDialog {
        SharedData.savePendingAction(kind: SharedData.PendingAction.search, query: query)
        return .result(dialog: IntentDialog("Searching AI Tech Update for \(query)."))
    }
}

// MARK: - Play latest video

struct PlayLatestVideoIntent: AppIntent {
    static var title: LocalizedStringResource = "Play Latest Video"
    static var description = IntentDescription("Open the newest AI Tech Update video or short.")
    static var openAppWhenRun: Bool = true

    func perform() async throws -> some IntentResult & ProvidesDialog {
        if let video = await SiriFeed.latestVideo() {
            SharedData.savePendingAction(
                kind: SharedData.PendingAction.playVideo,
                videoID: video.id,
                videoTitle: video.title
            )
            return .result(dialog: IntentDialog("Here's the latest video: \(video.title)"))
        }
        SharedData.savePendingAction(kind: SharedData.PendingAction.playVideo)
        return .result(dialog: IntentDialog("Opening the Watch tab with the latest videos."))
    }
}

// MARK: - Shortcuts

/// The phrases Siri learns for this app. `\(.applicationName)` keeps the
/// app name in sync with the bundle's display name automatically.
struct AITechUpdateShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: LatestStoryIntent(),
            phrases: [
                "What's the latest from \(.applicationName)",
                "What's new on \(.applicationName)",
                "Latest story on \(.applicationName)"
            ],
            shortTitle: "Latest Story",
            systemImageName: "newspaper"
        )
        AppShortcut(
            intent: SearchStoriesIntent(),
            phrases: [
                "Search \(.applicationName)",
                "Find stories on \(.applicationName)"
            ],
            shortTitle: "Search Stories",
            systemImageName: "magnifyingglass"
        )
        AppShortcut(
            intent: PlayLatestVideoIntent(),
            phrases: [
                "Play the latest video on \(.applicationName)",
                "Play the newest video from \(.applicationName)",
                "Watch the latest video on \(.applicationName)"
            ],
            shortTitle: "Play Latest Video",
            systemImageName: "play.rectangle"
        )
    }
}
