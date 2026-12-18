import Foundation
import BackgroundTasks
import UserNotifications

// MARK: - New-story alerts (local notifications, no server)

/// How "New story alerts" works without any push server: iOS wakes the
/// app in the background from time to time (BGAppRefreshTask), the app
/// fetches the same public content feed it always reads, and if the
/// newest story is one it hasn't seen before, it posts a *local*
/// notification with that story's title. No accounts, no tokens, no
/// server — the feed itself is the trigger.
///
/// The Settings toggle stores its state in the "storyAlertsEnabled"
/// user default; the background check reads the same key, and foreground
/// feed refreshes keep the last-seen marker current so a story the user
/// has already seen in the app never triggers an alert afterwards.
enum NotificationsManager {
    static let taskIdentifier = "com.aitechupdate.app.feedrefresh"
    static let alertsEnabledKey = "storyAlertsEnabled"
    static let lastSeenStoryIDKey = "lastSeenStoryID"

    static var alertsEnabled: Bool {
        UserDefaults.standard.bool(forKey: alertsEnabledKey)
    }

    // MARK: Background refresh registration and scheduling

    /// Must be called before the app finishes launching (the App's init
    /// does), or BGTaskScheduler refuses the registration.
    static func registerBackgroundTask() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: taskIdentifier, using: nil) { task in
            guard let refreshTask = task as? BGAppRefreshTask else {
                task.setTaskCompleted(success: false)
                return
            }
            handleAppRefresh(task: refreshTask)
        }
    }

    /// Ask iOS for a background slot. The system decides when (based on
    /// how the app is used); the earliest date is a floor, not a promise.
    static func scheduleBackgroundRefresh() {
        let request = BGAppRefreshTaskRequest(identifier: taskIdentifier)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }

    private static func handleAppRefresh(task: BGAppRefreshTask) {
        // Chain the next refresh first, so the cadence survives this run.
        scheduleBackgroundRefresh()
        // The task's completion must be signalled exactly once, but
        // two paths race to do it: the work finishing, and the system
        // expiring the task (which cancels the work — and a cancelled
        // URLSession call returns through `try?` as nil, so the work
        // path still runs afterwards). Both funnel through a
        // one-shot guard so setTaskCompleted can never fire twice.
        let completion = OneShotTaskCompletion(task: task)
        let work = Task {
            await checkForNewStories()
            completion.finish(success: true)
        }
        task.expirationHandler = {
            work.cancel()
            completion.finish(success: false)
        }
    }

    // MARK: Permission

    /// Asks for notification permission. Called when the user turns the
    /// Settings toggle on; the answer only matters if alerts stay enabled.
    static func requestAuthorization() async -> Bool {
        let center = UNUserNotificationCenter.current()
        return (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    // MARK: The check

    /// Fetches the feed and alerts if its newest story is new to us.
    /// Always records the newest story as seen (and mirrors it to the
    /// widget's shared data); only posts a notification when there was a
    /// previous marker, it differs, and alerts are enabled — so the very
    /// first background run seeds the marker silently instead of alerting
    /// about a story that isn't actually new.
    static func checkForNewStories() async {
        var request = URLRequest(url: FeedConfig.contentFeedURL)
        request.timeoutInterval = FeedConfig.fetchTimeout
        request.cachePolicy = .reloadIgnoringLocalCacheData
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            return
        }
        let items = FeedDecoder.decode(data)
        guard let newest = items.first else { return }

        SharedData.saveLatestStory(title: newest.title, date: newest.date)

        let defaults = UserDefaults.standard
        let lastSeen = defaults.string(forKey: lastSeenStoryIDKey)
        defaults.set(newest.id, forKey: lastSeenStoryIDKey)

        guard let lastSeen, lastSeen != newest.id, alertsEnabled else { return }
        postNotification(story: newest)
    }

    private static func postNotification(story: FeedItem) {
        let content = UNMutableNotificationContent()
        content.title = "New from AI Tech Update"
        content.body = story.title
        content.sound = .default
        // Carry the story's identity in the alert, so a tap on it can
        // open that story (see the tap-routing section below). Before
        // this, the alert carried nothing at all and a tap just opened
        // the app wherever it happened to be.
        content.userInfo = [
            storyIDUserInfoKey: story.id,
            storyTypeUserInfoKey: story.type,
            youtubeIDUserInfoKey: story.youtubeId ?? ""
        ]
        let request = UNNotificationRequest(
            identifier: UUID().uuidString,
            content: content,
            trigger: nil // Deliver immediately.
        )
        UNUserNotificationCenter.current().add(request)
    }

    // MARK: - Notification tap routing

    /// userInfo keys carried by every new-story alert. The tap handler
    /// (AppDelegate, in PushRegistrar.swift) reads the same keys; a
    /// remote push that wants the same routing puts its story identity
    /// under these keys too — custom APNs keys arrive in userInfo as-is.
    static let storyIDUserInfoKey = "storyID"
    static let storyTypeUserInfoKey = "storyType"
    static let youtubeIDUserInfoKey = "youtubeID"

    private static let pendingTapStoryIDKey = "pendingNotificationTapStoryID"
    private static let pendingTapStoryTypeKey = "pendingNotificationTapStoryType"
    private static let pendingTapYouTubeIDKey = "pendingNotificationTapYouTubeID"

    /// A notification tap waiting for the UI to act on it: the story
    /// the alert announced, by feed id, plus — for video stories — the
    /// YouTube id, which is what `Video.id` holds for feed content.
    struct PendingStoryTap {
        let storyID: String
        let storyType: String?
        let youtubeID: String?
    }

    /// Records a notification tap for ContentView to act on. The
    /// delegate callback can fire before the UI exists (a tap that
    /// cold-starts the app) or while it is already running (a warm
    /// start), so the tap is parked in defaults here and ContentView
    /// collects it when it appears / next activates — the same one-shot
    /// hand-off pattern the Siri intents use via SharedData.
    static func savePendingStoryTap(userInfo: [AnyHashable: Any]) {
        // Local alerts use "storyID"; accept the snake-case spelling
        // too, in case a server-sent payload words it that way.
        let storyID = (userInfo[storyIDUserInfoKey] as? String)
            ?? (userInfo["story_id"] as? String)
        guard let storyID, !storyID.isEmpty else { return }
        let defaults = UserDefaults.standard
        defaults.set(storyID, forKey: pendingTapStoryIDKey)
        if let storyType = userInfo[storyTypeUserInfoKey] as? String {
            defaults.set(storyType, forKey: pendingTapStoryTypeKey)
        } else {
            defaults.removeObject(forKey: pendingTapStoryTypeKey)
        }
        if let youtubeID = userInfo[youtubeIDUserInfoKey] as? String {
            defaults.set(youtubeID, forKey: pendingTapYouTubeIDKey)
        } else {
            defaults.removeObject(forKey: pendingTapYouTubeIDKey)
        }
    }

    /// Reads the parked tap (if any) and clears it, so each tap is
    /// acted on exactly once.
    static func takePendingStoryTap() -> PendingStoryTap? {
        let defaults = UserDefaults.standard
        guard let storyID = defaults.string(forKey: pendingTapStoryIDKey),
              !storyID.isEmpty else {
            return nil
        }
        let tap = PendingStoryTap(
            storyID: storyID,
            storyType: defaults.string(forKey: pendingTapStoryTypeKey),
            youtubeID: defaults.string(forKey: pendingTapYouTubeIDKey)
        )
        defaults.removeObject(forKey: pendingTapStoryIDKey)
        defaults.removeObject(forKey: pendingTapStoryTypeKey)
        defaults.removeObject(forKey: pendingTapYouTubeIDKey)
        return tap
    }
}

/// One-shot completion guard for a BGAppRefreshTask: whichever of
/// the work / expiration paths arrives first signals completion;
/// the other is dropped. Thread-safe — the expiration handler can
/// fire on a different thread than the work task.
private final class OneShotTaskCompletion: @unchecked Sendable {
    private let task: BGAppRefreshTask
    private let lock = NSLock()
    private var finished = false

    init(task: BGAppRefreshTask) {
        self.task = task
    }

    func finish(success: Bool) {
        lock.lock()
        let shouldSignal = !finished
        finished = true
        lock.unlock()
        guard shouldSignal else { return }
        task.setTaskCompleted(success: success)
    }
}
