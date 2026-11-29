import SwiftUI

/// App shell: six tabs — Home, Watch, Read, Search, About, Settings — over
/// one shared ContentStore (bundled data, upgraded to the shared feed when
/// available). Launch flow: a brief branded splash, then the setup
/// walkthrough on first launch only, then the tabs.
struct ContentView: View {
    @StateObject private var store = ContentStore()
    @StateObject private var membership = MembershipStore()
    @StateObject private var bookmarks = BookmarksStore()
    @AppStorage("hasCompletedSetup") private var hasCompletedSetup = false
    @AppStorage("textSize") private var textSize = "system"
    @AppStorage("appLanguage") private var appLanguage = "system"
    @State private var showSplash = true

    /// True only when the screenshot UI tests launch the app (they set
    /// UITEST_SCREENSHOTS in the launch environment). Skips the splash and
    /// the first-launch walkthrough so captures show the real tabs. Has no
    /// effect in normal use — nothing sets that variable outside the tests.
    private var isScreenshotRun: Bool {
        ProcessInfo.processInfo.environment["UITEST_SCREENSHOTS"] != nil
    }

    private var dynamicTypeSize: DynamicTypeSize? {
        switch textSize {
        case "small": return .small
        case "large": return .large
        case "xlarge": return .xLarge
        default: return nil
        }
    }

    var body: some View {
        ZStack {
            TabView {
                HomeView()
                    .tabItem {
                        Label {
                            Text(L("Home"))
                        } icon: {
                            Image(systemName: "house.fill")
                        }
                    }
                WatchView()
                    .tabItem {
                        Label {
                            Text(L("Watch"))
                        } icon: {
                            Image(systemName: "play.rectangle")
                        }
                    }
                ReadView()
                    .tabItem {
                        Label {
                            Text(L("Read"))
                        } icon: {
                            Image(systemName: "book")
                        }
                    }
                SearchView()
                    .tabItem {
                        Label {
                            Text(L("Search"))
                        } icon: {
                            Image(systemName: "magnifyingglass")
                        }
                    }
                ChannelView()
                    .tabItem {
                        Label {
                            Text(L("About"))
                        } icon: {
                            Image(systemName: "info.circle")
                        }
                    }
                SettingsView()
                    .tabItem {
                        Label {
                            Text(L("Settings"))
                        } icon: {
                            Image(systemName: "gearshape.fill")
                        }
                    }
            }
            .tint(Color.brandLime)
            .glassTabBar()
            .modifier(TextSizeModifier(size: dynamicTypeSize))
            .environmentObject(store)
            .environmentObject(membership)
            .environmentObject(bookmarks)

            if !hasCompletedSetup && !showSplash && !isScreenshotRun {
                OnboardingView()
                    .transition(.opacity)
                    .zIndex(1)
            }

            if showSplash && !isScreenshotRun {
                SplashView {
                    withAnimation(.easeInOut(duration: 0.35)) {
                        showSplash = false
                    }
                }
                .transition(.opacity)
                .zIndex(2)
            }
        }
        .preferredColorScheme(.dark)
    }
}
