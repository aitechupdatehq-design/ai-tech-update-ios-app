import Foundation
import WidgetKit

// MARK: - App Group shared data (app → widget)

/// The one bridge between the app and the home-screen widget: an App
/// Group UserDefaults suite both processes can read. On every feed
/// refresh the app writes the newest story's title and date here, and
/// asks WidgetKit to reload the widget's timeline so it stays current.
///
/// The widget target compiles this same file, so the suite name and keys
/// can never drift apart between the two processes.
enum SharedData {
    static let appGroupID = "group.com.aitechupdate.app"
    static let latestTitleKey = "latestStoryTitle"
    static let latestDateKey = "latestStoryDate"
    static let latestVideoIDKey = "latestVideoID"
    static let latestVideoTitleKey = "latestVideoTitle"

    static func saveLatestStory(title: String, date: String) {
        guard let defaults = UserDefaults(suiteName: appGroupID) else { return }
        defaults.set(title, forKey: latestTitleKey)
        defaults.set(date, forKey: latestDateKey)
        WidgetCenter.shared.reloadAllTimelines()
    }

    static func latestStory() -> (title: String, date: String)? {
        guard let defaults = UserDefaults(suiteName: appGroupID),
              let title = defaults.string(forKey: latestTitleKey), !title.isEmpty else {
            return nil
        }
        return (title, defaults.string(forKey: latestDateKey) ?? "")
    }

    /// The newest video/short in the feed, mirrored alongside the newest
    /// story so the Siri "play latest video" intent can resolve it without
    /// a network fetch.
    static func saveLatestVideo(id: String, title: String) {
        guard let defaults = UserDefaults(suiteName: appGroupID) else { return }
        defaults.set(id, forKey: latestVideoIDKey)
        defaults.set(title, forKey: latestVideoTitleKey)
    }

    static func latestVideo() -> (id: String, title: String)? {
        guard let defaults = UserDefaults(suiteName: appGroupID),
              let id = defaults.string(forKey: latestVideoIDKey), !id.isEmpty else {
            return nil
        }
        return (id, defaults.string(forKey: latestVideoTitleKey) ?? "")
    }

    // MARK: - Pending actions (Siri intents → app)

    /// A one-shot instruction an App Intent leaves for the app: when the
    /// app next becomes active, ContentView reads it, navigates, and
    /// clears it. Kinds are plain strings so the intent side and the UI
    /// side can't drift into an enum mismatch across processes.
    enum PendingAction {
        static let home = "home"
        static let search = "search"
        static let playVideo = "playVideo"
    }

    static let pendingKindKey = "pendingActionKind"
    static let pendingQueryKey = "pendingActionQuery"
    static let pendingVideoIDKey = "pendingActionVideoID"
    static let pendingVideoTitleKey = "pendingActionVideoTitle"

    static func savePendingAction(kind: String, query: String? = nil,
                                  videoID: String? = nil, videoTitle: String? = nil) {
        guard let defaults = UserDefaults(suiteName: appGroupID) else { return }
        defaults.set(kind, forKey: pendingKindKey)
        defaults.set(query, forKey: pendingQueryKey)
        defaults.set(videoID, forKey: pendingVideoIDKey)
        defaults.set(videoTitle, forKey: pendingVideoTitleKey)
    }

    /// Reads the pending action (if any) and clears it, so each intent
    /// is acted on exactly once.
    static func takePendingAction() -> (kind: String, query: String?, videoID: String?, videoTitle: String?)? {
        guard let defaults = UserDefaults(suiteName: appGroupID),
              let kind = defaults.string(forKey: pendingKindKey), !kind.isEmpty else {
            return nil
        }
        let action = (
            kind: kind,
            query: defaults.string(forKey: pendingQueryKey),
            videoID: defaults.string(forKey: pendingVideoIDKey),
            videoTitle: defaults.string(forKey: pendingVideoTitleKey)
        )
        defaults.removeObject(forKey: pendingKindKey)
        defaults.removeObject(forKey: pendingQueryKey)
        defaults.removeObject(forKey: pendingVideoIDKey)
        defaults.removeObject(forKey: pendingVideoTitleKey)
        return action
    }
}
