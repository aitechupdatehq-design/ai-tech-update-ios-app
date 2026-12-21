import SwiftUI

/// Minimal iOS container for the standalone AI Tech Update Watch app.
///
/// This app is never launched on iPhone. It exists so the watch-only
/// AITechUpdateWatch app can be delivered to App Store Connect: the
/// container holds the deliverable bundle ID
/// (com.aitechupdate.app.watchkitapp), embeds the watch app under
/// Watch/ ("Embed Watch Content" build phase), and is flagged
/// ITSWatchOnlyContainer in Info.plist so App Store Connect treats
/// the product as a watch-only app.
@main
struct AITechUpdateWatchContainerApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}

struct ContentView: View {
    var body: some View {
        EmptyView()
    }
}
