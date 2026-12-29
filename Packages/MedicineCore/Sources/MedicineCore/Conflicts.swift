import Foundation

/// "a", "a và b", "a, b và c".
public func joinVi(_ items: [String]) -> String {
    guard let last = items.last else { return "" }
    return items.count == 1 ? last : items.dropLast().joined(separator: ", ") + " và " + last
}

/// "07:05", giờ 24 giờ hai chữ số (AC-36, AC-44; không dùng cách bỏ số 0 đầu).
public func clockHHmm(_ date: Date, calendar: Calendar) -> String {
    let c = calendar.dateComponents([.hour, .minute], from: date)
    return String(format: "%02d:%02d", c.hour!, c.minute!)
}

/// Dòng trạng thái đồng bộ ở Cài đặt: đúng một trong bốn (AC-44).
public enum SyncStatusLine: Equatable, Sendable {
    case syncing
    case upToDate(Date)
    case pending(Int)
    case failed

    /// Còn thay đổi chờ đẩy thì luôn là "Chờ đồng bộ", dù lần gần nhất hỏng do mạng hay do máy chủ (AC-31, AC-44);
    /// "Chưa đồng bộ được" chỉ khi không còn gì chờ mà lần gần nhất vẫn hỏng (AC-32).
    public static func of(syncing: Bool, failed: Bool, pending: Int, lastSyncedAt: Date?) -> SyncStatusLine {
        if syncing { return .syncing }
        if pending > 0 { return .pending(pending) }
        if failed { return .failed }
        return lastSyncedAt.map(SyncStatusLine.upToDate) ?? .pending(0)
    }
}

/// Một thuốc có từ hai ghi nhận ở cùng một cữ (hai máy cùng bấm "Đã uống" rồi gộp, AC-36). Không bản ghi nào bị xoá.
public struct DuplicateDose: Hashable, Sendable {
    public let medID: UUID
    public let key: DoseKey
    /// Giờ uống, tăng dần.
    public let times: [Date]

    /// Khoá "Đã hiểu" theo cặp (thuốc, cữ); có ngày để dọn khoá cũ.
    public var id: String { "\(medID.uuidString)|\(key.day.id)|\(key.slot.rawValue)" }

    /// Các cặp (thuốc, cữ) có từ hai ghi nhận; `day` có thì chỉ xét ngày đó. Mới nhất trước.
    public static func find(_ intakes: [Intake], day: DayStamp? = nil) -> [DuplicateDose] {
        Dictionary(grouping: intakes.filter { day == nil || $0.key.day == day }) { "\($0.medID)|\($0.key.day.id)|\($0.key.slot.rawValue)" }
            .values.filter { $0.count >= 2 }
            .map { DuplicateDose(medID: $0[0].medID, key: $0[0].key, times: $0.map(\.takenAt).sorted()) }
            .sorted { ($0.times.last!, $0.id) > ($1.times.last!, $1.id) }
    }

    /// "lúc 07:05, 07:10 và 07:20", giờ 24 giờ hai chữ số.
    public func clockText(calendar: Calendar) -> String {
        "lúc " + joinVi(times.map { clockHHmm($0, calendar: calendar) })
    }

    /// Câu của biểu ngữ ở Hôm nay.
    public func message(name: String, calendar: Calendar) -> String {
        "\(name) cữ \(key.slot.title): đã ghi uống \(clockText(calendar: calendar)). Có thể đã uống trùng."
    }

    /// Đã bấm "Đã hiểu" khi có đúng số ghi nhận này (hoặc nhiều hơn); thêm ghi nhận thì hiện lại.
    public func isDismissed(_ dismissed: [String: Int]) -> Bool { (dismissed[id] ?? 0) >= times.count }

    /// Ghi nhớ "Đã hiểu" và bỏ khoá của ngày khác để bảng không phình mãi.
    public func dismissing(_ dismissed: [String: Int], today: DayStamp) -> [String: Int] {
        var result = dismissed.filter { $0.key.contains("|\(today.id)|") }
        result[id] = times.count
        return result
    }
}

public enum OverlappingCourses {
    /// Ngày bắt đầu (tăng dần) của các đợt đang mở khi nhóm có từ hai đợt mở; không thì rỗng (AC-39).
    /// ponytail: từ ba đợt vẫn hiện cùng câu "2 đợt" (đúng chữ AC), chỉ liệt kê đủ ngày ở dòng chi tiết.
    public static func openStarts(_ courses: [(start: Date, end: Date?)]) -> [Date] {
        let open = courses.filter { $0.end == nil }.map(\.start).sorted()
        return open.count >= 2 ? open : []
    }
}

/// Từ hai thuốc đang dùng cùng tên trong một cữ (AC-131). Chỉ cảnh báo: không gộp, không xoá, không đổi lịch.
public struct SameNameMeds: Equatable, Identifiable, Sendable {
    public let name: String
    public let slot: Slot
    public let medIDs: Set<UUID>

    /// Khoá "Đã hiểu" theo nhóm (tên, cữ).
    public var id: String { "\(Self.key(name))|\(slot.rawValue)" }

    public var message: String { "Có \(medIDs.count) thuốc cùng tên \"\(name)\" trong cữ \(slot.title). Hãy kiểm tra để tránh uống trùng." }

    /// Bỏ khoảng trắng thừa, dấu tiếng Việt về dạng dựng sẵn.
    private static func clean(_ name: String) -> String {
        name.precomposedStringWithCanonicalMapping.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    private static func key(_ name: String) -> String { clean(name).lowercased() }

    /// `meds`: thuốc đang dùng và các cữ uống của nó. Thuốc không đặt tên thì bỏ qua. Xếp theo cữ rồi tên.
    public static func find(_ meds: [(id: UUID, name: String?, slots: Set<Slot>)]) -> [SameNameMeds] {
        Slot.allCases.flatMap { slot in
            let named = meds.filter { $0.slots.contains(slot) && !clean($0.name ?? "").isEmpty }
            return Dictionary(grouping: named) { key($0.name!) }
                .sorted { $0.key < $1.key }
                .compactMap { _, group -> SameNameMeds? in
                    let ids = Set(group.map(\.id))
                    guard ids.count >= 2 else { return nil }
                    return SameNameMeds(name: group.map { clean($0.name!) }.min()!, slot: slot, medIDs: ids)
                }
        }
    }

    /// Đã bấm "Đã hiểu" khi nhóm có đủ các thuốc này; thêm thuốc khác cùng tên thì hiện lại.
    public func isDismissed(_ dismissed: [String: Set<UUID>]) -> Bool { dismissed[id].map(medIDs.isSubset) ?? false }

    public func dismissing(_ dismissed: [String: Set<UUID>]) -> [String: Set<UUID>] {
        var result = dismissed
        result[id] = medIDs
        return result
    }
}
