import Foundation

/// Những ngày thuốc được uống khi không phải ngày nào cũng uống; `nil` ở mọi nơi dùng kiểu này nghĩa là mỗi ngày.
///
/// Lưu chung trong từ điển lịch (`slotDoses`) bằng vài khoá phụ, nên lịch sử sửa (`PastDoses`), đồng bộ và màn người thân
/// luôn mang theo quy tắc cùng số viên, không có chỗ nào đọc được số viên mà thiếu quy tắc ngày.
// ponytail: bản app không biết các khoá này sẽ hiểu là uống mỗi ngày. Chưa phát hành bản nào như vậy; nếu sau này đổi cách
// lưu thì phải giữ đọc được dạng này.
public enum DayRule: Hashable, Codable, Sendable {
    /// Thứ trong tuần theo `Calendar`: 1 = Chủ Nhật ... 7 = Thứ Bảy.
    case weekdays(Set<Int>)
    /// Cứ `days` ngày một lần, tính từ `from`.
    case every(days: Int, from: DayStamp)

    /// Dài nhất bằng tầm đặt báo thức (`Snapshot.maxAlarmDays`) trừ một: uống xong lần này là lần sau đã có chuông.
    public static let everyRange = 2...30

    private enum Key { static let weekdays = "weekdays", every = "everyDays", anchor = "anchorDay" }

    /// nil khi lịch là mỗi ngày.
    public init?(raw: [String: Int]) {
        if let mask = raw[Key.weekdays], mask & 127 != 0, mask & 127 != 127 {
            self = .weekdays(Set((1...7).filter { mask & (1 << ($0 - 1)) != 0 }))
        } else if let days = raw[Key.every], days >= 2 {
            self = .every(days: days, from: DayStamp(ordinal: raw[Key.anchor] ?? 0))
        } else {
            return nil
        }
    }

    /// Các khoá phụ để ghép vào từ điển lịch; rỗng khi chọn đủ bảy ngày (tức là mỗi ngày).
    public var raw: [String: Int] {
        switch self {
        case .weekdays(let days):
            let mask = days.reduce(0) { $0 | (1 << ($1 - 1)) }
            return mask == 127 || mask == 0 ? [:] : [Key.weekdays: mask]
        case .every(let days, let from):
            return days < 2 ? [:] : [Key.every: days, Key.anchor: from.ordinal]
        }
    }

    /// Từ điển lịch đầy đủ của một thuốc.
    public static func schedule(_ doses: [Slot: Int], _ rule: DayRule?) -> [String: Int] {
        Dictionary(uniqueKeysWithValues: doses.map { ($0.key.rawValue, $0.value) }).merging(rule?.raw ?? [:]) { a, _ in a }
    }

    /// false khi chưa chọn thứ nào: không được lưu, vì lịch rỗng sẽ bị hiểu là mỗi ngày.
    public var isValid: Bool {
        switch self {
        case .weekdays(let days): !days.isEmpty
        case .every(let days, _): Self.everyRange.contains(days)
        }
    }

    /// Số viên cần cho mọi ngày uống trong khoảng, tính cả cữ `from`; ít nhất đủ một ngày uống (đợt ngắn hơn một tuần).
    public func pills(_ doses: [Slot: Int], from: DoseKey, through last: DayStamp) -> Int {
        var total = 0
        for ordinal in from.day.ordinal...max(from.day.ordinal, last.ordinal) where includes(DayStamp(ordinal: ordinal)) {
            for (slot, n) in doses where DoseKey(day: DayStamp(ordinal: ordinal), slot: slot) >= from { total += max(n, 0) }
        }
        return total > 0 ? total : doses.values.reduce(0) { $0 + max($1, 0) }
    }

    public func includes(_ day: DayStamp) -> Bool {
        switch self {
        case .weekdays(let days): days.contains(day.weekday)
        case .every(let days, let from): day >= from && (day.ordinal - from.ordinal) % days == 0
        }
    }

    /// Số ngày ngắn nhất giữa hai ngày uống liền nhau.
    public var minGap: Int {
        switch self {
        case .weekdays(let days):
            let sorted = days.sorted()
            return zip(sorted, sorted.dropFirst() + [(sorted.first ?? 0) + 7]).map { $1 - $0 }.min() ?? 7
        case .every(let days, _): return days
        }
    }

    /// Ngày uống đầu tiên không trước `day`.
    public func next(from day: DayStamp) -> DayStamp {
        switch self {
        case .weekdays: (0..<7).map { DayStamp(ordinal: day.ordinal + $0) }.first(where: includes) ?? day
        case .every(let days, let from):
            day <= from ? from : DayStamp(ordinal: day.ordinal + (days - (day.ordinal - from.ordinal) % days) % days)
        }
    }

    /// "Thứ Hai, Thứ Năm hằng tuần", "Cách ngày", "3 ngày một lần".
    public var text: String {
        switch self {
        case .weekdays(let days):
            // Tuần của người Việt bắt đầu từ Thứ Hai.
            tr("\(joinVi(days.sorted { ($0 + 5) % 7 < ($1 + 5) % 7 }.map(Self.weekdayName))) hằng tuần")
        case .every(let days, _): days == 2 ? tr("Cách ngày (uống một ngày, nghỉ một ngày)") : tr("\(days) ngày một lần")
        }
    }

    public static func weekdayName(_ weekday: Int) -> String {
        [tr("Chủ Nhật"), tr("Thứ Hai"), tr("Thứ Ba"), tr("Thứ Tư"), tr("Thứ Năm"), tr("Thứ Sáu"), tr("Thứ Bảy")][weekday - 1]
    }
}

extension DayStamp {
    /// Số ngày kể từ 1/1/1970 theo lịch Gregorian; không phụ thuộc múi giờ.
    public var ordinal: Int {
        let y = month <= 2 ? year - 1 : year
        let era = y / 400, yoe = y - era * 400
        let doy = (153 * (month + (month > 2 ? -3 : 9)) + 2) / 5 + day - 1
        return era * 146_097 + yoe * 365 + yoe / 4 - yoe / 100 + doy - 719_468
    }

    public init(ordinal: Int) {
        let z = ordinal + 719_468
        let era = z / 146_097, doe = z - era * 146_097
        let yoe = (doe - doe / 1460 + doe / 36_524 - doe / 146_096) / 365
        let doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
        let mp = (5 * doy + 2) / 153
        let month = mp < 10 ? mp + 3 : mp - 9
        self.init(year: yoe + era * 400 + (month <= 2 ? 1 : 0), month: month, day: doy - (153 * mp + 2) / 5 + 1)
    }

    /// 1 = Chủ Nhật ... 7 = Thứ Bảy, như `Calendar`.
    public var weekday: Int { (ordinal + 4) % 7 + 1 }
}
