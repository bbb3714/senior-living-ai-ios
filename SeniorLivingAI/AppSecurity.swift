import Foundation

/// The WebView is not a general-purpose browser. The WordPress server remains
/// authoritative for sessions, roles, relationships and all application data.
enum AppSecurity {
    static let host = "exrid.ca"
    static let dashboardURL = URL(string: "https://exrid.ca/senior-living-ai-dashboard/")!
    static let loginPath = "/senior-living-ai-login"
    static let dashboardPath = "/senior-living-ai-dashboard"

    static func trustedOrigin(scheme: String, host: String, port: Int) -> Bool {
        scheme.lowercased() == "https" && host.lowercased() == Self.host &&
            (port == 0 || port == 443)
    }

    static func appComponents(_ url: URL?) -> URLComponents? {
        guard let url = url,
              let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              trustedOrigin(scheme: parts.scheme ?? "", host: parts.host ?? "", port: parts.port ?? 443),
              (parts.port == nil || parts.port == 443),
              parts.user == nil, parts.password == nil else { return nil }
        return parts
    }

    static func isAppPage(_ url: URL?) -> Bool {
        guard let parts = appComponents(url) else { return false }
        let path = parts.percentEncodedPath
        return [loginPath, loginPath + "/", dashboardPath, dashboardPath + "/"].contains(path)
    }

    static func canNavigate(_ url: URL?) -> Bool {
        if isAppPage(url) { return true }
        guard let parts = appComponents(url), parts.percentEncodedPath == "/wp-login.php" else {
            return false
        }
        // WordPress's existing nonce-protected sign-out is intentionally the
        // only top-level route outside the two configured app pages.
        let actions = (parts.queryItems ?? []).filter { $0.name == "action" }
        return actions.count == 1 && actions.first?.value == "logout"
    }

    static func canLoadSubframe(_ url: URL?) -> Bool {
        guard let url = url, let scheme = url.scheme?.lowercased() else { return false }
        // Permit ordinary HTTPS embeds and local media frames; no external
        // top-level navigation or capture privileges follow from this.
        return scheme == "https" || scheme == "blob" || scheme == "data" ||
            url.absoluteString == "about:blank" || url.absoluteString == "about:srcdoc"
    }
}
