import Foundation

/// Thân của `GET /v1/links/{id}/data` (backend/README.md). Chỉ giữ trong bộ nhớ (AC-119).
public struct RelativeData: Decodable, Sendable {
    struct Med: Decodable, Sendable {
        var id: UUID
        var courseID: UUID?
        var name: String?
        var slotDoses: [String: Int]
        var totalPills: Int
        var startDate: Date
        var endDate: Date?
        var pillsTakenBefore: Int?
        /// Vắng (server hoặc máy mẹ bản cũ) = không có lịch cũ (AC-132).
        var pastDoses: [PastDoses]?
        /// Chỉ có ở thuốc của đợt "Dùng lại".
        var plannedDoses: Int?
        /// Vắng hoặc rỗng = chủ máy.
        var person: String?
    }
    struct Taken: Decodable, Sendable {
        var medID: UUID
        var dayID: String
        var slotRaw: String
        var takenAt: Date
        var pills: Int
    }
    struct Skip: Decodable, Sendable {
        var dayID: String
        var slotRaw: String
    }

    var timeZone: String?
    var syncedAt: String?
    var serverTime: String
    var slotTimes: SlotTimes?
    var meds: [Med]
    var intakes: [Taken]
    var skips: [Skip]

    enum CodingKeys: String, CodingKey {
        case timeZone = "time_zone", syncedAt = "synced_at", serverTime = "server_time", slotTimes = "slot_times"
        case meds, intakes, skips
    }
}

/// Trạng thái một cữ trên màn người xem. Cố ý không có "Quên"/"Bỏ lỡ": máy mẹ có thể đã ghi khi ngoại tuyến (Q-36).
public enum RelativeStatus: Equatable, Sendable {
    case taken(at: Date)
    case partial(taken: Int, of: Int)
    case skipped
    case upcoming(at: Date)
    /// Máy mẹ đã đồng bộ SAU giờ cữ mà không có bản ghi.
    case notRecorded(asOf: Date)
    /// Máy mẹ chưa đồng bộ kể từ giờ cữ: không kết luận gì về việc uống.
    case noNews(since: Date)

    public static let askFirst = tr("Hãy hỏi trước khi nhắc uống, tránh uống trùng.")

    public var needsAsking: Bool {
        switch self {
        case .partial, .notRecorded, .noNews: true
        case .taken, .skipped, .upcoming: false
        }
    }
}

/// Những gì màn người xem hiện, dựng bằng cùng luật `Snapshot` của máy mẹ và theo múi giờ máy mẹ.
public struct RelativeBoard: Sendable {
    public struct Dose: Identifiable, Sendable {
        public let key: DoseKey
        public let start: Date
        public let status: RelativeStatus
        public let medNames: [String]
        /// Trống khi cữ chỉ có thuốc của chủ máy; "" là chủ máy.
        public let people: [Share]
        public var id: DoseKey { key }
    }
    /// Phần của một người trong cữ chung.
    public struct Share: Identifiable, Sendable {
        public let who: String
        public let status: RelativeStatus
        public let medNames: [String]
        public var id: String { who }
    }
    public struct Day: Identifiable, Sendable {
        public let day: DayStamp
        public let doses: [Dose]
        public var id: DayStamp { day }
    }
    public struct LowStock: Identifiable, Sendable {
        public let id: UUID
        public let text: String
    }

    public static let lowStockDays = 3

    public let calendar: Calendar
    /// Giờ server lúc tải: cùng đồng hồ với `syncedAt`, không phụ thuộc đồng hồ máy người xem.
    public let now: Date
    public let syncedAt: Date
    public let today: [Dose]
    /// 6 ngày trước hôm nay, mới nhất trước; ngày không có cữ thì bỏ.
    public let past: [Day]
    public let lowStock: [LowStock]
    public let duplicates: [String]

    /// nil: máy mẹ chưa đồng bộ xong lần nào (hoặc không biết múi giờ) nên không kết luận gì.
    public init?(_ data: RelativeData) {
        guard let zone = data.timeZone.flatMap({ TimeZone(identifier: $0) }),
              let syncedAt = data.syncedAt.flatMap(Self.date), let now = Self.date(data.serverTime) else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let times = data.slotTimes ?? .standard

        // Cùng thứ tự với `liveMeds` của máy mẹ để thuốc không tên được đánh cùng số.
        let meds = data.meds.sorted { ($0.startDate, $0.id.uuidString) < ($1.startDate, $1.id.uuidString) }
        var names: [UUID: String] = [:]
        var position: [UUID?: Int] = [:]
        for med in meds {
            let index = position[med.courseID, default: 0]
            position[med.courseID] = index + 1
            let name = (med.name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            names[med.id] = name.isEmpty ? tr("Thuốc \(index + 1)") : name
        }
        // Số viên đã trừ phần uống trước cửa sổ; màn xem không cảnh báo giãn cách.
        func plan(_ m: RelativeData.Med) -> MedPlan {
            MedPlan(id: m.id, slotDoses: m.slotDoses, past: m.pastDoses ?? [],
                    totalPills: max(m.totalPills, 0) - (m.pillsTakenBefore ?? 0), startDate: m.startDate, endDate: m.endDate,
                    spacing: .off, person: m.person.flatMap { People.clean($0) }, calendar: calendar, times: times)
        }
        func key(_ dayID: String, _ slotRaw: String) -> DoseKey? {
            guard let day = DayStamp(id: dayID), let slot = Slot(rawValue: slotRaw) else { return nil }
            return DoseKey(day: day, slot: slot)
        }
        let intakes = data.intakes.compactMap { r in
            key(r.dayID, r.slotRaw).map { Intake(medID: r.medID, key: $0, takenAt: r.takenAt, pills: r.pills) }
        }
        let skips = Set(data.skips.compactMap { key($0.dayID, $0.slotRaw) })
        // Hoãn không đổi gì ở màn người xem (vẫn là "chưa có bản ghi") nên không nạp.
        func snapshot(_ meds: [RelativeData.Med]) -> Snapshot {
            let ids = Set(meds.map(\.id))
            return Snapshot(meds: meds.map(plan), intakes: intakes.filter { ids.contains($0.medID) }, snoozes: [:], skips: skips,
                            times: times, calendar: calendar)
        }
        // Như máy mẹ: Hôm nay chỉ thuốc của đợt đang mở, lịch sử gồm cả đợt đã kết thúc.
        let open = snapshot(meds.filter { $0.endDate == nil })
        let all = snapshot(meds)

        func doses(_ snap: Snapshot, on day: DayStamp) -> [Dose] {
            snap.keys(on: day, now: now).compactMap { key in
                let start = key.start(times: times, calendar: calendar)
                func part(_ snap: Snapshot) -> (RelativeStatus, [String])? {
                    guard let status = snap.status(of: key, now: now) else { return nil }
                    let shown: RelativeStatus = switch status {
                    case .taken(let at): .taken(at: at)
                    case .partial(let taken, let of): .partial(taken: taken, of: of)
                    case .skipped: .skipped
                    case .notYet: .upcoming(at: start)
                    case .due, .snoozed, .missed: syncedAt > start ? .notRecorded(asOf: syncedAt) : .noNews(since: syncedAt)
                    }
                    return (shown, snap.scheduledMeds(at: key, now: now).compactMap { names[$0.id] })
                }
                guard let (status, medNames) = part(snap) else { return nil }
                let people = snap.people(at: key, now: now)
                return Dose(key: key, start: start, status: status, medNames: medNames,
                            people: people == [""] ? [] : people.compactMap { who in part(snap.of(who)).map { Share(who: who, status: $0.0, medNames: $0.1) } })
            }
        }

        let day = DayStamp(now, calendar: calendar)
        self.calendar = calendar
        self.now = now
        self.syncedAt = syncedAt
        today = doses(open, on: day)
        past = (1...6).compactMap { back in
            let past = day.adding(days: -back, calendar: calendar)
            let found = doses(all, on: past)
            return found.isEmpty ? nil : Day(day: past, doses: found)
        }
        let refillFree = Set(data.meds.filter { $0.plannedDoses != nil }.map(\.id))
        let tagged = names.merging(all.meds.compactMap { m in names[m.id].map { (m.id, People.tag($0, m.person)) } }) { $1 }
        lowStock = open.lowStockMeds(days: Self.lowStockDays, now: now, excluding: refillFree).compactMap { med in
            let days = open.daysCovered(med, now: now)
            guard let name = tagged[med.id] else { return nil }
            return LowStock(id: med.id, text: days == 0 ? tr("\(name) đã hết thuốc") : tr("\(name) chỉ còn đủ \(days) ngày"))
        }
        duplicates = DuplicateDose.find(all.intakes, day: day).compactMap { d in
            tagged[d.medID].map { tr("\($0) cữ \(d.key.slot.title): Có thể đã uống trùng") }
        }
    }

    /// Hôm nay (theo máy mẹ) "HH:mm", khác ngày "HH:mm ngày d/M".
    public func stamp(_ date: Date) -> String {
        let time = clockHHmm(date, calendar: calendar)
        let day = DayStamp(date, calendar: calendar)
        return day == DayStamp(now, calendar: calendar) ? time : tr("\(time) ngày \(day.dm)")
    }

    public func text(_ status: RelativeStatus) -> String {
        switch status {
        case .taken(let at): tr("Đã uống lúc \(stamp(at))")
        case .partial(let taken, let of): tr("Đã uống \(taken) trên \(of) loại")
        case .skipped: tr("Bỏ qua")
        case .upcoming(let at): tr("Cữ tới \(stamp(at))")
        case .notRecorded(let at): tr("Chưa ghi uống (tính đến \(stamp(at)))")
        case .noNews(let at): tr("Chưa có tin mới từ \(stamp(at))")
        }
    }

    /// RFC 3339, có hoặc không có phần lẻ của giây.
    public static func date(_ text: String) -> Date? {
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return ISO8601DateFormatter().date(from: text) ?? fractional.date(from: text)
    }
}

/// Mã mời 8 chữ số và tên gọi người thân (AC-109, AC-111).
public enum InviteText {
    public static let codeLength = 8

    public static func sanitizedCode(_ raw: String) -> String {
        String(raw.unicodeScalars.filter { ("0"..."9").contains($0) }.prefix(codeLength).map(Character.init))
    }

    /// Tên đã cắt khoảng trắng, dạng NFC, dài 1..30 (đếm Unicode scalar như server); không hợp lệ thì nil.
    public static func name(_ raw: String) -> String? {
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines).precomposedStringWithCanonicalMapping
        return (1...30).contains(name.unicodeScalars.count) ? name : nil
    }

    /// Dưới 60 giây tính giây, còn lại tính phút làm tròn lên; nil = đã hết hạn.
    public static func expiry(secondsLeft: TimeInterval) -> String? {
        let s = Int(secondsLeft.rounded(.up))
        guard s > 0 else { return nil }
        return s < 60 ? tr("Hết hạn sau \(s) giây") : tr("Hết hạn sau \((s + 59) / 60) phút")
    }

    public static func share(code: String) -> String {
        tr("Mã mời xem thuốc: \(code). Mã dùng được một lần, trong 15 phút.")
    }
}
