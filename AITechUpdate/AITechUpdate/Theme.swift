import SwiftUI

// MARK: - Colour palette

extension Color {
    init(hex: String) {
        let h = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var v: UInt64 = 0
        Scanner(string: h).scanHexInt64(&v)
        let r = Double((v >> 16) & 0xFF) / 255
        let g = Double((v >> 8) & 0xFF) / 255
        let b = Double(v & 0xFF) / 255
        self.init(red: r, green: g, blue: b)
    }

    // Channel brand
    static let brandNavy = Color(hex: "08142A")
    static let brandNavyLight = Color(hex: "12233F")
    static let brandLime = Color(hex: "BFFF3C")
    // Festive holiday accents (same set as the website's holiday theme)
    static let brandGold = Color(hex: "E8C46A")
    static let festiveRed = Color(hex: "C0392B")
    static let festiveGreen = Color(hex: "2E8B57")
}

// MARK: - Shared styling

/// Polished card look used across Home, Watch and Read: lighter navy surface,
/// generous rounding, a hairline edge and a soft shadow.
struct CardStyle: ViewModifier {
    func body(content: Content) -> some View {
        content
            .background(Color.brandNavyLight)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(Color.white.opacity(0.07), lineWidth: 1)
            )
            .shadow(color: Color.black.opacity(0.35), radius: 8, x: 0, y: 4)
    }
}

extension View {
    func cardStyle() -> some View {
        modifier(CardStyle())
    }
}

/// A plain-language section heading, used so every category and section
/// reads the same way on every tab.
struct SectionHeaderView: View {
    let title: String
    var subtitle: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.title3)
                .fontWeight(.bold)
                .foregroundColor(.white)
            if let subtitle {
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundColor(.gray)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// A thin row of holiday "lights" in the festive colours — the small
/// seasonal touch carried over from the website's holiday theme.
struct FestiveLightsView: View {
    private let colors: [Color] = [.festiveRed, .brandGold, .festiveGreen, .brandLime]

    var body: some View {
        HStack(spacing: 10) {
            ForEach(0..<14, id: \.self) { index in
                Circle()
                    .fill(colors[index % colors.count])
                    .frame(width: 6, height: 6)
                    .shadow(color: colors[index % colors.count].opacity(0.8), radius: 3)
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Honesty label badge

/// The channel's confirmed / reported / rumour label, colour-coded the same
/// way everywhere it appears: lime for confirmed, gold for reported,
/// festive red for rumours.
struct LabelBadgeView: View {
    let label: String

    private var color: Color {
        if label == "Rumour" { return Color.festiveRed }
        if label.contains("Reported") && !label.contains("Confirmed") { return Color.brandGold }
        return Color.brandLime
    }

    var body: some View {
        Text(label)
            .font(.caption)
            .fontWeight(.bold)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(color.opacity(0.18))
            .foregroundColor(color)
            .clipShape(Capsule())
            .overlay(Capsule().stroke(color.opacity(0.5), lineWidth: 1))
            .accessibilityLabel("Story label: \(label)")
    }
}

// MARK: - Brand marks

/// The channel chip logo, drawn in code: lime rounded square, chip pins, play triangle.
struct ChipLogoView: View {
    var size: CGFloat = 44

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.22)
                .fill(Color.brandLime)
            RoundedRectangle(cornerRadius: size * 0.16)
                .stroke(Color.brandNavy, lineWidth: size * 0.045)
                .padding(size * 0.22)
            Image(systemName: "play.fill")
                .font(.system(size: size * 0.28, weight: .bold))
                .foregroundColor(Color.brandNavy)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

struct BrandHeaderView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                ChipLogoView(size: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text("AI TECH UPDATE")
                        .font(.headline)
                        .foregroundColor(.white)
                    Text("no hype, no fluff")
                        .font(.caption)
                        .foregroundColor(Color.brandLime)
                }
                Spacer()
            }
            FestiveLightsView()
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("AI Tech Update. No hype, no fluff.")
    }
}
