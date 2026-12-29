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
}
