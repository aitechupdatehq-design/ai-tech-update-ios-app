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

/// Card look used across Home, Watch and Read. On iOS 26 and later this is
/// Apple's Liquid Glass — a translucent glass surface that picks up the
/// brand background behind it. On earlier systems it falls back to the
/// previous look: lighter navy surface, generous rounding, a hairline edge
/// and a soft shadow.
struct CardStyle: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content
                .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        } else {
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
    @AppStorage("showFestiveLights") private var showFestiveLights = true
    private let colors: [Color] = [.festiveRed, .brandGold, .festiveGreen, .brandLime]

    var body: some View {
        if showFestiveLights {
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
            .foregroundColor(color)
            .modifier(BadgeStyle(color: color))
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

// MARK: - Liquid Glass toolkit (iOS 26+, graceful fallback before that)

/// The app's backdrop: a deep-navy gradient with a soft lime glow at the
/// top and a blue glow at the bottom, so Liquid Glass surfaces have brand
/// colour to refract. Replaces the flat navy fill on every tab.
struct BrandBackground: View {
    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color(hex: "0B1B36"), Color.brandNavy, Color(hex: "050D1D")],
                startPoint: .top, endPoint: .bottom
            )
            RadialGradient(
                colors: [Color.brandLime.opacity(0.10), Color.clear],
                center: .topTrailing, startRadius: 0, endRadius: 420
            )
            RadialGradient(
                colors: [Color(hex: "2E6BFF").opacity(0.10), Color.clear],
                center: .bottomLeading, startRadius: 0, endRadius: 460
            )
        }
        .ignoresSafeArea()
    }
}

/// Capsule surface for the honesty-label badge: colour-tinted glass on
/// iOS 26+, translucent fill with a hairline before that.
struct BadgeStyle: ViewModifier {
    let color: Color

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content
                .glassEffect(.regular.tint(color.opacity(0.35)), in: Capsule())
        } else {
            content
                .background(color.opacity(0.18))
                .clipShape(Capsule())
                .overlay(Capsule().stroke(color.opacity(0.5), lineWidth: 1))
        }
    }
}

/// Capsule surface for the category / filter chips: lime-tinted glass when
/// selected, clear glass when not. Pre-iOS 26: the previous solid fills.
struct ChipStyle: ViewModifier {
    let isSelected: Bool

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            if isSelected {
                content
                    .glassEffect(.regular.tint(Color.brandLime), in: Capsule())
            } else {
                content
                    .glassEffect(.regular, in: Capsule())
            }
        } else {
            content
                .background(isSelected ? Color.brandLime : Color.brandNavyLight)
                .clipShape(Capsule())
                .overlay(Capsule().stroke(Color.brandLime.opacity(0.4), lineWidth: 1))
        }
    }
}

/// Plain glass capsule for the small category pills on the video page.
struct PillStyle: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content
                .glassEffect(.regular, in: Capsule())
        } else {
            content
                .background(Color.brandNavyLight)
                .clipShape(Capsule())
        }
    }
}

/// Glass circle behind a logo or a large icon (splash, setup walkthrough).
struct GlassCircleStyle: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content
                .glassEffect(.regular, in: Circle())
        } else {
            content
        }
    }
}

/// Glass capsule behind a small floating group (the splash loading pill).
struct GlassCapsuleStyle: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content
                .glassEffect(.regular, in: Capsule())
        } else {
            content
        }
    }
}

/// Buttons in Apple's glass styles on iOS 26+ (prominent = filled glass),
/// bordered styles before that.
struct GlassButtonStyle: ViewModifier {
    var prominent: Bool = false

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            if prominent {
                content.buttonStyle(.glassProminent)
            } else {
                content.buttonStyle(.glass)
            }
        } else {
            if prominent {
                content.buttonStyle(.borderedProminent)
            } else {
                content.buttonStyle(.bordered)
            }
        }
    }
}

/// Lets the tab bar minimise away as you scroll down (iOS 26+ Liquid Glass
/// behaviour); a no-op before that. The tab bar itself turns to glass
/// automatically on iOS 26 when built with the current SDK.
struct GlassTabBarStyle: ViewModifier {
    func body(content: Content) -> some View {
        #if targetEnvironment(macCatalyst)
        content
        #else
        if #available(iOS 26.0, *) {
            content.tabBarMinimizeBehavior(.onScrollDown)
        } else {
            content
        }
        #endif
    }
}

extension View {
    func glassButton(prominent: Bool = false) -> some View {
        modifier(GlassButtonStyle(prominent: prominent))
    }

    func glassTabBar() -> some View {
        modifier(GlassTabBarStyle())
    }
}

// MARK: - Adaptive layout (iPad + Mac)

/// Column set for the card grids: two columns on regular-width screens
/// (iPad, Mac, large iPhones in landscape), one column on phones — where a
/// single flexible column behaves exactly like the old vertical stack.
func cardColumns(for sizeClass: UserInterfaceSizeClass?) -> [GridItem] {
    if sizeClass == .regular {
        return [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]
    }
    return [GridItem(.flexible(), spacing: 12)]
}

/// Applies the Settings text-size choice app-wide. "System default" passes
/// nil and leaves the phone's own Dynamic Type setting in charge.
struct TextSizeModifier: ViewModifier {
    let size: DynamicTypeSize?

    func body(content: Content) -> some View {
        if let size {
            content.dynamicTypeSize(size)
        } else {
            content
        }
    }
}
