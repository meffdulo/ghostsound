import AuthenticationServices
import CryptoKit
import Combine
import Security
import UIKit

private struct Credentials: Codable {
    let access: String
    let refresh: String
    let expires: Date
}
private enum Vault {
    static let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "com.ghostsound.app.oauth", kSecAttrAccount as String: "session"]
    static func load() -> Credentials? {
        var q = query
        q[kSecReturnData as String] = true
        var item: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &item) == errSecSuccess, let d = item as? Data else { return nil }
        return try? JSONDecoder().decode(Credentials.self, from: d)
    }
    static func save(_ value: Credentials?) throws {
        guard let value else {
            let status = SecItemDelete(query as CFDictionary)
            guard status == errSecSuccess || status == errSecItemNotFound else { throw ClientError.message("Cannot clear Keychain.") }
            return
        }
        let attrs = [kSecValueData as String: try JSONEncoder().encode(value), kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly] as [String: Any]
        var status = SecItemUpdate(query as CFDictionary, attrs as CFDictionary)
        if status == errSecItemNotFound { status = SecItemAdd(query.merging(attrs) { $1 } as CFDictionary, nil) }
        guard status == errSecSuccess else { throw ClientError.message("Cannot store session in Keychain.") }
    }
}

@MainActor final class Session: NSObject, ObservableObject, ASWebAuthenticationPresentationContextProviding {
    static let redirect = "ghostsound://oauth/callback"
    private let client = Bundle.main.object(forInfoDictionaryKey: "SCClientID") as? String ?? ""
    private let broker = URL(string: Bundle.main.object(forInfoDictionaryKey: "SCTokenBroker") as? String ?? "")
    private var credentials = Vault.load()
    private var refreshTask: Task<Credentials, Error>?
    private var generation = UUID()
    private var browser: ASWebAuthenticationSession?
    @Published private(set) var connected = Vault.load() != nil
    var configured: Bool { !client.isEmpty && broker?.scheme == "https" && broker?.host != nil }

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first ?? ASPresentationAnchor()
    }

    private func random() throws -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else { throw ClientError.message("Secure random generator unavailable.") }
        return Data(bytes).base64URL
    }

    func login() async throws {
        guard configured, browser == nil else { throw ClientError.message("Configure the SoundCloud client and HTTPS token broker first.") }
        let verifier = try random(), state = try random()
        var parts = URLComponents(string: "https://secure.soundcloud.com/authorize")!
        parts.queryItems = ["client_id": client, "redirect_uri": Self.redirect, "response_type": "code", "state": state,
                            "code_challenge_method": "S256", "code_challenge": Data(SHA256.hash(data: Data(verifier.utf8))).base64URL].map(URLQueryItem.init)
        defer { browser = nil }
        let result: URL = try await withCheckedThrowingContinuation { continuation in
            let session = ASWebAuthenticationSession(url: parts.url!, callbackURLScheme: "ghostsound") { url, error in
                if let url { continuation.resume(returning: url) } else { continuation.resume(throwing: error ?? CancellationError()) }
            }
            browser = session
            session.presentationContextProvider = self
            if !session.start() { continuation.resume(throwing: ClientError.message("Cannot open system login.")) }
        }
        let items = URLComponents(url: result, resolvingAgainstBaseURL: false)?.queryItems ?? []
        guard result.host == "oauth", result.path == "/callback", items.first(where: { $0.name == "state" })?.value == state,
              let code = items.first(where: { $0.name == "code" })?.value else { throw ClientError.message("SoundCloud sign-in was declined or expired.") }
        try install(try await exchange(["grant_type": "authorization_code", "code": code, "code_verifier": verifier]))
    }

    private func exchange(_ payload: [String: String]) async throws -> Credentials {
        guard configured, let broker else { throw ClientError.message("Token broker is unavailable.") }
        var request = URLRequest(url: broker)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(payload)
        let (data, response) = try await URLSession(configuration: .ephemeral, delegate: NoRedirect(), delegateQueue: nil).data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else { throw ClientError.message("Token exchange failed. Reconnect in Profile.") }
        struct Reply: Decodable { let access_token: String; let refresh_token: String; let expires_in: Double }
        let reply = try JSONDecoder().decode(Reply.self, from: data)
        return Credentials(access: reply.access_token, refresh: reply.refresh_token, expires: Date().addingTimeInterval(reply.expires_in))
    }

    private func install(_ fresh: Credentials) throws {
        try Vault.save(fresh)
        credentials = fresh
        connected = true
    }
    func token(rejected: String? = nil) async throws -> String {
        guard let credentials else { throw ClientError.message("Connect SoundCloud in Profile.") }
        if credentials.expires.timeIntervalSinceNow > 60 && credentials.access != rejected { return credentials.access }
        if let refreshTask { return try await refreshTask.value.access }
        let current = generation
        let task = Task {
            let fresh = try await exchange(["grant_type": "refresh_token", "refresh_token": credentials.refresh])
            guard generation == current else { throw CancellationError() }
            try install(fresh)
            return fresh
        }
        refreshTask = task
        defer { if current == generation { refreshTask = nil } }
        return try await task.value.access
    }
    func logout() throws {
        try Vault.save(nil)
        generation = UUID()
        refreshTask?.cancel()
        refreshTask = nil
        credentials = nil
        connected = false
    }
}
private extension Data {
    var base64URL: String { base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "") }
}
final class NoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) { completionHandler(nil) }
}
