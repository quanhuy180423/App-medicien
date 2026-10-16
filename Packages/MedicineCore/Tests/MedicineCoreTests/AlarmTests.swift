import Foundation
import Testing
@testable import MedicineCore

private func snap(_ meds: [MedPlan], intakes: [Intake] = [], snoozes: [DoseKey: Date] = [:],
                  times: SlotTimes = .standard) -> Snapshot {
    Snapshot(meds: meds, intakes: intakes, snoozes: snoozes, times: times, calendar: vnCal)
}

private let a = med(start: 16, slots: [.sang, .toi], total: 30)

@Test func mainAndFollowUps() {
    let occ = snap([a]).alarmOccurrences(now: oct(16, 7, 0), horizonDays: 1)
    #expect(occ.map(\.fireDate) == [oct(16, 8, 0), oct(16, 8, 10), oct(16, 8, 20), oct(16, 8, 30),
                                    oct(16, 18, 30), oct(16, 18, 40), oct(16, 18, 50), oct(16, 19, 0)])
    #expect(occ.map(\.kind) == [.main, .followUp(1), .followUp(2), .followUp(3),
                                .main, .followUp(1), .followUp(2), .followUp(3)])
}

@Test func pastFiresDropped() {
    let occ = snap([a]).alarmOccurrences(now: oct(16, 8, 12), horizonDays: 1)
    #expect(occ.prefix(3).map(\.fireDate) == [oct(16, 8, 20), oct(16, 8, 30), oct(16, 18, 30)])
}

@Test func snoozeReplacesMain() {
    let s = snap([a], snoozes: [key(16, .sang): oct(16, 8, 15)])
    let occ = s.alarmOccurrences(now: oct(16, 8, 5), horizonDays: 1).filter { $0.key == key(16, .sang) }
    #expect(occ.map(\.fireDate) == [oct(16, 8, 15), oct(16, 8, 25), oct(16, 8, 35), oct(16, 8, 45)])
    #expect(occ.map(\.kind) == [.snooze, .followUp(1), .followUp(2), .followUp(3)])
}

/// Hết hạn hoãn mà chưa trả lời: vẫn giữ chuỗi nhắc của lần hoãn, cùng ID như lúc đặt.
@Test func expiredSnoozeKeepsFollowUps() {
    let b = med(start: 16, slots: [.trua], total: 30)
    let s = snap([b], snoozes: [key(16, .trua): oct(16, 12, 55)])
    let planned = s.alarmOccurrences(now: oct(16, 12, 46), horizonDays: 1).filter { $0.key == key(16, .trua) }
    let later = s.alarmOccurrences(now: oct(16, 12, 56), horizonDays: 1).filter { $0.key == key(16, .trua) }
    #expect(s.status(of: key(16, .trua), now: oct(16, 12, 56)) == .due)
    #expect(later.map(\.fireDate) == [oct(16, 13, 5), oct(16, 13, 15), oct(16, 13, 25)])
    #expect(later.map(\.kind) == [.followUp(1), .followUp(2), .followUp(3)])
    #expect(later.map(\.id) == Array(planned.dropFirst().map(\.id)))
}

@Test func takenAndPartialSilent() {
    let b = med(start: 16, slots: [.sang], total: 30)
    let taken = Intake(medID: a.id, key: key(16, .sang), takenAt: oct(16, 8, 1), pills: 1)
    #expect(snap([a], intakes: [taken]).alarmOccurrences(now: oct(16, 8, 5), horizonDays: 1)
        .filter { $0.key == key(16, .sang) }.isEmpty)
    // partial: a taken, b not
    let partial = snap([a, b], intakes: [taken])
    #expect(partial.status(of: key(16, .sang), now: oct(16, 8, 5)) == .partial(taken: 1, of: 2))
    #expect(partial.alarmOccurrences(now: oct(16, 8, 5), horizonDays: 1).filter { $0.key == key(16, .sang) }.isEmpty)
}

@Test func followUpsStopAtCutoff() {
    var t = SlotTimes.standard
    t.toi = TimeOfDay(hour: 23, minute: 45)
    let occ = snap([a], times: t).alarmOccurrences(now: oct(16, 7, 0), horizonDays: 1).filter { $0.key == key(16, .toi) }
    #expect(occ.map(\.fireDate) == [oct(16, 23, 45), oct(16, 23, 55)])
}

@Test func noAlarmsWhenOutOfStock() {
    let one = med(start: 16, slots: [.sang, .toi], total: 1)
    let taken = Intake(medID: one.id, key: key(16, .sang), takenAt: oct(16, 8, 1), pills: 1)
    #expect(snap([one], intakes: [taken]).alarmOccurrences(now: oct(16, 9, 0)).isEmpty)
}

@Test func occurrencesUseCurrentTimes() {
    var t = SlotTimes.standard
    t.toi = TimeOfDay(hour: 20, minute: 0)
    let occ = snap([a], times: t).alarmOccurrences(now: oct(16, 7, 0), horizonDays: 1).filter { $0.key == key(16, .toi) }
    #expect(occ.first?.fireDate == oct(16, 20, 0))
}

@Test func idsStableAndResolvable() {
    let s = snap([a], snoozes: [key(16, .sang): oct(16, 8, 15)])
    let first = s.alarmOccurrences(now: oct(16, 8, 5))
    let second = s.alarmOccurrences(now: oct(16, 8, 5))
    #expect(first.map(\.id) == second.map(\.id))
    #expect(Set(first.map(\.id)).count == first.count)
    for occ in first {
        #expect(DoseKey.resolve(alarmID: occ.id, fireDate: occ.fireDate, times: .standard, calendar: vnCal) == occ.key)
    }
    #expect(DoseKey.resolve(alarmID: UUID(), fireDate: oct(16, 8, 0), times: .standard, calendar: vnCal) == nil)
}

@Test func lowStockDate() {
    let six = med(start: 16, slots: [.sang, .toi], total: 6)
    let s = snap([six])
    #expect(s.lastCoveredDay(six, now: oct(16, 7, 0)) == DayStamp(oct(18, 12, 0), calendar: vnCal))
    #expect(s.lowStockNotifyDate(six, now: oct(16, 7, 0), thresholdDays: 3) == oct(16, 9, 0))
    #expect(s.lowStockNotifyDate(six, now: oct(16, 10, 0), thresholdDays: 3) == nil)
}

@Test func lowStockNilWhenNoDosesLeft() {
    let none = med(start: 16, slots: [.sang], total: 0)
    #expect(snap([none]).lowStockNotifyDate(none, now: oct(16, 7, 0), thresholdDays: 3) == nil)
}

@Test func alarmIDMatchesFixedMD5() {
    // md5("2026-10-16|sang|main|1792112400"): chặn đổi công thức ID vô tình.
    #expect(key(16, .sang).alarmID(.main, fireDate: oct(16, 8, 0)).uuidString.lowercased()
        == "255e246a-c8f9-b915-b98b-56acf0881512")
}
