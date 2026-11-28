import SwiftUI

// MARK: - Settings tab

/// The app's settings — every control here does something real:
/// playback behaviour, appearance, content refresh, and app info.
/// (No notification toggle: the app has no push notifications, so
/// offering one would be a switch that does nothing.)
struct SettingsView: View {
    @EnvironmentObject private var store: ContentStore
    @EnvironmentObject private var membership: MembershipStore

    @AppStorage("autoplayVideos") private var autoplayVideos = false
    @AppStorage("showFestiveLights") private var showFestiveLights = true
    @AppStorage("textSize") private var textSize = "system"
    @AppStorage("autoRefreshOnLaunch") private var autoRefreshOnLaunch = true
    @AppStorage("hasCompletedSetup") private var hasCompletedSetup = false

    @State private var isRefreshing = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Toggle("Autoplay videos", isOn: $autoplayVideos)
                        .foregroundColor(.white)
                    Text("On: a video starts playing as soon as its page opens. Off: you tap play yourself.")
                        .font(.caption)
                        .foregroundColor(.gray)
                } header: {
                    Text("Playback")
                }
                .listRowBackground(Color.brandNavyLight.opacity(0.55))

                Section {
                    Toggle("Festive lights", isOn: $showFestiveLights)
                        .foregroundColor(.white)
                    Picker("Text size", selection: $textSize) {
                        Text("Small").tag("small")
                        Text("System default").tag("system")
                        Text("Large").tag("large")
                        Text("Extra large").tag("xlarge")
                    }
                    .foregroundColor(.white)
                } header: {
                    Text("Appearance")
                }
                .listRowBackground(Color.brandNavyLight.opacity(0.55))

                Section {
                    Toggle("Refresh stories on launch", isOn: $autoRefreshOnLaunch)
                        .foregroundColor(.white)
                    Button {
                        Task {
                            isRefreshing = true
                            await store.refresh()
                            isRefreshing = false
                        }
                    } label: {
                        HStack {
                            Text("Refresh stories now")
                            Spacer()
                            if isRefreshing {
                                ProgressView()
                            }
                        }
                    }
                    LabeledContent("Stories in the app", value: "\(store.videos.count + store.articles.count)")
                        .foregroundColor(.white)
                    LabeledContent("Source", value: store.isUsingFeed ? "Live feed" : "Saved stories")
                        .foregroundColor(.white)
                    if let lastRefreshed = store.lastRefreshed {
                        LabeledContent("Last refreshed", value: lastRefreshed.formatted(date: .abbreviated, time: .shortened))
                            .foregroundColor(.white)
                    }
                } header: {
                    Text("Content")
                }
                .listRowBackground(Color.brandNavyLight.opacity(0.55))

                Section {
                    Button("Show the setup walkthrough again") {
                        hasCompletedSetup = false
                    }
                } header: {
                    Text("Setup")
                }
                .listRowBackground(Color.brandNavyLight.opacity(0.55))

                Section {
                    NavigationLink {
                        SupportView()
                    } label: {
                        Label("Support the channel", systemImage: "heart.fill")
                            .foregroundColor(.white)
                    }
                    LabeledContent("Membership", value: membership.isSupporter ? "Supporter — thank you" : "Not subscribed")
                        .foregroundColor(.white)
                } header: {
                    Text("Support")
                }
                .listRowBackground(Color.brandNavyLight.opacity(0.55))

                Section {
                    LabeledContent("App", value: "AI Tech Update")
                        .foregroundColor(.white)
                    LabeledContent("Version", value: versionText)
                        .foregroundColor(.white)
                    LabeledContent("Channel", value: Channel.handle)
                        .foregroundColor(.white)
                } header: {
                    Text("About")
                }
                .listRowBackground(Color.brandNavyLight.opacity(0.55))
            }
            .scrollContentBackground(.hidden)
            .background(BrandBackground())
            .tint(Color.brandLime)
            .navigationTitle("Settings")
        }
    }

    private var versionText: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = info?["CFBundleVersion"] as? String ?? "—"
        return "\(version) (\(build))"
    }
}
