import Foundation
import Testing
@testable import MedicineCore

private func snap(_ meds: [MedPlan], intakes: [Intake] = []) -> Snapshot {
    Snapshot(meds: meds, intakes: intakes, snoozes: [:], times: .standard, calendar: vnCal)
}

private func take(_ m: MedPlan, _ k: DoseKey, at: Date) -> Intake {
    Intake(medID: m.id, key: k, takenAt: at, pills: m.pills(at: k.slot))
}

private func medA(total: Int = 30) -> MedPlan { med(start: 16, doses: [.sang: 1, .toi: 1], total: total) }

@Test func firstAndLastStarting() {
    let t = SlotTimes.standard
    #expect(DoseKey.firstStarting(atOrAfter: oct(16, 15, 0), times: t, calendar: vnCal) == key(16, .toi))
    #expect(DoseKey.firstStarting(atOrAfter: oct(16, 19, 0), times: t, calendar: vnCal) == key(17, .sang))
    #expect(DoseKey.firstStarting(atOrAfter: oct(16, 12, 0), times: t, calendar: vnCal) == key(16, .trua))
    #expect(DoseKey.lastStarting(atOrBefore: oct(16, 15, 0), times: t, calendar: vnCal) == key(16, .trua))
    #expect(DoseKey.lastStarting(atOrBefore: oct(16, 7, 0), times: t, calendar: vnCal) == key(15, .toi))
    #expect(DoseKey.lastStarting(atOrBefore: oct(16, 12, 0), times: t, calendar: vnCal) == key(16, .trua))
}

@Test func startKeySkipsEarlierSlots() {
    var a = medA()
    a.startKey = key(16, .toi)
    let s = snap([a])
    #expect(s.status(of: key(16, .sang), now: oct(16, 19, 0)) == nil)
    #expect(s.keys(on: key(16, .sang).day, now: oct(16, 19, 0)) == [key(16, .toi)])
}

@Test func startKeyBoundsCoverageBeforeCutoff() {
    // Sáng/Trưa còn chưa hết hạn lúc 15:00 nên chỉ mốc đầu mới loại được chúng.
    var a = medA(total: 1)
    a.startKey = key(16, .toi)
    let s = snap([a])
    #expect(s.lastCoveredKey(a, now: oct(16, 15, 0)) == key(16, .toi))
    #expect(s.status(of: key(16, .sang), now: oct(16, 15, 0)) == nil)
}

@Test func endKeyBoundsSchedule() {
    var a = medA()
    a.endKey = key(16, .sang)
    let s = snap([a])
    let now = oct(16, 9, 0)
    #expect(!s.isScheduled(a, at: key(16, .toi), now: now))
    #expect(s.lastCoveredKey(a, now: now) == key(16, .sang))
    // Cữ Tối đã hết hạn (sau 0:00): chỉ mốc cuối mới loại được nó; cữ Sáng vẫn thuộc lịch.
    #expect(!s.isScheduled(a, at: key(16, .toi), now: oct(17, 1, 0)))
    #expect(s.isScheduled(a, at: key(16, .sang), now: oct(17, 1, 0)))
    let occ = s.alarmOccurrences(now: now)
    #expect(!occ.contains { $0.key == key(16, .toi) || $0.key.day == key(17, .sang).day })
}

@Test func emptyGroupIsNotFinished() {
    #expect(!snap([medA()]).isFinished([], now: oct(16, 19, 0)))
}

@Test func finishedWhenNoCoverage() {
    let a = medA(total: 2)
    let taken = [take(a, key(16, .sang), at: oct(16, 8, 1)), take(a, key(16, .toi), at: oct(16, 18, 31))]
    #expect(snap([a], intakes: taken).isFinished([a.id], now: oct(16, 19, 0)))
    let b = medA(total: 3)
    let taken3 = [take(b, key(16, .sang), at: oct(16, 8, 1)), take(b, key(16, .toi), at: oct(16, 18, 31))]
    #expect(!snap([b], intakes: taken3).isFinished([b.id], now: oct(16, 19, 0)))
    // Thuốc không thấy trong snapshot thì không đóng nhóm.
    #expect(!snap([a], intakes: taken).isFinished([a.id, UUID()], now: oct(16, 19, 0)))
}

@Test func notFinishedBeforeStart() {
    var a = medA(total: 0)
    a.startKey = key(20, .sang)
    #expect(!snap([a]).isFinished([a.id], now: oct(16, 9, 0)))
}

@Test func reuseMath() {
    #expect(ReuseMath.doses(days: 5, perDay: 2) == 10)
    #expect(ReuseMath.days(doses: 10, perDay: 3) == 4)
    #expect(ReuseMath.slots(perDay: 2) == [.sang, .toi] && ReuseMath.slots(perDay: 3) == [.sang, .trua, .toi])
    #expect(ReuseMath.lastKey(from: key(16, .toi), slots: [.sang, .toi], doses: 10, calendar: vnCal) == key(21, .sang))
    #expect(ReuseMath.lastKey(from: key(16, .sang), slots: [.sang, .trua, .toi], doses: 10, calendar: vnCal) == key(19, .sang))
    // Giữ lịch cũ: thuốc 1 viên mỗi sáng vẫn là 1 viên mỗi ngày, không thành 2.
    #expect(ReuseMath.pills([.sang: 1], from: key(16, .toi), through: key(20, .toi)) == 4)
    #expect(ReuseMath.pills([.sang: 1, .toi: 2], from: key(16, .toi), through: key(18, .sang)) == 6)
}

/// Hết thuốc ngày 3, mua thêm ngày 20 lúc 8:30: khoảng trống không phải "Quên", cữ sáng đang tới giờ vẫn uống được.
@Test func outOfStockDaysAreNotForgotten() {
    let id = UUID(), schedule = ["sang": 1]
    func snap(_ past: [PastDoses], total: Int) -> Snapshot {
        let plan = MedPlan(id: id, slotDoses: schedule, past: past, totalPills: total, startDate: oct(1, 7, 0), endDate: nil, spacing: .off,
                           calendar: vnCal, times: .standard)
        return Snapshot(meds: [plan], intakes: (1...3).map { Intake(medID: id, key: key($0, .sang), takenAt: oct($0, 8, 5), pills: 1) },
                        snoozes: [:], times: .standard, calendar: vnCal)
    }
    let empty = snap([], total: 3), now = oct(20, 8, 30)
    #expect(empty.ranOut(empty.meds[0], now: oct(3, 8, 6))?.takenAt == oct(3, 8, 5))
    #expect(empty.ranOut(snap([], total: 9).meds[0], now: oct(3, 8, 6)) == nil)
    let past = PastDoses.outOfStock([], current: schedule, lastTaken: key(3, .sang), now: now, times: .standard, calendar: vnCal)
    let after = snap(past, total: 33)
    #expect(after.adherence(days: 20, now: now) == (3, 3))
    #expect(after.reportCell(key(10, .sang), now: now) == "Hết thuốc" && after.reportCell(key(10, .toi), now: now) == "-")
    #expect(after.reportCell(key(3, .sang), now: now) == "08:05" || after.reportCell(key(3, .sang), now: now) == "8:05")
    #expect(after.status(of: key(20, .sang), now: now).map { if case .due = $0 { true } else { false } } == true)
    #expect(after.status(of: key(21, .sang), now: now) != nil)
    // Mua lúc 1 giờ sáng: cữ sáng hôm đó vẫn uống, và không bị coi là đang chờ lịch mới.
    let night = oct(20, 1, 0), early = PastDoses.outOfStock([], current: schedule, lastTaken: key(3, .sang), now: night, times: .standard, calendar: vnCal)
    #expect(!PastDoses.isWaiting(early, now: night))
    #expect(snap(early, total: 33).status(of: key(20, .sang), now: oct(20, 8, 1)).map { if case .due = $0 { true } else { false } } == true)
    #expect(snap(early, total: 33).adherence(days: 20, now: night) == (3, 3))
    // Mua ngay trong ngày: chưa có khoảng trống nào để ghi.
    #expect(PastDoses.outOfStock([], current: schedule, lastTaken: key(3, .sang), now: oct(3, 8, 10), times: .standard, calendar: vnCal).isEmpty)
}
