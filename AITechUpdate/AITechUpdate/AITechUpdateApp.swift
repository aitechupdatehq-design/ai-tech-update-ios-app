import SwiftUI

@main
struct AITechUpdateApp: App {
    @Environment(\.scenePhase) private var scenePhase
    #if os(iOS)
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    #endif

    init() {
        // Background-task handlers must be registered before launch
        // finishes, or BGTaskScheduler refuses them.
        NotificationsManager.registerBackgroundTask()
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
        }
        .onChange(of: scenePhase) { _, phase in
            // Each trip to the background re-arms the feed-refresh task
            // that powers new-story alerts (see NotificationsManager).
            if phase == .background {
                NotificationsManager.scheduleBackgroundRefresh()
            }
        }
    }
}
