import Foundation
import MedicineCore

/// Mạng của đồng bộ theo hợp đồng `backend/README.md` (push/pull). Chỉ dựa vào mã HTTP.
nonisolated struct SyncAPI: SyncTransport {
    let baseURL: URL
    let token: String

    func push(_ changes: [SyncChange]) async throws {
        var req = request(baseURL.appending(path: "v1/sync/push"), timeout: 120)
        req.httpMethod = "POST"
        // Server so nội dung theo thứ tự khoá: thứ tự cố định thì đẩy lại không bị coi là thay đổi mới.
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        req.httpBody = try encoder.encode(["changes": changes])
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        _ = try await send(req)
    }

    func pull(cursor: String?) async throws -> SyncPage {
        var url = baseURL.appending(path: "v1/sync/pull")
        if let cursor { url.append(queryItems: [URLQueryItem(name: "cursor", value: cursor)]) }
        let data = try await send(request(url, timeout: 60))
        // Thân 200 không đọc được: coi như lỗi máy chủ, giữ con trỏ cũ.
        do { return try JSONDecoder().decode(SyncPage.self, from: data) } catch { throw SyncError.status(200) }
    }

    /// Báo cho server máy này đã đồng bộ tới đâu, để người thân biết "Cập nhật lúc" (AC-115).
    func checkpoint(deviceID: String, timeZone: String, pendingChanges: Int, lastDoseAt: Date?) async throws {
        var req = request(baseURL.appending(path: "v1/sync/checkpoint"), timeout: 15)
        req.httpMethod = "POST"
        req.httpBody = try JSONSerialization.data(withJSONObject: [
            "device_id": deviceID, "time_zone": timeZone, "pending_changes": pendingChanges,
            "last_dose_at": lastDoseAt.map { $0.ISO8601Format() } ?? NSNull() as Any,
        ])
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        _ = try await send(req)
    }

    private func request(_ url: URL, timeout: TimeInterval) -> URLRequest {
        var req = URLRequest(url: url, timeoutInterval: timeout)
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        return req
    }

    private func send(_ req: URLRequest) async throws -> Data {
        let data: Data, resp: URLResponse
        do { (data, resp) = try await URLSession.shared.data(for: req) } catch { throw SyncError.unreachable }
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if code == 401 { throw SyncError.unauthorized }
        guard code == 200 else { throw SyncError.status(code) }
        return data
    }
}
