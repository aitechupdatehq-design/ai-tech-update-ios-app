import SwiftUI
import UIKit

// MARK: - Settings tab

/// The app's settings — every control here does something real:
/// playback behaviour, appearance (including the festive alternate
/// icon and the interface language), new-story alerts, content refresh,
/// and app info.
struct SettingsView: View {
    @EnvironmentObject private var store: ContentStore
    @EnvironmentObject private var membership: MembershipStore

    @AppStorage("autoplayVideos") private var autoplayVideos = false
    @AppStorage("showFestiveLights") private var showFestiveLights = true
    @AppStorage("textSize") private var textSize = "system"
    @AppStorage("autoRefreshOnLaunch") private var autoRefreshOnLaunch = true
    @AppStorage("hasCompletedSetup") private var hasCompletedSetup = false
    @AppStorage("appLanguage") private var appLanguage = "system"
    @AppStorage("storyAlertsEnabled") private var storyAlertsEnabled = false

    @State private var isRefreshing = false
    @State private var festiveIconOn = UIApplication.shared.alternateIconName == "AppIcon-Festive"

    /// Turning the festive icon on/off goes through UIKit's alternate-icon
    /// API; the toggle's state is kept in @State so it reflects the switch
    /// immediately, and the system applies the icon change itself.
    private var festiveIconBinding: Binding<Bool> {
        Binding(
            get: { festiveIconOn },
            set: { newValue in
                festiveIconOn = newValue
                guard UIApplication.shared.supportsAlternateIcons else { return }
                UIApplication.shared.setAlternateIconName(newValue ? "AppIcon-Festive" : nil) { _ in }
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
                    Task { _ = await NotificationsManager.requestAuthorization() }
                }
            }
        )
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Toggle(L("Autoplay videos"), isOn: $autoplayVideos)
                        .foregroundColor(.white)
                    Text(L("On: a video starts playing as soon as its page opens. Off: you tap play yourself."))
                        .font(.caption)
                        .foregroundColor(.gray)
                } header: {
                    Text(L("Playback"))
                }
                .listRowBackground(Color.brandNavyLight.opacity(0.55))

                Section {
                    Toggle(L("Festive lights"), isOn: $showFestiveLights)
                        .foregroundColor(.white)
                    Toggle(L("Festive app icon"), isOn: festiveIconBinding)
                        .foregroundColor(.white)
                    Picker(selection: $textSize) {
                        Text(L("Small")).tag("small")
                        Text(L("System default")).tag("system")
                        Text(L("Large")).tag("large")
                        Text(L("Extra large")).tag("xlarge")
                    } label: {
                        Text(L("Text size"))
                    }
                    .foregroundColor(.white)
                    Picker(selection: $appLanguage) {
                        Text(L("System")).tag("system")
                        Text("English").tag("en")
                        Text("Français").tag("fr")
                    } label: {
                        Text(L("Language"))
                    }
                    .foregroundColor(.white)
                } header: {
                    Text(L("Appearance"))
                }
                .listRowBackground(Color.brandNavyLight.opacity(0.55))

                Section {
                    Toggle(L("New story alerts"), isOn: alertsBinding)
                        .foregroundColor(.white)
                    Text(L("Get a notification on this device when a new story appears in the feed."))
                        .font(.caption)
                        .foregroundColor(.gray)
                } header: {
                    Text(L("Notifications"))
                }
                .listRowBackground(Color.brandNavyLight.opacity(0.55))

                Section {
                    Toggle(L("Refresh stories on launch"), isOn: $autoRefreshOnLaunch)
                        .foregroundColor(.white)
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
                    .foregroundColor(.white)
                    LabeledContent {
                        Text(L(store.isUsingFeed ? "Live feed" : "Saved stories"))
                    } label: {
                        Text(L("Source"))
                    }
                    .foregroundColor(.white)
                    if let lastRefreshed = store.lastRefreshed {
                        LabeledContent {
                            Text(lastRefreshed.formatted(date: .abbreviated, time: .shortened))
                        } label: {
                            Text(L("Last refreshed"))
                        }
                        .foregroundColor(.white)
                    }
                } header: {
                    Text(L("Content"))
                }
                .listRowBackground(Color.brandNavyLight.opacity(0.55))

                Section {
                    Button(L("Show the setup walkthrough again")) {
                        hasCompletedSetup = false
                    }
                } header: {
                    Text(L("Setup"))
                }
                .listRowBackground(Color.brandNavyLight.opacity(0.55))

                Section {
                    NavigationLink {
                        SupportView()
                    } label: {
                        Label(L("Support the channel"), systemImage: "heart.fill")
                            .foregroundColor(.white)
                    }
                    LabeledContent {
                        Text(L(membership.isSupporter ? "Supporter — thank you" : "Not subscribed"))
                    } label: {
                        Text(L("Membership"))
                    }
                    .foregroundColor(.white)
                } header: {
                    Text(L("Support"))
                }
                .listRowBackground(Color.brandNavyLight.opacity(0.55))

                Section {
                    LabeledContent {
                        Text("AI Tech Update")
                    } label: {
                        Text(L("App"))
                    }
                    .foregroundColor(.white)
                    LabeledContent {
                        Text(versionText)
                    } label: {
                        Text(L("Version"))
                    }
                    .foregroundColor(.white)
                    LabeledContent {
                        Text(Channel.handle)
                    } label: {
                        Text(L("Channel"))
                    }
                    .foregroundColor(.white)
                } header: {
                    Text(L("About"))
                }
                .listRowBackground(Color.brandNavyLight.opacity(0.55))
            }
            .scrollContentBackground(.hidden)
            .background(BrandBackground())
            .tint(Color.brandLime)
            .navigationTitle(L("Settings"))
        }
    }

    private var versionText: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = info?["CFBundleVersion"] as? String ?? "—"
        return "\(version) (\(build))"
    }
}
