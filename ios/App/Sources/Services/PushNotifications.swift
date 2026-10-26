import UIKit
import UserNotifications
import EverythingFightsKit

/// Where a tapped notification should take you.
enum DeepLink: Equatable {
    case offers
    case inbox
}

/// Hands push tokens and taps from the system to whoever's listening (the AppModel).
@MainActor
final class PushHub {
    static let shared = PushHub()
    var onToken: ((String) -> Void)?
    var onOpen: ((DeepLink) -> Void)?

    /// What a notification's data means for navigation.
    nonisolated static func link(for userInfo: [AnyHashable: Any]) -> DeepLink {
        switch userInfo["kind"] as? String {
        case "offer", "offer_accepted": return .offers
        default: return .inbox
        }
    }
}

/// The app delegate, only for the push callbacks SwiftUI doesn't give us.
final class PushDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        let hex = deviceTokenHex(deviceToken)
        Task { @MainActor in PushHub.shared.onToken?(hex) }
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        // simulator or no push entitlement: nothing to do
    }

    // show banners even while the app is open
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound, .list]
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let link = PushHub.link(for: response.notification.request.content.userInfo)
        await MainActor.run { PushHub.shared.onOpen?(link) }
    }
}
