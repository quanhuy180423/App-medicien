import Foundation

/// Giá trị JSON bất kỳ: `data` của bản ghi đồng bộ do app tự đặt trường, server chỉ lưu và trả lại.
/// Tách `int`/`double` để số nguyên (số viên) không thành số thực khi đẩy lại (server kiểm số nguyên).
public enum JSONValue: Codable, Equatable, Sendable {
    case null, bool(Bool), int(Int), double(Double), string(String), array([JSONValue]), object([String: JSONValue])

    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let v = try? c.decode(Bool.self) { self = .bool(v) }
        else if let v = try? c.decode(Int.self) { self = .int(v) }
        else if let v = try? c.decode(Double.self) { self = .double(v) }
        else if let v = try? c.decode(String.self) { self = .string(v) }
        else if let v = try? c.decode([JSONValue].self) { self = .array(v) }
        else { self = .object(try c.decode([String: JSONValue].self)) }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .null: try c.encodeNil()
        case .bool(let v): try c.encode(v)
        case .int(let v): try c.encode(v)
        case .double(let v): try c.encode(v)
        case .string(let v): try c.encode(v)
        case .array(let v): try c.encode(v)
        case .object(let v): try c.encode(v)
        }
    }

    /// Ngày giờ mã hoá mặc định (giây kể từ 2001, số thực) để đi về không mất phần lẻ của giây.
    public init<T: Encodable>(encoding value: T) throws {
        self = try JSONDecoder().decode(JSONValue.self, from: JSONEncoder().encode(value))
    }

    public func decode<T: Decodable>(_ type: T.Type) throws -> T {
        try JSONDecoder().decode(type, from: JSONEncoder().encode(self))
    }
}

/// `kind` trong hợp đồng đồng bộ của backend; thứ tự khai báo là cha trước con.
public enum SyncKind: String, Codable, Sendable, CaseIterable {
    case prescription, course, medication
    case intakeRecord = "intake_record", doseSnooze = "dose_snooze", skipRecord = "skip_record"
    case slotTimes = "slot_times"
    /// Mọi bản ghi của tab Sức khoẻ (`CarePayload`).
    case careRecord = "care_record"

    var order: Int { Self.allCases.firstIndex(of: self)! }
}

public struct SyncRef: Hashable, Sendable {
    public var kind: SyncKind
    public var id: String

    public init(_ kind: SyncKind, _ id: String) {
        self.kind = kind
        self.id = id
    }
}

/// Một thay đổi cho cả đẩy lẫn kéo; `data == nil` là bia mộ.
public struct SyncChange: Codable, Equatable, Sendable {
    public var kind: SyncKind
    public var id: String
    public var data: JSONValue?

    public init(kind: SyncKind, id: String, data: JSONValue?) {
        self.kind = kind
        self.id = id
        self.data = data
    }

    public var ref: SyncRef { SyncRef(kind, id) }
    public var isTombstone: Bool { data == nil }

    enum CodingKeys: String, CodingKey { case kind, id, deleted, data }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        kind = try c.decode(SyncKind.self, forKey: .kind)
        id = try c.decode(String.self, forKey: .id)
        let deleted = try c.decodeIfPresent(Bool.self, forKey: .deleted) ?? false
        data = deleted ? nil : try c.decode(JSONValue.self, forKey: .data)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(kind, forKey: .kind)
        try c.encode(id, forKey: .id)
        try c.encode(data == nil, forKey: .deleted)
        try c.encodeIfPresent(data, forKey: .data)
    }
}

public struct SyncPage: Decodable, Sendable {
    public var changes: [SyncChange]
    public var cursor: String
    public var hasMore: Bool
    /// Trang có loại bản ghi mà bản app này chưa biết (từ bản mới hơn); đã bỏ qua để không chặn các liều uống đi cùng.
    public var skippedUnknown = false

    public init(changes: [SyncChange], cursor: String, hasMore: Bool) {
        self.changes = changes
        self.cursor = cursor
        self.hasMore = hasMore
    }

    enum CodingKeys: String, CodingKey { case changes, cursor, hasMore = "has_more" }

    /// nil khi `kind` chưa biết; loại đã biết mà hỏng thì vẫn ném lỗi.
    private struct Known: Decodable {
        var change: SyncChange?

        init(from decoder: Decoder) throws {
            let kind = try decoder.container(keyedBy: SyncChange.CodingKeys.self).decode(String.self, forKey: .kind)
            change = SyncKind(rawValue: kind) == nil ? nil : try SyncChange(from: decoder)
        }
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let all = try c.decode([Known].self, forKey: .changes)
        changes = all.compactMap(\.change)
        skippedUnknown = changes.count < all.count
        cursor = try c.decode(String.self, forKey: .cursor)
        hasMore = try c.decode(Bool.self, forKey: .hasMore)
    }
}

public enum SyncError: Error, Equatable, Sendable {
    /// 401: phiên hết hạn hoặc bị thu hồi; dừng đồng bộ tới khi đăng nhập lại.
    case unauthorized
    /// Mất mạng hoặc hết giờ chờ.
    case unreachable
    /// Mã HTTP khác 200 (5xx, 413...); giữ hàng đợi, lần sau thử lại.
    case status(Int)
}

/// Mạng của đồng bộ; app dùng URLSession, test dùng bản giả.
public protocol SyncTransport: Sendable {
    func push(_ changes: [SyncChange]) async throws
    func pull(cursor: String?) async throws -> SyncPage
}

public enum Sync {
    /// Thân push tối đa 10 MB; chừa chỗ cho phần bọc và sai số ước lượng.
    public static let maxBatchBytes = 8 * 1024 * 1024

    /// Bản ghi chạm tới trong hàng đợi (có thể lặp) thành thay đổi cần đẩy: còn trên máy thì gửi bản hiện tại, không còn thì bia mộ.
    /// `current` ném lỗi (không mã hoá được) thì ném ra, không bao giờ thành bia mộ.
    public static func outgoing(touched: [SyncRef], current: (SyncRef) throws -> JSONValue?) rethrows -> [SyncChange] {
        var seen = Set<SyncRef>()
        return try touched.filter { seen.insert($0).inserted }
            .map { SyncChange(kind: $0.kind, id: $0.id, data: try current($0)) }
    }

    /// Cha trước con, gói theo kích thước JSON. Bản ghi một mình đã quá giới hạn (ảnh quá lớn) đi riêng ở cuối để không chặn các lô khác.
    public static func batches(_ changes: [SyncChange], maxBytes: Int = maxBatchBytes) -> [[SyncChange]] {
        var out: [[SyncChange]] = [], current: [SyncChange] = [], size = 0, oversize: [[SyncChange]] = []
        for change in sorted(changes) {
            let bytes = (try? JSONEncoder().encode(change).count) ?? 0
            if bytes > maxBytes { oversize.append([change]); continue }
            if size + bytes > maxBytes, !current.isEmpty {
                out.append(current)
                current = []
                size = 0
            }
            current.append(change)
            size += bytes
        }
        if !current.isEmpty { out.append(current) }
        return out + oversize
    }

    /// Đẩy hết các lô theo thứ tự; lỗi ở lô nào thì ném ra ngay. Đẩy lại cả hàng đợi là an toàn vì server idempotent theo id.
    public static func push(_ changes: [SyncChange], via transport: some SyncTransport) async throws {
        for batch in batches(changes) { try await transport.push(batch) }
    }

    /// Kéo mọi trang sau `cursor`. Chỉ trả con trỏ mới khi đã kéo xong hết, để app lưu con trỏ sau khi áp dụng.
    public static func pullAll(from cursor: String?, via transport: some SyncTransport) async throws -> (changes: [SyncChange], cursor: String?, skippedUnknown: Bool) {
        var cursor = cursor, all: [SyncChange] = [], skipped = false
        while true {
            let page = try await transport.pull(cursor: cursor)
            all += page.changes
            skipped = skipped || page.skippedUnknown
            let advanced = page.cursor != cursor
            cursor = page.cursor
            // Con trỏ không tiến mà vẫn báo còn: dừng để không lặp mãi.
            if !page.hasMore || !advanced { break }
        }
        return (latest(all), cursor, skipped)
    }

    /// Mỗi bản ghi giữ thay đổi sau cùng (server nhận sau cùng thắng); xếp cha trước con.
    public static func latest(_ changes: [SyncChange]) -> [SyncChange] {
        var last: [SyncRef: Int] = [:]
        for (i, c) in changes.enumerated() { last[c.ref] = i }
        return sorted(changes.enumerated().filter { last[$0.element.ref] == $0.offset }.map(\.element))
    }

    /// Phần kéo về được phép áp dụng. Bản ghi đã đổi trên máy từ lúc đẩy (`pending`) thì giữ bản của máy: bản kéo về
    /// thường chính là bản cũ vừa đẩy, áp dụng sẽ làm sống lại liều đã hoàn tác. Bia mộ luôn áp dụng (server không hồi sinh).
    public static func applicable(_ changes: [SyncChange], pending: Set<SyncRef>) -> [SyncChange] {
        changes.filter { $0.isTombstone || !pending.contains($0.ref) }
    }

    public enum Action: Equatable, Sendable { case insert, update, delete, ignore }

    /// Áp dụng một thay đổi kéo về. IntakeRecord chỉ thêm, không bao giờ sửa; bia mộ chỉ xoá đúng bản ghi đó.
    /// Áp dụng lại cùng thay đổi là vô hại: `update` ghi đè bằng chính giá trị đó.
    public static func action(for change: SyncChange, existsLocally: Bool) -> Action {
        if change.isTombstone { return existsLocally ? .delete : .ignore }
        if !existsLocally { return .insert }
        return change.kind == .intakeRecord ? .ignore : .update
    }

    static func sorted(_ changes: [SyncChange]) -> [SyncChange] {
        changes.enumerated().sorted { ($0.element.kind.order, $0.offset) < ($1.element.kind.order, $1.offset) }.map(\.element)
    }
}
