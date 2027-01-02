import AuthenticationServices
import MedicineCore
import SwiftUI

/// Hộp thoại Google bằng ASWebAuthenticationSession, không SDK. Không ghi log `code` hay token.
enum GoogleSignIn {
    static let failedText = tr("Chưa đăng nhập được bằng Google. Hãy thử lại.")
    static let notReadyText = tr("Đăng nhập bằng Google chưa sẵn sàng trên bản này.")
    /// Giá trị công khai, khai báo ở build setting `GOOGLE_CLIENT_ID` (AC-86); rỗng = chưa sẵn sàng.
    static let clientID = Bundle.main.object(forInfoDictionaryKey: "GoogleClientID") as? String ?? ""

    struct NotConfigured: Error {}

    static func credential(nonce: String, session: WebAuthenticationSession) async throws -> IdentityCredential {
        guard let oauth = GoogleOAuth(clientID: clientID, nonce: nonce, state: random(), verifier: random()) else { throw NotConfigured() }
        let url = try await session.authenticate(using: oauth.authorizationURL, callbackURLScheme: oauth.callbackScheme)
        switch oauth.callback(url) {
        case .cancelled: throw CancellationError()
        case .failed: throw URLError(.badServerResponse)
        case .code(let code):
            var request = URLRequest(url: GoogleOAuth.tokenURL, timeoutInterval: 15)
            request.httpMethod = "POST"
            request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            request.httpBody = oauth.tokenBody(code: code)
            let (data, response) = try await URLSession.shared.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200,
                  let token = (try JSONSerialization.jsonObject(with: data) as? [String: Any])?["id_token"] as? String,
                  let sub = GoogleOAuth.subject(ofIDToken: token) else { throw URLError(.badServerResponse) }
            return IdentityCredential(sub: sub, identityToken: token)
        }
    }

    /// 64 ký tự hex ngẫu nhiên (đủ độ dài cho `code_verifier` của PKCE).
    private static func random() -> String {
        (0..<32).map { _ in String(format: "%02x", UInt8.random(in: .min ... .max)) }.joined()
    }
}
