import Foundation
import Testing
@testable import MedicineCore

struct DoctorReportTests {
    private let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Ho_Chi_Minh")!
        return c
    }()

    private func day(_ d: Int) -> DayStamp { DayStamp(id: "2026-12-\(d < 10 ? "0" : "")\(d)")! }
    private func at(_ d: Int, _ h: Int, _ m: Int = 0) -> Date { day(d).date(at: TimeOfDay(hour: h, minute: m), calendar: calendar) }

    private func med(_ start: Int, _ doses: [Slot: Int], end: DoseKey? = nil) -> MedPlan {
        MedPlan(id: UUID(), startDay: day(start), endKey: end, doses: doses, totalPills: 100, spacing: .off)
    }

    private func take(_ m: MedPlan, _ d: Int, _ slot: Slot, _ h: Int, _ min: Int = 0) -> Intake {
        Intake(medID: m.id, key: DoseKey(day: day(d), slot: slot), takenAt: at(d, h, min), pills: 1)
    }

    private func snapshot(_ meds: [MedPlan], _ intakes: [Intake], skips: Set<DoseKey> = []) -> Snapshot {
        Snapshot(meds: meds, intakes: intakes, snoozes: [:], skips: skips, times: .standard, calendar: calendar)
    }

    private func report(_ s: Snapshot, days: Int = 7, now: Date, current: [MedPlan]? = nil) -> DoctorReport {
        DoctorReport(snapshot: s, current: (current ?? s.meds).map { (id: $0.id, name: "Thuốc") }, days: days, now: now)
    }

    @Test func cellsAndRatio() {
        let a = med(21, [.sang: 1, .trua: 2])
        let b = med(21, [.sang: 1])
        // 21: đủ, đủ. 22: một phần, bỏ qua. 23: trùng, quên. 24 (13:00): đủ, chưa ghi.
        let s = snapshot([a, b], [
            take(a, 21, .sang, 8, 5), take(b, 21, .sang, 8, 6), take(a, 21, .trua, 12),
            take(a, 22, .sang, 8),
            take(a, 23, .sang, 7, 58), take(a, 23, .sang, 8, 3), take(b, 23, .sang, 8),
            take(a, 24, .sang, 8), take(b, 24, .sang, 8),
        ], skips: [DoseKey(day: day(22), slot: .trua)])
        let r = report(s, now: at(24, 13))
        #expect(r.period == "Từ ngày 18/12/2026 đến ngày 24/12/2026")
        #expect(r.created == "Tạo lúc 13:00, 24/12/2026")
        #expect(r.diary.map(\.label).first == "18/12/2026")
        #expect(r.diary.count == 7)
        #expect(r.diary[0].cells == ["-", "-", "-"])
        #expect(r.diary[3].cells == ["08:06", "12:00", "-"])
        #expect(r.diary[4].cells == ["Uống một phần", "Bỏ qua", "-"])
        #expect(r.diary[5].cells == ["Trùng 07:58, 08:03", "Quên", "-"])
        #expect(r.diary[6].cells == ["08:00", "Chưa ghi", "-"])
        // Đủ: 21 sáng, 21 trưa, 23 sáng, 24 sáng = 4; thêm một phần, bỏ qua, quên = 7.
        #expect(r.adherence == "Đúng cữ: 4/7 (57%)")
        #expect(r.meds.map(\.cells) == [["1", "2", "-"], ["1", "-", "-"]])
    }

    @Test func partialStillShownWhenDuplicated() {
        let a = med(23, [.sang: 1]), b = med(23, [.sang: 1])
        let s = snapshot([a, b], [take(a, 23, .sang, 8), take(a, 23, .sang, 8, 2)])
        #expect(report(s, now: at(24, 7)).diary[5].cells[0] == "Uống một phần\nTrùng 08:00, 08:02")
    }

    @Test func nothingConcludedHasNoPercent() {
        let a = med(24, [.sang: 1])
        let r = report(snapshot([a], []), now: at(24, 9))
        #expect(r.diary.last?.cells == ["Chưa ghi", "-", "-"])
        #expect(r.adherence == "Chưa có dữ liệu")
        #expect(report(snapshot([], []), now: at(24, 9)).adherence == "Chưa có dữ liệu")
    }

    @Test func roundsPercentAndRangeIsParameter() {
        let a = med(21, [.sang: 1])
        let s = snapshot([a], [take(a, 21, .sang, 8), take(a, 22, .sang, 8)])
        let r = report(s, days: 90, now: at(24, 7))
        #expect(r.adherence == "Đúng cữ: 2/3 (67%)")
        #expect(r.diary.count == 90)
    }

    @Test func endedCourseStaysInDiaryButNotInCurrentList() {
        let old = med(21, [.sang: 1], end: DoseKey(day: day(22), slot: .sang))
        let future = med(26, [.sang: 1])
        let s = snapshot([old, future], [take(old, 21, .sang, 8)])
        let r = report(s, now: at(24, 9), current: [future])
        #expect(r.meds.isEmpty)
        #expect(r.diary[3].cells[0] == "08:00")
        #expect(r.diary[4].cells[0] == "Quên")
        #expect(r.diary[5].cells[0] == "-")
    }

    @Test func recordKeptAfterSlotRemoved() {
        let a = med(21, [.trua: 1])
        let s = snapshot([a], [take(a, 23, .sang, 8, 10)])
        #expect(report(s, now: at(24, 7)).diary[5].cells[0] == "08:10")
    }
}
