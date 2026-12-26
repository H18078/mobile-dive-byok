import Foundation
import Security

/// An owner-supplied OpenAI-compatible server: its `…/v1` base, a model and a
/// key (BYOK). The destination, the model and the key stay together in one
/// device-only Keychain item. Nothing is sent anywhere else.
struct CustomAPI: Codable, Equatable, Sendable {
    let base: URL
    let model: String
    let key: String
    /// Whether the model counts positions in pixels of the picture. Off means
    /// thousandths from 0 to 1000.
    var pixels: Bool = true
    /// Optional JSON added to every request, such as `{"thinking":{"type":"disabled"}}`
    /// for DeepSeek, whose thinking mode is on by default.
    var extra: String?

    /// Normalise what the owner typed into the `…/v1` base every path hangs off.
    static func endpoint(_ input: String) -> URL? {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard var parts = URLComponents(string: text, encodingInvalidCharacters: false),
              let scheme = parts.scheme?.lowercased(), ["https", "http"].contains(scheme),
              let host = parts.host?.lowercased(), !host.isEmpty,
              parts.user == nil, parts.password == nil, parts.query == nil, parts.fragment == nil,
              (1...65535).contains(parts.port ?? 443) else { return nil }
        guard scheme == "https" || local(host) else { return nil }
        var path = parts.percentEncodedPath
        while path.hasSuffix("/") { path.removeLast() }
        if path.hasSuffix("/chat/completions") { path.removeLast("/chat/completions".count) }
        if !path.hasSuffix("/v1") { path += "/v1" }
        parts.percentEncodedPath = path
        return parts.url
    }

    /// Localhost, .local names and the usual private IPv4 ranges may use plain HTTP.
    private static func local(_ host: String) -> Bool {
        if host == "localhost" || host.hasSuffix(".local") { return true }
        let parts = host.split(separator: ".", omittingEmptySubsequences: false).map { UInt8($0) }
        guard parts.count == 4, parts.allSatisfy({ $0 != nil }) else { return false }
        let o = parts.map { $0! }
        guard o.map(String.init).joined(separator: ".") == host else { return false }
        return o[0] == 10 || o[0] == 127 || (o[0] == 192 && o[1] == 168) || (o[0] == 172 && (16...31).contains(o[1]))
    }

    /// The saved key only goes to the exact destination it was saved for.
    func key(for destination: URL?) -> String? {
        destination == base && !key.isEmpty ? key : nil
    }

    /// A router setup for the model this server runs.
    var setup: RouterSetup {
        RouterSetup(hands: RouterModel(id: model, name: model, maker: "Your API", pixels: pixels))
    }

    func request(_ path: String) -> URLRequest {
        var request = URLRequest(url: base.appending(path: path), timeoutInterval: 30)
        if !key.isEmpty { request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization") }
        return request
    }

    /// Extra request settings the owner typed, as JSON. Curly quotes are accepted.
    static func object(_ json: String?) -> [String: Any]? {
        let text = json?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !text.isEmpty else { return nil }
        let plain = text.replacingOccurrences(of: "[\u{201C}\u{201D}]", with: "\"", options: .regularExpression)
        return try? JSONSerialization.jsonObject(with: Data(plain.utf8)) as? [String: Any]
    }

    /// The call's request, cut down to the fields every OpenAI-compatible server knows.
    func completion(_ body: [String: Any]) throws -> URLRequest {
        var request = request("chat/completions")
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        var payload = body.filter { ["messages", "tools", "tool_choice", "temperature", "max_tokens"].contains($0.key) }
        for (key, value) in Self.object(extra) ?? [:] where !["messages", "tools", "stream", "model"].contains(key) {
            payload[key] = value
        }
        payload["model"] = model
        payload["stream"] = true
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)
        return request
    }

    /// The ids the server lists at `GET /v1/models`. Only the key is sent.
    static func models(base: URL, key: String) async throws -> [String] {
        var request = URLRequest(url: base.appending(path: "models"), timeoutInterval: 20)
        if !key.isEmpty { request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization") }
        let (data, response) = try await URLSession(configuration: .ephemeral).data(for: request, delegate: CustomEndpoint())
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw CustomAPIError(message: "HTTP \(status). Check the URL and the API key.") }
        let list = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["data"] as? [[String: Any]] ?? []
        return Array(Set(list.compactMap { $0["id"] as? String })).sorted()
    }

    // MARK: Keychain

    private static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: (Bundle.main.bundleIdentifier ?? "MobileDive") + ".customapi",
         kSecAttrAccount as String: "configuration"]
    }
    static func read() -> CustomAPI? {
        var query = query
        query[kSecReturnData as String] = true
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess, let data = item as? Data,
              let config = try? JSONDecoder().decode(Self.self, from: data),
              endpoint(config.base.absoluteString) == config.base else { return nil }
        return config
    }
    func save() throws {
        let fields: [String: Any] = [kSecValueData as String: try JSONEncoder().encode(self),
                                     kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly]
        var status = SecItemUpdate(Self.query as CFDictionary, fields as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(Self.query.merging(fields) { _, new in new } as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw CustomAPIError(message: "Unlock your phone to save the key.") }
    }
    static func clear() throws {
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw CustomAPIError(message: "Unlock your phone and try again.")
        }
    }
    static var saved: Bool { read() != nil }
}

struct CustomAPIError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

/// Neither the key nor a screenshot should follow a proxy redirect.
final class CustomEndpoint: NSObject, URLSessionTaskDelegate, Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}
