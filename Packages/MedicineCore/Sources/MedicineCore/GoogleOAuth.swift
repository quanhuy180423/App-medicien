import CryptoKit
import Foundation

/// OAuth "authorization code + PKCE" cho client iOS của Google (không có client secret, AC-86). Phần thuần: không gọi mạng.
public struct GoogleOAuth: Sendable {
    public static let tokenURL = URL(string: "https://oauth2.googleapis.com/token")!
    private static let clientSuffix = ".apps.googleusercontent.com"

    public let clientID: String
    public let state: String
    public let verifier: String
    public let authorizationURL: URL
    /// Scheme redirect của client iOS = client ID đảo ngược.
    public let callbackScheme: String
    private var redirectURI: String { callbackScheme + ":/oauth2redirect" }

    /// nil khi client ID chưa cấu hình hoặc không đúng dạng client ID Google.
    public init?(clientID: String, nonce: String, state: String, verifier: String) {
        guard clientID.hasSuffix(Self.clientSuffix), clientID.count > Self.clientSuffix.count else { return nil }
        self.clientID = clientID
        self.state = state
        self.verifier = verifier
        callbackScheme = "com.googleusercontent.apps." + clientID.dropLast(Self.clientSuffix.count)
        var url = URLComponents(string: "https://accounts.google.com/o/oauth2/v2/auth")!
        url.queryItems = [
            .init(name: "client_id", value: clientID),
            .init(name: "redirect_uri", value: callbackScheme + ":/oauth2redirect"),
            .init(name: "response_type", value: "code"),
            .init(name: "scope", value: "openid"),
            .init(name: "code_challenge", value: Self.challenge(verifier)),
            .init(name: "code_challenge_method", value: "S256"),
            .init(name: "state", value: state),
            .init(name: "nonce", value: nonce),
            .init(name: "prompt", value: "select_account"),
        ]
        authorizationURL = url.url!
    }

    public enum Callback: Equatable, Sendable { case code(String), cancelled, failed }

    /// Đọc URL quay về. `state` lệch thì bỏ, kể cả khi có `code`.
    public func callback(_ url: URL) -> Callback {
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ name: String) -> String? { items.first { $0.name == name }?.value }
        guard value("state") == state else { return .failed }
        if let error = value("error") { return error == "access_denied" ? .cancelled : .failed }
        guard let code = value("code"), !code.isEmpty else { return .failed }
        return .code(code)
    }

    /// Thân `application/x-www-form-urlencoded` đổi `code` lấy ID token.
    public func tokenBody(code: String) -> Data {
        let unreserved = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        let fields = [("client_id", clientID), ("code", code), ("code_verifier", verifier),
                      ("grant_type", "authorization_code"), ("redirect_uri", redirectURI)]
        return Data(fields.map { "\($0.0)=\($0.1.addingPercentEncoding(withAllowedCharacters: unreserved) ?? "")" }.joined(separator: "&").utf8)
    }

    public static func challenge(_ verifier: String) -> String {
        Data(SHA256.hash(data: Data(verifier.utf8))).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }

    /// `sub` trong ID token, chỉ để gắn máy. Chữ ký, `aud`, hạn, nonce do backend kiểm.
    public static func subject(ofIDToken token: String) -> String? {
        let parts = token.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3 else { return nil }
        var payload = parts[1].replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        payload += String(repeating: "=", count: (4 - payload.count % 4) % 4)
        guard let data = Data(base64Encoded: payload),
              let claims = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let sub = claims["sub"] as? String, !sub.isEmpty else { return nil }
        return sub
    }
}
