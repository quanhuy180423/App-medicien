import Foundation

/// Nội dung "Báo cáo cho bác sĩ" (AC-105..107), đã thành chữ; app chỉ việc vẽ.
public struct DoctorReport: Sendable {
    /// Một hàng bảng: nhãn (tên thuốc hoặc ngày) và ba ô theo thứ tự Sáng, Trưa, Tối.
    public struct Row: Hashable, Sendable {
        public let label: String
        public let cells: [String]
    }

    public let period: String
    public let created: String
    public let adherence: String
    /// Thuốc đang uống, ô là số viên mỗi cữ.
    public let meds: [Row]
    /// Mọi ngày trong khoảng, cũ nhất ở trên.
    public let diary: [Row]

    /// - snapshot: phải gồm MỌI thuốc (cả đợt đã xong) để ngày cũ còn đủ.
    /// - current: thuốc của đợt đang mở, theo thứ tự hiển thị; thuốc chưa tới ngày bắt đầu bị bỏ.
    /// - days: số ngày tính cả hôm nay.
    public init(snapshot: Snapshot, current: [(id: UUID, name: String)], days: Int, now: Date) {
        let calendar = snapshot.calendar
        let today = DayStamp(now, calendar: calendar)
        let count = max(days, 1)
        let range = (0..<count).reversed().map { today.adding(days: -$0, calendar: calendar) }
        func dmy(_ d: DayStamp) -> String { "\(d.day)/\(d.month)/\(d.year)" }

        period = "Từ ngày \(dmy(range[0])) đến ngày \(dmy(today))"
        created = "Tạo lúc \(clockHHmm(now, calendar: calendar)), \(dmy(today))"
        let ratio = snapshot.adherence(days: count, now: now)
        adherence = ratio.total == 0 ? "Chưa có dữ liệu"
            : "Đúng cữ: \(ratio.taken)/\(ratio.total) (\(Int((Double(ratio.taken) * 100 / Double(ratio.total)).rounded()))%)"
        meds = current.compactMap { item in
            guard let plan = snapshot.meds.first(where: { $0.id == item.id }), plan.startDay <= today else { return nil }
            return Row(label: item.name, cells: Slot.allCases.map { plan.pills(at: $0) > 0 ? "\(plan.pills(at: $0))" : "-" })
        }
        diary = range.map { day in
            Row(label: dmy(day), cells: Slot.allCases.map { snapshot.reportCell(DoseKey(day: day, slot: $0), now: now) })
        }
    }
}

extension Snapshot {
    func reportCell(_ key: DoseKey, now: Date) -> String {
        let here = intakes(at: key)
        let status = status(of: key, now: now)
        // Hai thuốc cùng trùng đúng các giờ đó thì chỉ ghi một lần.
        let repeated = Set(DuplicateDose.find(here).map { $0.times.map { clockHHmm($0, calendar: calendar) }.joined(separator: ", ") })
        if !repeated.isEmpty {
            let text = "Trùng " + repeated.sorted().joined(separator: "; ")
            if case .partial = status { return "Uống một phần\n" + text }
            return text
        }
        switch status {
        case .taken(let at): return clockHHmm(at, calendar: calendar)
        case .partial: return "Uống một phần"
        case .skipped: return "Bỏ qua"
        case .missed: return "Quên"
        case .due, .snoozed: return "Chưa ghi"
        case .notYet: return "-"
        // Đã sửa cữ uống sau khi ghi: vẫn phải thấy lần uống đã có.
        case nil: return here.map(\.takenAt).max().map { clockHHmm($0, calendar: calendar) } ?? "-"
        }
    }
}
