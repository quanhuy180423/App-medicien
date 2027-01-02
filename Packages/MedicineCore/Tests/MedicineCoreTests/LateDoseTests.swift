import Foundation
import Testing
@testable import MedicineCore

/// Giờ cữ 8:00, 12:00, 18:30.
struct LateDoseTests {
    private func advice(_ slots: Set<Slot>, _ slot: Slot = .sang, at now: Date, name: String = "Metformin", taken: [Slot] = []) -> LateAdvice? {
        let m = med(start: 1, slots: slots, total: 100)
        let snap = Snapshot(meds: [m], intakes: taken.map { Intake(medID: m.id, key: key(16, $0), takenAt: now, pills: 1) },
                            snoozes: [:], times: .standard, calendar: vnCal)
        return snap.lateAdvice(at: key(16, slot), names: [m.id: name], now: now)[m.id]
    }

    @Test func quietUpToTwoHours() {
        #expect(advice([.sang, .trua, .toi], at: oct(16, 10, 0)) == nil)
        #expect(advice([.sang, .trua, .toi], at: oct(16, 10, 1)) == .skip(next: key(16, .trua)))
        #expect(advice([.sang], at: oct(16, 9, 0), name: "Insulin") == nil)
    }

    @Test func onceOrTwiceADaySkipsOnlyNearTheNextDose() {
        #expect(advice([.sang], at: oct(16, 17, 0)) == nil)
        #expect(advice([.sang, .toi], at: oct(16, 14, 30)) == nil)
        #expect(advice([.sang, .toi], at: oct(16, 14, 31)) == .skip(next: key(16, .toi)))
        // Cữ trưa đã tới giờ: uống cả hai là gấp đôi.
        #expect(advice([.sang, .trua], at: oct(16, 12, 30)) == .skip(next: key(16, .trua)))
        #expect(advice([.sang, .toi], .toi, at: oct(16, 23, 0)) == nil)
    }

    @Test func threeTimesADayAlwaysSkips() {
        #expect(advice([.sang, .trua, .toi], .toi, at: oct(16, 21, 0)) == .skip(next: key(17, .sang)))
    }

    @Test func medicinesWithTheirOwnRule() {
        for name in ["Insulin Mixtard", "Tegretol 200mg", "Madopar", "Tacrolimus", "Thuốc tránh thai", "Carbamazepine"] {
            #expect(advice([.sang], at: oct(16, 11, 0), name: name) == .ask, "\(name)")
        }
        #expect(advice([.sang, .toi], at: oct(16, 13, 0), name: "Pradaxa 110") == .skip(next: key(16, .toi)))
    }

    @Test func recordedDoseHasNoAdvice() {
        #expect(advice([.sang, .trua, .toi], at: oct(16, 11, 0), taken: [.sang]) == nil)
    }

    @Test func wording() {
        let day = key(16, .toi).day
        #expect(LateAdvice.skip(next: key(16, .toi)).text(times: .standard, day: day) == "Đã trễ nhiều. Thường thì bỏ liều này, đợi uống cữ tối lúc 18:30.")
        #expect(LateAdvice.skip(next: key(17, .sang)).text(times: .standard, day: day).hasSuffix("đợi uống cữ sáng ngày mai lúc 8:00."))
    }

    /// Cữ trưa đã uống rồi thì không được bảo "đợi uống cữ trưa": dễ uống trưa lần nữa.
    @Test func neverPointsToADoseAlreadyTaken() {
        #expect(advice([.sang, .trua, .toi], at: oct(16, 15, 30), taken: [.trua]) == .skip(next: key(16, .toi)))
        #expect(advice([.sang, .trua, .toi], at: oct(16, 15, 30), taken: [.trua, .toi]) == .skip(next: key(17, .sang)))
    }

    @Test func everyOtherDayPointsToTheRealNextDay() {
        var m = med(start: 16, slots: [.sang, .trua, .toi], total: 100)
        m.rule = .every(days: 2, from: key(16, .sang).day)
        let snap = Snapshot(meds: [m], intakes: [], snoozes: [:], times: .standard, calendar: vnCal)
        let found = snap.lateAdvice(at: key(16, .toi), names: [m.id: "Metformin"], now: oct(16, 21, 0))[m.id]
        #expect(found == .skip(next: key(18, .sang)))
        #expect(found?.text(times: .standard, day: key(16, .toi).day).hasSuffix("đợi uống cữ sáng ngày 18/10 lúc 8:00.") == true)
    }

    @Test func shortNamesGarbledByTelexStillAsk() {
        for name in ["Lántu", "Sìrol"] { #expect(advice([.sang], at: oct(16, 11, 0), name: name) == .ask, "\(name)") }
    }

    /// Cữ sáng uống thiếu không được che cữ trưa đang tới giờ.
    @Test func dueSlotComesBeforeAPartialOne() {
        let a = med(start: 1, slots: [.sang, .trua], total: 100), b = med(start: 1, slots: [.sang], total: 100)
        let snap = Snapshot(meds: [a, b], intakes: [Intake(medID: a.id, key: key(16, .sang), takenAt: oct(16, 8, 5), pills: 1)],
                            snoozes: [:], times: .standard, calendar: vnCal)
        #expect(snap.featured(now: oct(16, 11, 0)) == key(16, .sang))
        #expect(snap.featured(now: oct(16, 12, 40)) == key(16, .trua))
    }

    @Test func slotSkippedByTheOtherPersonIsDone() {
        let a = med(start: 1, slots: [.sang, .toi], total: 100)
        var b = med(start: 1, slots: [.sang], total: 100)
        b.person = "Bà"
        var snap = Snapshot(meds: [a, b], intakes: [Intake(medID: a.id, key: key(16, .sang), takenAt: oct(16, 8, 5), pills: 1)],
                            snoozes: [:], times: .standard, calendar: vnCal)
        #expect(snap.featured(now: oct(16, 9, 0)) == key(16, .sang))
        snap.skips = [key(16, .sang)]
        #expect(snap.featured(now: oct(16, 9, 0)) == key(16, .toi))
    }
}
