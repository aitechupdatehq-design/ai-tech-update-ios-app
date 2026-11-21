import SwiftUI

// MARK: - About tab

/// What the channel is, how its stories are labelled, and the links out —
/// subscribe, channel, website, support. (Shown as the "About" tab;
/// the type keeps its original name.)
struct ChannelView: View {
    @EnvironmentObject private var store: ContentStore

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    BrandHeaderView()
                    Text("AI Tech Update covers Apple, AI, and the smart home — honestly, with Canadian pricing and rumours labelled as rumours.")
                        .font(.body)
                        .foregroundColor(.white)

                    VStack(spacing: 12) {
                        Link(destination: Channel.subscribeURL) {
                            Label("Subscribe on YouTube", systemImage: "play.rectangle.fill")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(Color.brandLime)
                        Link(destination: Channel.channelURL) {
                            Label("Open the channel", systemImage: "person.crop.circle")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        Link(destination: Channel.websiteURL) {
                            Label("Visit the website", systemImage: "globe")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        Link(destination: Channel.donateURL) {
                            Label("Support via PayPal", systemImage: "heart.fill")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                    }
                    .tint(Color.brandLime)

                    // How the channel labels its stories — the honesty system,
                    // explained in plain language.
                    VStack(alignment: .leading, spacing: 10) {
                        SectionHeaderView(title: "How Stories Are Labelled", subtitle: "Every story carries one of these")
                        labelRow(label: "Confirmed", explanation: "Announced by Apple or the company itself — facts on the record.")
                        labelRow(label: "Reported", explanation: "From named reporting (for example, Bloomberg). Solid, but not announced.")
                        labelRow(label: "Rumour", explanation: "Unconfirmed reports and speculation — labelled, never presented as fact.")
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text("AI Tech Update")
                            .font(.headline)
                            .foregroundColor(.white)
                        Text("\(Channel.handle) · no hype, no fluff")
                            .font(.subheadline)
                            .foregroundColor(.gray)
                        Text("This app currently holds \(store.videos.count) videos and \(store.articles.count) articles. Content refreshes automatically from the channel's shared feed when it is available; the bundled stories keep the app fully working offline and before then. New uploads always appear on the channel and website first.")
                            .font(.caption)
                            .foregroundColor(.gray)
                    }
                    Spacer()
                }
                .padding()
            }
            .background(Color.brandNavy)
            .navigationTitle("About")
        }
    }

    private func labelRow(label: String, explanation: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            LabelBadgeView(label: label)
            Text(explanation)
                .font(.subheadline)
                .foregroundColor(.white)
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(label): \(explanation)")
    }
}
