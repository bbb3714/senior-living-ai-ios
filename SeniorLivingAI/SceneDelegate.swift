import UIKit
import UserNotifications

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    private var privacyCover: UIView?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession,
               options connectionOptions: UIScene.ConnectionOptions) {
        guard let windowScene = scene as? UIWindowScene else { return }
        let newWindow = UIWindow(windowScene: windowScene)
        newWindow.rootViewController = DashboardViewController()
        window = newWindow
        newWindow.makeKeyAndVisible()
        if let response = connectionOptions.notificationResponse,
           response.actionIdentifier == UNNotificationDefaultActionIdentifier {
            let request = response.notification.request
            let kind = request.content.userInfo["slai_kind"] as? String ?? ""
            PushNotifications.shared.receivedTap(kind, identifier: request.identifier)
        }
    }

    // Best-effort snapshot privacy. This does not suspend, reauthenticate or
    // reload the authenticated web session when the phone is unlocked.
    func sceneWillResignActive(_ scene: UIScene) {
        NativeCalls.shared.sceneInactive()
        guard let window = window, privacyCover == nil else { return }
        let cover = UIView(frame: window.bounds)
        cover.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        cover.backgroundColor = Brand.background
        cover.isAccessibilityElement = false
        cover.accessibilityElementsHidden = true
        let mark = UIImageView(image: UIImage(named: "AppMark"))
        mark.contentMode = .scaleAspectFit
        mark.layer.cornerRadius = 20
        mark.clipsToBounds = true
        mark.translatesAutoresizingMaskIntoConstraints = false
        cover.addSubview(mark)
        NSLayoutConstraint.activate([
            mark.widthAnchor.constraint(equalToConstant: 82),
            mark.heightAnchor.constraint(equalTo: mark.widthAnchor),
            mark.centerXAnchor.constraint(equalTo: cover.centerXAnchor),
            mark.centerYAnchor.constraint(equalTo: cover.centerYAnchor)
        ])
        window.addSubview(cover)
        privacyCover = cover
    }

    func sceneDidBecomeActive(_ scene: UIScene) {
        privacyCover?.removeFromSuperview()
        privacyCover = nil
        DispatchQueue.main.async { [weak self] in
            (self?.window?.rootViewController as? DashboardViewController)?.refreshIOSPush(renewToken: true)
            (self?.window?.rootViewController as? DashboardViewController)?.openPendingIOSNotification()
            NativeCalls.shared.sceneActive()
        }
    }
}
