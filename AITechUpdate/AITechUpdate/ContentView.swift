import SwiftUI
import UIKit
import PencilKit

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
    // 3.1: remote feature flags (phased rollouts) and the optional app
    // lock live at the root alongside the other stores.
    @StateObject private var flags = FeatureFlags()
    @StateObject private var appLock = AppLockManager()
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
    /// Mirrors scenePhase for the privacy shield: the shield must be up
    /// in the same render pass that leaves .active, or the app
    /// switcher snapshot can catch content (see AppLock.swift).
    @State private var sceneIsActive = true
    /// Notification-tap routing (3.1 fix): a tap on a new-story alert
    /// parks the story it announced; collectPendingStoryTap() picks it
    /// up here, resolvePendingStoryTap() finds it in the store, and
    /// the sheets below present it. The tap is held in state (not
    /// consumed) until the story is actually on screen, because on a
    /// cold start the store may still be showing bundled data when
    /// the tap first arrives.
    @State private var pendingStoryTap: NotificationsManager.PendingStoryTap?
    @State private var routedArticle: Article?
    @State private var routedVideo: Video?
    /// Story sheets sit above the privacy shield, so they are dismissed
    /// while the shield is up and restored when it comes down unlocked.
    @State private var shieldedArticle: Article?
    @State private var shieldedVideo: Video?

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

    /// The privacy shield shows while the app is locked, and — with the
    /// lock on — whenever the scene isn't active, so the switcher never
    /// displays content.
    private var showPrivacyShield: Bool {
        appLock.isLocked || (appLock.isEnabled && !sceneIsActive)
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
            .environmentObject(flags)

            if !hasCompletedSetup && !showSplash && !isScreenshotRun {
                OnboardingView()
                    .transition(.opacity)
                    .zIndex(1)
            }

            // 3.1 offline support: while the device has no connection,
            // a small note says the stories on screen are the saved
            // ones. Under the splash, over everything else.
            if store.isOffline {
                VStack {
                    OfflineBannerView()
                        .padding(.top, 8)
                    Spacer()
                }
                .transition(.opacity)
                .zIndex(1.5)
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

            // 3.1 app lock: the navy shield sits above everything —
            // while locked it IS the app; in the switcher it is what
            // the snapshot shows.
            if showPrivacyShield {
                PrivacyShieldView(isLocked: appLock.isLocked) {
                    Task { await appLock.authenticate() }
                }
                .zIndex(4)
            }
        }
        .preferredColorScheme(darkModeEnabled ? .dark : .light)
        // A story opened from a notification tap, presented over
        // whichever tab is current, with a Done button to dismiss.
        .sheet(item: $routedArticle) { article in
            NavigationStack {
                ArticleReaderView(article: article)
                    .toolbar {
                        ToolbarItem(placement: .topBarLeading) {
                            Button(L("Done")) { routedArticle = nil }
                        }
                    }
            }
            // The sheet is outside the tab view, so it does not inherit
            // the stores the reader reads. Without them the reader
            // crashes as soon as it asks whether Read Aloud is available.
            .environmentObject(store)
            .environmentObject(membership)
            .environmentObject(bookmarks)
            .environmentObject(auth)
            .environmentObject(flags)
        }
        .sheet(item: $routedVideo) { video in
            NavigationStack {
                VideoDetailView(video: video)
                    .toolbar {
                        ToolbarItem(placement: .topBarLeading) {
                            Button(L("Done")) { routedVideo = nil }
                        }
                    }
                    .navigationDestination(for: Video.self) { next in
                        VideoDetailView(video: next)
                    }
                    .navigationDestination(for: Article.self) { next in
                        ArticleReaderView(article: next)
                    }
            }
            .environmentObject(store)
            .environmentObject(membership)
            .environmentObject(bookmarks)
            .environmentObject(auth)
            .environmentObject(flags)
        }
        .onAppear {
            // Cold launch never delivers a scenePhase change, so the
            // lock has to engage here, before any story sheet is
            // presented. Those sheets sit above the privacy shield.
            appLock.lockOnLaunch()
            if appLock.isLocked {
                hideStoriesForPrivacyShield()
                Task { await appLock.authenticate() }
            }
            consumePendingAction()
            collectPendingStoryTap()
            resolvePendingStoryTap()
            // The scene starts active without an onChange firing, so
            // start the periodic auto-refresh loop here too (the store
            // method cancels any loop already running, so this is safe
            // alongside the scenePhase start below).
            store.startAutoRefreshLoop()
            auth.attach(bookmarks: bookmarks)
            Task { await auth.restoreSession() }
            // 3.1: first flags fetch of the session (defaults and the
            // UserDefaults cache are already in place, so nothing waits
            // on this).
            Task { await flags.refresh() }
        }
        // 3.1 tweak 5: a light tap as the tab changes.
        .onChange(of: selectedTab) { _, _ in
            Haptics.lightTap()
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
            sceneIsActive = (phase == .active)
            if phase == .active {
                // 3.1: flags re-read on every foreground return, so a
                // rollout change lands without a relaunch; the app
                // lock checks its background clock and, if it locked,
                // prompts right away. A story sheet is dismissed first
                // so it cannot sit above the shield.
                Task { await flags.refresh() }
                appLock.noteForeground()
                if appLock.isLocked {
                    hideStoriesForPrivacyShield()
                    Task { await appLock.authenticate() }
                } else {
                    restoreStoriesAfterShield()
                }
                consumePendingAction()
                collectPendingStoryTap()
                resolvePendingStoryTap()
                Task { await store.refreshOnForeground() }
                store.startAutoRefreshLoop()
            } else {
                // The shield covers the tabs, but a story sheet is
                // presented above it. Dismiss the sheet in this same
                // pass so the switcher snapshot cannot show the story.
                if appLock.isEnabled {
                    hideStoriesForPrivacyShield()
                }
                store.stopAutoRefreshLoop()
                if phase == .background {
                    appLock.noteBackground()
                }
            }
        }
        // A notification tap collected on a cold start usually beats
        // the feed: retry the routing each time the store's content
        // changes, so the story opens as soon as it has loaded.
        .onChange(of: store.articles) { _, _ in
            resolvePendingStoryTap()
        }
        .onChange(of: store.videos) { _, _ in
            resolvePendingStoryTap()
        }
        .onChange(of: appLock.isLocked) { _, locked in
            if locked {
                hideStoriesForPrivacyShield()
            } else {
                restoreStoriesAfterShield()
                collectPendingStoryTap()
                resolvePendingStoryTap()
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

    /// Picks up the story tap the notification delegate parked (see
    /// NotificationsManager.savePendingStoryTap). Kept in state rather
    /// than acted on immediately: on a cold start the store may not
    /// hold the story yet.
    private func collectPendingStoryTap() {
        guard pendingStoryTap == nil else { return }
        // Leave the tap in defaults while the shield is up. Taking it
        // now would keep it only in memory, and a kill before unlock
        // would drop the story the notification announced.
        guard !showPrivacyShield else { return }
        pendingStoryTap = NotificationsManager.takePendingStoryTap()
    }

    /// Opens the story a notification tap announced, once the store
    /// holds it. Articles resolve by their feed id; video stories by
    /// their YouTube id (which is what `Video.id` holds for feed
    /// content — see FeedMapping). If feed content has loaded and the
    /// story still isn't there, it has rotated out of the feed: fall
    /// back to the Home feed and drop the tap, rather than holding it
    /// forever. Setup comes first — a tap that arrives before the
    /// first-launch walkthrough is finished waits for a later pass.
    /// Story sheets are presented above the privacy shield, so they
    /// come down whenever the shield is up — locked, or merely
    /// inactive with App Lock on. The open story is kept so a return
    /// inside the grace period can put it back.
    private func hideStoriesForPrivacyShield() {
        if let routedArticle {
            shieldedArticle = routedArticle
        }
        if let routedVideo {
            shieldedVideo = routedVideo
        }
        routedArticle = nil
        routedVideo = nil
    }

    private func restoreStoriesAfterShield() {
        guard sceneIsActive, !appLock.isLocked else { return }
        if let shieldedArticle {
            routedArticle = shieldedArticle
            self.shieldedArticle = nil
        }
        if let shieldedVideo {
            routedVideo = shieldedVideo
            self.shieldedVideo = nil
        }
    }

    private func resolvePendingStoryTap() {
        guard !showPrivacyShield else { return }
        guard let tap = pendingStoryTap else { return }
        guard hasCompletedSetup || isScreenshotRun else { return }
        if tap.storyType != "video" && tap.storyType != "short",
           let article = store.articles.first(where: { $0.id == tap.storyID }) {
            routedArticle = article
            pendingStoryTap = nil
            return
        }
        if let youtubeID = tap.youtubeID, !youtubeID.isEmpty,
           let video = store.videos.first(where: { $0.id == youtubeID }) {
            routedVideo = video
            pendingStoryTap = nil
            return
        }
        if tap.storyType == "video" || tap.storyType == "short",
           let article = store.articles.first(where: { $0.id == tap.storyID }) {
            routedArticle = article
            pendingStoryTap = nil
            return
        }
        if store.isUsingFeed {
            selectedTab = Tab.home
            pendingStoryTap = nil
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
                        PencilNotesView()
                    } label: {
                        Label(L("Pencil Notes"), systemImage: "pencil")
                            .foregroundColor(.primaryText)
                    }
                } header: {
                    Text(L("Notes"))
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
                    HStack(spacing: 12) {
                        Image(systemName: "tv")
                            .foregroundColor(.accentText)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L("Apple TV app"))
                                .foregroundColor(.primaryText)
                            Text(L("The feed on your big screen"))
                                .font(.caption)
                                .foregroundColor(.secondaryText)
                        }
                    }
                    HStack(spacing: 12) {
                        Image(systemName: "desktopcomputer")
                            .foregroundColor(.accentText)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L("Mac app"))
                                .foregroundColor(.primaryText)
                            Text(L("The feed in a window on your Mac"))
                                .font(.caption)
                                .foregroundColor(.secondaryText)
                        }
                    }
                } header: {
                    Text(L("Coming soon in 3.1"))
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

// MARK: - Pencil Notes

/// A single full-page PencilKit sketch pad, reached from the More
/// tab. It shares the canvas view with story annotation (ReadView)
/// and auto-saves its one drawing as you draw.
struct PencilNotesView: View {
    @State private var drawing = PencilDrawingStore.load(PencilDrawingStore.notesKey)
    @StateObject private var canvasHandle = PencilCanvasHandle()
    @State private var showClearConfirm = false
    @State private var saveWorkItem: DispatchWorkItem?

    var body: some View {
        PencilCanvasView(drawing: $drawing, handle: canvasHandle) {
            scheduleSave()
        }
        .background(Color.cardBackground)
        .navigationTitle(L("Pencil Notes"))
        .navigationBarTitleDisplayMode(.inline)
        // The pad is a drawing surface for its whole life, so the
        // tab bar stays out of its way: hidden, the canvas takes the
        // full height of the screen, down through where the tab bar
        // sat. Popping back to the More list removes the modifier
        // with the view and the tab bar returns.
        .toolbar(.hidden, for: .tabBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(role: .destructive) {
                    showClearConfirm = true
                } label: {
                    Label(L("Clear"), systemImage: "trash")
                }
            }
        }
        .confirmationDialog(L("Clear the notes pad?"), isPresented: $showClearConfirm, titleVisibility: .visible) {
            Button(L("Clear Notes"), role: .destructive) {
                drawing = PKDrawing()
                PencilDrawingStore.save(drawing, key: PencilDrawingStore.notesKey)
            }
            Button(L("Cancel"), role: .cancel) {}
        }
        .onDisappear {
            saveWorkItem?.cancel()
            PencilDrawingStore.save(drawing, key: PencilDrawingStore.notesKey)
        }
    }

    /// Debounced save while drawing; the pad also saves on disappear.
    private func scheduleSave() {
        saveWorkItem?.cancel()
        let item = DispatchWorkItem {
            PencilDrawingStore.save(drawing, key: PencilDrawingStore.notesKey)
        }
        saveWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: item)
    }
}
