import Foundation
import SwiftUI
import LocalAuthentication

// MARK: - Optional app lock (3.1 security hardening, item 4)
//
// A Settings toggle (off by default; key "appLockEnabled", shared with
// the @AppStorage of the same name in SettingsView). When on:
//
//   - Returning to the app after more than 60 seconds in the
//     background requires Face ID / Touch ID (with the device passcode
//     as the fallback when biometrics can't run) before any content
//     shows.
//   - Whenever the app is not active, ContentView covers the content
//     with the plain navy privacy screen, so the app switcher snapshot
//     shows the shield instead of stories or account details.
//
// Requires NSFaceIDUsageDescription in Info.plist (see the pbxproj
// registration plan) — iOS kills the app on a Face ID prompt without
// it.
@MainActor
final class AppLockManager: ObservableObject {
    /// True while the unlock prompt should gate the app.
    @Published private(set) var isLocked = false

    static let enabledKey = "appLockEnabled"
    /// How long the app may sit in the background before it locks.
    static let backgroundGrace: TimeInterval = 60

    private var backgroundedAt: Date?

    init() {
        // Lock before the first frame. onAppear is too late: the tabs
        // would already have drawn, and a force-quit relaunch would
        // flash stories before the shield appeared.
        if UserDefaults.standard.bool(forKey: Self.enabledKey) {
            isLocked = true
        }
    }

    var isEnabled: Bool {
        UserDefaults.standard.bool(forKey: Self.enabledKey)
    }

    /// Cold launch: a fresh process has shown no content yet, so with
    /// the lock on it starts locked — without this, force-quitting
    /// and reopening the app (or restarting the phone) walked
    /// straight past the lock, and only a long background stay ever
    /// engaged it. Called once from ContentView's onAppear, followed
    /// by authenticate() when it locked.
    func lockOnLaunch() {
        guard isEnabled else { return }
        isLocked = true
    }

    /// Proves the user can get back in BEFORE the lock is armed:
    /// runs one device-owner authentication (Face ID / Touch ID with
    /// the passcode as fallback) and reports whether it succeeded.
    /// The Settings toggle calls this when switched on and only keeps
    /// the setting on when it returns true — a failed or cancelled
    /// prompt leaves the lock off, so nobody can arm a lock they
    /// can't open. Static: the toggle lives in Settings, which has no
    /// access to ContentView's manager instance.
    static func verifyUnlockCapability() async -> Bool {
        let context = LAContext()
        do {
            return try await context.evaluatePolicy(
                .deviceOwnerAuthentication,
                localizedReason: L("Confirm it's you to turn on the app lock"))
        } catch {
            return false
        }
    }

    /// Called as the app leaves the foreground for the background.
    /// (.inactive alone — a Control Centre peek, an incoming-call
    /// banner — deliberately does not start the clock.)
    func noteBackground() {
        guard isEnabled else { return }
        backgroundedAt = Date()
    }

    /// Called when the app becomes active again. Locks when the
    /// background stay outlasted the grace period.
    func noteForeground() {
        defer { backgroundedAt = nil }
        guard isEnabled, let backgroundedAt else { return }
        if Date().timeIntervalSince(backgroundedAt) > Self.backgroundGrace {
            isLocked = true
        }
    }

    /// Runs the biometric prompt (passcode fallback when biometrics
    /// are unavailable or not enrolled). Unlocks on success; on any
    /// failure the app simply stays locked and the shield's button
    /// offers another try.
    func authenticate() async {
        guard isLocked else { return }
        let context = LAContext()
        var error: NSError?
        let policy: LAPolicy = context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error)
            ? .deviceOwnerAuthenticationWithBiometrics
            : .deviceOwnerAuthentication
        do {
            let success = try await context.evaluatePolicy(
                policy,
                localizedReason: L("Unlock AI Tech Update"))
            if success {
                isLocked = false
            }
        } catch {
            // Cancelled or failed — stay locked, no error surface.
        }
    }
}

// MARK: Privacy shield

/// The plain navy cover: shown while the app is locked (with an
/// Unlock button) and, without the button, whenever the app is in the
/// switcher with the lock on — the snapshot the system keeps shows
/// this, never content.
struct PrivacyShieldView: View {
    let isLocked: Bool
    var onUnlock: (() -> Void)? = nil

    var body: some View {
        ZStack {
            Color.brandNavy
                .ignoresSafeArea()
            VStack(spacing: 16) {
                ChipLogoView(size: 72)
                if isLocked {
                    Text(L("Locked"))
                        .font(.headline)
                        .foregroundColor(.white)
                    Button {
                        onUnlock?()
                    } label: {
                        Label(L("Unlock"), systemImage: "faceid")
                            .font(.headline)
                            .foregroundColor(Color.brandNavy)
                            .padding(.horizontal, 20)
                            .padding(.vertical, 10)
                            .background(Color.brandLime, in: Capsule())
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
    }
}
