import SwiftUI

// MARK: - About tab

/// What the channel is, how its stories are labelled, and the links out —
/// subscribe, channel, website, support. (Shown as the "About" tab;
/// the type keeps its original name.)
struct ChannelView: View {
    @EnvironmentObject private var store: ContentStore
    @EnvironmentObject private var membership: MembershipStore
    @AppStorage("hasCompletedSetup") private var hasCompletedSetup = false
    @AppStorage("appLanguage") private var appLanguage = "system"

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    BrandHeaderView()
                    Text("AI Tech Update covers Apple, AI, and the smart home — honestly, with Canadian pricing and rumours labelled as rumours.")
                        .font(.body)
                        .foregroundColor(.primaryText)

                    VStack(spacing: 12) {
                        Link(destination: Channel.subscribeURL) {
                            Label(L("Subscribe on YouTube"), systemImage: "play.rectangle.fill")
                                .frame(maxWidth: .infinity)
                                .foregroundColor(Color.brandNavy)
                        }
                        .glassButton(prominent: true)
                        .tint(Color.brandLime)
                        Link(destination: Channel.channelURL) {
                            Label(L("Open the channel"), systemImage: "person.crop.circle")
                                .frame(maxWidth: .infinity)
                        }
                        .glassButton()
                        Link(destination: Channel.websiteURL) {
                            Label(L("Visit the website"), systemImage: "globe")
                                .frame(maxWidth: .infinity)
                        }
                        .glassButton()
                        NavigationLink {
                            SupportView()
                        } label: {
                            Label(L("Support the channel"), systemImage: "heart.fill")
                                .frame(maxWidth: .infinity)
                        }
                        .glassButton()
                        Button {
                            hasCompletedSetup = false
                        } label: {
                            Label(L("Replay the setup walkthrough"), systemImage: "sparkles")
                                .frame(maxWidth: .infinity)
                        }
                        .glassButton()
                    }
                    .tint(Color.accentText)

                    // How the channel labels its stories — the honesty system,
                    // explained in plain language.
                    VStack(alignment: .leading, spacing: 10) {
                        SectionHeaderView(title: L("How Stories Are Labelled"), subtitle: L("Every story carries one of these"))
                        labelRow(label: "Confirmed", explanation: "Announced by Apple or the company itself — facts on the record.")
                        labelRow(label: "Reported", explanation: "From named reporting (for example, Bloomberg). Solid, but not announced.")
                        labelRow(label: "Rumour", explanation: "Unconfirmed reports and speculation — labelled, never presented as fact.")
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text("AI Tech Update")
                            .font(.headline)
                            .foregroundColor(.primaryText)
                        Text("\(Channel.handle) · no hype, no fluff")
                            .font(.subheadline)
                            .foregroundColor(.secondaryText)
                        if membership.isSupporter {
                            HStack(spacing: 6) {
                                LabelBadgeView(label: "Supporter")
                                Text("Thanks for backing the channel.")
                                    .font(.caption)
                                    .foregroundColor(.secondaryText)
                            }
                        }
                        Text("This app currently holds \(store.videos.count) videos and \(store.articles.count) articles. Content refreshes automatically from the channel's shared feed when it is available; the bundled stories keep the app fully working offline and before then. New uploads always appear on the channel and website first.")
                            .font(.caption)
                            .foregroundColor(.secondaryText)
                    }
                    Spacer()
                }
                .padding()
            }
            .background(BrandBackground())
            .navigationTitle(L("About"))
        }
    }

    private func labelRow(label: String, explanation: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            LabelBadgeView(label: label)
            Text(explanation)
                .font(.subheadline)
                .foregroundColor(.primaryText)
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(label): \(explanation)")
    }
}
