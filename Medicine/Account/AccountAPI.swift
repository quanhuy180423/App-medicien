import Foundation
import MedicineCore

/// Máy chủ: Debug chỉ HTTP tới localhost, Release chỉ HTTPS (AC-41).
enum AccountConfig {
    #if DEBUG
    static let baseURL = URL(string: "http://127.0.0.1:8080")!
    #else
    // ponytail: tên miền giữ chỗ; thay bằng máy chủ thật khi triển khai (chỉ https).
    static let baseURL = URL(string: "https://api.medicine.example")!
    #endif
}

struct SessionInfo {
    let token: String
    let expiresAt: Date
    let accountID: String?
}

/// Client gọi login/me/logout và đăng nhập Email/Google. App chỉ dựa vào mã HTTP và `error.code`, không dựa vào `message`.
enum AccountAPI {
    enum Failure: Error { case unreachable, status(Int, code: String?, retryAfter: Int?), badResponse }

    /// Hạn chờ của các lệnh đăng nhập GĐ3 (design.md: khoảng 15 giây rồi coi như mất kết nối).
    private static let authTimeout: TimeInterval = 15

    static func login(identityToken: String, nonce: String) async throws -> SessionInfo {
        try await tokenExchange("v1/auth/apple", identityToken: identityToken, nonce: nonce, timeout: 10)
    }

    /// Google: cùng dạng với Apple (AC-66).
    static func loginGoogle(identityToken: String, nonce: String) async throws -> SessionInfo {
        try await tokenExchange("v1/auth/google", identityToken: identityToken, nonce: nonce, timeout: authTimeout)
    }

    /// Gửi mã OTP tới email (chưa chuẩn hoá cũng được, backend chuẩn hoá lại); 200 là đã gửi, không có dữ liệu trả về.
    static func requestEmailCode(email: String) async throws {
        let body = try JSONSerialization.data(withJSONObject: ["email": email])
        _ = try await send("v1/auth/email/request", token: nil, body: body, timeout: authTimeout)
    }

    /// `code` phải là chuỗi đúng 6 chữ số (backend trả 400 nếu không).
    static func verifyEmailCode(email: String, code: String) async throws -> SessionInfo {
        let body = try JSONSerialization.data(withJSONObject: ["email": email, "code": code])
        return try session(from: try await send("v1/auth/email/verify", token: nil, body: body, timeout: authTimeout))
    }

    /// Ánh xạ lỗi gọi API sang kết quả nghiệp vụ (MedicineCore, có test).
    static func failure(of error: Error) -> AuthFailure {
        guard case Failure.status(let status, let code, let retryAfter) = error else { return .unavailable }
        return .classify(status: status, code: code, retryAfter: retryAfter)
    }

    private static func tokenExchange(_ path: String, identityToken: String, nonce: String, timeout: TimeInterval) async throws -> SessionInfo {
        let body = try JSONSerialization.data(withJSONObject: ["identity_token": identityToken, "nonce": nonce])
        return try session(from: try await send(path, token: nil, body: body, timeout: timeout))
    }

    private static func session(from json: [String: Any]) throws -> SessionInfo {
        guard let token = json["session_token"] as? String, let exp = date(json["expires_at"]) else { throw Failure.badResponse }
        return SessionInfo(token: token, expiresAt: exp, accountID: json["account_id"] as? String)
    }

    /// Hạn của phiên đang dùng; 401 `session_expired`/`unauthorized` ném `.status(401, ...)`.
    static func me(token: String) async throws -> Date {
        let json = try await send("v1/me", token: token, body: nil, method: "GET")
        guard let exp = date(json["expires_at"]) else { throw Failure.badResponse }
        return exp
    }

    /// Xoá tài khoản (AC-93..97). Chỉ coi là xong khi server trả đúng `status: ok`.
    static func deleteAccount(token: String) async throws {
        let json = try await send("v1/me", token: token, body: nil, method: "DELETE", timeout: authTimeout)
        guard json["status"] as? String == "ok" else { throw Failure.badResponse }
    }

    /// Nỗ lực tốt nhất: ngoại tuyến hay lỗi đều bỏ qua, không thử lại (AC-22).
    static func logout(token: String) async {
        _ = try? await send("v1/auth/logout", token: token, body: nil, timeout: 5)
    }

    private static func send(_ path: String, token: String?, body: Data?, method: String = "POST", timeout: TimeInterval = 10) async throws -> [String: Any] {
        var req = URLRequest(url: AccountConfig.baseURL.appending(path: path), timeoutInterval: timeout)
        req.httpMethod = method
        req.setValue(AppLanguage.code, forHTTPHeaderField: "Accept-Language") // thư mã đăng nhập theo tiếng của app
        if let body {
            req.httpBody = body
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        if let token { req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        let data: Data, resp: URLResponse
        do { (data, resp) = try await URLSession.shared.data(for: req) } catch { throw Failure.unreachable }
        guard let http = resp as? HTTPURLResponse else { throw Failure.badResponse }
        guard http.statusCode == 200 else {
            let code = ((try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["error"] as? [String: Any])?["code"] as? String
            throw Failure.status(http.statusCode, code: code, retryAfter: http.value(forHTTPHeaderField: "Retry-After").flatMap { Int($0) })
        }
        return (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
    }

    private static func date(_ value: Any?) -> Date? {
        guard let s = value as? String else { return nil }
        let plain = ISO8601DateFormatter()
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return plain.date(from: s) ?? fractional.date(from: s)
    }
}
