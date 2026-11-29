import SwiftUI

/// Branded splash shown briefly at launch: navy background, the chip logo,
/// a spinning loading indicator in brand lime, and the channel tagline.
/// Purely an intro — the app's bundled stories are already usable behind it
/// while the shared feed refreshes, so the timer is short and fixed.
struct SplashView: View {
    var onFinished: () -> Void

    @State private var logoScale: CGFloat = 0.85
    @State private var logoOpacity: Double = 0

    var body: some View {
        ZStack {
            BrandBackground()

            VStack(spacing: 18) {
                Spacer()

                logo
                    .scaleEffect(logoScale)
                    .opacity(logoOpacity)

                VStack(spacing: 6) {
                    Text("AI TECH UPDATE")
                        .font(.title)
                        .fontWeight(.bold)
                        .foregroundColor(.primaryText)
                    Text("no hype, no fluff")
                        .font(.subheadline)
                        .foregroundColor(Color.accentText)
                }
                .opacity(logoOpacity)

                FestiveLightsView()

                Spacer()

                HStack(spacing: 12) {
                    ProgressView()
                        .progressViewStyle(.circular)
                        .tint(Color.accentText)
                        .scaleEffect(1.3)
                    Text("Loading the latest stories…")
                        .font(.caption)
                        .foregroundColor(.primaryText)
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 10)
                .modifier(GlassCapsuleStyle())

                Spacer()
                    .frame(height: 32)
            }
            .padding()
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("AI Tech Update is loading")
        .onAppear {
            withAnimation(.easeOut(duration: 0.45)) {
                logoScale = 1
                logoOpacity = 1
            }
        }
        .task {
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            onFinished()
        }
    }

    /// The chip logo on a Liquid Glass disc (iOS 26+); plain before that.
    @ViewBuilder
    private var logo: some View {
        if #available(iOS 26.0, *) {
            ChipLogoView(size: 84)
                .padding(20)
                .modifier(GlassCircleStyle())
        } else {
            ChipLogoView(size: 96)
        }
    }
}
