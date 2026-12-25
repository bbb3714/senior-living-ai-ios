import UIKit
import WebKit

final class DashboardViewController: UIViewController, WKNavigationDelegate, WKUIDelegate {
    private var webView: WKWebView!
    private let launchPanel = LaunchPanel(frame: .zero)
    private var launchTimeout: Task<Void, Never>?
    private var openingNavigation: WKNavigation?
    private var awaitingLaunch = false
    private var didDisplayPage = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Brand.background
        // The cookie jar belongs to the installed app. No native credentials
        // are copied from Safari, Android, Keychain or the WordPress database.
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()
        configuration.applicationNameForUserAgent = "SeniorLivingAI-iOS/0.9.9"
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
        openDashboard()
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
        alert.addAction(UIAlertAction(title: signingOut ? "Sign out" : "OK", style: signingOut ? .destructive : .default) { _ in completionHandler(true) })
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
