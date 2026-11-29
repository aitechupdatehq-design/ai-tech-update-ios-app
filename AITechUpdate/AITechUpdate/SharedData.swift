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
}
