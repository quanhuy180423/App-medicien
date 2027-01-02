import Foundation

/// Hạn dùng của một thuốc trong tủ. Id bản ghi suy ra từ id thuốc nên mỗi thuốc một bản, hai máy cùng ghi không thành hai.
public struct MedExpiry: CarePayload {
    public static let type = "med_expiry"
    /// `DayStamp.id` của ngày cuối còn dùng được; nil là đã bỏ hạn dùng (id cố định nên không xoá bản ghi).
    public var day: String?

    public init(day: DayStamp?) { self.day = day?.id }

    /// Id bản ghi của thuốc, và ngược lại: gọi hai lần là về id cũ. Không dùng thẳng id thuốc: thuốc khi cần cũng là một
    /// bản ghi Sức khoẻ, trùng id là đè mất thuốc trên máy và trên server.
    public static func recordID(_ id: UUID) -> UUID {
        var bytes = id.uuid
        bytes.15 ^= 0xE5
        return UUID(uuid: bytes)
    }

    public var stamp: DayStamp? { day.flatMap(DayStamp.init(id:)) }
}

/// Câu nhắc về hạn dùng; nil khi còn lâu mới hết hạn.
public struct ExpiryNotice: Equatable, Sendable {
    public let expired: Bool
    public let text: String

    /// `covered`: ngày cuối còn đủ viên, nil khi không tính được (thuốc khi cần).
    public init?(_ day: DayStamp, covered: DayStamp? = nil, today: DayStamp) {
        let left = day.ordinal - today.ordinal, date = day.dmy
        expired = left < 0
        if expired {
            // Không viết "đừng uống thuốc": thuốc huyết áp, tiểu đường mà ngưng hẳn cũng nguy hiểm.
            text = tr("Hộp này đã hết hạn từ \(date). Đừng dùng hộp này nữa, hãy mua hộp mới sớm.")
        } else if left <= 30 {
            text = (left == 0 ? tr("Hôm nay là ngày cuối còn hạn") : tr("Còn \(left) ngày là hết hạn")) + tr(" (\(date)). Nhớ mua hộp mới.")
        } else if let covered, covered > day {
            text = tr("Hết hạn ngày \(date), trước khi uống hết số viên đang có.")
        } else { return nil }
    }

    /// 9:00 sáng, 14 ngày trước ngày hết hạn; mốc đã qua thì nil (trong app vẫn hiện câu nhắc).
    public static func reminder(for day: DayStamp, now: Date, calendar: Calendar) -> Date? {
        let date = day.adding(days: -14, calendar: calendar).date(at: TimeOfDay(hour: 9, minute: 0), calendar: calendar)
        return date > now ? date : nil
    }
}

extension DayStamp {
    /// "27/12/2026". Đừng ghép `year` thẳng vào `Text`: SwiftUI sẽ viết thành "2.026".
    public var dmy: String { AppLanguage.isEnglish ? "\(dm), \(year)" : "\(day)/\(month)/\(year)" }

    /// "16/10"; tiếng Anh viết tên tháng vì 1/2 bị đọc thành ngày 2 tháng 1.
    public var dm: String { AppLanguage.isEnglish ? "\(Self.months[month - 1]) \(day)" : "\(day)/\(month)" }

    /// "16 tháng 10"
    public var dayMonth: String { AppLanguage.isEnglish ? dm : "\(day) tháng \(month)" }

    private static let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
}
