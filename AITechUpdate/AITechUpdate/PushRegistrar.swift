import Foundation
import UserNotifications
#if os(iOS)
import UIKit
#endif

// MARK: - Remote push registration (2.0)

/// The app side of the push backend. Until 1.3, "alerts" were local
/// notifications brewed on-device; 2.0 registers the device's APNs
/// token with the register-token Edge Function so the server can push
/// new-story alerts per topic. Registration happens:
///   • when iOS hands us a token (AppDelegate below),
///   • when the user changes a topic switch in Settings,
///   • on sign-in and sign-out, so the token row's account link
///     (device_tokens.user_id) stays correct — the function links the
///     row only when it receives a verified user JWT, and leaves the
///     link untouched when none is sent.
///
/// Topic choices persist in UserDefaults next to the existing
/// "storyAlertsEnabled" key, one Bool per topic, defaulting to on.
enum PushRegistrar {
    private static let tokenKey = "apnsTokenHex"

    static func topicDefaultsKey(_ topic: String) -> String {
        "pushTopic.\(topic)"
    }

    static func isTopicEnabled(_ topic: String) -> Bool {
        let defaults = UserDefaults.standard
        guard defaults.object(forKey: topicDefaultsKey(topic)) != nil else { return true }
        return defaults.bool(forKey: topicDefaultsKey(topic))
    }

    static var selectedTopics: [String] {
        SupabaseConfig.topics.filter(isTopicEnabled)
    }

    static var storedToken: String? {
        UserDefaults.standard.string(forKey: tokenKey)
    }

    static func storeToken(_ hex: String) {
        UserDefaults.standard.set(hex, forKey: tokenKey)
    }

    /// Asks iOS for a device token when notification permission has
    /// already been granted. Called when the user first turns alerts
    /// on (the launch-time path lives in the AppDelegate); a no-op on
    /// macOS in Build A.
    static func registerForRemoteNotificationsIfAuthorized() {
        #if os(iOS)
        UNUserNotificationCenter.current().getNotificationSettings { settings in
            guard settings.authorizationStatus == .authorized else { return }
            DispatchQueue.main.async {
                UIApplication.shared.registerForRemoteNotifications()
            }
        }
        #endif
    }

    /// Registers (or re-registers) the stored token with the backend,
    /// attaching the current user's JWT when one is available so the
    /// row links to the account. Fire-and-forget by design: a failed
    /// registration is retried at the next natural trigger, and push
    /// is never worth blocking the UI over.
    static func registerCurrentToken() {
        guard let token = storedToken else { return }
        let jwt = SessionVault.currentAccessToken
        Task {
            await register(token: token, accessToken: jwt)
        }
    }

    static func register(token: String, accessToken: String?) async {
        let url = SupabaseConfig.functionsURL.appendingPathComponent("register-token")
        var request = SupabaseHTTP.request(url: url, method: "POST", accessToken: accessToken)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let body: [String: Any] = [
            "token": token,
            "topics": selectedTopics,
            "platform": "ios",
            // 3.3 (Plus topic alerts): the alert-delivery tier for this
            // device. MembershipStore keeps the flag in step with the
            // StoreKit entitlement and re-registers when it flips, so
            // the backend can send Plus members' topic alerts instantly
            // at publish time while everyone else keeps the standard
            // (batched) delivery they have always had. Free behaviour
            // is unchanged — the flag is simply false.
            "plus_instant": UserDefaults.standard.bool(forKey: MembershipStore.plusInstantAlertsKey),
]
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)
        _ = try? await URLSession.shared.data(for: request)
    }

}
#if os(iOS)
// MARK: - Orientation control (landscape player)

/// The orientation mask the AppDelegate hands to the system (see
/// `application(_:supportedInterfaceOrientationsFor:)` below). It
/// defaults to `.all` — exactly the behaviour the Info.plist alone
/// produced before 3.2.1, so nothing outside playback changes — and
/// the fullscreen landscape player (LandscapePlayerView in
/// VideoPlayerView.swift) narrows it to `.landscape` for exactly as
/// long as it is on screen, then restores `.all`.
enum OrientationController {
    private(set) static var mask: UIInterfaceOrientationMask = .all

    /// Narrow the app to `mask` and ask the active scene to rotate
    /// to match.
    static func lock(_ newMask: UIInterfaceOrientationMask) {
        mask = newMask
        requestGeometryUpdate()
    }

    /// Restore the default mask (`.all`) and let the scene
    /// re-evaluate. Called from the player screen's onDisappear, so
    /// it runs however the cover went away — close button, gesture,
    /// or the app being backgrounded mid-play.
    static func unlock() {
        mask = .all
        requestGeometryUpdate()
    }

    private static func requestGeometryUpdate() {
        guard let scene = UIApplication.shared.connectedScenes
                .compactMap({ $0 as? UIWindowScene })
                .first(where: { $0.activationState == .foregroundActive })
            ?? UIApplication.shared.connectedScenes
                .compactMap({ $0 as? UIWindowScene }).first,
            let window = scene.windows.first(where: { $0.isKeyWindow })
                ?? scene.windows.first
        else { return }
        // iPad multitasking: in Split View / Stage Manager the app's
        // window does not fill the screen, and a geometry request
        // there is advisory at best — skip it rather than fight the
        // user's layout. (The mask above still governs any fullscreen
        // presentation.) attemptRotationToDeviceOrientation is
        // harmless in both cases and lets a restored mask take
        // effect promptly on a fullscreen window.
        if window.bounds.size == scene.screen.bounds.size {
            scene.requestGeometryUpdate(.iOS(interfaceOrientations: mask))
        }
        UIViewController.attemptRotationToDeviceOrientation()
    }
}

// MARK: - App delegate (remote-notification token delivery + tap routing)

/// SwiftUI has no hook for the APNs token callbacks, so a minimal
/// UIKit delegate rides along via @UIApplicationDelegateAdaptor in
/// the App struct. It asks iOS for a token once notification
/// permission exists, hands any token it gets to PushRegistrar, and —
/// as the notification centre's delegate — receives taps on alerts so
/// they can open the story they announced (see NotificationsManager's
/// tap routing). (macOS keeps the 1.3 local-alert behaviour in
/// Build A; remote registration there is a later wave.)
final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        // The tap delegate must be set during launch: a tap that
        // cold-starts the app is delivered to it right after launch,
        // and with no delegate set (the pre-3.1 behaviour) the tap
        // was simply dropped — the app opened and nothing routed.
        UNUserNotificationCenter.current().delegate = self
        UNUserNotificationCenter.current().getNotificationSettings { settings in
            guard settings.authorizationStatus == .authorized else { return }
            DispatchQueue.main.async {
                UIApplication.shared.registerForRemoteNotifications()
            }
        }
        return true
    }

    /// The orientations the app allows right now: the shared mask
    /// from OrientationController — `.all` normally (the Info.plist
    /// behaviour the app has always had), narrowed to `.landscape`
    /// only while the fullscreen landscape player is up.
    func application(
        _ application: UIApplication,
        supportedInterfaceOrientationsFor window: UIWindow?
    ) -> UIInterfaceOrientationMask {
        OrientationController.mask
    }

    /// A tap on an alert — the local new-story alerts and any remote
    /// push alike. The story identity the alert carried is parked for
    /// ContentView, which opens that story when it appears (cold
    /// start) or next activates (warm start). A dismissal is not a
    /// tap and routes nowhere.
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        if response.actionIdentifier != UNNotificationDismissActionIdentifier {
            NotificationsManager.savePendingStoryTap(
                userInfo: response.notification.request.content.userInfo
            )
        }
        completionHandler()
    }

    func application(
        _ application: UIApplication,
        didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data
    ) {
        let hex = deviceToken.map { String(format: "%02x", $0) }.joined()
        PushRegistrar.storeToken(hex)
        PushRegistrar.registerCurrentToken()
    }

    func application(
        _ application: UIApplication,
        didFailToRegisterForRemoteNotificationsWithError error: Error
    ) {
        // Nothing actionable in the app: registration is retried on
        // the next launch / sign-in / topic change, and the local
        // new-story alerts keep working in the meantime.
    }
}
#endif
