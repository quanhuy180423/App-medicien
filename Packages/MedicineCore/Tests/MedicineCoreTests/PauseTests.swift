import Foundation
import Testing
@testable import MedicineCore

/// Tạm ngưng thuốc tới ngày hẹn.
struct PauseTests {
    private let id = UUID(), schedule = ["sang": 1, "toi": 1]

    private func snap(_ past: [PastDoses], doses: [String: Int]? = nil, taken: [Int] = []) -> Snapshot {
        let plan = MedPlan(id: id, slotDoses: doses ?? schedule, past: past, totalPills: 60, startDate: oct(1, 7, 0), endDate: nil, spacing: .off,
                           calendar: vnCal, times: .standard)
        return Snapshot(meds: [plan], intakes: taken.map { Intake(medID: id, key: key($0, .sang), takenAt: oct($0, 8, 5), pills: 1) },
                        snoozes: [:], times: .standard, calendar: vnCal)
    }
    private func pause(_ history: [PastDoses] = [], until day: Int, now: Date) -> [PastDoses] {
        PastDoses.pausing(history, current: schedule, until: key(day, .sang).day, now: now, calendar: vnCal)
    }

    @Test func stopsRemindersUntilTheChosenDay() {
        let now = oct(10, 9, 0), past = pause(until: 15, now: now), s = snap(past, taken: [10])
        #expect(s.meds[0].pausedUntil(key(10, .sang).day) == key(15, .sang).day)
        #expect(s.meds[0].pausedUntil(key(15, .sang).day) == nil)
        // Cữ đã uống vẫn còn, từ đó tới hết ngày 14 không có cữ nào, ngày 15 có lại và đã được đặt chuông.
        #expect(s.keys(on: key(10, .sang).day, now: now) == [key(10, .sang)])
        #expect((11...14).allSatisfy { s.keys(on: key($0, .sang).day, now: now).isEmpty })
        #expect(s.alarmOccurrences(now: now).first?.fireDate == oct(15, 8, 0))
        #expect(!s.isFinished([id], now: now))
        // Không phải "lịch mới từ ngày mai", không tính quên, báo cáo ghi đúng lý do.
        #expect(!PastDoses.isWaiting(past, now: now))
        #expect(s.adherence(days: 3, now: oct(14, 23, 0)).total == 0)
        #expect(s.reportCell(key(12, .sang), now: oct(20, 9, 0)) == "Tạm ngưng")
    }

    @Test func pausingDropsTheDoseThatIsDueNow() {
        let now = oct(10, 8, 10)
        #expect(snap([]).status(of: key(10, .sang), now: now) == .due)
        #expect(snap(pause(until: 12, now: now)).status(of: key(10, .sang), now: now) == nil)
    }

    @Test func resumingEarlyAndUndoingAMistake() {
        let past = pause(until: 15, now: oct(10, 8, 10))
        // Bấm nhầm, huỷ ngay: cữ sáng đang chờ vẫn được nhắc.
        #expect(PastDoses.resuming(past, current: schedule, now: oct(10, 8, 12), times: .standard, calendar: vnCal).isEmpty)
        let early = snap(PastDoses.resuming(past, current: schedule, now: oct(12, 9, 0), times: .standard, calendar: vnCal))
        #expect(early.meds[0].pausedUntil(key(12, .sang).day) == nil)
        #expect(early.status(of: key(12, .toi), now: oct(12, 9, 0)) == .notYet)
        #expect(early.status(of: key(11, .sang), now: oct(12, 9, 0)) == nil)
    }

    @Test func changingTheDayAndEditingWhilePaused() {
        let past = pause(until: 15, now: oct(10, 9, 0)), longer = pause(past, until: 20, now: oct(12, 9, 0))
        #expect(longer.count == 2 && snap(longer).meds[0].pausedUntil(key(12, .sang).day) == key(20, .sang).day)
        // Đổi liều lúc đang ngưng không được làm thuốc chạy lại sớm.
        let new = ["sang": 2]
        let edited = PastDoses.applying(past, current: schedule, new: new, fromTomorrow: nil, at: oct(11, 9, 0), times: .standard, calendar: vnCal)
        let s = snap(edited, doses: new)
        #expect(s.keys(on: key(12, .sang).day, now: oct(11, 9, 0)).isEmpty)
        #expect(s.pills(s.meds[0], at: key(15, .sang)) == 2)
        #expect(AddedSlotQuestion(history: past, current: schedule, new: ["trua": 1], takenAt: [oct(10, 8, 5)], now: oct(10, 9, 5), times: .standard, calendar: vnCal) == nil)
    }

    private func resume(_ history: [PastDoses], current: [String: Int], now: Date) -> [PastDoses] {
        PastDoses.resuming(history, current: current, now: now, times: .standard, calendar: vnCal)
    }

    /// Đã uống sáng, chuyển sang tối "Từ ngày mai", rồi ngưng và uống lại trong ngày: tối nay không được nhắc thêm lần nữa.
    @Test func resumingTheSameDayNeverAddsASecondDose() {
        let old = ["sang": 1], new = ["toi": 1]
        let waiting = PastDoses.applying([], current: old, new: new, fromTomorrow: true, at: oct(10, 9, 0), times: .standard, calendar: vnCal)
        let paused = PastDoses.pausing(waiting, current: new, until: key(13, .sang).day, now: oct(10, 9, 5), calendar: vnCal)
        // Sửa lúc đang ngưng cũng vậy.
        let edited = PastDoses.applying(PastDoses.pausing([], current: old, until: key(13, .sang).day, now: oct(10, 9, 0), calendar: vnCal),
                                        current: old, new: new, fromTomorrow: nil, at: oct(10, 9, 5), times: .standard, calendar: vnCal)
        for (history, now) in [(paused, oct(10, 9, 6)), (edited, oct(10, 9, 6)), (paused, oct(10, 13, 0)), (edited, oct(10, 13, 0))] {
            let s = snap(resume(history, current: new, now: now), doses: new, taken: [10])
            #expect(s.status(of: key(10, .toi), now: oct(10, 18, 30)) == nil)
            #expect(s.status(of: key(11, .toi), now: oct(11, 18, 30)) == .due)
            #expect(s.status(of: key(11, .sang), now: oct(11, 8, 30)) == nil)
            #expect(s.nextDose(of: s.meds[0], now: now) == key(11, .toi))
        }
        // Qua ngày khác mới uống lại thì theo lịch mới ngay.
        let later = snap(resume(edited, current: new, now: oct(11, 9, 0)), doses: new, taken: [10])
        #expect(later.status(of: key(11, .toi), now: oct(11, 18, 30)) == .due)
    }

    @Test func resumingInTheEveningIsNoLongerPaused() {
        let s = snap(resume(pause(until: 15, now: oct(10, 9, 0)), current: schedule, now: oct(12, 19, 0)))
        #expect(s.meds[0].pausedUntil(key(12, .sang).day) == nil)
        // Cữ tối đã tới giờ từ trước thì không nhắc; màn hình nói rõ cữ tiếp theo.
        #expect(s.nextDose(of: s.meds[0], now: oct(12, 19, 0)) == key(13, .sang))
    }

    /// Thuốc chưa tới ngày bắt đầu mà bị ngưng ngắn hơn: ngày uống lại là ngày bắt đầu.
    @Test func pauseNeverPromisesADayBeforeTheStart() {
        let plan = MedPlan(id: id, slotDoses: schedule, past: pause(until: 13, now: oct(10, 9, 0)), totalPills: 60, startDate: oct(20, 7, 0),
                           endDate: nil, spacing: .off, calendar: vnCal, times: .standard)
        #expect(plan.pausedUntil(key(10, .sang).day) == key(20, .sang).day)
    }

    @Test func reportSaysPausedOnlyWhileTheCourseRuns() {
        let past = pause(until: 20, now: oct(10, 9, 0)), s = snap(past)
        #expect(DoctorReport(snapshot: s, current: [(id, "Aspirin")], days: 3, now: oct(12, 9, 0)).meds[0].label == "Aspirin\nĐang tạm ngưng, uống lại từ 20/10/2026")
        let ended = MedPlan(id: id, slotDoses: schedule, past: past, totalPills: 60, startDate: oct(1, 7, 0), endDate: oct(12, 9, 0), spacing: .off,
                            calendar: vnCal, times: .standard)
        let e = Snapshot(meds: [ended], intakes: [], snoozes: [:], times: .standard, calendar: vnCal)
        #expect(e.reportCell(key(11, .sang), now: oct(25, 9, 0)) == "Tạm ngưng")
        #expect(e.reportCell(key(14, .sang), now: oct(25, 9, 0)) == "-")
    }

    @Test func wallScheduleSaysPaused() {
        let s = snap(pause(until: 15, now: oct(10, 9, 0)))
        #expect(WallSchedule(s, names: [id: "Aspirin"], relief: [], now: oct(10, 9, 0)).sections[0].lines == ["Aspirin: 1 viên. ĐANG TẠM NGƯNG, uống lại từ 15/10"])
    }
}
