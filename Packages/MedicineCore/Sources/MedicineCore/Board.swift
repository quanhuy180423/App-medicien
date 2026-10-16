import Foundation

public enum DoseStatus: Hashable, Sendable {
    case notYet, due, snoozed(until: Date), taken(at: Date), partial(taken: Int, of: Int), missed

    /// Cữ còn cần người dùng xử lý.
    public var isOpenish: Bool {
        switch self {
        case .due, .snoozed, .partial: true
        case .notYet, .taken, .missed: false
        }
    }
}

extension Snapshot {
    public func scheduledMeds(at key: DoseKey, now: Date) -> [MedPlan] {
        meds.filter { isScheduled($0, at: key, now: now) }
    }

    /// Chỉ các cữ có thuốc, theo thứ tự cữ.
    public func keys(on day: DayStamp, now: Date) -> [DoseKey] {
        Slot.allCases.map { DoseKey(day: day, slot: $0) }.filter { !scheduledMeds(at: $0, now: now).isEmpty }
    }

    /// nil khi cữ không có thuốc.
    public func status(of key: DoseKey, now: Date) -> DoseStatus? {
        let scheduled = scheduledMeds(at: key, now: now)
        guard !scheduled.isEmpty else { return nil }
        let ids = Set(scheduled.map(\.id))
        let here = intakes.filter { $0.key == key && ids.contains($0.medID) }
        let taken = Set(here.map(\.medID)).count
        if taken == scheduled.count { return .taken(at: here.map(\.takenAt).max()!) }
        if taken > 0 { return .partial(taken: taken, of: scheduled.count) }
        if now < key.start(times: times, calendar: calendar) { return .notYet }
        if now >= key.cutoff(times: times, calendar: calendar) { return .missed }
        if let until = snoozes[key], until > now { return .snoozed(until: until) }
        return .due
    }

    public func featured(now: Date) -> DoseKey? {
        let today = keys(on: DayStamp(now, calendar: calendar), now: now)
        let statuses = today.map { ($0, status(of: $0, now: now)) }
        if let open = statuses.first(where: { k, s in
            (s?.isOpenish ?? false) && now < k.cutoff(times: times, calendar: calendar)
        }) { return open.0 }
        return statuses.first(where: { $0.1 == .notYet })?.0
    }

    /// Thuốc chưa ghi nhận ở cữ này mà lần uống trước còn quá gần: ID thuốc → giờ lần uống trước.
    public func spacingWarnings(at key: DoseKey, now: Date) -> [UUID: Date] {
        var result: [UUID: Date] = [:]
        for med in scheduledMeds(at: key, now: now) {
            guard case .warn(let hours) = med.spacing else { continue }
            let mine = intakes.filter { $0.medID == med.id }
            guard !mine.contains(where: { $0.key == key }),
                  let last = mine.filter({ $0.key < key }).map(\.takenAt).max(),
                  now.timeIntervalSince(last) < hours * 3600 else { continue }
            result[med.id] = last
        }
        return result
    }

    public func lockScreenMedIDs(at key: DoseKey, now: Date) -> [UUID] {
        let warned = spacingWarnings(at: key, now: now)
        return scheduledMeds(at: key, now: now).map(\.id).filter { id in
            warned[id] == nil && !intakes.contains { $0.medID == id && $0.key == key }
        }
    }

    public func medIDsToRecord(_ requested: [UUID], at key: DoseKey) -> [UUID] {
        let done = Set(intakes.lazy.filter { $0.key == key }.map(\.medID))
        return requested.filter { !done.contains($0) }
    }
}
