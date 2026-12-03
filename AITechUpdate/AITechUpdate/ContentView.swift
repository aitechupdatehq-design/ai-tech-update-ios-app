import SwiftUI
import UIKit

/// App shell: five tabs — Home, Watch, Read, Search and a More tab that
/// carries About, Settings and the support entries — over
/// one shared ContentStore (bundled data, upgraded to the shared feed when
/// available). Launch flow: a brief branded splash, then the setup
/// walkthrough on first launch only, then the tabs.
struct ContentView: View {
    @StateObject private var store = ContentStore()
    @StateObject private var membership = MembershipStore()
    @StateObject private var bookmarks = BookmarksStore()
    @StateObject private var auth = AuthStore()
    @AppStorage("hasCompletedSetup") private var hasCompletedSetup = false
    @AppStorage("darkModeEnabled") private var darkModeEnabled = true
    @AppStorage("textSize") private var textSize = "system"
    @AppStorage("appLanguage") private var appLanguage = "system"
    /// Hand-off slots for Siri pending actions: consumePendingAction()
    /// fills these, and the Search / Watch tabs pick them up.
    @AppStorage("siriSearchQuery") private var siriSearchQuery = ""
    @AppStorage("siriPlayVideoID") private var siriPlayVideoID = ""
    @Environment(\.scenePhase) private var scenePhase
    @State private var selectedTab = 0
    @State private var showSplash = true

    /// Tab indices, in TabView order.
    private enum Tab {
        static let home = 0
        static let watch = 1
        static let read = 2
        static let search = 3
        static let more = 4
    }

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
            TabView(selection: $selectedTab) {
                HomeView()
                    .tabItem {
                        Label {
                            Text(L("Home"))
                        } icon: {
                            Image(systemName: "house.fill")
                        }
                    }
                    .tag(Tab.home)
                WatchView()
                    .tabItem {
                        Label {
                            Text(L("Watch"))
                        } icon: {
                            Image(systemName: "play.rectangle")
                        }
                    }
                    .tag(Tab.watch)
                ReadView()
                    .tabItem {
                        Label {
                            Text(L("Read"))
                        } icon: {
                            Image(systemName: "book")
                        }
                    }
                    .tag(Tab.read)
                SearchView()
                    .tabItem {
                        Label {
                            Text(L("Search"))
                        } icon: {
                            Image(systemName: "magnifyingglass")
                        }
                    }
                    .tag(Tab.search)
                MoreView()
                    .tabItem {
                        Label {
                            Text(L("More"))
                        } icon: {
                            Image(systemName: "ellipsis.circle.fill")
                        }
                    }
                    .tag(Tab.more)
            }
            .tint(Color.accentText)
            .glassTabBar()
            .modifier(TextSizeModifier(size: dynamicTypeSize))
            .environmentObject(store)
            .environmentObject(membership)
            .environmentObject(bookmarks)
            .environmentObject(auth)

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
        .preferredColorScheme(darkModeEnabled ? .dark : .light)
        .onAppear {
            consumePendingAction()
            // The scene starts active without an onChange firing, so
            // start the periodic auto-refresh loop here too (the store
            // method cancels any loop already running, so this is safe
            // alongside the scenePhase start below).
            store.startAutoRefreshLoop()
            auth.attach(bookmarks: bookmarks)
            Task { await auth.restoreSession() }
        }
        .onChange(of: scenePhase) { _, phase in
            // A Siri intent leaves its pending action in the App Group
            // suite just before the app comes forward — pick it up the
            // moment the scene activates (onAppear covers cold launch).
            // Returning to the foreground also refreshes the feed when
            // it's stale and (re)starts the periodic auto-refresh loop;
            // leaving the foreground stops the loop, so auto-refresh
            // only ever runs while the app is in use. Cold launch is
            // not double-refreshed: this handler doesn't fire for the
            // initial active phase, and the launch refresh covers it.
            if phase == .active {
                consumePendingAction()
                Task { await store.refreshOnForeground() }
                store.startAutoRefreshLoop()
            } else {
                store.stopAutoRefreshLoop()
            }
        }
    }

    /// Acts on the one-shot action a Siri intent left behind: switch to
    /// the intent's tab and seed the hand-off value the tab reads (the
    /// search query for Search, the video ID for Watch). Home needs no
    /// seed — the latest story already leads that tab.
    private func consumePendingAction() {
        guard let action = SharedData.takePendingAction() else { return }
        switch action.kind {
        case SharedData.PendingAction.search:
            if let query = action.query, !query.isEmpty {
                siriSearchQuery = query
            }
            selectedTab = Tab.search
        case SharedData.PendingAction.playVideo:
            if let videoID = action.videoID, !videoID.isEmpty {
                siriPlayVideoID = videoID
            }
            selectedTab = Tab.watch
        default:
            selectedTab = Tab.home
        }
    }

}

// MARK: - More tab

/// The More tab. The app has six destinations but the iPhone tab bar
/// only fits five slots, so About and Settings used to fall into the
/// system's plain white More list — two rows and nothing else. This
/// screen is the app's own More list: About and Settings up top, then
/// the App Icon picker, the support entries (donations, feedback,
/// membership) and the app info, all in the app's own styling.
struct MoreView: View {
    @EnvironmentObject private var membership: MembershipStore

    @State private var currentIconName: String? = UIApplication.shared.alternateIconName

    /// Same alternate-icon call the Settings picker makes; kept in step
    /// with the icon the system is actually using via the completion
    /// handler and .onAppear below.
    private func selectAppIcon(_ choice: AppIconChoice) {
        guard UIApplication.shared.supportsAlternateIcons else { return }
        UIApplication.shared.setAlternateIconName(choice.iconName) { _ in
            DispatchQueue.main.async {
                currentIconName = UIApplication.shared.alternateIconName
            }
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    NavigationLink {
                        ChannelView()
                    } label: {
                        Label(L("About"), systemImage: "info.circle")
                            .foregroundColor(.primaryText)
                    }
                    NavigationLink {
                        SettingsView()
                    } label: {
                        Label(L("Settings"), systemImage: "gearshape.fill")
                            .foregroundColor(.primaryText)
                    }
                    NavigationLink {
                        AppIconPickerView(currentIconName: currentIconName) { selectAppIcon($0) }
                    } label: {
                        HStack {
                            Label(L("App Icon"), systemImage: "app.badge")
                                .foregroundColor(.primaryText)
                            Spacer()
                            Text(L(appIconChoices.first { $0.iconName == currentIconName }?.title ?? "Default"))
                                .foregroundColor(.secondaryText)
                        }
                    }
                }
                .listRowBackground(Color.rowBackground)

                Section {
                    NavigationLink {
                        SupportView()
                    } label: {
                        Label(L("Support the channel"), systemImage: "heart.fill")
                            .foregroundColor(.primaryText)
                    }
                    NavigationLink {
                        FeedbackView()
                    } label: {
                        Label(L("Submit Feedback"), systemImage: "text.bubble")
                            .foregroundColor(.primaryText)
                    }
                    LabeledContent {
                        Text(L(membership.isSupporter ? "Supporter — thank you" : "Not subscribed"))
                    } label: {
                        Text(L("Membership"))
                    }
                    .foregroundColor(.primaryText)
                } header: {
                    Text(L("Support"))
                }
                .listRowBackground(Color.rowBackground)

                Section {
                    HStack(spacing: 12) {
                        Image(systemName: "applewatch")
                            .foregroundColor(.accentText)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L("Apple Watch app"))
                                .foregroundColor(.primaryText)
                            Text(L("Headlines and summaries on your wrist"))
                                .font(.caption)
                                .foregroundColor(.secondaryText)
                        }
                    }
                    HStack(spacing: 12) {
                        Image(systemName: "visionpro")
                            .foregroundColor(.accentText)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L("Vision Pro app"))
                                .foregroundColor(.primaryText)
                            Text(L("The feed in a big spatial window"))
                                .font(.caption)
                                .foregroundColor(.secondaryText)
                        }
                    }
                } header: {
                    Text(L("Coming soon in 3.0"))
                }
                .listRowBackground(Color.rowBackground)

                Section {
                    LabeledContent {
                        Text(versionText)
                    } label: {
                        Text(L("Version"))
                    }
                    .foregroundColor(.primaryText)
                    LabeledContent {
                        Text(Channel.handle)
                    } label: {
                        Text(L("Channel"))
                    }
                    .foregroundColor(.primaryText)
                } header: {
                    Text(L("About"))
                }
                .listRowBackground(Color.rowBackground)
            }
            .scrollContentBackground(.hidden)
            .background(BrandBackground())
            .tint(Color.accentText)
            .navigationTitle(L("More"))
            .onAppear {
                currentIconName = UIApplication.shared.alternateIconName
            }
        }
    }

    private var versionText: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = info?["CFBundleVersion"] as? String ?? "—"
        return "\(version) (\(build))"
    }
}

