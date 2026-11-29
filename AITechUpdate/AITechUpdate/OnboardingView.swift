import SwiftUI

/// First-launch setup walkthrough: a short paged tour of what the app does
/// and how it works. Shown once, until the viewer finishes or skips it
/// (UserDefaults flag "hasCompletedSetup"); it can be replayed any time from
/// the About tab, which simply clears the same flag.
struct OnboardingView: View {
    @AppStorage("hasCompletedSetup") private var hasCompletedSetup = false
    @State private var page = 0

    private struct Step {
        let systemImage: String?
        let title: String
        let body: String
    }

    private let steps: [Step] = [
        Step(systemImage: nil,
             title: "Welcome to AI Tech Update",
             body: "Apple, AI and smart-home coverage — honestly, with Canadian pricing and rumours labelled as rumours."),
        Step(systemImage: "play.rectangle.fill",
             title: "Watch the videos",
             body: "Every video and Short from the channel, playable right in the app. New uploads appear here as they're published."),
        Step(systemImage: "book.fill",
             title: "Read the stories",
             body: "Each story carries a label — Confirmed, Reported or Rumour — so you always know what's fact and what's speculation."),
        Step(systemImage: "arrow.clockwise.circle.fill",
             title: "Always up to date",
             body: "The app refreshes itself from the channel's live feed, and the built-in stories keep everything working offline too. That's the whole setup — you're ready.")
    ]

    var body: some View {
        ZStack {
            BrandBackground()

            VStack(spacing: 0) {
                TabView(selection: $page) {
                    ForEach(steps.indices, id: \.self) { index in
                        stepView(steps[index])
                            .tag(index)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .always))
                .indexViewStyle(.page(backgroundDisplayMode: .never))

                HStack {
                    if page < steps.count - 1 {
                        Button("Skip") { finish() }
                            .foregroundColor(.secondaryText)
                    }
                    Spacer()
                    Button(page == steps.count - 1 ? "Get Started" : "Next") {
                        if page == steps.count - 1 {
                            finish()
                        } else {
                            withAnimation { page += 1 }
                        }
                    }
                    .glassButton(prominent: true)
                    .tint(Color.brandLime)
                    .foregroundColor(Color.brandNavy)
                    .fontWeight(.semibold)
                }
                .padding(.horizontal)
                .padding(.bottom, 24)
            }
        }
    }

    private func stepView(_ step: Step) -> some View {
        VStack(spacing: 22) {
            Spacer()

            if let systemImage = step.systemImage {
                Image(systemName: systemImage)
                    .font(.system(size: 52, weight: .semibold))
                    .foregroundColor(Color.accentText)
                    .padding(30)
                    .modifier(GlassCircleStyle())
                    .accessibilityHidden(true)
            } else if #available(iOS 26.0, *) {
                ChipLogoView(size: 76)
                    .padding(20)
                    .modifier(GlassCircleStyle())
            } else {
                ChipLogoView(size: 88)
            }

            Text(step.title)
                .font(.title2)
                .fontWeight(.bold)
                .foregroundColor(.primaryText)
                .multilineTextAlignment(.center)

            Text(step.body)
                .font(.body)
                .foregroundColor(.secondaryText)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)

            Spacer()
            Spacer()
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(step.title). \(step.body)")
    }

    private func finish() {
        withAnimation(.easeInOut(duration: 0.3)) {
            hasCompletedSetup = true
        }
    }
}
