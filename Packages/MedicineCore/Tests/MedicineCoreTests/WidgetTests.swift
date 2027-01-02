import Foundation
import Testing
@testable import MedicineCore

struct WidgetTests {
    /// Hai thuốc Sáng + Tối, một thuốc Trưa.
    let a = med(start: 10, slots: [.sang, .toi], total: 60)
    let b = med(start: 10, slots: [.sang, .toi], total: 60)
    let c = med(start: 10, slots: [.trua], total: 30)

    func intake(_ m: MedPlan, _ key: DoseKey, _ at: Date) -> Intake { Intake(medID: m.id, key: key, takenAt: at, pills: 1) }

    func snap(_ meds: [MedPlan]? = nil, _ intakes: [Intake] = [], snoozes: [DoseKey: Date] = [:], skips: Set<DoseKey> = []) -> Snapshot {
        Snapshot(meds: meds ?? [a, b, c], intakes: intakes, snoozes: snoozes, skips: skips, times: .standard, calendar: vnCal)
    }

    /// Ghi ngày 15 rồi đọc lại qua JSON như giữa hai tiến trình.
    func data(_ s: Snapshot, written: Date = oct(15, 7, 0), startDates: [UUID: Date] = [:]) throws -> WidgetData {
        try JSONDecoder().decode(WidgetData.self, from: JSONEncoder().encode(WidgetData(s, startDates: startDates, now: written)))
    }

    func headline(_ d: WidgetData, _ now: Date) -> String {
        switch d.content(now: now, calendar: vnCal).headline {
        case .dose(let row): "\(row.title) | \(row.text)"
        case .note(let note): note.text
        }
    }

    func texts(_ d: WidgetData, _ now: Date) -> [String] { d.content(now: now, calendar: vnCal).rows.map(\.text) }

    @Test func followsTheDayWithoutOpeningTheApp() throws {
        let d = try data(snap())
        #expect(headline(d, oct(15, 7, 0)) == "Sáng · 2 thuốc | Cữ tới 08:00")
        #expect(headline(d, oct(15, 8, 0)) == "Sáng · 2 thuốc | Chưa uống")
        #expect(texts(d, oct(15, 18, 30)) == ["Chưa uống", "Chưa uống", "Chưa uống"])
        #expect(headline(d, oct(15, 18, 30)) == "Tối · 2 thuốc | Chưa uống")
        #expect(d.content(now: oct(15, 7, 0), calendar: vnCal).rows.map(\.spoken).first == "Cữ Sáng, 2 thuốc, Cữ tới 08:00")
    }

    @Test func oneLineForTheLockScreen() throws {
        let twice = [intake(a, key(15, .sang), oct(15, 8, 0)), intake(a, key(15, .sang), oct(15, 8, 9))]
        func line(_ d: WidgetData, _ now: Date) -> String { d.content(now: now, calendar: vnCal).line }
        #expect(line(try data(snap()), oct(15, 7, 0)) == "Sáng: cữ tới 08:00")
        #expect(line(try data(snap()), oct(15, 8, 0)) == "Sáng: chưa uống")
        #expect(line(try data(snap([])), oct(15, 8, 0)) == "Không có thuốc đang uống")
        #expect(line(try data(snap(nil, twice)), oct(15, 9, 0)) == "Có thể uống trùng, mở app")
    }

    /// Chạm widget chỉ mở màn uống cho cữ đã tới giờ và chưa xong.
    @Test func tapOpensOnlyADoseThatIsDue() {
        let morning = [a, b].map { intake($0, key(15, .sang), oct(15, 8, 5)) }
        #expect(snap().doseToTake(now: oct(15, 7, 59)) == nil)
        #expect(snap().doseToTake(now: oct(15, 8, 0)) == key(15, .sang))
        #expect(snap(nil, [morning[0]]).doseToTake(now: oct(15, 8, 10)) == key(15, .sang))
        #expect(snap(snoozes: [key(15, .sang): oct(15, 8, 20)]).doseToTake(now: oct(15, 8, 10)) == key(15, .sang))
        #expect(snap(nil, morning).doseToTake(now: oct(15, 8, 10)) == nil)
        #expect(snap(skips: [key(15, .sang)]).doseToTake(now: oct(15, 8, 10)) == nil)
        #expect(snap([]).doseToTake(now: oct(15, 8, 0)) == nil)
    }

    @Test func midnightDropsYesterdaysTaken() throws {
        let taken = [intake(a, key(15, .sang), oct(15, 8, 5)), intake(b, key(15, .sang), oct(15, 8, 6)),
                     intake(c, key(15, .trua), oct(15, 12, 1)),
                     intake(a, key(15, .toi), oct(15, 18, 31)), intake(b, key(15, .toi), oct(15, 18, 31))]
        let d = try data(snap(nil, taken), written: oct(15, 19, 0))
        #expect(texts(d, oct(15, 23, 59)) == ["Đã uống lúc 08:06", "Đã uống lúc 12:01", "Đã uống lúc 18:31"])
        #expect(headline(d, oct(15, 23, 59)) == "Hôm nay đã uống xong")
        #expect(headline(d, oct(16, 0, 0)) == "Sáng · 2 thuốc | Cữ tới 08:00")
        #expect(texts(d, oct(16, 0, 0)) == ["Cữ tới 08:00", "Cữ tới 12:00", "Cữ tới 18:30"])
    }

    @Test func snoozeEnds() throws {
        let d = try data(snap(snoozes: [key(15, .sang): oct(15, 8, 20)]), written: oct(15, 8, 10))
        #expect(headline(d, oct(15, 8, 19)) == "Sáng · 2 thuốc | Hoãn đến 08:20")
        #expect(headline(d, oct(15, 8, 20)) == "Sáng · 2 thuốc | Chưa uống")
    }

    @Test func skippedAndDayOver() throws {
        let d = try data(snap([a, b], skips: [key(15, .sang), key(15, .toi)]), written: oct(15, 19, 0))
        #expect(texts(d, oct(15, 19, 0)) == ["Đã bỏ qua", "Đã bỏ qua"])
        #expect(headline(d, oct(15, 19, 0)) == "Hôm nay đã hết cữ")
    }

    @Test func partialBeatsSnoozeAndSkip() throws {
        let one = [intake(a, key(15, .sang), oct(15, 8, 5))]
        for s in [snap(nil, one), snap(nil, one, snoozes: [key(15, .sang): oct(15, 9, 0)]), snap(nil, one, skips: [key(15, .sang)])] {
            let d = try data(s, written: oct(15, 8, 10))
            #expect(headline(d, oct(15, 8, 10)) == "Sáng · 2 thuốc | Mới uống một phần")
            #expect(texts(d, oct(15, 20, 0)).first == "Mới uống một phần")
        }
    }

    @Test func duplicateWarningOnlyForToday() throws {
        // Thuốc của đợt đã đóng (không còn trong `meds`) vẫn cảnh báo, như biểu ngữ ở Hôm nay.
        let closed = med(start: 10, slots: [.sang], total: 5)
        let twice = [intake(closed, key(15, .sang), oct(15, 8, 0)), intake(closed, key(15, .sang), oct(15, 8, 9))]
        let d = try data(snap(nil, twice), written: oct(15, 9, 0))
        #expect(d.content(now: oct(15, 9, 0), calendar: vnCal).duplicate)
        #expect(!d.content(now: oct(16, 0, 0), calendar: vnCal).duplicate)
        #expect(try data(snap([], twice), written: oct(15, 9, 0)).content(now: oct(15, 9, 0), calendar: vnCal)
            == WidgetContent(headline: .note(.noMeds), duplicate: true))
    }

    @Test func noMedsAndNoDosesToday() throws {
        #expect(headline(try data(snap([])), oct(15, 9, 0)) == "Không có thuốc đang uống")
        #expect(headline(try data(snap([med(start: 17, slots: [.sang], total: 5)])), oct(15, 9, 0)) == "Hôm nay không có cữ")
    }

    @Test func staleDataNeverClaimsAStatus() throws {
        for d in [try data(snap()), try data(snap([]))] {
            #expect(headline(d, oct(17, 23, 59)) != "Mở app để xem")
            #expect(d.content(now: oct(18, 0, 0), calendar: vnCal) == .openApp)
            #expect(d.content(now: oct(13, 23, 59), calendar: vnCal) == .openApp)
        }
    }

    @Test func timelineHasEveryChange() throws {
        let d = try data(snap(snoozes: [key(15, .sang): oct(15, 8, 20)]), written: oct(15, 8, 10))
        let line = d.timeline(from: oct(15, 8, 10), calendar: vnCal)
        #expect(line.map(\.date) == [oct(15, 8, 10), oct(15, 8, 20), oct(15, 12, 0), oct(15, 18, 30),
                                     oct(16, 0, 0), oct(16, 8, 0), oct(16, 12, 0), oct(16, 18, 30),
                                     oct(17, 0, 0), oct(17, 8, 0), oct(17, 12, 0), oct(17, 18, 30), oct(18, 0, 0)])
        #expect(line.last?.content == .openApp)
        // Giữa hai mốc nội dung không đổi: quét mỗi 5 phút phải khớp mốc gần nhất trước đó.
        for minute in stride(from: 0, to: 4 * 24 * 60, by: 5) {
            let now = oct(15, 8, 10).addingTimeInterval(Double(minute) * 60)
            #expect(line.last { $0.date <= now }!.content == d.content(now: now, calendar: vnCal))
        }
        #expect(d.timeline(from: oct(20, 9, 0), calendar: vnCal).map(\.content) == [.openApp])
    }

    /// Bỏ lịch sử cũ và chặn số viên không được làm khác trạng thái app tính từ dữ liệu đầy đủ, kể cả khi thuốc sắp hết.
    @Test func trimmedDataMatchesTheFullSnapshot() throws {
        for total in [9, 10, 11, 12, 13, 14, 500] {
            let low = med(start: 5, doses: [.sang: 1, .toi: 2], total: total)
            let history = (12...14).flatMap { day in
                [Intake(medID: low.id, key: key(day, .sang), takenAt: oct(day, 8, 0), pills: 1),
                 Intake(medID: low.id, key: key(day, .toi), takenAt: oct(day, 18, 30), pills: 2)]
            }
            let full = snap([low], history, skips: [key(13, .sang), key(15, .sang)])
            let d = try data(full)
            #expect(d.intakes.count == 2)
            for hour in 0..<72 {
                let now = oct(15, 0, 0).addingTimeInterval(Double(hour) * 3600)
                let keys = full.keys(on: DayStamp(now, calendar: vnCal), now: now)
                let content = d.content(now: now, calendar: vnCal)
                #expect(content.rows.map(\.status) == keys.map { full.status(of: $0, now: now)! })
            }
        }
    }

    @Test func timeZoneChangeUsesTheNewLocalDay() throws {
        var la = vnCal
        la.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        // 9:00 ngày 15 ở VN là 19:00 ngày 14 ở Los Angeles: thuốc thêm lúc đó bắt đầu từ Trưa 15 ở VN, từ Sáng 15 ở LA.
        var m = med(start: 15, slots: Set(Slot.allCases), total: 30)
        m.startKey = key(15, .trua)
        let taken = [intake(a, key(14, .toi), oct(14, 18, 40)), intake(b, key(14, .toi), oct(14, 18, 41))]
        let d = try data(snap([a, b, m], taken), written: oct(15, 9, 0), startDates: [m.id: oct(15, 9, 0)])
        #expect(d.content(now: oct(15, 9, 0), calendar: vnCal).rows.map(\.count) == [2, 1, 3])
        let there = d.content(now: oct(15, 9, 0), calendar: la)
        #expect(there.rows.map(\.slot) == [.sang, .toi])
        #expect(there.rows.last?.text == "Đã uống lúc 04:41") // 18:41 ngày 14 ở VN theo giờ Los Angeles
        let next = la.date(from: DateComponents(year: 2026, month: 10, day: 15, hour: 7))!
        #expect(d.content(now: next, calendar: la).rows.map(\.count) == [3, 1, 3])
    }

    @Test func fileRoundTripAndBrokenFile() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "widget-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        #expect(WidgetData.read(from: url) == nil)
        try WidgetData(snap(), startDates: [:], now: oct(15, 7, 0)).write(to: url)
        #expect(headline(try #require(WidgetData.read(from: url)), oct(15, 8, 0)) == "Sáng · 2 thuốc | Chưa uống")
        try Data("{\"day\":".utf8).write(to: url)
        #expect(WidgetData.read(from: url) == nil)
    }
}
