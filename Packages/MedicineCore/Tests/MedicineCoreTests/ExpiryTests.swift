import Foundation
import Testing
@testable import MedicineCore

struct ExpiryTests {
    private func day(_ id: String) -> DayStamp { DayStamp(id: id)! }

    @Test func noticeByDaysLeft() {
        let today = day("2026-10-15")
        #expect(ExpiryNotice(day("2026-10-14"), today: today)?.expired == true)
        // Ngày ghi trên hộp vẫn còn dùng được.
        #expect(ExpiryNotice(today, today: today)?.expired == false)
        #expect(ExpiryNotice(day("2026-10-27"), today: today)?.text == "Còn 12 ngày là hết hạn (27/10/2026). Nhớ mua hộp mới.")
        #expect(ExpiryNotice(day("2026-11-14"), today: today) != nil)
        #expect(ExpiryNotice(day("2026-11-15"), today: today) == nil)
    }

    @Test func warnsWhenPillsOutlastTheExpiry() {
        let today = day("2026-10-15"), end = day("2026-12-31")
        #expect(ExpiryNotice(end, covered: day("2027-01-01"), today: today)?.text == "Hết hạn ngày 31/12/2026, trước khi uống hết số viên đang có.")
        #expect(ExpiryNotice(end, covered: end, today: today) == nil)
    }

    @Test func reminderIsTwoWeeksBeforeAndNeverInThePast() {
        #expect(ExpiryNotice.reminder(for: day("2026-10-31"), now: oct(15, 8, 0), calendar: vnCal) == oct(17, 9, 0))
        #expect(ExpiryNotice.reminder(for: day("2026-10-20"), now: oct(15, 8, 0), calendar: vnCal) == nil)
    }

    @Test func recordIDIsNeverTheMedicineID() {
        let med = UUID()
        #expect(MedExpiry.recordID(med) != med && MedExpiry.recordID(MedExpiry.recordID(med)) == med)
    }

    @Test func clearedExpirySurvivesARoundTrip() throws {
        let data = try JSONEncoder().encode(MedExpiry(day: nil))
        #expect(try JSONDecoder().decode(MedExpiry.self, from: data).stamp == nil)
        #expect(MedExpiry(day: day("2027-05-31")).stamp == day("2027-05-31"))
    }
}
