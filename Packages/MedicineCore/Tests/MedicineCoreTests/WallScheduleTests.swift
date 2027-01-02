import Foundation
import Testing
@testable import MedicineCore

struct WallScheduleTests {
    private func med(_ doses: [Slot: Int], rule: DayRule? = nil, start: Int = 1) -> MedPlan {
        MedPlan(id: UUID(), startDay: key(start, .sang).day, doses: doses, rule: rule, totalPills: 30, spacing: .off)
    }

    @Test func listsEachSlotAndSpellsOutUnusualDays() {
        let daily = med([.sang: 1, .toi: 2]), weekly = med([.sang: 4], rule: .weekdays([2]))
        let third = med([.toi: 1], rule: .every(days: 3, from: key(1, .sang).day)), later = med([.toi: 1], start: 20)
        let snap = Snapshot(meds: [weekly, daily, third, later], intakes: [], snoozes: [:], times: .standard, calendar: vnCal)
        let sheet = WallSchedule(snap, names: [daily.id: "Amlodipin", weekly.id: "Methotrexat", third.id: "Cortison", later.id: "Vitamin C"],
                                 relief: [ReliefMed(name: "Panadol", pills: 1, minHours: 6, maxPerDay: 3)], now: oct(16, 9, 0))
        #expect(sheet.sections.map(\.lines) == [
            ["Amlodipin: 1 viên", "Methotrexat: 4 viên. CHỈ Thứ Hai hằng tuần"],
            ["Amlodipin: 2 viên", "Cortison: 1 viên. KHÔNG uống mỗi ngày, chỉ các ngày 16/10, 19/10, 22/10, 25/10, 28/10, 31/10. Sau đó in tờ mới", "Vitamin C: 1 viên. Bắt đầu từ 20/10"],
            ["Panadol: Mỗi lần 1 viên, cách nhau ít nhất 6 giờ, tối đa 3 lần trong 24 giờ."],
        ])
        #expect(sheet.sections[0].title == "Sáng 8:00")
    }

    private func lines(_ med: MedPlan, courseOnly: Bool = false, taken: [DoseKey] = []) -> [String] {
        let snap = Snapshot(meds: [med], intakes: taken.map { Intake(medID: med.id, key: $0, takenAt: oct($0.day.day, 8, 5), pills: 1) }, snoozes: [:],
                            times: .standard, calendar: vnCal)
        return WallSchedule(snap, names: [med.id: "X"], relief: [], courseOnly: courseOnly ? [med.id] : [], now: oct(10, 9, 1)).sections.flatMap(\.lines)
    }

    /// Giấy không được bảo uống sớm: lịch mới "Từ ngày mai" và thuốc hằng tuần chưa tới ngày bắt đầu.
    @Test func neverTellsToTakeItEarly() {
        let id = UUID()
        let past = PastDoses.applying([], current: ["sang": 1], new: ["toi": 1], fromTomorrow: true, at: oct(10, 9, 0), times: .standard, calendar: vnCal)
        let moved = MedPlan(id: id, slotDoses: ["toi": 1], past: past, totalPills: 30, startDate: oct(1, 7, 0), endDate: nil, spacing: .off,
                            calendar: vnCal, times: .standard)
        #expect(lines(moved, taken: [key(10, .sang)]) == ["X: 1 viên. Bắt đầu từ 11/10"])
        #expect(lines(med([.sang: 4], rule: .weekdays([2]), start: 20)) == ["X: 4 viên. Bắt đầu từ 20/10. CHỈ Thứ Hai hằng tuần"])
    }

    /// Đã sửa lịch từ tuần trước: không liệt kê ngày đã qua.
    @Test func oldEditDoesNotListPastDays() {
        let third = DayRule.schedule([.toi: 1], .every(days: 3, from: key(2, .sang).day))
        let plan = MedPlan(id: UUID(), slotDoses: third, past: [PastDoses(until: oct(2, 7, 0), slotDoses: ["sang": 1])], totalPills: 30, startDate: oct(1, 7, 0),
                           endDate: nil, spacing: .off, calendar: vnCal, times: .standard)
        #expect(lines(plan) == ["X: 1 viên. KHÔNG uống mỗi ngày, chỉ các ngày 11/10, 14/10, 17/10, 20/10, 23/10, 26/10. Sau đó in tờ mới"])
    }

    /// Đợt có số liều định trước: ghi ngày hết, hết viên rồi thì không in nữa dù hộp còn dư.
    @Test func plannedCourseHasAnEnd() {
        var antibiotic = med([.sang: 1, .toi: 1], start: 10)
        antibiotic.totalPills = 6
        #expect(lines(antibiotic, courseOnly: true, taken: [key(10, .sang)]) == Array(repeating: "X: 1 viên. Uống đến hết 12/10 rồi thôi", count: 2))
        antibiotic.totalPills = 1
        #expect(lines(antibiotic, courseOnly: true, taken: [key(10, .sang)]).isEmpty)
        #expect(!lines(antibiotic, taken: [key(10, .sang)]).isEmpty)
        let third = MedPlan(id: UUID(), startDay: key(10, .sang).day, doses: [.toi: 1], rule: .every(days: 3, from: key(10, .sang).day), totalPills: 2, spacing: .off)
        #expect(lines(third, courseOnly: true) == ["X: 1 viên. KHÔNG uống mỗi ngày, chỉ các ngày 10/10, 13/10. Uống đến hết 13/10 rồi thôi"])
    }
}
