import Foundation
import Testing
@testable import MedicineCore

/// AC-132: sửa lịch không tính lại ngày cũ. Giờ cữ chuẩn 8:00 / 12:00 / 18:30.
struct ScheduleHistoryTests {
    private func record(_ history: [PastDoses], _ old: [String: Int], _ new: [String: Int], _ at: Date) -> [PastDoses] {
        PastDoses.recording(history, old: old, new: new, at: at, times: .standard, calendar: vnCal)
    }

    /// Thuốc từ ngày 10, sửa từ `old` sang `new` lúc `at`.
    private func edited(_ old: [Slot: Int], _ new: [Slot: Int], at: Date, total: Int = 100) -> MedPlan {
        var m = med(start: 10, doses: new, total: total)
        m.past = [.init(until: at, doses: old, times: .standard, calendar: vnCal)]
        return m
    }

    private func snap(_ m: MedPlan, _ intakes: [Intake] = []) -> Snapshot {
        Snapshot(meds: [m], intakes: intakes, snoozes: [:], times: .standard, calendar: vnCal)
    }

    @Test func addedSlotDoesNotTouchEarlierDays() {
        let s = snap(edited([.sang: 1], [.sang: 1, .trua: 1], at: oct(15, 9, 0)))
        let now = oct(15, 13, 0)
        #expect(s.status(of: key(14, .trua), now: now) == nil)
        #expect(s.status(of: key(14, .sang), now: now) == .missed)
        #expect(s.status(of: key(15, .trua), now: now) == .due)
        // Ngày 10..14: mỗi ngày một cữ Sáng.
        #expect(s.adherence(days: 6, now: oct(15, 7, 0)).total == 5)
        #expect(s.reportCell(key(14, .trua), now: now) == "-")
        #expect(s.reportCell(key(14, .sang), now: now) == "Quên")
    }

    @Test func sameDayEditBeforeAndAfterSlotTime() {
        let before = snap(edited([.sang: 1], [.sang: 1, .trua: 1], at: oct(15, 11, 59)))
        #expect(before.status(of: key(15, .trua), now: oct(15, 13, 0)) == .due)
        let after = snap(edited([.sang: 1], [.sang: 1, .trua: 1], at: oct(15, 12, 1)))
        #expect(after.status(of: key(15, .trua), now: oct(15, 13, 0)) == nil)
        #expect(after.status(of: key(16, .trua), now: oct(16, 13, 0)) == .due)
    }

    @Test func removedSlotKeepsOldResultAndTakenDose() {
        let m = edited([.sang: 1, .trua: 1], [.sang: 1], at: oct(15, 9, 0))
        let taken = Intake(medID: m.id, key: key(15, .trua), takenAt: oct(15, 8, 30), pills: 1)
        let s = snap(m, [taken])
        let now = oct(16, 13, 0)
        #expect(s.status(of: key(14, .trua), now: now) == .missed)
        #expect(s.status(of: key(15, .trua), now: now) == .taken(at: oct(15, 8, 30)))
        #expect(s.status(of: key(16, .trua), now: now) == nil)
        #expect(s.reportCell(key(14, .trua), now: now) == "Quên")
    }

    @Test func changedPillCountAppliesPerDay() {
        let m = edited([.sang: 2], [.sang: 1], at: oct(15, 9, 0), total: 5)
        #expect(m.pills(at: key(14, .sang)) == 2)
        #expect(m.pills(at: key(15, .sang)) == 1)
        #expect(m.pills(at: key(16, .sang)) == 1)
        // Ngày hết thuốc tính từ sau lúc sửa theo lịch mới: 5 viên đủ 5 ngày 16..20.
        #expect(snap(m).lastCoveredDay(m, now: oct(16, 7, 0)) == key(20, .sang).day)
    }

    @Test func legacyDataKeepsCurrentRule() {
        let m = med(start: 10, doses: [.sang: 1], total: 100)
        #expect(m.past == nil)
        #expect(m.pills(at: key(11, .sang)) == 1)
        let taken = Intake(medID: m.id, key: key(11, .trua), takenAt: oct(11, 12, 0), pills: 1)
        #expect(snap(m, [taken]).status(of: key(11, .trua), now: oct(12, 9, 0)) == nil)
    }

    @Test func repeatedEditsDoNotGrow() {
        let a = ["sang": 1], b = ["sang": 2], c = ["sang": 1, "trua": 1]
        var h = record([], a, b, oct(15, 9, 0))
        h = record(h, b, c, oct(15, 9, 5))
        #expect(h == [PastDoses(until: oct(15, 9, 0), slotDoses: a)])
        // Cữ Trưa đã tới giữa hai lần sửa: lịch giữa chừng phải được giữ.
        h = record(h, c, a, oct(15, 13, 0))
        #expect(h.map(\.slotDoses) == [a, c])
        // Chỉ đổi tên (lịch như cũ, kể cả cữ 0 viên): không ghi.
        #expect(record([], a, ["sang": 1, "toi": 0], oct(15, 13, 0)).isEmpty)
    }

    // MARK: - Cữ hôm nay đã tới giờ lúc sửa (PM chốt)

    @Test func openSlotRemovedOrChangedFollowsNewScheduleAtOnce() {
        let removed = edited([.sang: 1, .toi: 1], [.toi: 1], at: oct(15, 8, 30))
        #expect(snap(removed).status(of: key(15, .sang), now: oct(15, 8, 30)) == nil)
        #expect(snap(removed).status(of: key(14, .sang), now: oct(15, 8, 30)) == .missed)
        let changed = edited([.sang: 2], [.sang: 1], at: oct(15, 8, 30))
        #expect(snap(changed).pills(changed, at: key(15, .sang)) == 1)
    }

    @Test func snoozedSlotRemovedCancelsItsAlarms() {
        var s = snap(edited([.sang: 1], [.toi: 1], at: oct(15, 8, 30)))
        s.snoozes = [key(15, .sang): oct(15, 8, 40)]
        let id = key(15, .sang).alarmID(.snooze, fireDate: oct(15, 8, 40))
        #expect(s.status(of: key(15, .sang), now: oct(15, 8, 31)) == nil)
        let changes = s.alarmChanges(existing: [.init(id: id, isAlerting: false, fireDate: oct(15, 8, 40))], now: oct(15, 8, 31))
        #expect(changes.cancel == [id])
        #expect(!changes.schedule.contains { $0.key == key(15, .sang) })
        let ringing = s.alarmChanges(existing: [.init(id: id, isAlerting: true, fireDate: oct(15, 8, 40))], now: oct(15, 8, 41))
        #expect(ringing.stop == [id])
    }

    @Test func takenSkippedOrExpiredKeepsOldSchedule() {
        let m = edited([.sang: 2], [.toi: 1], at: oct(15, 8, 30))
        let taken = Intake(medID: m.id, key: key(15, .sang), takenAt: oct(15, 8, 10), pills: 2)
        #expect(snap(m, [taken]).status(of: key(15, .sang), now: oct(15, 9, 0)) == .taken(at: oct(15, 8, 10)))
        var skipped = snap(m)
        skipped.skips = [key(15, .sang)]
        #expect(skipped.status(of: key(15, .sang), now: oct(15, 9, 0)) == .skipped)
        #expect(skipped.pills(m, at: key(15, .sang)) == 2)
        // Sửa sau giờ Tối: Sáng đã quá hạn.
        let late = edited([.sang: 1], [.toi: 1], at: oct(15, 19, 0))
        #expect(snap(late).status(of: key(15, .sang), now: oct(15, 20, 0)) == .missed)
    }

    @Test func addedSlotAlreadyPastIsNotCountedToday() {
        let s = snap(edited([.toi: 1], [.sang: 1, .toi: 1], at: oct(15, 8, 30)))
        #expect(s.status(of: key(15, .sang), now: oct(15, 9, 0)) == nil)
        #expect(s.status(of: key(16, .sang), now: oct(16, 9, 0)) == .due)
    }

    @Test func moveMorningToNoonAt830() {
        let m = edited([.sang: 1], [.trua: 1], at: oct(15, 8, 30))
        let untaken = snap(m)
        #expect(untaken.status(of: key(15, .sang), now: oct(15, 9, 0)) == nil)
        #expect(untaken.status(of: key(15, .trua), now: oct(15, 12, 0)) == .due)
        let taken = snap(m, [Intake(medID: m.id, key: key(15, .sang), takenAt: oct(15, 8, 10), pills: 1)])
        #expect(taken.status(of: key(15, .sang), now: oct(15, 9, 0)) == .taken(at: oct(15, 8, 10)))
        #expect(taken.status(of: key(15, .trua), now: oct(15, 12, 0)) == .due)
    }

    @Test func expiryBetweenTwoEditsKeepsBoth() {
        let a = ["toi": 1], b = ["toi": 2], c = ["sang": 1]
        let h = record(record([], a, b, oct(15, 23, 0)), b, c, oct(16, 1, 0))
        #expect(h.map(\.slotDoses) == [a, b])
    }

    // MARK: - "Từ ngày mai"

    /// Thuốc từ ngày 10 dựng từ lịch sử đã lưu, như `Medication.plan` ở app.
    private func planned(_ history: [PastDoses], _ current: [String: Int]) -> MedPlan {
        func slots(_ raw: [String: Int]) -> [Slot: Int] {
            Dictionary(uniqueKeysWithValues: raw.map { (Slot(rawValue: $0.key)!, $0.value) })
        }
        var m = med(start: 10, doses: slots(current), total: 100)
        m.past = history.map { .init(until: $0.until, doses: slots($0.slotDoses), times: .standard, calendar: vnCal) }
        return m
    }

    private func apply(_ history: [PastDoses], _ current: [String: Int], _ new: [String: Int], tomorrow: Bool?, _ at: Date) -> [PastDoses] {
        PastDoses.applying(history, current: current, new: new, fromTomorrow: tomorrow, at: at, times: .standard, calendar: vnCal)
    }

    private func ask(_ history: [PastDoses], _ current: [String: Int], _ new: [String: Int], taken: [Date], _ at: Date) -> String? {
        AddedSlotQuestion(history: history, current: current, new: new, takenAt: taken, now: at,
                          times: .standard, calendar: vnCal)?.message
    }

    @Test func asksOnlyWhenTakenTodayAndAnUpcomingSlotIsAdded() {
        let sang = ["sang": 1], trua = ["trua": 1], taken = [oct(15, 7, 55), oct(15, 8, 10)]
        #expect(ask([], sang, trua, taken: taken, oct(15, 8, 30)) == "Đã uống lúc 08:10. Cữ Trưa mới bắt đầu từ khi nào? Chọn \"Từ ngày mai\" thì hôm nay vẫn theo lịch cũ.")
        #expect(ask([], sang, ["trua": 1, "toi": 1], taken: taken, oct(15, 8, 30))?.hasPrefix("Đã uống lúc 08:10. Cữ Trưa, Tối mới bắt đầu") == true)
        #expect(ask([], sang, trua, taken: [], oct(15, 8, 30)) == nil)
        #expect(ask([], sang, trua, taken: [oct(14, 8, 0)], oct(15, 8, 30)) == nil)
        #expect(ask([], sang, trua, taken: taken, oct(15, 13, 0)) == nil)  // Trưa đã qua giờ
        #expect(ask([], sang, ["sang": 2], taken: taken, oct(15, 8, 30)) == nil)
    }

    @Test func fromTomorrowKeepsTodayUnchanged() {
        let old = ["sang": 1, "toi": 1], new = ["sang": 1, "trua": 1]
        let h = apply([], old, new, tomorrow: true, oct(15, 8, 30))
        let m = planned(h, new)
        let s = snap(m, [Intake(medID: m.id, key: key(15, .sang), takenAt: oct(15, 8, 10), pills: 1)])
        let now = oct(15, 8, 30)
        #expect(s.status(of: key(15, .sang), now: now) == .taken(at: oct(15, 8, 10)))
        #expect(s.status(of: key(15, .trua), now: oct(15, 12, 5)) == nil)
        #expect(s.status(of: key(15, .toi), now: oct(15, 18, 35)) == .due)  // tối nay vẫn nhắc
        #expect(s.alarmOccurrences(now: now).filter { $0.key.day == key(15, .sang).day }.map(\.key.slot).contains(.toi))
        #expect(s.status(of: key(16, .trua), now: oct(16, 12, 5)) == .due)
        #expect(s.status(of: key(16, .toi), now: oct(16, 19, 0)) == nil)
        // Chọn "Từ hôm nay": Trưa hôm nay được tính, Tối bỏ luôn.
        let today = snap(planned(apply([], old, new, tomorrow: false, now), new))
        #expect(today.status(of: key(15, .trua), now: oct(15, 12, 5)) == .due)
        #expect(today.status(of: key(15, .toi), now: oct(15, 18, 35)) == nil)
    }

    @Test func pillCountAlsoWaitsForTomorrow() {
        let m = planned(apply([], ["toi": 2], ["toi": 1], tomorrow: true, oct(15, 8, 30)), ["toi": 1])
        #expect(m.pills(at: key(15, .toi)) == 2)
        #expect(m.pills(at: key(16, .toi)) == 1)
    }

    @Test func secondEditTheSameDayKeepsTodaysSchedule() {
        let a = ["sang": 1, "toi": 1], b = ["sang": 1, "trua": 1], c = ["sang": 2, "trua": 1]
        let first = apply([], a, b, tomorrow: true, oct(15, 8, 30))
        // Không hỏi (chỉ đổi số viên, hoặc lưu lại y nguyên): hôm nay vẫn là lịch `a`, không nhân đôi bản ghi.
        #expect(ask(first, b, b, taken: [oct(15, 8, 10)], oct(15, 9, 0)) == nil)
        #expect(apply(first, b, b, tomorrow: nil, oct(15, 9, 0)) == first)
        let second = apply(first, b, c, tomorrow: nil, oct(15, 13, 0))
        #expect(second == first)
        let s = snap(planned(second, c))
        #expect(s.status(of: key(15, .toi), now: oct(15, 18, 35)) == .due)
        #expect(s.status(of: key(15, .trua), now: oct(15, 13, 0)) == nil)
        #expect(s.pills(planned(second, c), at: key(15, .sang)) == 1)
        // Đổi về đúng lịch hôm nay thì không còn gì chờ.
        #expect(apply(first, b, a, tomorrow: nil, oct(15, 9, 0)).isEmpty)
        // Thêm cữ nữa thì hỏi lại, liệt kê mọi cữ hôm nay chưa có; "Từ ngày mai" vẫn giữ lịch `a`.
        let d = ["sang": 1, "trua": 1, "toi": 1]
        #expect(ask(first, b, c.merging(["toi": 1]) { $1 }, taken: [oct(15, 8, 10)], oct(15, 9, 0))?.contains("Cữ Trưa mới") == true)
        #expect(apply(first, b, d, tomorrow: true, oct(15, 9, 0)) == first)
        // Sang ngày sau sửa tiếp: kết quả ngày 15 không đổi.
        let next = apply(first, b, ["toi": 1], tomorrow: nil, oct(16, 13, 0))
        let later = snap(planned(next, ["toi": 1]))
        #expect(later.status(of: key(15, .toi), now: oct(16, 14, 0)) == .missed)
        #expect(later.status(of: key(15, .trua), now: oct(16, 14, 0)) == nil)
    }

    @Test func waitingScheduleIsVisibleUntilMidnight() {
        let h = apply([], ["toi": 1], ["trua": 1], tomorrow: true, oct(15, 8, 30))
        #expect(PastDoses.isWaiting(h, now: oct(15, 23, 59)))
        #expect(!PastDoses.isWaiting(h, now: oct(16, 0, 0)))
        #expect(!PastDoses.isWaiting([], now: oct(15, 8, 30)))
        #expect(!PastDoses.isWaiting(apply([], ["toi": 1], ["trua": 1], tomorrow: false, oct(15, 8, 30)), now: oct(15, 8, 31)))
    }

    @Test func widgetKeepsHistory() throws {
        let m = edited([.sang: 1], [.sang: 1, .trua: 1], at: oct(15, 13, 0))
        let data = WidgetData(snap(m), startDates: [:], now: oct(15, 13, 0))
        let back = try JSONDecoder().decode(WidgetData.self, from: JSONEncoder().encode(data))
        #expect(back.content(now: oct(15, 14, 0), calendar: vnCal).rows.map(\.slot) == [.sang])
    }
}
