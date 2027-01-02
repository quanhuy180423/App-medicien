import Foundation

extension Snapshot {
    /// Số viên cần mua thêm để đủ uống `days` ngày, tính cả hôm nay. Không tính cữ đã uống, đã bỏ qua, đã hết giờ, sau khi đợt kết thúc.
    public func pillsToBuy(_ med: MedPlan, days: Int, now: Date) -> Int {
        let today = DayStamp(now, calendar: calendar)
        let need = (0..<max(days, 0)).reduce(0) { sum, n in
            let day = today.adding(days: n, calendar: calendar)
            return sum + Slot.allCases.reduce(0) { total, slot in
                let key = DoseKey(day: day, slot: slot)
                guard med.contains(key), !skips.contains(key), key.cutoff(times: times, calendar: calendar) > now,
                      !intakes.contains(where: { $0.medID == med.id && $0.key == key }) else { return total }
                return total + pills(med, at: key)
            }
        }
        // Hai máy cùng ghi một liều làm số còn lại âm; phần âm không phải là thuốc phải mua bù.
        return max(0, need - max(0, remaining(med)))
    }
}

/// Hết thuốc là app dừng nhắc, nên phải báo ra ngoài app: người chỉ bấm "Đã uống" trên màn khoá không bao giờ thấy thẻ trong app.
public enum OutOfStock {
    /// 30 phút sau lần uống cuối, rồi 9:00 sáng hôm sau và 3 ngày sau; mốc đã qua thì bỏ.
    public static func reminders(since: Date, now: Date, calendar: Calendar) -> [Date] {
        let day = DayStamp(since, calendar: calendar), nine = TimeOfDay(hour: 9, minute: 0)
        return ([since.addingTimeInterval(1800)] + [1, 3].map { day.adding(days: $0, calendar: calendar).date(at: nine, calendar: calendar) }).filter { $0 > now }
    }
}

/// Một dòng trong danh sách mua thuốc.
public struct RefillItem: Equatable, Sendable {
    public var name: String
    public var buy: Int
    public var left: Int

    public init(name: String, buy: Int, left: Int) {
        self.name = name
        self.buy = buy
        self.left = left
    }

    /// Tin nhắn gửi người đi mua hộ.
    public static func text(_ items: [RefillItem], days: Int) -> String {
        ([tr("Nhờ mua thuốc, đủ uống \(days) ngày:")] + items.map { tr("- \($0.name): \($0.buy) viên (ở nhà còn \($0.left) viên)") }
            + [tr("Mua đúng tên và hàm lượng như trên. Thuốc kê đơn thì mang theo toa.")]).joined(separator: "\n")
    }
}
