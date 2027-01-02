import Foundation

/// File sao lưu: đúng các bản ghi mà đồng bộ vẫn gửi đi, kèm Cài đặt, để không có hai cách đóng gói dữ liệu.
public struct Backup: Codable, Equatable, Sendable {
    /// Tăng khi thêm `SyncKind` hoặc đổi cách đọc: app cũ phải từ chối file, không được khôi phục thiếu thuốc.
    public static let currentFormat = 1
    private static let appName = "medicine"

    private var app = Backup.appName
    private var format = Backup.currentFormat
    public var savedAt: Date
    public var records: [SyncChange]
    public var settings: JSONValue

    public init(savedAt: Date, records: [SyncChange], settings: JSONValue) {
        self.savedAt = savedAt
        self.records = Sync.latest(records)
        self.settings = settings
    }

    public enum Failure: Error, Equatable, Sendable {
        /// Không phải file của app, hoặc file hỏng, bị cắt dở.
        case unreadable
        /// File từ bản app mới hơn.
        case tooNew
    }

    private struct Header: Decodable { var app: String, format: Int }

    public static func read(_ data: Data) throws -> Backup {
        guard let header = try? JSONDecoder().decode(Header.self, from: data), header.app == appName else { throw Failure.unreadable }
        guard header.format <= currentFormat else { throw Failure.tooNew }
        guard var backup = try? JSONDecoder().decode(Backup.self, from: data) else { throw Failure.unreadable }
        backup.records = Sync.latest(backup.records)
        // Bia mộ hay id lạ không bao giờ do app ghi ra: file đã bị sửa.
        guard backup.records.allSatisfy({ !$0.isTombstone && $0.kind != .slotTimes && UUID(uuidString: $0.id) != nil && $0.data?.hasAbsurdNumber == false }),
              !backup.settings.hasAbsurdNumber else { throw Failure.unreadable }
        return backup
    }

    public func count(_ kind: SyncKind) -> Int { records.filter { $0.kind == kind }.count }
}

extension Sync {
    /// Lần đăng nhập đầu sau khi khôi phục từ file: file có thể cũ hơn tài khoản, đẩy thẳng lên sẽ đè liều bác sĩ vừa đổi.
    /// So ba bên theo từng trường: trường người dùng đã sửa trên máy này từ lúc khôi phục (khác `base`) thì giữ, còn lại theo server.
    /// Nhờ vậy sửa số viên còn lại không kéo theo liều cũ của file lên tài khoản, mà giảm liều trên máy này cũng không bị mất.
    /// - base: bản ghi ngay sau khi khôi phục; local: bản ghi bây giờ.
    /// - apply: ghi vào máy trước khi đẩy. deletions: bản ghi đã xoá trên máy từ lúc khôi phục, phải báo cho server.
    // ponytail: hai bên cùng sửa một trường thì máy này thắng, như một máy ngoại tuyến bình thường; cần hỏi người dùng thì báo ở đây.
    public static func rebase(base: [SyncChange], local: [SyncChange], server: [SyncChange]) -> (apply: [SyncChange], deletions: [SyncChange]) {
        func byRef(_ changes: [SyncChange]) -> [SyncRef: SyncChange] { Dictionary(changes.map { ($0.ref, $0) }, uniquingKeysWith: { $1 }) }
        let base = byRef(base), mine = byRef(local)
        let deletions = base.keys.filter { mine[$0] == nil }.map { SyncChange(kind: $0.kind, id: $0.id, data: nil) }
        let apply = server.compactMap { theirs -> SyncChange? in
            guard !theirs.isTombstone else { return theirs }
            guard let now = mine[theirs.ref]?.data else { return base[theirs.ref] == nil ? theirs : nil }
            guard case .object(let now) = now, case .object(var merged)? = theirs.data else { return theirs }
            // Không có trong bản gốc: người dùng vừa lập trên máy này (hạn dùng có id cố định theo thuốc nên trùng bản trên tài khoản).
            let old: [String: JSONValue] = if case .object(let fields)? = base[theirs.ref]?.data { fields } else { [:] }
            // Đợt tự đóng vì số viên trong file đã cũ, không phải người dùng bấm: theo tài khoản, kẻo mở lại thuốc bác sĩ đã ngưng.
            let closedItself = theirs.kind == .course && now["autoClosed"] == .bool(true) && (now["rating"] ?? .null) == .null && now["ratingDismissed"] != .bool(true)
            for key in Set(old.keys).union(now.keys) where old[key] != now[key] {
                if closedItself && ["endDate", "endReasonRaw", "autoClosed"].contains(key) { continue }
                merged[key] = theirs.kind == .careRecord && key == "payload" ? mergedPayload(old[key], now[key], merged[key]) : now[key] ?? .null
            }
            return SyncChange(kind: theirs.kind, id: theirs.id, data: .object(merged))
        }
        return (apply, deletions)
    }

    /// Nội dung bản ghi Sức khoẻ nằm gọn trong một trường `payload`: phải gộp từng trường bên trong, kẻo sửa số viên lại kéo theo
    /// khoảng cách uống cũ của file, hoặc sửa bệnh nền làm mất mục dị ứng mới trên tài khoản.
    private static func mergedPayload(_ old: JSONValue?, _ now: JSONValue?, _ theirs: JSONValue?) -> JSONValue {
        func open(_ v: JSONValue?) -> JSONValue? {
            guard case .string(let text)? = v, let data = Data(base64Encoded: text) else { return nil }
            return try? JSONDecoder().decode(JSONValue.self, from: data)
        }
        guard let mine = open(now), let server = open(theirs), let data = try? JSONEncoder().encode(merge(open(old), mine, server)) else { return now ?? .null }
        return .string(data.base64EncodedString())
    }

    private static func merge(_ old: JSONValue?, _ now: JSONValue, _ theirs: JSONValue) -> JSONValue {
        guard case .object(let mine) = now, case .object(var merged) = theirs else { return old == now ? theirs : now }
        let base: [String: JSONValue] = if case .object(let fields)? = old { fields } else { [:] }
        for key in Set(base.keys).union(mine.keys) where base[key] != mine[key] {
            if key == "allergies", case .string(let a)? = merged[key], case .string(let b)? = mine[key], base[key] != merged[key] {
                // Hai bên cùng sửa mục dị ứng: giữ cả hai, thà cảnh báo thừa.
                merged[key] = .string(EmergencyCard.union(a, b))
            } else if let value = mine[key] {
                merged[key] = merged[key].map { merge(base[key], value, $0) } ?? value
            } else {
                merged[key] = nil
            }
        }
        return .object(merged)
    }

    /// Bản gốc mới sau khi đã gộp mà chưa đẩy xong: bản của tài khoản, và bản trên máy cho thứ tài khoản chưa có.
    /// Mất mạng giữa chừng thì lần sau vẫn biết người dùng đã sửa, đã xoá gì.
    public static func mergedBase(local: [SyncChange], server: [SyncChange]) -> [SyncChange] {
        let theirs = Dictionary(server.map { ($0.ref, $0) }, uniquingKeysWith: { $1 })
        return local.map { mine in theirs[mine.ref].flatMap { $0.isTombstone ? nil : $0 } ?? mine }
    }
}

extension JSONValue {
    /// Không có số nào của app lớn cỡ này. Số khổng lồ trong file bị sửa tay làm tràn phép tính, và app văng ở mỗi lần mở.
    var hasAbsurdNumber: Bool {
        switch self {
        case .int(let n): n.magnitude > 100_000_000_000
        case .double(let n): !(abs(n) <= 1e11)
        case .array(let values): values.contains(where: \.hasAbsurdNumber)
        case .object(let fields): fields.contains { key, value in
            // Bản ghi Sức khoẻ: JSON nằm trong base64.
            if key == "payload", case .string(let text) = value, let data = Data(base64Encoded: text),
               let inner = try? JSONDecoder().decode(JSONValue.self, from: data) { return inner.hasAbsurdNumber }
            return value.hasAbsurdNumber
        }
        case .null, .bool, .string: false
        }
    }
}
