import UIKit
import UserNotifications

/// Production alert notifications only. APNs tokens are held in memory and
/// sent from the authenticated, isolated WKWebView context; no native password,
/// bearer session, or call credentials are used here.
@MainActor
final class PushNotifications {
    static let shared = PushNotifications()
    weak var dashboard: DashboardViewController?
    private(set) var token: String?
    private(set) var authorization: UNAuthorizationStatus = .notDetermined
    private(set) var registrationFailed = false
    private var checking = false
    private var lastAttempt: Date?
    var pendingKind: String?
    private var handledTaps: [String] = []

    var enabled: Bool {
        authorization == .authorized || authorization == .provisional || authorization == .ephemeral
    }

    func refresh(askPermission: Bool, renewToken: Bool = false) {
        #if DEBUG
        // This milestone deliberately supports production/TestFlight tokens only.
        return
        #else
        guard !checking, UIApplication.shared.applicationState == .active else { return }
        checking = true
        Task { @MainActor in
            let center = UNUserNotificationCenter.current()
            let previous = authorization
            authorization = (await center.notificationSettings()).authorizationStatus
            if authorization == .notDetermined && askPermission {
                _ = try? await center.requestAuthorization(options: [.alert, .sound, .badge])
                authorization = (await center.notificationSettings()).authorizationStatus
            }
            checking = false
            guard UIApplication.shared.applicationState == .active else { return }
            // Even after a denial, obtain the current token solely to remove a
            // prior server binding. iOS never displays denied notifications.
            if authorization != .notDetermined {
                let elapsed = lastAttempt.map { Date().timeIntervalSince($0) } ?? .infinity
                if renewToken || (token == nil && elapsed >= 60) {
                    lastAttempt = Date()
                    registrationFailed = false
                    UIApplication.shared.registerForRemoteNotifications()
                }
            }
            dashboard?.syncIOSPush(force: previous != authorization || renewToken)
        }
        #endif
    }

    func registered(_ data: Data) {
        token = data.map { String(format: "%02x", $0) }.joined()
        registrationFailed = false
        dashboard?.syncIOSPush(force: true)
    }

    func failed() {
        registrationFailed = true
        dashboard?.syncIOSPush(force: true)
    }

    func signedOut() {
        pendingKind = nil
        UNUserNotificationCenter.current().removeAllDeliveredNotifications()
    }

    func receivedTap(_ kind: String, identifier: String) {
        guard ["message", "residence_message", "missed"].contains(kind),
              !handledTaps.contains(identifier) else { return }
        handledTaps.append(identifier)
        if handledTaps.count > 20 { handledTaps.removeFirst() }
        pendingKind = kind
        dashboard?.openPendingIOSNotification()
    }
}
