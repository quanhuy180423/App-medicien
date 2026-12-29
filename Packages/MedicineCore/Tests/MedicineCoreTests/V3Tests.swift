import Foundation
import Testing
@testable import MedicineCore

private func snap(_ meds: [MedPlan], intakes: [Intake] = [], snoozes: [DoseKey: Date] = [:],
                  skips: Set<DoseKey> = [], reminder: ReminderRule = .standard) -> Snapshot {
    Snapshot(meds: meds, intakes: intakes, snoozes: snoozes, skips: skips, times: .standard, calendar: vnCal,
             reminder: reminder)
}

private func take(_ m: MedPlan, _ k: DoseKey, at: Date) -> Intake {
    Intake(medID: m.id, key: k, takenAt: at, pills: m.pills(at: k.slot))
}

@Test func perSlotDosesCoverage() {
    let m = med(start: 16, doses: [.sang: 1, .toi: 2], total: 6)
    #expect(m.slots == [.sang, .toi] && m.pills(at: .toi) == 2 && m.pills(at: .trua) == 0)
    #expect(snap([m]).lastCoveredKey(m, now: oct(16, 7, 0)) == key(17, .toi))
    // Cữ có 0 viên không được tính.
    #expect(med(start: 16, doses: [.sang: 1, .trua: 0], total: 6).slots == [.sang])
}

@Test func skippedStatusSilencesAlarms() {
    let m = med(start: 16, slots: [.sang, .trua], total: 30)
    let s = snap([m], intakes: [take(m, key(16, .sang), at: oct(16, 8, 1))], skips: [key(16, .trua)])
    #expect(s.status(of: key(16, .trua), now: oct(16, 12, 5)) == .skipped)
    #expect(!DoseStatus.skipped.isOpenish)
    #expect(s.featured(now: oct(16, 12, 5)) != key(16, .trua))
    #expect(!s.alarmOccurrences(now: oct(16, 12, 5)).contains { $0.key == key(16, .trua) })
}

@Test func ringChainNoSnooze() {
    let s = snap([med(start: 16, slots: [.trua], total: 30)])
    #expect(s.ringTimes(of: key(16, .trua)) == [oct(16, 12, 0), oct(16, 12, 10), oct(16, 12, 20)])
    #expect(s.ringNumber(of: key(16, .trua), now: oct(16, 12, 15)) == 2)
    #expect(s.ringNumber(of: key(16, .trua), now: oct(16, 11, 59)) == 0)
}

@Test func ringChainWithSnooze() {
    let s = snap([med(start: 16, slots: [.trua], total: 30)], snoozes: [key(16, .trua): oct(16, 12, 11)])
    #expect(s.ringTimes(of: key(16, .trua)) == [oct(16, 12, 0), oct(16, 12, 11), oct(16, 12, 21)])
}

// Trước đây kỳ vọng ba lần reo gốc: sai, vì nút đã hứa nhắc lại lúc hết hoãn thì phải có lần reo đó (T-26).
@Test func ringChainCapsAfterLateSnooze() {
    let s = snap([med(start: 16, slots: [.trua], total: 30)], snoozes: [key(16, .trua): oct(16, 12, 31)])
    #expect(s.ringTimes(of: key(16, .trua)) == [oct(16, 12, 0), oct(16, 12, 10), oct(16, 12, 31)])
    #expect(s.alarmOccurrences(now: oct(16, 12, 21), horizonDays: 1).filter { $0.key == key(16, .trua) }.map(\.fireDate) == [oct(16, 12, 31)])
}

@Test func secondSnoozeStillRings() {
    // Hoãn lần hai lúc 12:22 đến 12:32.
    let s = snap([med(start: 16, slots: [.trua], total: 30)], snoozes: [key(16, .trua): oct(16, 12, 32)])
    #expect(s.ringTimes(of: key(16, .trua)).last == oct(16, 12, 32))
    #expect(s.ringNumber(of: key(16, .trua), now: oct(16, 12, 32)) == 3)
}

@Test func snoozeBeforeMovedSlotTimeIsIgnored() {
    let m = med(start: 16, slots: [.trua], total: 30)
    func rings(truaAt hour: Int, _ minute: Int) -> [Date] {
        var times = SlotTimes.standard
        times.trua = TimeOfDay(hour: hour, minute: minute)
        return Snapshot(meds: [m], intakes: [], snoozes: [key(16, .trua): oct(16, 12, 15)], times: times, calendar: vnCal)
            .ringTimes(of: key(16, .trua))
    }
    #expect(rings(truaAt: 15, 0) == [oct(16, 15, 0), oct(16, 15, 10), oct(16, 15, 20)])
    // Dời tới 12:10, hoãn đến 12:15 còn hiệu lực: vẫn reo đúng giờ cữ mới dù cách mốc hoãn chưa tới một lần nhắc.
    #expect(rings(truaAt: 12, 10) == [oct(16, 12, 10), oct(16, 12, 15), oct(16, 12, 25)])
}

@Test func expiredSnoozeKeepsChain() {
    let s = snap([med(start: 16, slots: [.trua], total: 30)], snoozes: [key(16, .trua): oct(16, 12, 11)])
    let planned = s.alarmOccurrences(now: oct(16, 12, 5), horizonDays: 1).filter { $0.key == key(16, .trua) }
    let later = s.alarmOccurrences(now: oct(16, 12, 12), horizonDays: 1).filter { $0.key == key(16, .trua) }
    #expect(later.map(\.fireDate) == [oct(16, 12, 21)])
    #expect(later.map(\.id) == planned.suffix(1).map(\.id))
}

@Test func customRule() {
    // Quy tắc tuỳ chỉnh: 5 phút × 5 lần.
    let s = snap([med(start: 16, slots: [.toi], total: 30)], reminder: ReminderRule(interval: 300, maxRings: 5))
    #expect(s.ringTimes(of: key(16, .toi)) == [oct(16, 18, 30), oct(16, 18, 35), oct(16, 18, 40), oct(16, 18, 45), oct(16, 18, 50)])
}

@Test func lateIntake() {
    let m = med(start: 16, slots: [.trua], total: 30)
    let s = snap([m])
    #expect(!s.isLate(take(m, key(16, .trua), at: oct(16, 12, 9))))
    #expect(s.isLate(take(m, key(16, .trua), at: oct(16, 12, 10))))
}

@Test func adherenceSevenDays() {
    let m = med(start: 10, slots: [.sang, .toi], total: 100)
    var intakes: [Intake] = []
    for day in 10...15 {
        intakes.append(take(m, key(day, .sang), at: oct(day, 8, 1)))
        if day != 13 { intakes.append(take(m, key(day, .toi), at: oct(day, 18, 31))) }
    }
    intakes.append(take(m, key(16, .sang), at: oct(16, 8, 1)))
    let r = snap([m], intakes: intakes).adherence(days: 7, now: oct(16, 9, 0))
    #expect(r.taken == 12 && r.total == 13)
    // Bỏ qua vào total, không vào taken; cữ hôm nay còn mở không tính.
    let other = med(start: 10, slots: [.sang], total: 100)
    let r2 = snap([other], intakes: [take(other, key(15, .sang), at: oct(15, 8, 1))], skips: [key(14, .sang)])
        .adherence(days: 3, now: oct(16, 9, 0))
    #expect(r2.taken == 1 && r2.total == 2)
}

@Test func skippedKeyDoesNotReservePills() {
    let m = med(start: 16, doses: [.sang: 1, .toi: 1], total: 2)
    #expect(snap([m]).lastCoveredKey(m, now: oct(16, 7, 0)) == key(16, .toi))
    #expect(snap([m], skips: [key(16, .sang)]).lastCoveredKey(m, now: oct(16, 7, 0)) == key(17, .sang))
}

/// Cữ uống thiếu chỉ vào tổng khi đã hết hạn.
@Test func adherenceCountsPartialOnlyAfterCutoff() {
    let a = med(start: 16, slots: [.sang], total: 30)
    let b = med(start: 16, slots: [.sang], total: 30)
    let s = snap([a, b], intakes: [take(a, key(16, .sang), at: oct(16, 8, 1))])
    let open = s.adherence(days: 1, now: oct(16, 9, 0))
    #expect(open.taken == 0 && open.total == 0)
    let closed = s.adherence(days: 1, now: oct(16, 18, 30))
    #expect(closed.taken == 0 && closed.total == 1)
}
