import Foundation

@main
struct NavigationPolicyTests {
    static func main() {
        let allowed = [
            "https://exrid.ca/senior-living-ai-dashboard/",
            "https://exrid.ca/senior-living-ai-dashboard/#slai-1",
            "https://exrid.ca:443/senior-living-ai-login",
            "https://exrid.ca/senior-living-ai-login/?slai_auth=forgot",
            "https://exrid.ca/senior-living-ai-login/?slai_auth=reset",
            "https://exrid.ca/wp-login.php?action=logout&_wpnonce=fixture&redirect_to=https%3A%2F%2Fexrid.ca%2Fsenior-living-ai-login%2F"
        ]
        for item in allowed {
            precondition(AppSecurity.canNavigate(URL(string: item)), "Expected authorized route: \(item)")
        }
        let rejected = [
            "http://exrid.ca/senior-living-ai-dashboard/",
            "https://www.exrid.ca/senior-living-ai-dashboard/",
            "https://exrid.ca.evil.example/senior-living-ai-dashboard/",
            "https://exrid.ca@evil.example/senior-living-ai-dashboard/",
            "https://evil.example@exrid.ca/senior-living-ai-dashboard/",
            "https://exrid.ca:8443/senior-living-ai-dashboard/",
            "https://exrid.ca:0/senior-living-ai-dashboard/",
            "https://exrid.ca/wp-admin/",
            "https://exrid.ca/wp-login.php",
            "https://exrid.ca/wp-login.php?action=logout&action=login",
            "https://exrid.ca/wp-login.php?action=login",
            "https://exrid.ca/senior-living-ai-dashboard/evil",
            "https://exrid.ca/senior-living-ai-dashboard/../wp-admin/",
            "https://exrid.ca/%73enior-living-ai-dashboard/",
            "file:///private/data",
            "javascript:alert(1)", "tel:1234", "data:text/html,test",
            "https://evil.example/redirect"
        ]
        for item in rejected {
            precondition(!AppSecurity.canNavigate(URL(string: item)), "Expected blocked route: \(item)")
        }
        precondition(!AppSecurity.canNavigate(nil))
        precondition(AppSecurity.trustedOrigin(scheme: "https", host: "exrid.ca", port: 0))
        precondition(AppSecurity.trustedOrigin(scheme: "https", host: "EXRID.CA", port: 443))
        precondition(!AppSecurity.trustedOrigin(scheme: "https", host: "exrid.ca.evil.example", port: 443))
        precondition(!AppSecurity.trustedOrigin(scheme: "http", host: "exrid.ca", port: 80))
        precondition(!AppSecurity.trustedOrigin(scheme: "https", host: "exrid.ca", port: 8443))
        precondition(AppSecurity.canLoadSubframe(URL(string: "https://example.com/embed")))
        precondition(AppSecurity.canLoadSubframe(URL(string: "about:blank")))
        precondition(!AppSecurity.canLoadSubframe(URL(string: "http://example.com/embed")))
        precondition(!AppSecurity.canLoadSubframe(URL(string: "file:///private/data")))
        print("PASS: exact trusted app navigation, logout, origin and embedded-media policy")
    }
}
