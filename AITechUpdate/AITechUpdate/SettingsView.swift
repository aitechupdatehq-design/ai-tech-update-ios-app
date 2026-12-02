import SwiftUI
import UIKit

// MARK: - Settings tab

/// The app's settings — every control here does something real:
/// playback behaviour, appearance (dark mode, the festive alternate
/// icon and the interface language), new-story alerts, content refresh,
/// and app info.
struct SettingsView: View {
    @EnvironmentObject private var store: ContentStore
    @EnvironmentObject private var membership: MembershipStore
    @EnvironmentObject private var auth: AuthStore

    @AppStorage("autoplayVideos") private var autoplayVideos = false
    @AppStorage("darkModeEnabled") private var darkModeEnabled = true
    @AppStorage("showFestiveLights") private var showFestiveLights = true
    @AppStorage("textSize") private var textSize = "system"
    @AppStorage("autoRefreshOnLaunch") private var autoRefreshOnLaunch = true
    @AppStorage("autoRefreshStories") private var autoRefreshStories = true
    @AppStorage("hasCompletedSetup") private var hasCompletedSetup = false
    @AppStorage("appLanguage") private var appLanguage = "system"
    @AppStorage("storyAlertsEnabled") private var storyAlertsEnabled = false
    @AppStorage("pushTopic.apple") private var pushTopicApple = true
    @AppStorage("pushTopic.ai") private var pushTopicAI = true
    @AppStorage("pushTopic.rumours") private var pushTopicRumours = true
    @AppStorage("pushTopic.shorts") private var pushTopicShorts = true

    @State private var isRefreshing = false
    @State private var festiveIconOn = UIApplication.shared.alternateIconName == "AppIcon-Festive"

    /// Turning the festive icon on/off goes through UIKit's alternate-icon
    /// API; the toggle's state is kept in @State so it reflects the switch
    /// immediately. The set call is asynchronous, so its completion
    /// handler reconciles the toggle with the icon the system is
    /// actually using — if the change was refused, the toggle snaps
    /// back instead of claiming an icon the phone isn't showing. The
    /// state is also re-read from the system whenever Settings
    /// appears (see .onAppear below), because the system returns the
    /// icon to the primary one when the app is reinstalled, and a
    /// long-lived tab's @State would otherwise keep the stale value.
    private var festiveIconBinding: Binding<Bool> {
        Binding(
            get: { festiveIconOn },
            set: { newValue in
                festiveIconOn = newValue
                guard UIApplication.shared.supportsAlternateIcons else { return }
                UIApplication.shared.setAlternateIconName(newValue ? "AppIcon-Festive" : nil) { _ in
                    DispatchQueue.main.async {
                        festiveIconOn = UIApplication.shared.alternateIconName == "AppIcon-Festive"
                    }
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
        NavigationStack {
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
                    Text(L("On: a video starts playing as soon as its page opens. Off: you tap play yourself."))
                        .font(.caption)
                        .foregroundColor(.secondaryText)
                } header: {
                    Text(L("Playback"))
                }
                .listRowBackground(Color.rowBackground)

                Section {
                    Toggle(L("Dark Mode"), isOn: $darkModeEnabled)
                        .foregroundColor(.primaryText)
                    Toggle(L("Festive lights"), isOn: $showFestiveLights)
                        .foregroundColor(.primaryText)
                    Toggle(L("Festive app icon"), isOn: festiveIconBinding)
                        .foregroundColor(.primaryText)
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
                    Toggle(L("New story alerts"), isOn: alertsBinding)
                        .foregroundColor(.primaryText)
                    Text(L("Get a notification on this device when a new story appears in the feed."))
                        .font(.caption)
                        .foregroundColor(.secondaryText)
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
                } header: {
                    Text(L("Notifications"))
                }
                .listRowBackground(Color.rowBackground)

                Section {
                    Toggle(L("Refresh stories on launch"), isOn: $autoRefreshOnLaunch)
                        .foregroundColor(.primaryText)
                    Toggle(L("Auto-refresh stories"), isOn: $autoRefreshStories)
                        .foregroundColor(.primaryText)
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
            }
            .scrollContentBackground(.hidden)
            .background(BrandBackground())
            .tint(Color.accentText)
            .navigationTitle(L("Settings"))
            .onAppear {
                festiveIconOn = UIApplication.shared.alternateIconName == "AppIcon-Festive"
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
