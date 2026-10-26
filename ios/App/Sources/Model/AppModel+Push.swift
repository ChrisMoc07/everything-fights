import SwiftUI
import UserNotifications
import EverythingFightsKit

extension AppModel {
    /// Hook the push callbacks up to this model. Call once at launch.
    func listenForPush() {
        PushHub.shared.onToken = { [weak self] hex in Task { await self?.uploadPushToken(hex) } }
        PushHub.shared.onOpen = { [weak self] link in self?.deepLink = link }
    }

    /// Asks once, at a moment it makes sense (after sending an offer, or from Settings).
    func askForNotifications() async {
        guard !isDemo else { return }
        let granted = (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .badge, .sound])) ?? false
        notificationsAllowed = granted
        UserDefaults.standard.set(true, forKey: "askedForPush")
        if granted { UIApplication.shared.registerForRemoteNotifications() }
    }

    var hasAskedForNotifications: Bool { UserDefaults.standard.bool(forKey: "askedForPush") }

    func refreshNotificationStatus() async {
        let s = await UNUserNotificationCenter.current().notificationSettings()
        notificationsAllowed = s.authorizationStatus == .authorized || s.authorizationStatus == .provisional
        if notificationsAllowed { UIApplication.shared.registerForRemoteNotifications() }
    }

    private func uploadPushToken(_ hex: String) async {
        guard let api, token != nil else { return }
        #if DEBUG
        let sandbox = true
        #else
        let sandbox = false
        #endif
        try? await api.registerDevice(token: hex, sandbox: sandbox)
    }
}
