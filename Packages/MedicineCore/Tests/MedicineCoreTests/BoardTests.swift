import Foundation
import Testing
@testable import MedicineCore

private func take(_ m: MedPlan, _ k: DoseKey, at: Date) -> Intake {
    Intake(medID: m.id, key: k, takenAt: at, pills: m.pills(at: k.slot))
}

private func snap(_ meds: [MedPlan], _ intakes: [Intake] = [], snoozes: [DoseKey: Date] = [:],
                  times: SlotTimes = .standard) -> Snapshot {
    Snapshot(meds: meds, intakes: intakes, snoozes: snoozes, times: times, calendar: vnCal)
}

private let A = med(start: 16, slots: [.sang, .trua], total: 30)
private let B = med(start: 16, slots: [.trua], total: 30)

@Test func statusTimeline() {
    let k = key(16, .trua)
    let s = snap([A, B], snoozes: [k: oct(16, 12, 15)])
    #expect(s.status(of: k, now: oct(16, 11, 59)) == .notYet)
    #expect(s.status(of: k, now: oct(16, 12, 5)) == .snoozed(until: oct(16, 12, 15)))
    #expect(s.status(of: k, now: oct(16, 12, 16)) == .due)
    #expect(snap([A, B]).status(of: k, now: oct(16, 12, 5)) == .due)
}

@Test func takenAndPartial() {
    let k = key(16, .trua)
    let both = snap([A, B], [take(A, k, at: oct(16, 12, 1)), take(B, k, at: oct(16, 12, 3))])
    #expect(both.status(of: k, now: oct(16, 12, 5)) == .taken(at: oct(16, 12, 3)))
    let one = snap([A, B], [take(A, k, at: oct(16, 12, 1))])
    #expect(one.status(of: k, now: oct(16, 12, 5)) == .partial(taken: 1, of: 2))
    #expect(one.intakes(at: k).map(\.medID) == [A.id] && one.intakes(at: key(16, .sang)).isEmpty)
    #expect(DoseStatus.partial(taken: 1, of: 2).isOpenish)
    #expect(DoseStatus.due.isOpenish)
    #expect(DoseStatus.snoozed(until: oct(16, 12, 15)).isOpenish)
    #expect(!DoseStatus.notYet.isOpenish && !DoseStatus.missed.isOpenish && !DoseStatus.taken(at: oct(16, 12, 3)).isOpenish)
}

@Test func morningOpenUntilEvening() {
    let k = key(16, .sang)
    let s = snap([A, B])
    #expect(s.status(of: k, now: oct(16, 12, 40)) == .due)
    #expect(s.status(of: k, now: oct(16, 18, 31)) == .missed)
}

@Test func eveningMissedAfterMidnight() {
    let C = med(start: 16, slots: [.toi], total: 30)
    #expect(snap([C]).status(of: key(16, .toi), now: oct(17, 0, 1)) == .missed)
}

@Test func featuredPicksEarliestOpen() {
    let C = med(start: 16, slots: [.toi], total: 30)
    let now = oct(16, 12, 5)
    #expect(snap([A, B, C]).featured(now: now) == key(16, .sang))
    let sangDone = take(A, key(16, .sang), at: oct(16, 8, 5))
    #expect(snap([A, B, C], [sangDone]).featured(now: now) == key(16, .trua))
    let trua = [take(A, key(16, .trua), at: oct(16, 12, 1)), take(B, key(16, .trua), at: oct(16, 12, 2))]
    #expect(snap([A, B, C], [sangDone] + trua).featured(now: now) == key(16, .toi))
    #expect(snap([A, B], [sangDone] + trua).featured(now: now) == nil)
}

@Test func dayRollover() {
    let s = snap([A, B])
    #expect(s.featured(now: oct(17, 0, 1)) == key(17, .sang))
    #expect(s.status(of: key(17, .sang), now: oct(17, 0, 1)) == .notYet)
}

@Test func spacingWarnsAndDefaultsOff() {
    let prior = [take(A, key(16, .sang), at: oct(16, 12, 40))]
    let s = snap([A, B], prior)
    #expect(s.spacingWarnings(at: key(16, .trua), now: oct(16, 13, 0)) == [A.id: oct(16, 12, 40)])
    // Ruling U: ngưỡng là min(4 giờ, 8:00 → 12:00) − 60 phút = 3 giờ, nên hết cảnh báo từ 15:40.
    #expect(s.spacingWarnings(at: key(16, .trua), now: oct(16, 15, 39)) == [A.id: oct(16, 12, 40)])
    #expect(s.spacingWarnings(at: key(16, .trua), now: oct(16, 15, 41)).isEmpty)
    #expect(s.lockScreenMedIDs(at: key(16, .trua), now: oct(16, 13, 0)) == [B.id])
    var off = A
    off.spacing = .off
    #expect(snap([off, B], prior).spacingWarnings(at: key(16, .trua), now: oct(16, 13, 0)).isEmpty)
}

/// Ruling U: Sáng uống đúng giờ không làm Trưa (giờ mặc định) bị cảnh báo.
@Test func onTimeSangDoesNotWarnTrua() {
    let s = snap([A, B], [take(A, key(16, .sang), at: oct(16, 8, 5))])
    let now = oct(16, 12, 0).addingTimeInterval(30)
    #expect(s.spacingWarnings(at: key(16, .trua), now: now).isEmpty)
    #expect(Set(s.lockScreenMedIDs(at: key(16, .trua), now: now)) == [A.id, B.id])
}

@Test func lateSangWarnsTrua() {
    let s = snap([A, B], [take(A, key(16, .sang), at: oct(16, 11, 0))])
    #expect(s.spacingWarnings(at: key(16, .trua), now: oct(16, 12, 0)) == [A.id: oct(16, 11, 0)])
    #expect(s.lockScreenMedIDs(at: key(16, .trua), now: oct(16, 12, 0)) == [B.id])
}

@Test func lateTruaWarnsToi() {
    let C = med(start: 16, slots: [.trua, .toi], total: 30)
    let s = snap([C], [take(C, key(16, .trua), at: oct(16, 16, 0))])
    #expect(s.spacingWarnings(at: key(16, .toi), now: oct(16, 18, 30)) == [C.id: oct(16, 16, 0)])
}

@Test func recordFiltersAlreadyTaken() {
    let k = key(16, .trua)
    let s = snap([A, B], [take(A, k, at: oct(16, 12, 1))])
    #expect(s.medIDsToRecord([A.id, B.id], at: k) == [B.id])
}

@Test func pastStatusIgnoresNewTimes() {
    let k = key(16, .sang)
    let changed = SlotTimes(sang: TimeOfDay(hour: 9, minute: 30), trua: SlotTimes.standard.trua, toi: SlotTimes.standard.toi)
    let s = snap([A, B], [take(A, k, at: oct(16, 8, 5))], times: changed)
    #expect(s.status(of: k, now: oct(16, 12, 0)) == .taken(at: oct(16, 8, 5)))
}

@Test func keysOnlyScheduledSlots() {
    let C = med(start: 16, slots: [.toi], total: 30)
    let s = snap([C])
    #expect(s.keys(on: key(16, .sang).day, now: oct(16, 12, 0)) == [key(16, .toi)])
    #expect(s.status(of: key(16, .sang), now: oct(16, 12, 0)) == nil)
}

/// Quên Sáng, uống Trưa lúc 12:00 rồi mở lại Sáng: phải cảnh báo, dù lần uống thuộc cữ sau.
@Test func justTakenLaterSlotWarnsEarlierSlot() {
    let s = snap([A, B], [take(A, key(16, .trua), at: oct(16, 12, 0))])
    #expect(s.spacingWarnings(at: key(16, .sang), now: oct(16, 12, 5)) == [A.id: oct(16, 12, 0)])
    #expect(s.lockScreenMedIDs(at: key(16, .sang), now: oct(16, 12, 5)).isEmpty)
}

/// Khoảng cách người dùng chọn được giữ nguyên; chỉ khoảng giữa hai giờ cữ mới được du di.
@Test func shortSpacingStillWarns() {
    let C = med(start: 16, slots: [.sang, .trua], total: 30, spacing: .warn(minHours: 1))
    let s = snap([C], [take(C, key(16, .sang), at: oct(16, 11, 30))])
    #expect(s.spacingWarnings(at: key(16, .trua), now: oct(16, 12, 0)) == [C.id: oct(16, 11, 30)])
    #expect(s.spacingWarnings(at: key(16, .trua), now: oct(16, 12, 31)).isEmpty)
}

/// Đổi giờ cữ sau khi đợt đã đóng không được làm mất liều đã uống khỏi Lịch sử.
@Test func recordedDoseOutsideCourseRangeStaysVisible() {
    var C = med(start: 16, slots: [.sang], total: 2)
    C.endKey = key(16, .toi)
    let s = snap([C], [take(C, key(17, .sang), at: oct(17, 8, 5))])
    #expect(s.keys(on: key(17, .sang).day, now: oct(18, 9, 0)) == [key(17, .sang)])
}
