import Foundation

public enum Spacing: Hashable, Codable, Sendable {
    case warn(minHours: Double), off

    public static let standard = Spacing.warn(minHours: 4)
}

/// Quy tắc nhắc lại: số lần reo tính cả lần đầu.
public struct ReminderRule: Hashable, Codable, Sendable {
    public var interval: TimeInterval
    public var maxRings: Int

    public init(interval: TimeInterval, maxRings: Int) {
        self.interval = interval
        self.maxRings = maxRings
    }

    public static let standard = ReminderRule(interval: 600, maxRings: 3)
}

/// Lịch cũ của một thuốc (AC-132): số viên mỗi cữ đã dùng cho tới lúc sửa `until`. Lưu trên máy và đồng bộ.
public struct PastDoses: Codable, Hashable, Sendable {
    public var until: Date
    public var slotDoses: [String: Int]

    public init(until: Date, slotDoses: [String: Int]) {
        self.until = until
        self.slotDoses = slotDoses
    }

    /// Lịch sử sau khi đổi lịch `old` thành `new` lúc `now`. Chưa có cữ nào tới giờ kể từ lần sửa trước thì lịch `old`
    /// chưa áp cho cữ nào, không cần giữ (sửa nhiều lần không phình dữ liệu).
    public static func recording(_ history: [PastDoses], old: [String: Int], new: [String: Int], at now: Date,
                                 times: SlotTimes, calendar: Calendar) -> [PastDoses] {
        func boundary(_ date: Date) -> DoseKey { .firstStarting(atOrAfter: date, times: times, calendar: calendar) }
        // Cùng mốc nghĩa là giữa hai lần sửa không có cữ nào tới giờ hay quá hạn.
        func marks(_ date: Date) -> [DoseKey] { [boundary(date), .firstExpiring(after: date, times: times, calendar: calendar)] }
        guard old.filter({ $0.value > 0 }) != new.filter({ $0.value > 0 }),
              history.last.map({ marks($0.until) != marks(now) }) ?? true else { return history }
        return history + [PastDoses(until: now, slotDoses: old)]
    }

    /// Mua thêm sau khi đã hết sạch: ghi một đoạn lịch rỗng từ sau cữ uống cuối tới cữ đang tới giờ, để những ngày không có thuốc
    /// không bị tính là "Quên". Cữ đang tới giờ lúc mua vẫn được uống.
    public static func outOfStock(_ history: [PastDoses], current: [String: Int], lastTaken: DoseKey, now: Date,
                                  times: SlotTimes, calendar: Calendar) -> [PastDoses] {
        let from = max(lastTaken.cutoff(times: times, calendar: calendar), history.last?.until ?? .distantPast)
        // Không vượt quá `now`: mốc ở tương lai có nghĩa là "lịch mới chờ từ ngày mai" (`isWaiting`).
        let until = min(now, DoseKey.firstExpiring(after: now, times: times, calendar: calendar).start(times: times, calendar: calendar))
        guard from < until else { return history }
        return history + [PastDoses(until: from, slotDoses: current), PastDoses(until: until, slotDoses: [:])]
    }

    /// Khoá phụ đánh dấu đoạn tạm ngưng, để phân biệt với đoạn hết thuốc.
    static let pauseKey = "paused"

    /// Dài nhất nằm trong tầm đặt báo thức (`Snapshot.maxAlarmDays`): thuốc hằng ngày hết hạn ngưng là đã có sẵn chuông.
    // ponytail: thuốc uống thưa (mỗi tuần) ngưng gần 30 ngày thì liều đầu rơi ngoài tầm, chỉ có thông báo "Mở app" đúng giờ cữ.
    public static let pauseDays = 1...30

    private static func isPaused(_ history: [PastDoses], now: Date) -> Bool { history.last.map { $0.until > now && $0.slotDoses[pauseKey] != nil } ?? false }

    /// Tạm ngưng thuốc từ bây giờ (gồm cả cữ đang chờ uống) tới hết ngày trước `resume`. Đang ngưng thì chỉ đổi ngày uống lại.
    public static func pausing(_ history: [PastDoses], current: [String: Int], until resume: DayStamp, now: Date, calendar: Calendar) -> [PastDoses] {
        let end = PastDoses(until: resume.date(at: TimeOfDay(hour: 0, minute: 0), calendar: calendar), slotDoses: [pauseKey: 1])
        guard end.until > now else { return history }
        if isPaused(history, now: now) { return history.dropLast() + [end] }
        let (past, doses) = today(history, current: current, now: now)
        return past + [PastDoses(until: now, slotDoses: doses), end]
    }

    /// Uống lại ngay. Bấm nhầm rồi huỷ khi chưa qua cữ nào thì như chưa từng ngưng, để cữ đang chờ vẫn được nhắc.
    public static func resuming(_ history: [PastDoses], current: [String: Int], now: Date, times: SlotTimes, calendar: Calendar) -> [PastDoses] {
        guard isPaused(history, now: now), var end = history.last, let start = history.dropLast().last else { return history }
        func marks(_ date: Date) -> [DoseKey] {
            [.firstStarting(atOrAfter: date, times: times, calendar: calendar), .firstExpiring(after: date, times: times, calendar: calendar)]
        }
        let untouched = marks(start.until) == marks(now)
        end.until = now
        let past = untouched ? Array(history.dropLast(2)) : history.dropLast() + [end]
        // Lịch đã đổi mà chưa qua ngày: hôm nay vẫn theo lịch cũ, kẻo liều sáng đã uống rồi tối lại được nhắc theo lịch mới.
        let today = DayStamp(now, calendar: calendar)
        guard start.slotDoses.filter({ $0.value > 0 }) != current.filter({ $0.value > 0 }), DayStamp(start.until, calendar: calendar) == today else { return past }
        return past + [PastDoses(until: today.adding(days: 1, calendar: calendar).date(at: TimeOfDay(hour: 0, minute: 0), calendar: calendar), slotDoses: start.slotDoses)]
    }

    /// Đang có lịch chờ tới ngày mai ("Từ ngày mai"); qua 0:00 thì hết.
    public static func isWaiting(_ history: [PastDoses], now: Date) -> Bool {
        history.last.map { $0.until > now } ?? false && !isPaused(history, now: now)
    }

    /// Lịch đang áp cho hôm nay. Khác `current` khi còn cữ mới đang chờ "Từ ngày mai" (bản ghi có `until` ở tương lai).
    private static func today(_ history: [PastDoses], current: [String: Int], now: Date) -> (past: [PastDoses], doses: [String: Int]) {
        guard let last = history.last, last.until > now else { return (history, current) }
        return (Array(history.dropLast()), last.slotDoses)
    }

    /// Lịch sử sau khi đổi lịch từ `current` sang `new`. `fromTomorrow`: true = chọn "Từ ngày mai" (cả cữ lẫn số viên của
    /// lần sửa chờ tới 0:00 mai, biểu diễn bằng một bản ghi hết hiệu lực lúc đó nên máy khác và người thân tính giống hệt);
    /// false = chọn "Từ hôm nay"; nil = không hỏi, đang có lịch chờ thì hôm nay vẫn giữ lịch cũ.
    public static func applying(_ history: [PastDoses], current: [String: Int], new: [String: Int], fromTomorrow: Bool?,
                                at now: Date, times: SlotTimes, calendar: Calendar) -> [PastDoses] {
        // Sửa lúc đang tạm ngưng: vẫn ngưng tới đúng ngày hẹn, lịch mới áp từ ngày đó.
        if isPaused(history, now: now) { return history }
        let (past, old) = today(history, current: current, now: now)
        guard fromTomorrow ?? (past.count < history.count) else {
            return recording(past, old: old, new: new, at: now, times: times, calendar: calendar)
        }
        guard old.filter({ $0.value > 0 }) != new.filter({ $0.value > 0 }) else { return past }
        let midnight = DayStamp(now, calendar: calendar).adding(days: 1, calendar: calendar)
            .date(at: TimeOfDay(hour: 0, minute: 0), calendar: calendar)
        return past + [PastDoses(until: midnight, slotDoses: old)]
    }
}

/// Câu hỏi lúc lưu: hôm nay đã uống thuốc này mà lần sửa lại thêm cữ chưa tới giờ, dễ uống hai lần.
public struct AddedSlotQuestion: Equatable, Sendable {
    public static let title = tr("Hôm nay đã uống thuốc này")
    public let message: String

    /// nil: lưu thẳng, không hỏi. `takenAt`: giờ các lần đã uống của thuốc này.
    public init?(history: [PastDoses], current: [String: Int], new: [String: Int], takenAt: [Date], now: Date,
                 times: SlotTimes, calendar: Calendar) {
        let day = DayStamp(now, calendar: calendar)
        // Đang tạm ngưng thì hôm nay không có cữ nào, không có gì để hỏi.
        if let end = history.last, end.until > now, end.slotDoses[PastDoses.pauseKey] != nil { return nil }
        guard let last = takenAt.filter({ DayStamp($0, calendar: calendar) == day }).max() else { return nil }
        // Lưu mà không đổi lịch (chỉ đổi tên) thì không hỏi. "Cữ mới" so với lịch đang áp cho hôm nay.
        guard new.filter({ $0.value > 0 }) != current.filter({ $0.value > 0 }) else { return nil }
        let known = history.last.map { $0.until > now ? $0.slotDoses : current } ?? current
        // Hôm nay không phải ngày uống theo lịch nào thì lịch đó không có cữ nào hôm nay.
        func today(_ raw: [String: Int], _ slot: Slot) -> Int { DayRule(raw: raw)?.includes(day) == false ? 0 : raw[slot.rawValue] ?? 0 }
        let added = Slot.allCases.filter {
            today(new, $0) > 0 && today(known, $0) <= 0
                && DoseKey(day: day, slot: $0).start(times: times, calendar: calendar) >= now
        }
        guard !added.isEmpty else { return nil }
        let names = added.map(\.title).joined(separator: ", ")
        message = tr("Đã uống lúc \(clockHHmm(last, calendar: calendar)). Cữ \(names) mới bắt đầu từ khi nào? Chọn \"Từ ngày mai\" thì hôm nay vẫn theo lịch cũ.")
    }
}

public struct MedPlan: Identifiable, Hashable, Codable, Sendable {
    public var id: UUID
    public var startDay: DayStamp
    /// Cữ đầu tiên của lịch; nil thì bắt đầu từ Sáng của `startDay`.
    public var startKey: DoseKey?
    /// Cữ cuối cùng của lịch (gồm cả nó); nil thì không giới hạn.
    public var endKey: DoseKey?
    /// Số viên mỗi cữ; cữ có giá trị < 1 coi như không uống.
    public var doses: [Slot: Int]
    /// Ngày nào uống; nil = mỗi ngày.
    public var rule: DayRule?
    /// Số viên ban đầu cộng mọi lần mua thêm.
    public var totalPills: Int
    public var spacing: Spacing
    /// Các lịch trước mỗi lần sửa, cũ nhất trước; nil = chưa sửa lần nào.
    public var past: [Phase]?
    /// Người uống; nil = chủ máy.
    public var person: String?

    public struct Phase: Hashable, Codable, Sendable {
        /// Cữ đầu tiên chưa quá hạn lúc sửa: các cữ trước nó giữ nguyên lịch cũ.
        public var openFrom: DoseKey
        /// Cữ đầu tiên chưa tới giờ lúc sửa: từ nó theo hẳn lịch mới.
        public var before: DoseKey
        public var doses: [Slot: Int]
        public var rule: DayRule?
        /// true: đoạn tạm ngưng, không phải hết thuốc.
        public var paused: Bool?

        public init(until: Date, doses: [Slot: Int], rule: DayRule? = nil, paused: Bool? = nil, times: SlotTimes, calendar: Calendar) {
            openFrom = .firstExpiring(after: until, times: times, calendar: calendar)
            before = .firstStarting(atOrAfter: until, times: times, calendar: calendar)
            self.doses = doses
            self.rule = rule
            self.paused = paused
        }
    }

    /// Đang tạm ngưng: ngày uống lại; nil khi không ngưng.
    public func pausedUntil(_ today: DayStamp) -> DayStamp? {
        past?.last.flatMap { $0.paused == true && $0.openFrom.day > today ? max($0.openFrom.day, effectiveStart.day) : nil }
    }

    public init(id: UUID, startDay: DayStamp, startKey: DoseKey? = nil, endKey: DoseKey? = nil,
                doses: [Slot: Int], rule: DayRule? = nil, totalPills: Int, spacing: Spacing, past: [Phase]? = nil, person: String? = nil) {
        self.id = id
        self.startDay = startDay
        self.startKey = startKey
        self.endKey = endKey
        self.doses = doses
        self.rule = rule
        self.totalPills = totalPills
        self.spacing = spacing
        self.past = past
        self.person = person
    }

    /// Cữ của lịch HIỆN TẠI; tính theo một cữ cụ thể thì dùng `pills(at: DoseKey)`.
    public var slots: Set<Slot> { Set(doses.filter { $0.value >= 1 }.keys) }

    /// Số viên của buổi này trong một ngày CÓ uống; ngày cụ thể thì dùng `pills(at: DoseKey)`.
    public func pills(at slot: Slot) -> Int { max(doses[slot] ?? 0, 0) }

    private static func pills(_ doses: [Slot: Int], _ rule: DayRule?, at key: DoseKey) -> Int {
        rule?.includes(key.day) == false ? 0 : max(doses[key.slot] ?? 0, 0)
    }

    /// Số viên của đúng cữ (ngày, buổi) theo lịch có hiệu lực lúc đó.
    /// Cữ đã tới giờ mà chưa quá hạn lúc sửa: theo lịch mới ngay, riêng cữ mới thêm thì không tính (như thuốc mới tạo).
    /// `keepOld`: cữ đã bỏ qua nên vẫn giữ lịch cũ.
    public func pills(at key: DoseKey, keepOld: Bool = false) -> Int {
        guard let past, let first = past.first else { return Self.pills(doses, rule, at: key) }
        var n = Self.pills(first.doses, first.rule, at: key)
        for (i, edit) in past.enumerated() where key >= edit.openFrom {
            if key >= edit.before || (!keepOld && n > 0) {
                n = i + 1 < past.count ? Self.pills(past[i + 1].doses, past[i + 1].rule, at: key) : Self.pills(doses, rule, at: key)
            }
        }
        return n
    }

    /// Vì sao cữ này không uống: đã hết sạch thuốc (`PastDoses.outOfStock`) hay đang tạm ngưng; nil khi lịch vốn không có cữ này.
    func gapReason(at key: DoseKey) -> String? {
        guard let past, contains(key), Self.pills(doses, rule, at: key) > 0, pills(at: key) == 0 else { return nil }
        return past.indices.dropFirst().first { !past[$0].doses.values.contains { $0 > 0 } && key >= past[$0 - 1].openFrom && key < past[$0].before }
            .map { past[$0].paused == true ? tr("Tạm ngưng") : tr("Hết thuốc") }
    }

    public var effectiveStart: DoseKey { startKey ?? DoseKey(day: startDay, slot: .sang) }

    /// Cữ nằm trong khoảng [đầu, cuối] của lịch (chưa xét thuốc có uống ở cữ đó hay không).
    func contains(_ key: DoseKey) -> Bool { key >= effectiveStart && key <= (endKey ?? key) }
}

public struct Intake: Hashable, Codable, Sendable {
    public var medID: UUID
    public var key: DoseKey
    public var takenAt: Date
    public var pills: Int

    public init(medID: UUID, key: DoseKey, takenAt: Date, pills: Int) {
        self.medID = medID
        self.key = key
        self.takenAt = takenAt
        self.pills = pills
    }
}

/// Ghi nhận xếp theo thuốc rồi theo cữ, dựng một lần để mỗi lần vẽ không quét lại cả lịch sử.
struct IntakeIndex: Sendable {
    var byMed: [UUID: [DoseKey: [Intake]]] = [:]
    var pills: [UUID: Int] = [:]
    var lastKey: [UUID: DoseKey] = [:]

    init(_ intakes: [Intake]) {
        for i in intakes {
            byMed[i.medID, default: [:]][i.key, default: []].append(i)
            pills[i.medID, default: 0] += i.pills
            lastKey[i.medID] = max(lastKey[i.medID] ?? i.key, i.key)
        }
    }

    func has(_ medID: UUID, at key: DoseKey) -> Bool { byMed[medID]?[key] != nil }
}

public struct Snapshot: Sendable {
    public var meds: [MedPlan]
    public var intakes: [Intake] { didSet { index = IntakeIndex(intakes) } }
    public var snoozes: [DoseKey: Date]
    public var skips: Set<DoseKey>
    public var times: SlotTimes
    public var calendar: Calendar
    public var reminder: ReminderRule
    /// Lần uống ngoài lịch của cùng loại thuốc (thuốc khi cần trùng tên), để cữ theo lịch cũng cảnh báo.
    public var outside: [UUID: [Date]] = [:]
    /// Giới hạn của thuốc khi cần cùng loại, khi vừa có lần uống khi cần.
    public var relief: [UUID: [ReliefLoad]] = [:]
    /// Lần uống của thuốc cùng tên nhưng khác mã; chỉ điền cho thuốc không uống mỗi ngày.
    public var twins: [UUID: [Date]] = [:]
    private(set) var index: IntakeIndex

    public init(meds: [MedPlan], intakes: [Intake], snoozes: [DoseKey: Date], skips: Set<DoseKey> = [],
                times: SlotTimes, calendar: Calendar, reminder: ReminderRule = .standard) {
        self.meds = meds
        self.intakes = intakes
        self.index = IntakeIndex(intakes)
        self.snoozes = snoozes
        self.skips = skips
        self.times = times
        self.calendar = calendar
        self.reminder = reminder
    }

    static let maxScanDays = 3650

    /// Số viên của thuốc ở cữ này, có xét cữ đã bỏ qua.
    public func pills(_ med: MedPlan, at key: DoseKey) -> Int { med.pills(at: key, keepOld: skips.contains(key)) }

    public func remaining(_ med: MedPlan) -> Int {
        med.totalPills - (index.pills[med.id] ?? 0)
    }

    /// Cữ cuối cùng mà số viên còn lại đủ uống, tính từ `now`; nil khi không còn liều nào.
    public func lastCoveredKey(_ med: MedPlan, now: Date) -> DoseKey? {
        var pills = remaining(med)
        let taken = index.byMed[med.id] ?? [:]
        let today = DayStamp(now, calendar: calendar)
        var last: DoseKey?
        for offset in 0..<Self.maxScanDays {
            let day = today.adding(days: offset, calendar: calendar)
            guard day >= med.effectiveStart.day else { continue }
            for slot in Slot.allCases {
                let k = DoseKey(day: day, slot: slot)
                let need = med.pills(at: k)
                guard need > 0, k >= med.effectiveStart else { continue }
                if let end = med.endKey, k > end { return last }
                // Cữ đã bỏ qua sẽ không bao giờ uống nên không giữ chỗ viên thuốc.
                guard k.cutoff(times: times, calendar: calendar) > now, taken[k] == nil, !skips.contains(k) else { continue }
                guard pills >= need else { return last }
                pills -= need
                last = k
            }
        }
        return last
    }

    public func lastCoveredDay(_ med: MedPlan, now: Date) -> DayStamp? {
        lastCoveredKey(med, now: now)?.day
    }

    /// Số ngày từ hôm nay tới `lastCoveredDay`, tính cả hai đầu; 0 khi không còn liều nào.
    public func daysCovered(_ med: MedPlan, now: Date) -> Int {
        guard let end = lastCoveredDay(med, now: now) else { return 0 }
        return DayStamp(now, calendar: calendar).days(until: end, calendar: calendar) + 1
    }

    public func isScheduled(_ med: MedPlan, at key: DoseKey, now: Date) -> Bool {
        // Cữ đã ghi uống luôn được giữ, kể cả khi lịch lúc đó (theo lịch sử sửa) không có cữ này, hay khi đổi giờ cữ
        // làm mốc đầu/cuối của đợt lệch đi một cữ.
        if index.has(med.id, at: key) { return med.past != nil || med.pills(at: key) > 0 }
        guard med.contains(key) else { return false }
        guard pills(med, at: key) > 0 else { return false }
        if key.cutoff(times: times, calendar: calendar) <= now {
            if remaining(med) >= pills(med, at: key) { return true }
            guard let lastTaken = index.lastKey[med.id] else { return false }
            return key <= lastTaken
        }
        guard let last = lastCoveredKey(med, now: now) else { return false }
        return key <= last
    }
}

extension Snapshot {
    /// Thuốc còn đủ không quá `days` ngày, trừ `excluding` (thuốc của đợt "Dùng lại": đủ đúng số viên của đợt).
    public func lowStockMeds(days: Int, now: Date, excluding: Set<UUID>) -> [MedPlan] {
        meds.filter { !excluding.contains($0.id) && daysCovered($0, now: now) <= days }
    }

    /// Lần uống cuối của thuốc đã hết sạch (không còn đủ viên cho cữ nào); nil khi còn thuốc hoặc chưa uống lần nào.
    public func ranOut(_ med: MedPlan, now: Date) -> Intake? {
        var med = med
        med.endKey = nil
        guard lastCoveredKey(med, now: now) == nil, let key = index.lastKey[med.id] else { return nil }
        return index.byMed[med.id]?[key]?.max { $0.takenAt < $1.takenAt }
    }

    /// Cữ gần nhất còn phải uống của riêng thuốc này (gồm cữ đang tới giờ); nil khi không có trong tầm đặt báo thức.
    public func nextDose(of med: MedPlan, now: Date) -> DoseKey? {
        let today = DayStamp(now, calendar: calendar)
        return (0..<Self.maxAlarmDays).lazy.flatMap { offset in
            Slot.allCases.map { DoseKey(day: today.adding(days: offset, calendar: calendar), slot: $0) }
        }.first {
            $0.cutoff(times: times, calendar: calendar) > now && !skips.contains($0) && !index.has(med.id, at: $0) && isScheduled(med, at: $0, now: now)
        }
    }

    /// Mọi thuốc trong nhóm đã tới lúc bắt đầu mà không còn cữ nào phải uống. Tập rỗng hay thuốc không thấy thì chưa coi là hết.
    public func isFinished(_ medIDs: Set<UUID>, now: Date) -> Bool {
        guard !medIDs.isEmpty else { return false }
        let found = meds.filter { medIDs.contains($0.id) }
        return found.count == medIDs.count && found.allSatisfy {
            now >= $0.effectiveStart.start(times: times, calendar: calendar) && lastCoveredKey($0, now: now) == nil
        }
    }
}
