import Foundation
import Testing
@testable import MedicineCore

// 16/10/2026 là Thứ Sáu; Thứ Hai kế tiếp là 19/10.
private func ruled(_ rule: DayRule?, doses: [Slot: Int] = [.sang: 1], total: Int = 100, spacing: Spacing = .standard) -> MedPlan {
    MedPlan(id: UUID(), startDay: key(1, .sang).day, doses: doses, rule: rule, totalPills: total, spacing: spacing)
}

private func snap(_ meds: [MedPlan], intakes: [Intake] = []) -> Snapshot {
    Snapshot(meds: meds, intakes: intakes, snoozes: [:], times: .standard, calendar: vnCal)
}

private func days(_ s: Snapshot, _ range: ClosedRange<Int>, now: Date) -> [Int] {
    range.filter { !s.keys(on: key($0, .sang).day, now: now).isEmpty }
}

@Suite struct DayRuleTests {
    @Test func ordinalMatchesCalendar() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        for n in stride(from: 0, through: 60_000, by: 37) {
            let date = Date(timeIntervalSince1970: Double(n) * 86400)
            let day = DayStamp(date, calendar: cal)
            #expect(day.ordinal == n)
            #expect(DayStamp(ordinal: n) == day)
            #expect(day.weekday == cal.component(.weekday, from: date))
        }
    }

    /// Máy đặt lịch Phật giáo đọc năm 2569: thứ trong tuần và mã ngày vẫn phải theo dương lịch.
    @Test func buddhistCalendarKeepsTheSameDay() {
        var thai = Calendar(identifier: .buddhist)
        thai.timeZone = vnCal.timeZone
        let now = oct(16, 12, 0), day = DayStamp(now, calendar: thai)
        #expect(day == DayStamp(now, calendar: vnCal) && day.weekday == vnCal.component(.weekday, from: now))
        #expect(day.date(at: TimeOfDay(hour: 12, minute: 0), calendar: thai) == now)
        #expect(day.adding(days: 20, calendar: thai) == day.adding(days: 20, calendar: vnCal))
    }

    @Test func rawRoundTripAndEveryDayIsNil() {
        for rule in [DayRule.weekdays([2]), .weekdays([1, 4, 7]), .every(days: 2, from: key(16, .sang).day), .every(days: 28, from: key(3, .sang).day)] {
            #expect(DayRule(raw: rule.raw) == rule)
            #expect(rule.raw.values.allSatisfy { $0 >= 0 }) // server chỉ nhận số không âm
        }
        #expect(DayRule(raw: ["sang": 1]) == nil)
        #expect(DayRule(raw: DayRule.weekdays(Set(1...7)).raw) == nil)
    }

    @Test func textStartsTheWeekOnMonday() {
        #expect(DayRule.weekdays([1, 2, 5]).text == "Thứ Hai, Thứ Năm và Chủ Nhật hằng tuần")
        #expect(DayRule.every(days: 3, from: key(1, .sang).day).text == "3 ngày một lần")
    }

    @Test func onlyScheduledOnItsDays() {
        let now = oct(16, 7, 0)
        #expect(days(snap([ruled(.weekdays([2]))]), 16...30, now: now) == [19, 26])
        #expect(days(snap([ruled(.weekdays([2, 5]))]), 16...30, now: now) == [19, 22, 26, 29])
        #expect(days(snap([ruled(.every(days: 2, from: key(16, .sang).day))]), 16...22, now: now) == [16, 18, 20, 22])
        #expect(days(snap([ruled(.every(days: 3, from: key(18, .sang).day))]), 16...25, now: now) == [18, 21, 24])
    }

    @Test func pillsAreOnlyCountedOnDosingDays() {
        let weekly = ruled(.weekdays([2]), total: 3)
        // 19/10, 26/10, 2/11.
        #expect(snap([weekly]).lastCoveredDay(weekly, now: oct(16, 7, 0))?.id == "2026-11-02")
    }

    @Test func nextAndGap() {
        let rule = DayRule.weekdays([2, 5])
        #expect(rule.next(from: key(16, .sang).day) == key(19, .sang).day)
        #expect(rule.next(from: key(19, .sang).day) == key(19, .sang).day)
        #expect(rule.minGap == 3)
        #expect(DayRule.weekdays([2]).minGap == 7)
        #expect(DayRule.weekdays([1, 7]).minGap == 1)
        let every = DayRule.every(days: 3, from: key(18, .sang).day)
        #expect(every.next(from: key(16, .sang).day) == key(18, .sang).day)
        #expect(every.next(from: key(19, .sang).day) == key(21, .sang).day)
        #expect(every.next(from: key(21, .sang).day) == key(21, .sang).day)
    }

    /// Cả tuần không mở app thì chuông của liều tuần này và các tuần sau vẫn đã được đặt.
    @Test func weeklyDoseHasAlarmsWithoutOpeningTheApp() {
        let mains = snap([ruled(.weekdays([2]))]).alarmOccurrences(now: oct(16, 7, 0)).filter { $0.kind == .main }.map(\.key)
        #expect(mains.prefix(2) == [key(19, .sang), key(26, .sang)])
        #expect(mains.count == 4)
        // Thưa nhất cho phép: vừa ghi lần này xong là lần sau đã có chuông.
        let rare = ruled(.every(days: DayRule.everyRange.upperBound, from: key(1, .sang).day))
        let taken = snap([rare], intakes: [Intake(medID: rare.id, key: key(1, .sang), takenAt: oct(1, 8, 1), pills: 1)])
        #expect(taken.alarmOccurrences(now: oct(1, 8, 2)).contains { $0.key == key(31, .sang) && $0.kind == .main })
    }

    /// Đổi ngày uống của thuốc tuần: hai liều cách một ngày phải bị cảnh báo và không ghi được từ màn hình khoá.
    @Test func movingAWeeklyDoseWarnsAndLockScreenSkipsIt() {
        let moved = ruled(.weekdays([3]))
        let s = snap([moved], intakes: [Intake(medID: moved.id, key: key(19, .sang), takenAt: oct(19, 8, 0), pills: 1)])
        #expect(s.spacingWarnings(at: key(20, .sang), now: oct(20, 8, 0)) == [moved.id: oct(19, 8, 0)])
        #expect(s.lockScreenMedIDs(at: key(20, .sang), now: oct(20, 8, 0)).isEmpty)
        #expect(s.spacingWarnings(at: key(27, .sang), now: oct(27, 8, 0)).isEmpty)
    }

    /// Đổi từ mỗi ngày sang mỗi tuần không làm mất cữ cũ, và ngày cũ không thành "Quên".
    @Test func historyKeepsTheRuleOfItsTime() {
        let old = ["sang": 1], new = DayRule.schedule([.sang: 1], .weekdays([2]))
        let past = PastDoses.applying([], current: old, new: new, fromTomorrow: nil, at: oct(16, 9, 0), times: .standard, calendar: vnCal)
        #expect(past.count == 1)
        let plan = MedPlan(id: UUID(), slotDoses: new, past: past, totalPills: 100, startDate: oct(10, 0, 0), endDate: nil,
                           spacing: .standard, calendar: vnCal, times: .standard)
        let s = snap([plan])
        #expect(days(s, 10...26, now: oct(16, 9, 0)) == [10, 11, 12, 13, 14, 15, 19, 26])
        let back = PastDoses.applying(past, current: new, new: old, fromTomorrow: nil, at: oct(23, 9, 0), times: .standard, calendar: vnCal)
        let daily = MedPlan(id: UUID(), slotDoses: old, past: back, totalPills: 100, startDate: oct(10, 0, 0), endDate: nil,
                            spacing: .standard, calendar: vnCal, times: .standard)
        #expect(days(snap([daily]), 15...26, now: oct(23, 9, 0)) == [15, 19, 24, 25, 26])
    }

    @Test func noQuestionWhenTodayIsNotADosingDay() {
        // Đã uống Sáng thứ Sáu, thêm cữ Tối nhưng chỉ từ Thứ Hai: hôm nay không có cữ mới nên không hỏi.
        let q = AddedSlotQuestion(history: [], current: ["sang": 1], new: DayRule.schedule([.sang: 1, .toi: 1], .weekdays([2])),
                                  takenAt: [oct(16, 8, 0)], now: oct(16, 9, 0), times: .standard, calendar: vnCal)
        #expect(q == nil)
    }

    @Test func nextKeyAndStreakSkipDaysOff() {
        let m = ruled(.weekdays([2]))
        func took(_ d: Int) -> Intake { Intake(medID: m.id, key: key(d, .sang), takenAt: oct(d, 8, 0), pills: 1) }
        #expect(snap([m]).nextKey(from: key(16, .sang).day, now: oct(16, 7, 0)) == key(19, .sang))
        #expect(snap([m], intakes: [took(5), took(12), took(19)]).fullDayStreak(now: oct(21, 9, 0)) == 3)
        #expect(snap([m], intakes: [took(5), took(19)]).fullDayStreak(now: oct(21, 9, 0)) == 1)
        // Hôm nay chưa uống thì chưa tính nhưng không làm đứt chuỗi.
        #expect(snap([m], intakes: [took(5), took(12)]).fullDayStreak(now: oct(19, 9, 0)) == 2)
    }

    @Test func pillsForAShortCourseCoverAtLeastOneDose() {
        let monday = DayRule.weekdays([2])
        #expect(monday.pills([.sang: 4], from: key(16, .sang), through: key(20, .sang).day) == 4)
        #expect(monday.pills([.sang: 4], from: key(16, .sang), through: key(27, .sang).day) == 8)
        #expect(monday.pills([.sang: 4], from: key(20, .sang), through: key(22, .sang).day) == 4)
        // Cữ đầu là Tối Thứ Hai: Sáng hôm đó đã qua.
        #expect(monday.pills([.sang: 1, .toi: 1], from: key(19, .toi), through: key(26, .sang).day) == 3)
    }

    @Test func emptyWeekdaysAreNotSavable() {
        #expect(!DayRule.weekdays([]).isValid && DayRule.weekdays([2]).isValid)
    }

    /// Cảnh báo sát ngày của thuốc tuần không phụ thuộc công tắc "Khi uống gần nhau".
    @Test func weeklyGapWarnsEvenWithSpacingOff() {
        let m = ruled(.weekdays([3]), spacing: .off)
        let s = snap([m], intakes: [Intake(medID: m.id, key: key(19, .sang), takenAt: oct(19, 8, 0), pills: 1)])
        #expect(s.spacingWarnings(at: key(20, .sang), now: oct(20, 8, 0)).keys.contains(m.id))
    }

    /// Vừa uống thuốc khi cần cùng loại thì cữ theo lịch cảnh báo và màn hình khoá không ghi được.
    @Test func reliefDoseWarnsTheScheduledDose() {
        let m = ruled(nil)
        var s = snap([m])
        s.outside = [m.id: [oct(16, 6, 30)]]
        #expect(s.spacingWarnings(at: key(16, .sang), now: oct(16, 8, 0)) == [m.id: oct(16, 6, 30)])
        #expect(s.lockScreenMedIDs(at: key(16, .sang), now: oct(16, 8, 0)).isEmpty)
        #expect(s.spacingWarnings(at: key(16, .sang), now: oct(16, 10, 30)).isEmpty)
    }

    /// Hôm nay và Lịch sử tính lại chuỗi mỗi lần vẽ.
    @Test func yearLongStreakIsFast() {
        let m = MedPlan(id: UUID(), startDay: key(16, .sang).day.adding(days: -400, calendar: vnCal), doses: [.sang: 1, .trua: 1, .toi: 1],
                        totalPills: 9999, spacing: .standard)
        let intakes = (1...400).flatMap { back in
            Slot.allCases.map { slot -> Intake in
                let k = DoseKey(day: key(16, .sang).day.adding(days: -back, calendar: vnCal), slot: slot)
                return Intake(medID: m.id, key: k, takenAt: k.start(times: .standard, calendar: vnCal), pills: 1)
            }
        }
        let s = snap([m], intakes: intakes)
        let clock = ContinuousClock()
        let time = clock.measure { #expect(s.fullDayStreak(now: oct(16, 7, 0)) == 364) }
        #expect(time < .milliseconds(500), "\(time)")
    }
}
