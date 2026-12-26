import UIKit
import WebKit

final class DashboardViewController: UIViewController, WKNavigationDelegate, WKUIDelegate {
    private var webView: WKWebView!
    private let launchPanel = LaunchPanel(frame: .zero)
    private var launchTimeout: Task<Void, Never>?
    private var openingNavigation: WKNavigation?
    private var awaitingLaunch = false
    private var didDisplayPage = false
    private var pushPageGeneration = 0
    private var pushContext = false
    private var pushCheckingContext = false
    private var pushSyncInFlight = false
    private var pushSyncAgain = false
    private var pushLastSync: Date?
    private var pushLastSucceeded = false
    private var pushTimer: Timer?
    private var routingPush = false

    private var isDashboardPage: Bool {
        guard let parts = AppSecurity.appComponents(webView?.url) else { return false }
        return [AppSecurity.dashboardPath, AppSecurity.dashboardPath + "/"].contains(parts.percentEncodedPath)
    }

    // No arbitrary script-message bridge: native controls the only JS entry
    // points, uses an isolated world and never reads WordPress credentials.
    private static let pushContextScript = """
        if (location.origin !== 'https://exrid.ca' ||
            location.pathname.replace(/\\/$/, '') !== '/senior-living-ai-dashboard') return false;
        const marker = document.querySelector('[data-slai-ios-push]');
        const settings = document.querySelector('[data-slai-ios-settings]');
        if (!marker || !settings) return false;
        settings.hidden = false;
        const old = document.querySelector('.slai-pwa-availability');
        if (old) old.textContent = 'iPhone message notifications use Apple notification settings. Native incoming calls will be added separately.';
        return true;
        """
    private static let pushSyncScript = """
        if (location.origin !== 'https://exrid.ca' ||
            location.pathname.replace(/\\/$/, '') !== '/senior-living-ai-dashboard') return 'unavailable';
        const marker = document.querySelector('[data-slai-ios-push]');
        const status = document.querySelector('[data-slai-ios-status]');
        if (!marker || !status) return 'unavailable';
        status.textContent = label;
        if (!token) return 'waiting';
        const url = new URL(marker.dataset.url, location.href);
        const route = '/slai/v1/ios-push/device';
        if (url.origin !== location.origin || url.username || url.password ||
            !(url.pathname === '/wp-json' + route ||
              (url.pathname === '/' && url.searchParams.get('rest_route') === route))) return 'unavailable';
        const controller = new AbortController();
        const timer = setTimeout(() => controller.abort(), 8000);
        try {
          const response = await fetch(url, {
            method: 'POST', credentials: 'same-origin', cache: 'no-store', redirect: 'error',
            headers: {'Content-Type': 'application/json', 'X-WP-Nonce': marker.dataset.nonce},
            body: JSON.stringify({token, enabled}), signal: controller.signal
          });
          const data = await response.json();
          if (!response.ok || data.registered !== enabled) throw Error('unavailable');
          status.textContent = enabled ? 'Notifications enabled on this iPhone.' : label;
          return 'ok';
        } catch (_) {
          status.textContent = enabled ? 'Notification connection pending. Reopen the app to retry.' : label;
          return 'retry';
        } finally { clearTimeout(timer); }
        """


    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Brand.background
        // The cookie jar belongs to the installed app. No native credentials
        // are copied from Safari, Android, Keychain or the WordPress database.
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()
        configuration.applicationNameForUserAgent = "SeniorLivingAI-iOS/0.9.10"
        configuration.allowsInlineMediaPlayback = true
        // Do not relax WebKit's gesture requirement to enable silent autoplay.
        configuration.mediaTypesRequiringUserActionForPlayback = .all
        // This main-frame-only visual hint merely hides the browser's optional
        // installation control. It conveys no identity or permission.
        let hideInstall = """
        (() => {
          if (location.origin !== 'https://exrid.ca') return;
          const path = location.pathname.replace(/\\/$/, '');
          if (path !== '/senior-living-ai-login' && path !== '/senior-living-ai-dashboard') return;
          const style = document.createElement('style');
          style.textContent = '[data-slai-install-control]{display:none!important}';
          document.head?.appendChild(style);
        })();
        """
        configuration.userContentController.addUserScript(WKUserScript(
            source: hideInstall, injectionTime: .atDocumentEnd, forMainFrameOnly: true))

        let web = WKWebView(frame: .zero, configuration: configuration)
        webView = web
        web.navigationDelegate = self
        web.uiDelegate = self
        web.allowsBackForwardNavigationGestures = false
        web.allowsLinkPreview = false
        web.scrollView.contentInsetAdjustmentBehavior = .never
        web.isOpaque = false
        web.backgroundColor = Brand.background
        web.scrollView.backgroundColor = Brand.background
        web.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(web)
        NSLayoutConstraint.activate([
            web.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            web.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),
            web.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            web.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor)
        ])

        launchPanel.translatesAutoresizingMaskIntoConstraints = false
        launchPanel.onRetry = { [weak self] in self?.openDashboard() }
        view.addSubview(launchPanel)
        NSLayoutConstraint.activate([
            launchPanel.topAnchor.constraint(equalTo: view.topAnchor),
            launchPanel.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            launchPanel.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            launchPanel.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])
        PushNotifications.shared.dashboard = self
        pushTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refreshIOSPush() }
        }
        openDashboard()
    }

    func refreshIOSPush(renewToken: Bool = false) {
        guard isViewLoaded, didDisplayPage, isDashboardPage, !webView.isLoading,
              UIApplication.shared.applicationState == .active, !pushCheckingContext else { return }
        pushCheckingContext = true
        let generation = pushPageGeneration
        webView.callAsyncJavaScript(Self.pushContextScript, arguments: [:], in: nil, in: .defaultClient) { [weak self] result in
            guard let self = self, generation == self.pushPageGeneration else { return }
            self.pushCheckingContext = false
            guard self.isDashboardPage, case .success(let value) = result, (value as? Bool) == true else { self.pushContext = false; return }
            self.pushContext = true
            PushNotifications.shared.refresh(askPermission: true, renewToken: renewToken)
            self.syncIOSPush(force: renewToken)
        }
    }

    func syncIOSPush(force: Bool = false) {
        guard pushContext, isDashboardPage, !webView.isLoading,
              UIApplication.shared.applicationState == .active else { return }
        if pushSyncInFlight { if force { pushSyncAgain = true }; return }
        if !force, let last = pushLastSync, Date().timeIntervalSince(last) < (pushLastSucceeded ? 300 : 45) { return }
        let push = PushNotifications.shared
        let label: String
        #if DEBUG
        label = "Apple notifications require the TestFlight build."
        #else
        if push.authorization == .denied { label = "Notifications are off. Use Manage iPhone notifications to enable them." }
        else if push.authorization == .notDetermined { label = "Allow notifications when iPhone asks." }
        else if push.registrationFailed { label = "Apple registration unavailable. Reopen the app to retry." }
        else { label = "Connecting to Apple notifications…" }
        #endif
        let generation = pushPageGeneration
        pushSyncInFlight = true
        pushLastSync = Date()
        let usableToken = push.authorization == .notDetermined ? "" : (push.token ?? "")
        webView.callAsyncJavaScript(Self.pushSyncScript,
            arguments: ["token": usableToken, "enabled": push.enabled, "label": label],
            in: nil, in: .defaultClient) { [weak self] result in
                guard let self = self else { return }
                if generation == self.pushPageGeneration, case .success(let value) = result { self.pushLastSucceeded = (value as? String) == "ok" } else { self.pushLastSucceeded = false }
                self.pushSyncInFlight = false
                let again = self.pushSyncAgain || generation != self.pushPageGeneration
                self.pushSyncAgain = false
                if again { self.syncIOSPush(force: true) }
            }
    }

    func openPendingIOSNotification() {
        guard isViewLoaded, didDisplayPage, isDashboardPage, !webView.isLoading, !routingPush,
              UIApplication.shared.applicationState == .active, let kind = PushNotifications.shared.pendingKind else { return }
        // Only a fixed local category is routed; the dashboard still authenticates
        // and loads current authorized conversations. Never replay POST or navigate
        // to a payload URL. If another dialog/call is active, keep that UI intact.
        let script = """
            if (location.origin !== 'https://exrid.ca' ||
                location.pathname.replace(/\\/$/, '') !== '/senior-living-ai-dashboard') return false;
            if (document.querySelector('dialog[open]')) return false;
            if (!['message', 'residence_message'].includes(kind)) return false;
            // Fixed in-page route already used by the authenticated dashboard.
            location.hash = '#slai-push-' + kind;
            return true;
            """
        routingPush = true
        PushNotifications.shared.pendingKind = nil
        webView.callAsyncJavaScript(script, arguments: ["kind": kind], in: nil, in: .defaultClient) { [weak self] _ in
            guard let self = self else { return }
            self.routingPush = false
            self.openPendingIOSNotification()
        }
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        pushPageGeneration += 1
        pushContext = false
        pushCheckingContext = false
        pushLastSync = nil
        pushLastSucceeded = false
    }

    // Retry always issues a known safe GET. Never reload a submitted form.
    private func openDashboard() {
        launchTimeout?.cancel()
        awaitingLaunch = true
        didDisplayPage = false
        webView.stopLoading()
        launchPanel.loading()
        webView.accessibilityElementsHidden = true
        var request = URLRequest(url: AppSecurity.dashboardURL,
                                 cachePolicy: .reloadIgnoringLocalCacheData,
                                 timeoutInterval: 30)
        request.httpMethod = "GET"
        openingNavigation = webView.load(request)
        launchTimeout = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 30_000_000_000)
            guard !Task.isCancelled, let self = self, self.awaitingLaunch else { return }
            self.showFailure("Check your internet connection and try again.")
            self.webView.stopLoading()
        }
    }

    private func showFailure(_ message: String) {
        launchTimeout?.cancel()
        launchTimeout = nil
        awaitingLaunch = false
        openingNavigation = nil
        launchPanel.failed(message)
        webView.accessibilityElementsHidden = true
    }

    private func showPage() {
        launchTimeout?.cancel()
        launchTimeout = nil
        awaitingLaunch = false
        openingNavigation = nil
        didDisplayPage = true
        launchPanel.isHidden = true
        webView.accessibilityElementsHidden = false
    }

    private func rejectNavigation() {
        if awaitingLaunch {
            showFailure("The secure dashboard could not be opened. Please try again or contact your residence.")
        } else if didDisplayPage && launchPanel.isHidden && presentedViewController == nil {
            let alert = UIAlertController(title: "Link unavailable",
                                          message: "This link cannot be opened in Senior Living AI.",
                                          preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "OK", style: .default))
            present(alert, animated: true)
        }
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        // Embedded HTTPS media is supported, but only known app pages and
        // WordPress logout may become the main document. No arbitrary schemes.
        if let frame = action.targetFrame, !frame.isMainFrame {
            decisionHandler(AppSecurity.canLoadSubframe(action.request.url) ? .allow : .cancel)
            return
        }
        if action.request.url?.absoluteString == "slai-ios-settings://notifications",
           action.navigationType == .linkActivated, action.sourceFrame.isMainFrame,
           isDashboardPage, AppSecurity.isAppPage(action.sourceFrame.request.url), pushContext {
            decisionHandler(.cancel)
            if let settings = URL(string: UIApplication.openNotificationSettingsURLString) {
                UIApplication.shared.open(settings)
            }
            return
        }
        guard AppSecurity.canNavigate(action.request.url) else {
            decisionHandler(.cancel)
            rejectNavigation()
            return
        }
        if action.targetFrame == nil {
            // A same-origin GET target=_blank link stays in the installed app.
            // Never replay a POST or create a second unrestricted WebView.
            decisionHandler(.cancel)
            if action.request.httpMethod == "GET" && action.sourceFrame.isMainFrame &&
                AppSecurity.isAppPage(action.sourceFrame.request.url) {
                webView.load(action.request)
            } else {
                rejectNavigation()
            }
            return
        }
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse,
                 decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        guard response.isForMainFrame else {
            decisionHandler(AppSecurity.canLoadSubframe(response.response.url) ? .allow : .cancel)
            return
        }
        guard AppSecurity.canNavigate(response.response.url), response.canShowMIMEType else {
            decisionHandler(.cancel)
            rejectNavigation()
            return
        }
        // Allow normal application errors (invalid password, expired form)
        // rendered by WordPress; server errors use a clean recovery panel.
        if let http = response.response as? HTTPURLResponse, http.statusCode >= 500 {
            decisionHandler(.cancel)
            showFailure("The service is temporarily unavailable. Please try again shortly.")
            return
        }
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard AppSecurity.isAppPage(webView.url) else { return }
        // Ignore late completion after an explicit failure, until a retry.
        if awaitingLaunch || launchPanel.isHidden { showPage() }
        refreshIOSPush(renewToken: true)
        openPendingIOSNotification()
    }

    private func navigationFailed(_ navigation: WKNavigation?, error: Error) {
        let ns = error as NSError
        if ns.domain == NSURLErrorDomain && ns.code == NSURLErrorCancelled { return }
        if awaitingLaunch, let opening = openingNavigation,
           let navigation = navigation, opening !== navigation { return }
        if awaitingLaunch || launchPanel.isHidden {
            showFailure("Check your internet connection and try again.")
        }
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        navigationFailed(navigation, error: error)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        navigationFailed(navigation, error: error)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        showFailure("The dashboard needs to reopen. Your account stays protected.")
    }

    // The operating system and WebKit prompt the user. No automatic grants.
    // Embedded third-party content may never activate the microphone/camera.
    func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin,
                 initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType,
                 decisionHandler: @escaping (WKPermissionDecision) -> Void) {
        let trusted = frame.isMainFrame && AppSecurity.isAppPage(frame.request.url) &&
            AppSecurity.trustedOrigin(scheme: origin.protocol, host: origin.host, port: origin.port)
        decisionHandler(trusted ? .prompt : .deny)
    }

    private func canPresentDialog(_ frame: WKFrameInfo) -> Bool {
        frame.isMainFrame && AppSecurity.isAppPage(frame.request.url) &&
            view.window != nil && presentedViewController == nil
    }

    // WKWebView requires an explicit delegate for JavaScript confirm/alert.
    // This preserves the existing logout confirmation and dashboard actions.
    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
        guard canPresentDialog(frame) else { completionHandler(); return }
        let alert = UIAlertController(title: "Senior Living AI", message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default) { _ in completionHandler() })
        present(alert, animated: true)
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
        guard canPresentDialog(frame) else { completionHandler(false); return }
        let signingOut = message == "Are you sure you want to sign out?"
        let alert = UIAlertController(title: signingOut ? "Sign out?" : "Senior Living AI",
                                      message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: signingOut ? "Stay signed in" : "Cancel", style: .cancel) { _ in completionHandler(false) })
        alert.addAction(UIAlertAction(title: signingOut ? "Sign out" : "OK", style: signingOut ? .destructive : .default) { _ in
            if signingOut { PushNotifications.shared.signedOut() }
            completionHandler(true)
        })
        present(alert, animated: true)
    }

    func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String,
                 defaultText: String?, initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping (String?) -> Void) {
        guard canPresentDialog(frame) else { completionHandler(nil); return }
        let alert = UIAlertController(title: "Senior Living AI", message: prompt, preferredStyle: .alert)
        alert.addTextField { $0.text = defaultText }
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in completionHandler(nil) })
        alert.addAction(UIAlertAction(title: "OK", style: .default) { [weak alert] _ in
            completionHandler(alert?.textFields?.first?.text)
        })
        present(alert, animated: true)
    }
}
