import Foundation

/// Tờ lịch uống thuốc in ra giấy: mỗi cữ một khung, thuốc nào mấy viên. Giấy không tự cập nhật nên phải ghi ngày in.
public struct WallSchedule: Equatable, Sendable {
    public struct Section: Equatable, Sendable {
        public var title: String
        public var lines: [String]
    }

    public var sections: [Section]

    /// `courseOnly`: thuốc của đợt có số liều định trước (đợt "Dùng lại"): uống đủ là thôi, dù hộp còn dư.
    public init(_ snapshot: Snapshot, names: [UUID: String], relief: [ReliefMed], courseOnly: Set<UUID> = [], now: Date) {
        let today = DayStamp(now, calendar: snapshot.calendar)
        let ends = Dictionary(uniqueKeysWithValues: snapshot.meds.filter { courseOnly.contains($0.id) }.map { ($0.id, snapshot.lastCoveredDay($0, now: now)) })
        let meds = snapshot.meds.filter { ends[$0.id] != .some(nil) }
        sections = Slot.allCases.compactMap { slot in
            let lines = meds.filter { $0.pills(at: slot) >= 1 }.map { med -> String in
                tr("\(names[med.id] ?? tr("Thuốc")): \(med.pills(at: slot)) viên") + Self.days(med, slot, from: today, end: ends[med.id] ?? nil)
            }.sorted()
            return lines.isEmpty ? nil : Section(title: "\(slot.title) \(snapshot.times[slot].text)", lines: lines)
        }
        if !relief.isEmpty { sections.append(Section(title: tr("Chỉ uống khi cần"), lines: relief.map { "\($0.name): \($0.ruleText)" }.sorted())) }
    }

    /// Thuốc không uống mỗi ngày, chưa bắt đầu hay có ngày hết phải nói rõ: người đọc giấy dễ tưởng cữ nào cũng uống.
    private static func days(_ med: MedPlan, _ slot: Slot, from today: DayStamp, end: DayStamp?) -> String {
        func dm(_ d: DayStamp) -> String { d.dm }
        let paused = med.pausedUntil(today)
        // Lịch vừa đổi mà hôm nay chưa áp dụng ("Từ ngày mai", hay cữ mới thêm đã qua giờ).
        let edited = med.past?.last.map { $0.openFrom.day > today || med.pills(at: DoseKey(day: today, slot: slot)) == 0 ? $0.before.day : today } ?? today
        let first = max(today, med.effectiveStart.day, paused ?? edited)
        var text = paused.map { tr(". ĐANG TẠM NGƯNG, uống lại từ \(dm($0))") } ?? (first > today ? tr(". Bắt đầu từ \(dm(first))") : "")
        switch med.rule {
        case .weekdays?: text += tr(". CHỈ \(med.rule!.text)")
        case .every(let gap, _)?:
            let next = med.rule!.next(from: first), all = (0..<6).map { DayStamp(ordinal: next.ordinal + $0 * gap) }, listed = all.filter { $0 <= end ?? $0 }
            text += tr(". KHÔNG uống mỗi ngày, chỉ các ngày ") + listed.map(dm).joined(separator: ", ") + (listed.count == all.count ? tr(". Sau đó in tờ mới") : "")
        case nil: break
        }
        return text + (end.map { tr(". Uống đến hết \(dm($0)) rồi thôi") } ?? "")
    }
}
