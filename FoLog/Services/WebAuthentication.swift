import AuthenticationServices
import CryptoKit
import UIKit

enum WebAuthenticationError: LocalizedError {
    case invalidCallback, expired, wrongAccount, unavailable
    var errorDescription: String? {
        switch self {
        case .invalidCallback: String(localized: "Couldn't verify sign-in. Please try again.")
        case .expired: String(localized: "Sign-in timed out. Please try again.")
        case .wrongAccount: String(localized: "Verify with the same account you're signed into.")
        case .unavailable: String(localized: "Couldn't open the sign-in screen. Please try again.")
        }
    }
}

// Each login has a new private key. Only this app instance can decrypt the
// callback; access and refresh tokens never appear in plaintext in a URL.
struct WebAuthenticationChallenge {
    static let callbackScheme = "folog"
    static let info = Data("FoLog web auth v1".utf8)
    let privateKey: P256.KeyAgreement.PrivateKey
    let state: String
    let createdAt: Date
    init(privateKey: P256.KeyAgreement.PrivateKey = .init(), state: String = UUID().uuidString + UUID().uuidString, createdAt: Date = .now) {
        self.privateKey = privateKey; self.state = state; self.createdAt = createdAt
    }

    func url(base: URL, reauthenticating: Bool, language: String = AppLanguage.currentCode) throws -> URL {
        guard base.scheme == "https", base.user == nil, base.password == nil,
              base.query == nil, base.fragment == nil else { throw WebAuthenticationError.unavailable }
        var parts = URLComponents(url: base, resolvingAgainstBaseURL: false)!
        parts.queryItems = [
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "key", value: privateKey.publicKey.x963Representation.base64URL),
            URLQueryItem(name: "mode", value: reauthenticating ? "reauth" : "signin"),
            URLQueryItem(name: "lang", value: language == "ja" ? "ja" : "en")
        ]
        guard let url = parts.url else { throw WebAuthenticationError.unavailable }
        return url
    }

    func decrypt(_ callback: URL, now: Date = .now) throws -> Data {
        guard now.timeIntervalSince(createdAt) >= 0, now.timeIntervalSince(createdAt) <= 600 else { throw WebAuthenticationError.expired }
        guard let parts = URLComponents(url: callback, resolvingAgainstBaseURL: false),
              parts.scheme == Self.callbackScheme, parts.host == "auth", parts.path == "/callback",
              parts.user == nil, parts.password == nil, parts.port == nil,
              parts.queryItems == [URLQueryItem(name: "state", value: state)],
              let fragment = parts.fragment, fragment.count <= 32_768,
              let data = Data(base64URL: fragment) else { throw WebAuthenticationError.invalidCallback }
        struct Envelope: Decodable { let key: String; let box: String }
        do {
            let envelope = try JSONDecoder().decode(Envelope.self, from: data)
            guard let peerData = Data(base64URL: envelope.key), let boxData = Data(base64URL: envelope.box) else { throw WebAuthenticationError.invalidCallback }
            let peer = try P256.KeyAgreement.PublicKey(x963Representation: peerData)
            let secret = try privateKey.sharedSecretFromKeyAgreement(with: peer)
            let key = secret.hkdfDerivedSymmetricKey(using: SHA256.self, salt: Data(state.utf8), sharedInfo: Self.info, outputByteCount: 32)
            return try AES.GCM.open(AES.GCM.SealedBox(combined: boxData), using: key, authenticating: Data(state.utf8))
        } catch { throw WebAuthenticationError.invalidCallback }
    }
}

extension Data {
    var base64URL: String { base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "") }
    init?(base64URL: String) {
        guard !base64URL.isEmpty, base64URL.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }) else { return nil }
        let value = base64URL.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        self.init(base64Encoded: value + String(repeating: "=", count: (4 - value.count % 4) % 4))
    }
}

@MainActor final class WebAuthentication: NSObject, ASWebAuthenticationPresentationContextProviding {
    private var session: ASWebAuthenticationSession?
    private var anchor: ASPresentationAnchor?
    private var pendingChallenge: WebAuthenticationChallenge?
    private var continuation: CheckedContinuation<URL, Error>?
    private var timeout: Task<Void, Never>?

    func signIn(at base: URL, reauthenticating: Bool = false) async throws -> Data {
        guard session == nil else { throw WebAuthenticationError.unavailable }
        let challenge = WebAuthenticationChallenge()
        pendingChallenge = challenge
        let url = try challenge.url(base: base, reauthenticating: reauthenticating)
        guard let window = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
            .filter({ $0.activationState == .foregroundActive }).flatMap(\.windows).first(where: \.isKeyWindow) else { throw WebAuthenticationError.unavailable }
        anchor = window
        defer { timeout?.cancel(); timeout = nil; session?.cancel(); session = nil; anchor = nil; pendingChallenge = nil }
        let callback: URL = try await withCheckedThrowingContinuation { continuation in
            self.continuation = continuation
            let session = ASWebAuthenticationSession(url: url, callbackURLScheme: WebAuthenticationChallenge.callbackScheme) { url, error in
                Task { @MainActor in self.finish(url: url, error: error) }
            }
            session.presentationContextProvider = self
            session.prefersEphemeralWebBrowserSession = true
            self.session = session
            if !session.start() { finish(url: nil, error: WebAuthenticationError.unavailable) }
            timeout = Task {
                do { try await Task.sleep(for: .seconds(600)) } catch { return }
                self.finish(url: nil, error: WebAuthenticationError.expired)
            }
        }
        return try challenge.decrypt(callback)
    }

    // An email confirmation may open Safari instead of the original auth sheet.
    // Accept only the pending attempt, and consume its continuation exactly once.
    func handleCallback(_ url: URL) -> Bool {
        guard continuation != nil, let challenge = pendingChallenge,
              (try? challenge.decrypt(url)) != nil else { return false }
        finish(url: url, error: nil)
        return true
    }
    private func finish(url: URL?, error: Error?) {
        guard let continuation else { return }
        self.continuation = nil
        if let error { continuation.resume(throwing: error) }
        else if let url { continuation.resume(returning: url) }
        else { continuation.resume(throwing: WebAuthenticationError.invalidCallback) }
    }

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor { anchor ?? ASPresentationAnchor() }
}
