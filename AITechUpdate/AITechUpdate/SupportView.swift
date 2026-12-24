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
    // 3.3: the trial wording on the Plus card is remote-config gated
    // (see the membership card below).
    @EnvironmentObject private var remoteConfig: RemoteConfig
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
            // 3.3 (priority support): the chat store flags new threads
            // with the entitlement as it stands when Support opens.
            supportChat.isPlus = membership.isSupporter
            await supportChat.refreshBadge(auth: auth)
        }
        .onChange(of: membership.isSupporter) { _, isSupporter in
            supportChat.isPlus = isSupporter
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                Task { await supportChat.refreshBadge(auth: auth) }
            }
        }
    }

    /// 3.3: the trial wording ("7-day free trial", "Start free trial")
    /// shows only when BOTH switches say it is real: the remote config
    /// allows trial copy (plus.showTrialCopy — Andrew flips it once
    /// the offer exists) and StoreKit confirms the monthly product
    /// actually carries a free-trial introductory offer. Either one
    /// missing and the card sells the plans plainly, with no trial
    /// promised. Copy: plus-package/PLUS-SCREEN-COPY.md.
    private var showTrialCopy: Bool {
        remoteConfig.plusShowTrialCopy && membership.hasMonthlyFreeTrial
    }

    /// What Plus includes — the approved 3.3 list. Every line maps to
    /// a scope item in ~/workspace/ai-tech-update-3.3/SCOPE.md; the
    /// screen's standing rule holds: only list what actually exists.
    private static let plusBenefits: [String] = [
        "Listen to every story — every article read aloud in the channel's own narration voice.",
        "See it here first — new videos and stories show up in the app for Plus members before they go up on YouTube.",
        "The full archive — every story in the app, not just the latest ones, with search across all of it.",
        "Read the transcript — full video transcripts, right in the app.",
        "Instant topic alerts — pick the topics you follow and get pinged the moment a matching story lands.",
        "Take it offline — save stories and their audio to read and listen with no connection. Your saved list follows you across your devices.",
        "Your feed, your way — mute the topics you don't care about and order the feed the way you like it.",
        "The Vision Pro theatre — the immersive theatre is a Plus extra on Vision Pro.",
        "A weekly deep-dive — one longer Plus-only briefing in the app, every week.",
        "Priority support — message us in the app and Plus questions get answered first.",
        "The Supporter badge — in the app, with our thanks.",
    ]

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
            }
            Text("The channel is free for everyone, and it stays that way. Plus is for viewers who want to back the channel directly — and get more from the app while they're at it. No sponsors, no ads dressed as news: Plus is how this channel stays independent.")
                .font(.subheadline)
                .foregroundColor(.secondaryText)
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Self.plusBenefits, id: \.self) { benefit in
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.subheadline)
                            .foregroundColor(Color.accentText)
                        Text(benefit)
                            .font(.subheadline)
                            .foregroundColor(.secondaryText)
                    }
                }
            }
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
            } else if membership.monthlyProduct != nil || membership.annualProduct != nil {
                if let monthly = membership.monthlyProduct {
                    Button {
                        Task { await membership.purchase(monthly) }
                    } label: {
                        Label(showTrialCopy
                              ? "Start free trial — then \(monthly.displayPrice)/month"
                              : "Subscribe — \(monthly.displayPrice)/month",
                              systemImage: "star.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .glassButton(prominent: true)
                    .tint(Color.brandLime)
                    .foregroundColor(Color.brandNavy)
                    .disabled(membership.isWorking)
                }
                if let annual = membership.annualProduct {
                    Button {
                        Task { await membership.purchase(annual) }
                    } label: {
                        Label("Subscribe — \(annual.displayPrice)/year", systemImage: "calendar")
                            .frame(maxWidth: .infinity)
                    }
                    .glassButton()
                    .tint(Color.accentText)
                    .disabled(membership.isWorking)
                    Text("Yearly works out to about four months on us next to paying monthly.")
                        .font(.caption)
                        .foregroundColor(.secondaryText)
                }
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
            Text(showTrialCopy
                 ? "The free trial is for new subscribers. After the trial, and on the yearly plan, the subscription auto-renews at the price shown until cancelled. Cancel anytime in your Apple ID subscription settings. Payment is charged to your Apple ID."
                 : "The subscription auto-renews at the price shown until cancelled. Cancel anytime in your Apple ID subscription settings. Payment is charged to your Apple ID.")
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
