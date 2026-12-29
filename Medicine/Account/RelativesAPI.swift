import Foundation
import MedicineCore

/// Người thân (backend/README.md). Dữ liệu người thân và mã mời chỉ ở trong bộ nhớ: phiên URLSession tạm, không cache,
/// không cookie, không log (AC-119).
nonisolated enum RelativesAPI {
    struct Links: Decodable, Sendable {
        struct Viewer: Decodable, Identifiable, Sendable {
            let id: String
            let provider: AccountProvider
            let account_label: String?
            let linked_at: String
        }
        struct Watching: Decodable, Identifiable, Hashable, Sendable {
            let id: String
            let name: String
        }
        var viewers: [Viewer]
        var watching: [Watching]
    }

    struct Invite: Decodable, Sendable {
        let code: String
        let expires_at: String
    }

    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: config)
    }()

    static func invite(token: String) async throws -> Invite {
        try decode(try await send("v1/invites", token: token, method: "POST"))
    }

    static func redeem(code: String, name: String, token: String) async throws {
        let body = try JSONEncoder().encode(["code": code, "name": name])
        _ = try await send("v1/invites/redeem", token: token, method: "POST", body: body)
    }

    static func links(token: String) async throws -> Links {
        try decode(try await send("v1/links", token: token))
    }

    static func data(linkID: String, token: String) async throws -> RelativeData {
        try decode(try await send("v1/links/\(linkID)/data", token: token))
    }

    /// 404 = liên kết đã gỡ rồi, coi như xong.
    static func unlink(_ id: String, token: String) async throws {
        do { _ = try await send("v1/links/\(id)", token: token, method: "DELETE") } catch AccountAPI.Failure.status(404, _, _) {}
    }

    private static func decode<T: Decodable>(_ data: Data) throws -> T {
        do { return try JSONDecoder().decode(T.self, from: data) } catch { throw AccountAPI.Failure.badResponse }
    }

    private static func send(_ path: String, token: String, method: String = "GET", body: Data? = nil) async throws -> Data {
        var req = URLRequest(url: AccountConfig.baseURL.appending(path: path), timeoutInterval: 15)
        req.httpMethod = method
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        if let body {
            req.httpBody = body
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        let data: Data, resp: URLResponse
        do { (data, resp) = try await session.data(for: req) } catch { throw AccountAPI.Failure.unreachable }
        guard let http = resp as? HTTPURLResponse else { throw AccountAPI.Failure.badResponse }
        guard http.statusCode == 200 else {
            let code = ((try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["error"] as? [String: Any])?["code"] as? String
            throw AccountAPI.Failure.status(http.statusCode, code: code, retryAfter: http.value(forHTTPHeaderField: "Retry-After").flatMap { Int($0) })
        }
        return data
    }
}
