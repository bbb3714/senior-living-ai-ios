import Foundation
import Security

/// A revocable *call-only* credential, not a WordPress login. Accessible when
/// locked after first unlock, never synchronized to iCloud or backed up.
struct VoIPCredentials: Codable, Equatable {
    let binding: String
    let secret: String
    let token: String

    private static let service = "com.seniorlivingai.app.voip"
    private static let account = "device-binding"
    private static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }
    static func load() -> Self? {
        var q = query
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return nil }
        return try? JSONDecoder().decode(Self.self, from: data)
    }
    @discardableResult func save() -> Bool {
        guard let data = try? JSONEncoder().encode(self) else { return false }
        let changes: [String: Any] = [kSecValueData as String: data,
                                      kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        let result = SecItemUpdate(Self.query as CFDictionary, changes as CFDictionary)
        if result == errSecSuccess { return true }
        guard result == errSecItemNotFound else { return false }
        var q = Self.query
        for (key, value) in changes { q[key] = value }
        return SecItemAdd(q as CFDictionary, nil) == errSecSuccess
    }
    static func clear() { SecItemDelete(query as CFDictionary) }
    static func newSecret() -> String? {
        var data = Data(count: 32)
        let result = data.withUnsafeMutableBytes { ptr -> OSStatus in
            guard let address = ptr.baseAddress else { return errSecParam }
            return SecRandomCopyBytes(kSecRandomDefault, 32, address)
        }
        guard result == errSecSuccess else { return nil }
        return data.map { String(format: "%02x", $0) }.joined()
    }
}

final class VoIPNoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) { completionHandler(nil) }
}

/// Native signaling is limited to the fixed HTTPS endpoint; no browser cookies,
/// redirects, request URLs from pushes, or reusable WordPress session tokens.
enum VoIPAPI {
    static let endpoint = URL(string: "https://exrid.ca/wp-json/slai/v1/ios-call/operate")!
    static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.httpCookieStorage = nil
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.timeoutIntervalForRequest = 5
        config.timeoutIntervalForResource = 7
        return URLSession(configuration: config, delegate: VoIPNoRedirect(), delegateQueue: nil)
    }()
    enum Failure: Error { case rejected(Int), invalid }
    static func request(_ action: String, credential: VoIPCredentials, id: String = "",
                        uuid: UUID? = nil, after: Int = 0,
                        signals: [[String: Any]]? = nil) async throws -> [String: Any] {
        var body: [String: Any] = ["action": action, "binding": credential.binding, "secret": credential.secret]
        if action != "revoke" {
            guard let uuid = uuid else { throw Failure.invalid }
            body["id"] = id; body["uuid"] = uuid.uuidString.lowercased(); body["after"] = after
            if let signals = signals { body["signals"] = signals }
        }
        var req = URLRequest(url: endpoint)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("no-store", forHTTPHeaderField: "Cache-Control")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse else { throw Failure.invalid }
        guard http.statusCode == 200 else { throw Failure.rejected(http.statusCode) }
        guard data.count <= 500_000,
              let object = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              object["ok"] as? Bool == true else { throw Failure.invalid }
        return object
    }
}
