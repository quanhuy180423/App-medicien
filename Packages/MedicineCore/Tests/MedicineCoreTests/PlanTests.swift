import Foundation
import Testing
@testable import MedicineCore

private func intake(_ m: MedPlan, _ k: DoseKey, pills: Int = 1) -> Intake {
    Intake(medID: m.id, key: k, takenAt: k.start(times: .standard, calendar: vnCal), pills: pills)
}

private func snap(_ meds: [MedPlan], _ intakes: [Intake] = []) -> Snapshot {
    Snapshot(meds: meds, intakes: intakes, snoozes: [:], times: .standard, calendar: vnCal)
}

@Test func remainingSubtractsIntakes() {
    let m = med(start: 14, slots: [.sang], total: 30)
    let s = snap([m], [intake(m, key(14, .sang)), intake(m, key(15, .sang))])
    #expect(s.remaining(m) == 28)
}

@Test func coversForward() {
    let m = med(start: 16, slots: [.sang, .toi], total: 4)
    let s = snap([m])
    #expect(s.lastCoveredKey(m, now: oct(16, 7, 0)) == key(17, .toi))
    #expect(s.lastCoveredDay(m, now: oct(16, 7, 0)) == key(17, .toi).day)
    #expect(s.daysCovered(m, now: oct(16, 7, 0)) == 2)
}

@Test func missedDosePushesEnd() {
    let m = med(start: 16, slots: [.sang, .toi], total: 4)
    // 16 sáng đã đóng mà không ghi nhận: không còn tính, thuốc kéo dài thêm một cữ.
    #expect(snap([m]).lastCoveredKey(m, now: oct(16, 19, 0)) == key(18, .sang))
}

@Test func notEnoughForFullDose() {
    let m = med(start: 16, slots: [.toi], ppd: 2, total: 3)
    #expect(snap([m]).lastCoveredKey(m, now: oct(16, 7, 0)) == key(16, .toi))
    let m1 = med(start: 16, slots: [.toi], ppd: 2, total: 1)
    #expect(snap([m1]).lastCoveredKey(m1, now: oct(16, 7, 0)) == nil)
    #expect(snap([m1]).daysCovered(m1, now: oct(16, 7, 0)) == 0)
}

@Test func futureStart() {
    let m = med(start: 20, slots: [.sang], total: 1)
    #expect(snap([m]).lastCoveredKey(m, now: oct(16, 7, 0))?.day == DayStamp(id: "2026-10-20"))
}

@Test func pastScheduling() {
    let m = med(start: 14, slots: [.sang, .toi], total: 30)
    let s = snap([m], [intake(m, key(14, .sang))])
    let now = oct(16, 10, 0)
    #expect(s.isScheduled(m, at: key(15, .toi), now: now))
    #expect(!s.isScheduled(m, at: key(13, .sang), now: now))
    #expect(!s.isScheduled(m, at: key(16, .trua), now: now))
}

@Test func finishedMed() {
    let m = med(start: 14, slots: [.sang, .toi], total: 2)
    let s = snap([m], [intake(m, key(14, .sang)), intake(m, key(14, .toi))])
    let now = oct(16, 10, 0)
    #expect(s.remaining(m) == 0)
    #expect(!s.isScheduled(m, at: key(15, .sang), now: now))
    #expect(s.lastCoveredKey(m, now: now) == nil)
}
