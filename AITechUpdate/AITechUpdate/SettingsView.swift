import SwiftUI
import UIKit

// MARK: - Settings tab

/// The app's settings — the main screen carries the controls people
/// reach for most (playback, appearance including the app icon,
/// alerts, refresh) plus the About entries, and a More
/// screen holds the rest (push topics, content details, setup).
/// Support, Feedback, Membership and the App Icon picker live on the
/// More tab only — nothing is duplicated between the two screens.
/// Every control here does something real.
struct SettingsView: View {
    @EnvironmentObject private var store: ContentStore
    @EnvironmentObject private var auth: AuthStore

    @AppStorage("autoplayVideos") private var autoplayVideos = false
    @AppStorage("darkModeEnabled") private var darkModeEnabled = true
    @AppStorage("showFestiveLights") private var showFestiveLights = true
    @AppStorage("textSize") private var textSize = "system"
    @AppStorage("autoRefreshOnLaunch") private var autoRefreshOnLaunch = true
    @AppStorage("autoRefreshStories") private var autoRefreshStories = true
    @AppStorage("appLanguage") private var appLanguage = "system"
    @AppStorage("storyAlertsEnabled") private var storyAlertsEnabled = false
    // 3.1: the optional app lock (see AppLock.swift). AppLockManager
    // reads this same "appLockEnabled" user default.
    @AppStorage("appLockEnabled") private var appLockEnabled = false

    @State private var currentIconName: String? = UIApplication.shared.alternateIconName
    @State private var showClearCacheConfirm = false
    @State private var cacheCleared = false

    /// The current icon name is re-read from the system whenever Settings
    /// appears (see .onAppear below), because the system returns the icon
    /// to the primary one when the app is reinstalled — Clear Cache below
    /// re-applies it. The icon picker itself lives on the More tab only.

    /// Turning the lock on first proves the device can unlock it.
    /// A cancelled or failed prompt leaves the setting off, so the
    /// lock cannot be armed by someone who cannot open it.
    private var appLockBinding: Binding<Bool> {
        Binding(
            get: { appLockEnabled },
            set: { newValue in
                if newValue {
                    Task {
                        let allowed = await AppLockManager.verifyUnlockCapability()
                        appLockEnabled = allowed
                    }
                } else {
                    appLockEnabled = false
                }
            }
        )
    }

    /// Turning alerts on is also the moment to ask for notification
    /// permission — the only honest time to ask.
    private var alertsBinding: Binding<Bool> {
        Binding(
            get: { storyAlertsEnabled },
            set: { newValue in
                storyAlertsEnabled = newValue
                if newValue {
                    Task {
                        if await NotificationsManager.requestAuthorization() {
                            PushRegistrar.registerForRemoteNotificationsIfAuthorized()
                        }
                    }
                }
            }
        )
    }

    var body: some View {
        List {
                Section {
                    NavigationLink {
                        AccountView()
                    } label: {
                        Label(L(auth.isSignedIn ? "Account" : "Sign In / Create Account"),
                              systemImage: "person.crop.circle")
                            .foregroundColor(.primaryText)
                    }
                    if auth.isSignedIn, let email = auth.session?.email {
                        LabeledContent {
                            Text(email)
                        } label: {
                            Text(L("Signed in as"))
                        }
                        .foregroundColor(.primaryText)
                    }
                } header: {
                    Text(L("Account"))
                }
                .listRowBackground(Color.rowBackground)

                Section {
                    Toggle(L("Autoplay videos"), isOn: $autoplayVideos)
                        .foregroundColor(.primaryText)
                    Toggle(L("Dark Mode"), isOn: $darkModeEnabled)
                        .foregroundColor(.primaryText)
                    Toggle(L("Festive lights"), isOn: $showFestiveLights)
                        .foregroundColor(.primaryText)
                    Toggle(L("New story alerts"), isOn: alertsBinding)
                        .foregroundColor(.primaryText)
                    Toggle(L("Refresh stories on launch"), isOn: $autoRefreshOnLaunch)
                        .foregroundColor(.primaryText)
                    Toggle(L("Auto-refresh stories"), isOn: $autoRefreshStories)
                        .foregroundColor(.primaryText)
                } header: {
                    Text(L("Quick Settings"))
                }
                .listRowBackground(Color.rowBackground)

                // 3.1 (security item 4): the optional app lock.
                Section {
                    Toggle(L("App lock"), isOn: appLockBinding)
                        .foregroundColor(.primaryText)
                    Text(L("When on, the app asks for Face ID or Touch ID after a minute in the background, and hides its content in the app switcher."))
                        .font(.caption)
                        .foregroundColor(.secondaryText)
                } header: {
                    Text(L("Privacy"))
                }
                .listRowBackground(Color.rowBackground)

                Section {
                    Picker(selection: $textSize) {
                        Text(L("Small")).tag("small")
                        Text(L("System default")).tag("system")
                        Text(L("Large")).tag("large")
                        Text(L("Extra large")).tag("xlarge")
                    } label: {
                        Text(L("Text size"))
                    }
                    .foregroundColor(.primaryText)
                    Picker(selection: $appLanguage) {
                        Text(L("System")).tag("system")
                        Text("English").tag("en")
                        Text("Français").tag("fr")
                    } label: {
                        Text(L("Language"))
                    }
                    .foregroundColor(.primaryText)
                } header: {
                    Text(L("Appearance"))
                }
                .listRowBackground(Color.rowBackground)

                Section {
                    LabeledContent {
                        Text("AI Tech Update")
                    } label: {
                        Text(L("App"))
                    }
                    .foregroundColor(.primaryText)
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
                    Text(L("Ask Siri: try 'What's the latest from AI Tech Update'"))
                        .font(.caption)
                        .foregroundColor(.secondaryText)
                } header: {
                    Text(L("About"))
                }
                .listRowBackground(Color.rowBackground)

                Section {
                    NavigationLink {
                        MoreSettingsView()
                    } label: {
                        Label(L("More Settings"), systemImage: "ellipsis.circle")
                            .foregroundColor(.primaryText)
                    }
                    Text(L("Push topics, content details and setup."))
                        .font(.caption)
                        .foregroundColor(.secondaryText)
                } header: {
                    Text(L("More"))
                }
                .listRowBackground(Color.rowBackground)

                Section {
                    Button {
                        showClearCacheConfirm = true
                    } label: {
                        Label(L(cacheCleared ? "Cache cleared" : "Clear Cache"), systemImage: cacheCleared ? "checkmark.circle" : "trash")
                            .foregroundColor(.primaryText)
                    }
                } header: {
                    Text(L("Data"))
                }
                .listRowBackground(Color.rowBackground)
            }
            .scrollContentBackground(.hidden)
            .background(BrandBackground())
            .tint(Color.accentText)
            .navigationTitle(L("Settings"))
            .confirmationDialog(L("Clear the app's cache?"), isPresented: $showClearCacheConfirm, titleVisibility: .visible) {
                Button(L("Clear Cache"), role: .destructive) { clearCache() }
                Button(L("Cancel"), role: .cancel) {}
            } message: {
                Text(L("This removes downloaded feed data and temporary files. The app will fetch fresh copies. Your account, bookmarks and settings are not touched."))
            }
            .onAppear {
                currentIconName = UIApplication.shared.alternateIconName
            }
    }

    /// Clears the app's own caches (URL cache, Caches folder, tmp) and
    /// re-applies the current app icon so the Home Screen re-renders it.
    private func clearCache() {
        URLCache.shared.removeAllCachedResponses()
        let fm = FileManager.default
        var dirs: [URL] = []
        if let caches = fm.urls(for: .cachesDirectory, in: .userDomainMask).first { dirs.append(caches) }
        dirs.append(fm.temporaryDirectory)
        for dir in dirs {
            if let items = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) {
                for item in items { try? fm.removeItem(at: item) }
            }
        }
        if UIApplication.shared.supportsAlternateIcons {
            UIApplication.shared.setAlternateIconName(currentIconName) { _ in }
        }
        cacheCleared = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { cacheCleared = false }
    }

    private var versionText: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = info?["CFBundleVersion"] as? String ?? "—"
        return "\(version) (\(build))"
    }
}

// MARK: - More settings

/// The second Settings screen: push topics, content details and the
/// setup walkthrough — the controls that don't need to sit on the
/// main Settings screen.
struct MoreSettingsView: View {
    @EnvironmentObject private var store: ContentStore
    // 3.3: the alerts tier and the feed preferences both key off the
    // Plus entitlement.
    @EnvironmentObject private var membership: MembershipStore

    @AppStorage("pushTopic.apple") private var pushTopicApple = true
    @AppStorage("pushTopic.ai") private var pushTopicAI = true
    @AppStorage("pushTopic.rumours") private var pushTopicRumours = true
    @AppStorage("pushTopic.shorts") private var pushTopicShorts = true
    @AppStorage("hasCompletedSetup") private var hasCompletedSetup = false
    // 3.3 (item 11): the Plus feed preferences — muted topics as a
    // comma-joined list, and the feed order. PlusFeed (FeedService)
    // reads the same keys and applies them only for supporters.
    @AppStorage(PlusFeed.mutedTopicsKey) private var mutedTopicsCSV = ""
    @AppStorage(PlusFeed.orderKey) private var feedOrder = "newest"

    @State private var isRefreshing = false

    /// One mute switch for a topic, backed by the CSV preference.
    private func muteBinding(_ topic: String) -> Binding<Bool> {
        Binding(
            get: { PlusFeed.mutedTopics(fromCSV: mutedTopicsCSV).contains(topic) },
            set: { newValue in
                var topics = PlusFeed.mutedTopics(fromCSV: mutedTopicsCSV)
                if newValue { topics.insert(topic) } else { topics.remove(topic) }
                mutedTopicsCSV = topics.sorted().joined(separator: ",")
            }
        )
    }

    var body: some View {
        List {
            Section {
                Text(L("Push topics — choose what new-story pushes are about."))
                    .font(.caption)
                    .foregroundColor(.secondaryText)
                Toggle(L("Apple"), isOn: $pushTopicApple)
                    .foregroundColor(.primaryText)
                    .onChange(of: pushTopicApple) { _, _ in PushRegistrar.registerCurrentToken() }
                Toggle(L("AI"), isOn: $pushTopicAI)
                    .foregroundColor(.primaryText)
                    .onChange(of: pushTopicAI) { _, _ in PushRegistrar.registerCurrentToken() }
                Toggle(L("Rumours"), isOn: $pushTopicRumours)
                    .foregroundColor(.primaryText)
                    .onChange(of: pushTopicRumours) { _, _ in PushRegistrar.registerCurrentToken() }
                Toggle(L("Shorts"), isOn: $pushTopicShorts)
                    .foregroundColor(.primaryText)
                    .onChange(of: pushTopicShorts) { _, _ in PushRegistrar.registerCurrentToken() }
                // 3.3 (item 4): the delivery tier for those alerts.
                // Free alerts are unchanged — standard delivery, as
                // always. Plus members' alerts are sent the moment a
                // story lands; the tier rides the token registration
                // (see PushRegistrar) and follows the entitlement.
                LabeledContent {
                    Text(L(membership.isSupporter ? "Instant — Plus" : "Standard"))
                } label: {
                    Text(L("Alert speed"))
                }
                .foregroundColor(.primaryText)
                if !membership.isSupporter {
                    Text(L("Plus members get topic alerts the moment a story lands."))
                        .font(.caption)
                        .foregroundColor(.secondaryText)
                }
            } header: {
                Text(L("Notifications"))
            }
            .listRowBackground(Color.rowBackground)

            // 3.3 (item 11): mute topics + feed order, for Plus. The
            // preferences are stored either way but only take effect
            // while the entitlement is active (PlusFeed enforces it).
            Section {
                if membership.isSupporter {
                    Text(L("Muted topics disappear from your feed. Order applies to the Home, Watch, Read and Search lists."))
                        .font(.caption)
                        .foregroundColor(.secondaryText)
                    ForEach(SupabaseConfig.topics, id: \.self) { topic in
                        Toggle(L("Mute \(SupabaseConfig.topicLabel(topic))"), isOn: muteBinding(topic))
                            .foregroundColor(.primaryText)
                    }
                    Picker(selection: $feedOrder) {
                        Text(L("Newest first")).tag("newest")
                        Text(L("Oldest first")).tag("oldest")
                        Text(L("Title A–Z")).tag("title")
                    } label: {
                        Text(L("Feed order"))
                    }
                    .foregroundColor(.primaryText)
                } else {
                    Text(L("Mute the topics you don't care about and order the feed the way you like it — with AI Tech Update Plus."))
                        .font(.caption)
                        .foregroundColor(.secondaryText)
                    NavigationLink {
                        SupportView()
                    } label: {
                        Label(L("See AI Tech Update Plus"), systemImage: "star.fill")
                            .foregroundColor(.primaryText)
                    }
                }
            } header: {
                Text(L("Your Feed"))
            }
            .listRowBackground(Color.rowBackground)

            Section {
                Button {
                    Task {
                        isRefreshing = true
                        await store.refresh()
                        isRefreshing = false
                    }
                } label: {
                    HStack {
                        Text(L("Refresh stories now"))
                        Spacer()
                        if isRefreshing {
                            ProgressView()
                        }
                    }
                }
                LabeledContent {
                    Text("\(store.videos.count + store.articles.count)")
                } label: {
                    Text(L("Stories in the app"))
                }
                .foregroundColor(.primaryText)
                LabeledContent {
                    Text(L(store.isUsingFeed ? "Live feed" : "Saved stories"))
                } label: {
                    Text(L("Source"))
                }
                .foregroundColor(.primaryText)
                if let lastRefreshed = store.lastRefreshed {
                    LabeledContent {
                        Text(lastRefreshed.formatted(date: .abbreviated, time: .shortened))
                    } label: {
                        Text(L("Last refreshed"))
                    }
                    .foregroundColor(.primaryText)
                }
            } header: {
                Text(L("Content"))
            }
            .listRowBackground(Color.rowBackground)

            Section {
                Button(L("Show the setup walkthrough again")) {
                    hasCompletedSetup = false
                }
            } header: {
                Text(L("Setup"))
            }
            .listRowBackground(Color.rowBackground)
        }
        .scrollContentBackground(.hidden)
        .background(BrandBackground())
        .tint(Color.accentText)
        .navigationTitle(L("More Settings"))
    }
}

// MARK: - App icon picker

/// One selectable app icon. `iconName` is the alternate-icon name the
/// system knows (nil = the primary icon); `preview` is the asset-catalog
/// image shown as the row's thumbnail.
struct AppIconChoice: Identifiable {
    let id: String
    let title: String
    let iconName: String?
    let preview: String?
}

/// The icons Settings offers: the primary icon, the festive icon, and
/// the three AI profile characters.
let appIconChoices: [AppIconChoice] = [
    AppIconChoice(id: "default", title: "Default", iconName: nil, preview: "IconPreviewDefault"),
    AppIconChoice(id: "festive", title: "Festive", iconName: "AppIcon-Christmas", preview: "IconPreviewFestive"),
    AppIconChoice(id: "avatar1", title: "AI Character 1", iconName: "AppIcon-Avatar1", preview: "AvatarAI1"),
    AppIconChoice(id: "avatar2", title: "AI Character 2", iconName: "AppIcon-Avatar2", preview: "AvatarAI2"),
    AppIconChoice(id: "avatar3", title: "AI Character 3", iconName: "AppIcon-Avatar3", preview: "AvatarAI3"),
]

/// The App Icon settings screen: every icon the app ships, with a
/// checkmark on the one the Home Screen is currently using.
/// 3.3 (scope item 13): the alternate icons are a Plus extra — the
/// default icon stays free for everyone, and an alternate already in
/// use is never taken away; a non-supporter tapping an alternate gets
/// the Plus note below instead of the switch.
struct AppIconPickerView: View {
    @EnvironmentObject private var membership: MembershipStore
    let currentIconName: String?
    let onSelect: (AppIconChoice) -> Void

    @State private var showPlusNote = false

    private func isLocked(_ choice: AppIconChoice) -> Bool {
        choice.iconName != nil && !membership.isSupporter
    }

    var body: some View {
        List {
            Section {
                ForEach(appIconChoices) { choice in
                    Button {
                        if isLocked(choice) {
                            showPlusNote = true
                        } else {
                            showPlusNote = false
                            onSelect(choice)
                        }
                    } label: {
                        HStack(spacing: 12) {
                            AppIconPreview(preview: choice.preview)
                            Text(L(choice.title))
                                .foregroundColor(.primaryText)
                            Spacer()
                            if isLocked(choice) {
                                Image(systemName: "lock.fill")
                                    .font(.caption)
                                    .foregroundColor(.secondaryText)
                            }
                            if choice.iconName == currentIconName {
                                Image(systemName: "checkmark")
                                    .foregroundColor(.accentText)
                            }
                        }
                    }
                    .listRowBackground(Color.rowBackground)
                }
            } footer: {
                Text(L("The icon changes on your Home Screen right away."))
            }

            if showPlusNote && !membership.isSupporter {
                Section {
                    Text(L("Alternate icons are an AI Tech Update Plus extra."))
                        .font(.subheadline)
                        .foregroundColor(.secondaryText)
                    NavigationLink {
                        SupportView()
                    } label: {
                        Label(L("See AI Tech Update Plus"), systemImage: "star.fill")
                            .foregroundColor(.primaryText)
                    }
                }
                .listRowBackground(Color.rowBackground)
            }
        }
        .scrollContentBackground(.hidden)
        .background(BrandBackground())
        .tint(Color.accentText)
        .navigationTitle(L("App Icon"))
    }
}

/// A 48pt rounded thumbnail of an icon choice. Falls back to a plain
/// app glyph if the catalog image can't be loaded.
struct AppIconPreview: View {
    let preview: String?

    var body: some View {
        Group {
            if let preview, let image = UIImage(named: preview) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                Image(systemName: "app.fill")
                    .resizable()
                    .scaledToFit()
                    .padding(8)
            }
        }
        .frame(width: 48, height: 48)
        .clipShape(RoundedRectangle(cornerRadius: 11))
    }
}
