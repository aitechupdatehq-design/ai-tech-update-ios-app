import SwiftUI
import UIKit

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

// MARK: - Adaptive colours (Dark Mode toggle)

/// Builds a colour that follows the app's colour scheme: the `light`
/// hex in light mode, the `dark` hex in dark mode. Implemented as a
/// dynamic UIColor, so it tracks the scheme SwiftUI forces app-wide via
/// .preferredColorScheme — which the Settings "Dark Mode" toggle drives.
/// Every dark value below is exactly the colour the app has always used,
/// so dark mode is unchanged; the light values are the same brand in a
/// light key — near-white surfaces, navy text, deepened accent text.
private func adaptiveColor(light: String, lightAlpha: CGFloat = 1,
                           dark: String, darkAlpha: CGFloat = 1) -> Color {
    func ui(_ hex: String, _ alpha: CGFloat) -> UIColor {
        let h = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var v: UInt64 = 0
        Scanner(string: h).scanHexInt64(&v)
        return UIColor(red: CGFloat((v >> 16) & 0xFF) / 255,
                       green: CGFloat((v >> 8) & 0xFF) / 255,
                       blue: CGFloat(v & 0xFF) / 255,
                       alpha: alpha)
    }
    return Color(UIColor { traits in
        traits.userInterfaceStyle == .dark ? ui(dark, darkAlpha) : ui(light, lightAlpha)
    })
}

extension Color {
    /// Primary reading text: the white the app has always used on navy,
    /// or deep navy (#0B1B33) on the light background.
    static let primaryText = adaptiveColor(light: "0B1B33", dark: "FFFFFF")

    /// Secondary reading text (dates, captions, explanations). The dark
    /// value is #98989D — the system gray the app used before — and the
    /// light value is a muted navy-gray with real contrast on white.
    static let secondaryText = adaptiveColor(light: "5F718C", dark: "98989D")

    /// The lime accent used AS TEXT (links, category lines, taglines,
    /// bookmark buttons). Exactly brandLime in dark mode; on light
    /// backgrounds the raw lime is unreadable, so light mode uses a
    /// deepened green with 5:1 contrast on white.
    static let accentText = adaptiveColor(light: "4C7A06", dark: "BFFF3C")

    /// The "Reported" gold used as text: brandGold in dark mode, a
    /// deepened amber in light mode.
    static let reportedText = adaptiveColor(light: "8A6D1F", dark: "E8C46A")

    /// The "Rumour" red used as text — the same festive red in both
    /// modes; it already has strong contrast on white.
    static let rumourText = adaptiveColor(light: "C0392B", dark: "C0392B")

    /// Card surface for the pre-iOS 26 fallback styles: brandNavyLight
    /// in dark mode (as before), white in light mode.
    static let cardBackground = adaptiveColor(light: "FFFFFF", dark: "12233F")

    /// Hairline edge for the fallback card surface: white at 7% in dark
    /// mode (as before), navy at 10% in light mode.
    static let cardHairline = adaptiveColor(light: "0B1B33", lightAlpha: 0.10,
                                            dark: "FFFFFF", darkAlpha: 0.07)

    /// Drop shadow for the fallback card surface: black at 35% in dark
    /// mode (as before), soft navy in light mode.
    static let cardShadow = adaptiveColor(light: "0B1B33", lightAlpha: 0.15,
                                          dark: "000000", darkAlpha: 0.35)

    /// Settings list row surface: brandNavyLight at 55% in dark mode
    /// (as before), white at 80% in light mode.
    static let rowBackground = adaptiveColor(light: "FFFFFF", lightAlpha: 0.8,
                                             dark: "12233F", darkAlpha: 0.55)

    /// Hairline separators drawn straight on the app background (the
    /// article reader's divider): white at 20% in dark mode (as
    /// before), navy at 12% in light mode.
    static let separatorLine = adaptiveColor(light: "0B1B33", lightAlpha: 0.12,
                                             dark: "FFFFFF", darkAlpha: 0.20)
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
                .background(Color.cardBackground)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(Color.cardHairline, lineWidth: 1)
                )
                .shadow(color: Color.cardShadow, radius: 8, x: 0, y: 4)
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
                .foregroundColor(.primaryText)
            if let subtitle {
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundColor(.secondaryText)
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

    /// The badge's text colour: the badge colour itself in dark mode,
    /// a deepened variant in light mode, where the raw lime and gold
    /// would be unreadable on the tinted capsule.
    private var textColor: Color {
        if label == "Rumour" { return Color.rumourText }
        if label.contains("Reported") && !label.contains("Confirmed") { return Color.reportedText }
        return Color.accentText
    }

    var body: some View {
        Text(label)
            .font(.caption)
            .fontWeight(.bold)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .foregroundColor(textColor)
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
                        .foregroundColor(.primaryText)
                    Text("no hype, no fluff")
                        .font(.caption)
                        .foregroundColor(Color.accentText)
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

/// The app's backdrop: in dark mode, a deep-navy gradient with a soft
/// lime glow at the top and a blue glow at the bottom, so Liquid Glass
/// surfaces have brand colour to refract. In light mode (Dark Mode
/// toggle off), the same layout in a light key — near-white gradient
/// with a faint lime and blue wash. Replaces the flat navy fill on
/// every tab.
struct BrandBackground: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack {
            if colorScheme == .dark {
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
            } else {
                LinearGradient(
                    colors: [Color(hex: "FFFFFF"), Color(hex: "F4F7FB"), Color(hex: "E9EFF7")],
                    startPoint: .top, endPoint: .bottom
                )
                RadialGradient(
                    colors: [Color.brandLime.opacity(0.14), Color.clear],
                    center: .topTrailing, startRadius: 0, endRadius: 420
                )
                RadialGradient(
                    colors: [Color(hex: "2E6BFF").opacity(0.08), Color.clear],
                    center: .bottomLeading, startRadius: 0, endRadius: 460
                )
            }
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
                .background(isSelected ? Color.brandLime : Color.cardBackground)
                .clipShape(Capsule())
                .overlay(Capsule().stroke(Color.accentText.opacity(0.4), lineWidth: 1))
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
                .background(Color.cardBackground)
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

// MARK: - Press feedback for cards

/// Shared press style for tappable cards — the card NavigationLinks on
/// Home, Watch, Read and Search, and the video detail page's related
/// videos. Replaces .plain: the card eases down to 97% while pressed
/// and springs back on release, so taps feel physical. It only scales
/// the label in response to the button's own pressed state — it adds
/// no gestures and changes no layout — so NavigationLink activation
/// (tap a card, land on that item's page) is completely untouched.
struct PressableCardButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.spring(response: 0.3, dampingFraction: 0.65), value: configuration.isPressed)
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
