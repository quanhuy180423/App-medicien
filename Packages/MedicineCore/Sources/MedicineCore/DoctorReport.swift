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
    /// Trung bình huyết áp trong khoảng; nil khi không có lần đo nào.
    public let pressure: String?
    /// Số đo, triệu chứng và thuốc khi cần trong khoảng, cũ nhất ở trên; ô là [loại, kết quả].
    public let health: [Row]

    /// - snapshot: phải gồm MỌI thuốc (cả đợt đã xong) để ngày cũ còn đủ.
    /// - current: thuốc của đợt đang mở, theo thứ tự hiển thị; thuốc chưa tới ngày bắt đầu bị bỏ.
    /// - days: số ngày tính cả hôm nay.
    public init(snapshot: Snapshot, current: [(id: UUID, name: String)], days: Int, now: Date,
                readings: [(date: Date, value: HealthReading)] = [], relief: [(date: Date, value: ReliefDose)] = [], mmol: Bool = false) {
        let calendar = snapshot.calendar
        let today = DayStamp(now, calendar: calendar)
        let count = max(days, 1)
        let range = (0..<count).reversed().map { today.adding(days: -$0, calendar: calendar) }
        func dmy(_ d: DayStamp) -> String { d.dmy }

        period = tr("Từ ngày \(dmy(range[0])) đến ngày \(dmy(today))")
        created = tr("Tạo lúc \(clockHHmm(now, calendar: calendar)), \(dmy(today))")
        let ratio = snapshot.adherence(days: count, now: now)
        adherence = ratio.total == 0 ? tr("Chưa có dữ liệu")
            : tr("Đúng cữ: \(ratio.taken)/\(ratio.total) (\(Int((Double(ratio.taken) * 100 / Double(ratio.total)).rounded()))%)")
        meds = current.compactMap { item in
            guard let plan = snapshot.meds.first(where: { $0.id == item.id }), plan.startDay <= today else { return nil }
            return Row(label: item.name + (plan.rule.map { "\n\($0.text)" } ?? "")
                + (plan.pausedUntil(today).map { tr("\nĐang tạm ngưng, uống lại từ \(dmy($0))") } ?? ""), cells: Slot.allCases.map { plan.pills(at: $0) > 0 ? "\(plan.pills(at: $0))" : "-" })
        }
        pressure = PressureAverage(readings, days: count, now: now, calendar: calendar)
            .map { tr("Huyết áp trung bình \($0.count) lần đo: \($0.text) mmHg") }
        let events = readings.map { ($0.date, $0.value.kind.title, $0.value.text(mmol: mmol) + ($0.value.kind == .symptom ? "" : $0.value.note.map { "\n\($0)" } ?? "")) }
            + relief.map { ($0.date, tr("Thuốc khi cần"), tr("\($0.value.name) \($0.value.pills) viên")) }
        health = events.filter { $0.0 <= now && DayStamp($0.0, calendar: calendar) >= range[0] }.sorted { $0.0 < $1.0 }
            .map { Row(label: "\(dmy(DayStamp($0.0, calendar: calendar))) \(clockHHmm($0.0, calendar: calendar))", cells: [$0.1, $0.2]) }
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
            let text = tr("Trùng ") + repeated.sorted().joined(separator: "; ")
            if case .partial = status { return tr("Uống một phần\n") + text }
            return text
        }
        switch status {
        case .taken(let at): return clockHHmm(at, calendar: calendar)
        case .partial: return tr("Uống một phần")
        case .skipped: return tr("Bỏ qua")
        case .missed: return tr("Quên")
        case .due, .snoozed: return tr("Chưa ghi")
        case .notYet: return "-"
        // Đã sửa cữ uống sau khi ghi: vẫn phải thấy lần uống đã có.
        case nil: return here.map(\.takenAt).max().map { clockHHmm($0, calendar: calendar) } ?? meds.lazy.compactMap { $0.gapReason(at: key) }.first ?? "-"
        }
    }
}
