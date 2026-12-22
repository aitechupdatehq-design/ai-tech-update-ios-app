import SwiftUI
import StoreKit

// MARK: - Support the channel

/// One page for supporting AI Tech Update:
/// - AI Tech Update Plus membership (Apple subscription, in-app purchase)
/// - One-time donations: card / Apple Pay (Stripe payment page, opens in
///   Safari — shown only once that page exists) and PayPal.
/// Apple's rules are why it works this way: subscriptions inside an app
/// must use In-App Purchase, and donations are collected on the web.
struct SupportView: View {
    @EnvironmentObject private var membership: MembershipStore
    @EnvironmentObject private var auth: AuthStore
    @Environment(\.scenePhase) private var scenePhase
    // 3.2: support chat — the store lives here so the Help row's
    // unread badge and the chat screen share one source of truth.
    @StateObject private var supportChat = SupportChatStore()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(spacing: 14) {
                    Image(systemName: "heart.fill")
                        .font(.system(size: 40, weight: .semibold))
                        .foregroundColor(Color.accentText)
                        .padding(24)
                        .modifier(GlassCircleStyle())
                    Text("Support AI Tech Update")
                        .font(.title3)
                        .fontWeight(.bold)
                        .foregroundColor(.primaryText)
                    Text("The channel is free for everyone, and it stays that way. If it has helped you, a membership or a one-time donation helps keep it going — no hype, no pressure.")
                        .font(.subheadline)
                        .foregroundColor(.secondaryText)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 8)

                membershipCard

                VStack(alignment: .leading, spacing: 12) {
                    SectionHeaderView(title: "Donate Once", subtitle: "One-time support, handled securely on the web")
                    if let donateCardURL = Channel.donateCardURL {
                        Link(destination: donateCardURL) {
                            Label("Donate with Card or Apple Pay", systemImage: "creditcard.fill")
                                .frame(maxWidth: .infinity)
                        }
                        .glassButton(prominent: true)
                        .tint(Color.brandLime)
                        .foregroundColor(Color.brandNavy)
                    }
                    Link(destination: Channel.donateURL) {
                        Label("Donate with PayPal", systemImage: "dollarsign.circle.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .glassButton()
                    .tint(Color.accentText)
                }

                // 3.2: help entries — support chat (replaces the
                // one-way issue form in-app) and feedback —
                // plus the merch tracking line, matching the storefront
                // wording exactly (tweak 8, Andrew, Dec 2, 2026).
                VStack(alignment: .leading, spacing: 12) {
                    SectionHeaderView(title: "Help", subtitle: "Reports and feedback go straight to the team")
                    NavigationLink {
                        SupportChatView(store: supportChat)
                    } label: {
                        SupportChatLinkRow(unreadCount: supportChat.unreadCount)
                    }
                    .glassButton()
                    .tint(Color.accentText)
                    NavigationLink {
                        FeedbackView()
                    } label: {
                        Label("Submit Feedback", systemImage: "text.bubble")
                            .frame(maxWidth: .infinity)
                    }
                    .glassButton()
                    .tint(Color.accentText)
                    Text("Shopping in the merch store? Every order includes tracking — when your order ships, we'll email you the tracking link.")
                        .font(.caption)
                        .foregroundColor(.secondaryText)
                }

                if let message = membership.message {
                    Text(message)
                        .font(.subheadline)
                        .foregroundColor(Color.accentText)
                }
            }
            .padding()
            .frame(maxWidth: 700, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .center)
        }
        .background(BrandBackground())
        .navigationTitle("Support")
        .navigationBarTitleDisplayMode(.inline)
        .hideAncestorNavigationBar()
        .task {
            if membership.product == nil {
                await membership.loadProduct()
            }
            await membership.refreshEntitlement()
            await supportChat.refreshBadge(auth: auth)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                Task { await supportChat.refreshBadge(auth: auth) }
            }
        }
    }

    private var membershipCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Text("AI Tech Update Plus")
                    .font(.headline)
                    .foregroundColor(.primaryText)
                if membership.isSupporter {
                    LabelBadgeView(label: "Supporter")
                }
                Spacer()
                if let product = membership.product {
                    Text("\(product.displayPrice)/month")
                        .font(.headline)
                        .foregroundColor(Color.accentText)
                }
            }
            Text("A supporter membership for viewers who want to back the channel directly. Today it carries the Supporter badge in the app and our thanks — more supporter extras will be added over time, and we'll only ever list ones that actually exist.")
                .font(.subheadline)
                .foregroundColor(.secondaryText)
            if membership.isSupporter {
                Text("You're a supporter — thank you.")
                    .font(.subheadline)
                    .fontWeight(.semibold)
                    .foregroundColor(.primaryText)
                Link(destination: URL(string: "https://apps.apple.com/account/subscriptions")!) {
                    Label("Manage your subscription", systemImage: "gearshape")
                        .font(.subheadline)
                        .foregroundColor(Color.accentText)
                }
            } else if let product = membership.product {
                Button {
                    Task { await membership.purchase() }
                } label: {
                    Label("Subscribe — \(product.displayPrice)/month", systemImage: "star.fill")
                        .frame(maxWidth: .infinity)
                }
                .glassButton(prominent: true)
                .tint(Color.brandLime)
                .foregroundColor(Color.brandNavy)
                .disabled(membership.isWorking)
                Button("Restore Purchases") {
                    Task { await membership.restore() }
                }
                .font(.subheadline)
                .foregroundColor(Color.accentText)
                .disabled(membership.isWorking)
            } else {
                Text("Membership isn't available right now — please check back soon.")
                    .font(.subheadline)
                    .foregroundColor(.secondaryText)
            }
            Text("The subscription auto-renews monthly until cancelled. Cancel anytime in your Apple ID subscription settings. Payment is charged to your Apple ID.")
                .font(.caption)
                .foregroundColor(.secondaryText)
            HStack(spacing: 16) {
                Link("Terms of Use", destination: URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula")!)
                Link("Privacy Policy", destination: URL(string: "https://aitechupdate.ca/#privacy")!)
            }
            .font(.caption)
            .foregroundColor(.accentText)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle()
    }
}
