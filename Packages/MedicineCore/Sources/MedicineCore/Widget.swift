import Foundation

/// Nội dung widget ở một thời điểm (AC-98..104). Không có tên hay ảnh thuốc, chỉ số thuốc.
public struct WidgetContent: Equatable, Sendable {
    /// Một cữ có thuốc của hôm nay.
    public struct Row: Equatable, Sendable {
        public var slot: Slot
        public var count: Int
        public var status: DoseStatus
        /// Chữ trạng thái theo AC-99.
        public var text: String

        /// "Sáng · 3 thuốc"
        public var title: String { tr("\(slot.title) · \(count) thuốc") }
        public var spoken: String { tr("Cữ \(slot.title), \(count) thuốc, \(text)") }
    }

    /// Câu thay cho cữ nêu bật khi không có cữ nào.
    public enum Note: Sendable {
        case openApp, noMeds, noDoses, allTaken, dayOver

        public var text: String {
            switch self {
            case .openApp: tr("Mở app để xem")
            case .noMeds: tr("Không có thuốc đang uống")
            case .noDoses: tr("Hôm nay không có cữ")
            case .allTaken: tr("Hôm nay đã uống xong")
            case .dayOver: tr("Hôm nay đã hết cữ")
            }
        }
    }

    public enum Headline: Equatable, Sendable { case dose(Row), note(Note) }

    public var headline: Headline
    public var rows: [Row] = []
    /// Có cữ hôm nay bị ghi trùng (AC-36), kể cả khi đã bấm "Đã hiểu" trong app.
    public var duplicate = false

    public static let duplicateText = tr("Có thể uống trùng, mở app")
    /// Chạm widget. Không kèm cữ: widget có thể cũ, app tự tính cữ cần uống lúc mở. Không khai báo scheme trong Info.plist
    /// nên app khác không gọi được.
    public static let tapURL = URL(string: "medicine-widget://dose")!
    /// Một dòng cạnh ngày giờ ở màn hình khoá: "Sáng: chưa uống".
    public var line: String {
        if duplicate { return Self.duplicateText }
        return switch headline {
        case .dose(let row): "\(row.slot.title): \(row.text.prefix(1).lowercased())\(row.text.dropFirst())"
        case .note(let note): note.text
        }
    }
    /// Không đọc được dữ liệu hoặc dữ liệu quá hạn.
    public static let openApp = WidgetContent(headline: .note(.openApp))
}

/// Ảnh chụp nhỏ app ghi vào App Group cho widget. Giữ dữ kiện chứ không giữ trạng thái, để widget tính trạng thái ở mọi
/// thời điểm bằng đúng luật của `Snapshot` mà không cần mở app.
public struct WidgetData: Codable, Sendable {
    /// Số ngày dùng được tính từ ngày ghi, bằng tầm đặt trước của báo thức (`alarmOccurrences`).
    static let horizonDays = 3

    /// Ngày ghi.
    var day: DayStamp
    /// `totalPills` đã trừ các lần uống không còn trong `intakes`.
    var meds: [MedPlan]
    /// Để tính lại cữ đầu khi máy đổi múi giờ.
    var startDates: [UUID: Date]
    var intakes: [Intake]
    var snoozes: [DoseKey: Date]
    var skips: Set<DoseKey>
    var times: SlotTimes

    /// `snap.meds` là thuốc đang dùng; `snap.intakes` nên có cả thuốc của đợt đã đóng để thấy ghi nhận trùng.
    public init(_ snap: Snapshot, startDates: [UUID: Date], now: Date) {
        let day = DayStamp(now, calendar: snap.calendar)
        // Giữ cả hôm qua: bay về phía tây thì "hôm nay" có thể lùi một ngày.
        let first = day.adding(days: -1, calendar: snap.calendar)
        let kept = snap.intakes.filter { $0.key.day >= first }
        self.day = day
        meds = snap.meds.map { med in
            var med = med
            // Quá số viên đủ cho cả tầm dữ liệu thì không đổi kết quả, chỉ làm widget phải dò lịch xa.
            let daily = ([med.doses] + (med.past ?? []).map(\.doses)).map { $0.values.reduce(0) { $0 + max($1, 0) } }.max()!
            let enough = daily * (Self.horizonDays + 2)
            med.totalPills = min(snap.remaining(med), enough) + kept.filter { $0.medID == med.id }.reduce(0) { $0 + $1.pills }
            return med
        }
        self.startDates = startDates.filter { id, _ in snap.meds.contains { $0.id == id } }
        intakes = kept
        snoozes = snap.snoozes.filter { $0.key.day >= first }
        skips = snap.skips.filter { $0.day >= first }
        times = snap.times
    }

    private func snapshot(_ calendar: Calendar) -> Snapshot {
        Snapshot(meds: meds.map { med in
            var med = med
            if let start = startDates[med.id] { med.startKey = .firstStarting(atOrAfter: start, times: times, calendar: calendar) }
            return med
        }, intakes: intakes, snoozes: snoozes, skips: skips, times: times, calendar: calendar)
    }

    public func content(now: Date, calendar: Calendar) -> WidgetContent {
        let today = DayStamp(now, calendar: calendar)
        guard (-1..<Self.horizonDays).contains(day.days(until: today, calendar: calendar)) else { return .openApp }
        let snap = snapshot(calendar)
        let duplicate = !DuplicateDose.find(intakes, day: today).isEmpty
        guard !meds.isEmpty else { return WidgetContent(headline: .note(.noMeds), duplicate: duplicate) }
        let rows = snap.keys(on: today, now: now).compactMap { key in
            snap.status(of: key, now: now).map {
                WidgetContent.Row(slot: key.slot, count: snap.scheduledMeds(at: key, now: now).count, status: $0,
                                  text: Self.text($0, start: key.start(times: times, calendar: calendar), calendar: calendar))
            }
        }
        let featured = snap.featured(now: now)
        let headline: WidgetContent.Headline
        if let row = rows.first(where: { $0.slot == featured?.slot }) {
            headline = .dose(row)
        } else if rows.isEmpty {
            headline = .note(.noDoses)
        } else {
            headline = .note(rows.allSatisfy { if case .taken = $0.status { true } else { false } } ? .allTaken : .dayOver)
        }
        return WidgetContent(headline: headline, rows: rows, duplicate: duplicate)
    }

    private static func text(_ status: DoseStatus, start: Date, calendar: Calendar) -> String {
        switch status {
        case .notYet: tr("Cữ tới \(clockHHmm(start, calendar: calendar))")
        case .due, .missed: tr("Chưa uống")
        case .snoozed(let until): tr("Hoãn đến \(clockHHmm(until, calendar: calendar))")
        case .taken(let at): tr("Đã uống lúc \(clockHHmm(at, calendar: calendar))")
        case .skipped: tr("Đã bỏ qua")
        case .partial: tr("Mới uống một phần")
        }
    }

    /// Nội dung lúc `now` và ở mọi mốc trạng thái có thể đổi sau đó: giờ cữ (giờ Tối cũng là hạn của Sáng, Trưa), hết hoãn,
    /// nửa đêm. Mốc cuối là lúc dữ liệu quá hạn, nội dung "Mở app để xem".
    public func timeline(from now: Date, calendar: Calendar) -> [(date: Date, content: WidgetContent)] {
        let midnight = TimeOfDay(hour: 0, minute: 0)
        let end = day.adding(days: Self.horizonDays, calendar: calendar).date(at: midnight, calendar: calendar)
        var marks = Set(snoozes.values)
        for offset in -1..<Self.horizonDays {
            let d = day.adding(days: offset, calendar: calendar)
            marks.insert(d.date(at: midnight, calendar: calendar))
            for slot in Slot.allCases { marks.insert(d.date(at: times[slot], calendar: calendar)) }
        }
        return ([now] + (marks.filter { $0 < end } + [end]).filter { $0 > now }.sorted())
            .map { ($0, content(now: $0, calendar: calendar)) }
    }
}

// MARK: - Tệp trong App Group

extension WidgetData {
    /// nil khi app không có quyền App Group (bản build không ký).
    public static var fileURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: "group.huytrinh.Medicine")?
            .appending(path: "widget.json")
    }

    /// Ghi nguyên tử. Hỏng thì xoá tệp cũ: widget ghi "Mở app để xem" thay vì trạng thái đã sai.
    public func write(to url: URL) throws {
        do {
            // Widget màn hình khoá đọc lúc máy đang khoá, nên không dùng mức bảo vệ `complete`.
            try JSONEncoder().encode(self).write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        } catch {
            try? FileManager.default.removeItem(at: url)
            throw error
        }
    }

    /// nil khi tệp thiếu, hỏng hoặc máy chưa mở khoá lần nào từ lúc khởi động.
    public static func read(from url: URL) -> WidgetData? {
        (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(WidgetData.self, from: $0) }
    }
}
