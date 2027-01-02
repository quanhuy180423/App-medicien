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
    #expect(occ.map(\.fireDate) == [oct(16, 8, 0), oct(16, 8, 10), oct(16, 8, 20),
                                    oct(16, 18, 30), oct(16, 18, 40), oct(16, 18, 50)])
    #expect(occ.map(\.kind) == [.main, .followUp(1), .followUp(2), .main, .followUp(1), .followUp(2)])
}

@Test func pastFiresDropped() {
    let occ = snap([a]).alarmOccurrences(now: oct(16, 8, 12), horizonDays: 1)
    #expect(occ.prefix(3).map(\.fireDate) == [oct(16, 8, 20), oct(16, 18, 30), oct(16, 18, 40)])
}

@Test func snoozeReplacesMain() {
    let s = snap([a], snoozes: [key(16, .sang): oct(16, 8, 15)])
    let occ = s.alarmOccurrences(now: oct(16, 8, 5), horizonDays: 1).filter { $0.key == key(16, .sang) }
    // Hoãn lúc 8:05: chuỗi [8:00, 8:15, 8:25]; 8:00 đã qua.
    #expect(occ.map(\.fireDate) == [oct(16, 8, 15), oct(16, 8, 25)])
    #expect(occ.map(\.kind) == [.snooze, .followUp(1)])
}

/// Hết hạn hoãn mà chưa trả lời: vẫn giữ chuỗi nhắc của lần hoãn, cùng ID như lúc đặt.
@Test func expiredSnoozeKeepsFollowUps() {
    let b = med(start: 16, slots: [.trua], total: 30)
    let s = snap([b], snoozes: [key(16, .trua): oct(16, 12, 11)])
    let planned = s.alarmOccurrences(now: oct(16, 12, 2), horizonDays: 1).filter { $0.key == key(16, .trua) }
    let later = s.alarmOccurrences(now: oct(16, 12, 12), horizonDays: 1).filter { $0.key == key(16, .trua) }
    #expect(s.status(of: key(16, .trua), now: oct(16, 12, 12)) == .due)
    #expect(later.map(\.fireDate) == [oct(16, 12, 21)])
    #expect(later.map(\.kind) == [.followUp(1)])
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

// MARK: - alarmChanges (Ruling F/J)

private let ringingFire = oct(16, 8, 0)
private let ringing = ExistingAlarm(id: key(16, .sang).alarmID(.main, fireDate: ringingFire), isAlerting: true, fireDate: ringingFire)

/// Ruling F: đang reo mà cữ còn chờ thì không huỷ, không tắt, dù giờ reo đã ra khỏi kế hoạch.
@Test func alertingDueAlarmKept() {
    let stranger = ExistingAlarm(id: UUID(), isAlerting: true, fireDate: ringingFire)
    let c = snap([a]).alarmChanges(existing: [ringing, stranger], now: oct(16, 8, 1))
    #expect(c.cancel.isEmpty && c.stop.isEmpty)
}

/// Ruling J: đang reo mà cữ đã được trả lời (uống, hoãn) thì tắt, không huỷ.
@Test func alertingAnsweredAlarmStopped() {
    let taken = Intake(medID: a.id, key: key(16, .sang), takenAt: oct(16, 8, 1), pills: 1)
    let afterTaken = snap([a], intakes: [taken]).alarmChanges(existing: [ringing], now: oct(16, 8, 2))
    #expect(afterTaken.stop == [ringing.id] && afterTaken.cancel.isEmpty)
    let afterSnooze = snap([a], snoozes: [key(16, .sang): oct(16, 8, 12)]).alarmChanges(existing: [ringing], now: oct(16, 8, 2))
    #expect(afterSnooze.stop == [ringing.id] && afterSnooze.cancel.isEmpty)
}

@Test func cancelsUnplannedAndSchedulesMissing() {
    let s = snap([a])
    let now = oct(16, 7, 0)
    let plan = s.alarmOccurrences(now: now)
    let stale = ExistingAlarm(id: UUID(), isAlerting: false, fireDate: oct(16, 9, 0))
    let present = ExistingAlarm(id: plan[0].id, isAlerting: false, fireDate: plan[0].fireDate)
    let c = s.alarmChanges(existing: [stale, present], now: now)
    #expect(c.cancel == [stale.id])
    #expect(c.stop.isEmpty)
    #expect(c.schedule == Array(plan.dropFirst()))
}

/// AC-37, AC-50: bản "Đã uống" kéo từ máy khác thắng bản hoãn/bỏ qua của cữ; báo thức cữ đó không còn được đặt.
@Test func intakeFromOtherDeviceWinsOverSnoozeAndSilencesAlarms() {
    let k = key(16, .sang)
    let taken = Intake(medID: a.id, key: k, takenAt: oct(16, 7, 55), pills: 1)
    let s = snap([a], intakes: [taken], snoozes: [k: oct(16, 8, 15)])
    #expect(s.status(of: k, now: oct(16, 8, 5)) == .taken(at: oct(16, 7, 55)))
    #expect(s.alarmOccurrences(now: oct(16, 7, 0), horizonDays: 1).filter { $0.key == k }.isEmpty)
    // Báo thức đã đặt từ trước (chưa biết bản uống) bị huỷ khi đồng bộ về.
    let before = snap([a]).alarmOccurrences(now: oct(16, 7, 0), horizonDays: 1).filter { $0.key == k }
    let existing = before.map { ExistingAlarm(id: $0.id, isAlerting: false, fireDate: $0.fireDate) }
    #expect(Set(s.alarmChanges(existing: existing, now: oct(16, 7, 0)).cancel) == Set(before.map(\.id)))
}

@Test func alarmToOpenOnlyOncePerRingAndOnlyWhileDue() {
    let s = snap([a])
    let hit = s.alarmToOpen(existing: [ringing], opened: [], now: oct(16, 8, 1))
    #expect(hit?.id == ringing.id && hit?.key == key(16, .sang))
    #expect(s.alarmToOpen(existing: [ringing], opened: [ringing.id], now: oct(16, 8, 1)) == nil)
    let quiet = ExistingAlarm(id: ringing.id, isAlerting: false, fireDate: ringingFire)
    #expect(s.alarmToOpen(existing: [quiet], opened: [], now: oct(16, 8, 1)) == nil)
    let taken = Intake(medID: a.id, key: key(16, .sang), takenAt: oct(16, 8, 1), pills: 1)
    #expect(snap([a], intakes: [taken]).alarmToOpen(existing: [ringing], opened: [], now: oct(16, 8, 2)) == nil)
}

/// Còn 1 viên mà bỏ lỡ Sáng thì viên đó dồn sang Tối: Tối cũng phải có báo thức đặt sẵn, vì không ai mở app để đặt lại.
@Test func lastPillAlarmsEverySlotItMayMoveTo() {
    let C = med(start: 16, slots: [.sang, .toi], total: 1)
    let mains = snap([C]).alarmOccurrences(now: oct(16, 7, 0), horizonDays: 1).filter { $0.kind == .main }.map(\.key)
    #expect(mains == [key(16, .sang), key(16, .toi)])
    let taken = snap([C], intakes: [Intake(medID: C.id, key: key(16, .sang), takenAt: oct(16, 8, 1), pills: 1)])
    #expect(taken.alarmOccurrences(now: oct(16, 8, 2), horizonDays: 1).isEmpty)
}

/// Hết phần đã đặt báo thức thì mỗi ngày còn thuốc có một lời nhắc mở app.
@Test func openAppRemindersFollowTheAlarmHorizon() {
    let C = med(start: 16, slots: [.trua, .toi], total: 100)
    // 2 cữ × 3 lần reo = 6 báo thức mỗi ngày: 45 báo thức phủ trọn 7 ngày, 16 tới 22.
    #expect(snap([C]).openAppReminders(now: oct(16, 7, 0), days: 2) == [oct(23, 12, 0), oct(24, 12, 0)])
    var full = snap([med(start: 16, slots: [.sang, .trua, .toi], total: 200)])
    full.reminder = ReminderRule(interval: 600, maxRings: 5)
    #expect(full.alarmOccurrences(now: oct(16, 7, 0)).count == 45)
    #expect(full.openAppReminders(now: oct(16, 7, 0), days: 1) == [oct(19, 8, 0)])
    let few = med(start: 16, slots: [.trua], total: 0)
    #expect(snap([few]).openAppReminders(now: oct(16, 7, 0), days: 2).isEmpty)
}
