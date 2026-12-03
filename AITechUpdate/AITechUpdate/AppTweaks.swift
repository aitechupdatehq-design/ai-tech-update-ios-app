import SwiftUI
#if os(iOS)
import UIKit
#endif

// MARK: - Small shared utilities for the 3.1 tweaks
//
// One home for the little pieces several tweaks share, so the view
// files stay close to their 3.0 shape.

// MARK: Haptics (tweak 5)

/// A light tap on tab switches and bookmark saves — the two gestures
/// that happen constantly and benefit from physical confirmation.
/// iOS only; a no-op everywhere else.
enum Haptics {
    static func lightTap() {
        #if os(iOS)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        #endif
    }
}

// MARK: Submission cooldown (security item 6)

/// Client-side half of the report/feedback abuse guards: one
/// submission per form per 30 seconds from this device. (The other
/// half — the length caps — lives in the database schema and in the
/// forms' submit paths.) Stored as UserDefaults timestamps; this is a
/// courtesy brake against accidental double-sends and casual flooding,
/// not a security boundary — the database caps are the hard wall.
enum SubmissionCooldown {
    static let interval: TimeInterval = 30

    private static func key(_ form: String) -> String {
        "lastSubmission.\(form)"
    }

    static func canSend(_ form: String) -> Bool {
        remaining(form) <= 0
    }

    static func remaining(_ form: String) -> TimeInterval {
        let last = UserDefaults.standard.double(forKey: key(form))
        guard last > 0 else { return 0 }
        return max(0, interval - (Date().timeIntervalSince1970 - last))
    }

    static func record(_ form: String) {
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: key(form))
    }
}

// MARK: Branded empty state (tweak 6)

/// The app's own empty screen — chip logo, a headline and one line of
/// guidance — replacing the stock ContentUnavailableView where a list
/// can come up empty (no search results, no saved stories), so an
/// empty state still looks like AI Tech Update.
struct BrandEmptyStateView: View {
    let title: String
    let message: String

    var body: some View {
        VStack(spacing: 10) {
            ChipLogoView(size: 44)
            Text(title)
                .font(.headline)
                .foregroundColor(.primaryText)
            Text(message)
                .font(.subheadline)
                .foregroundColor(.secondaryText)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 32)
        .accessibilityElement(children: .combine)
    }
}

// MARK: New-story dot (tweak 3)

/// The lime dot cards show on stories that arrived after the app was
/// last opened (ContentStore tracks the set). Small, high-contrast,
/// and announced to VoiceOver by the card's own accessibility label.
struct NewStoryDot: View {
    var body: some View {
        Circle()
            .fill(Color.brandLime)
            .frame(width: 9, height: 9)
            .overlay(Circle().stroke(Color.brandNavy, lineWidth: 1.5))
            .accessibilityHidden(true)
    }
}
