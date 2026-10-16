import Testing
import Foundation
@testable import MedicineCore

@Test func dayStampRoundTrip() {
    let d = DayStamp(oct(16, 23, 59), calendar: vnCal)
    #expect(d.id == "2026-10-16")
    #expect(DayStamp(id: "2026-10-16") == d)
    #expect(DayStamp(id: "16/10") == nil)
    #expect(d.adding(days: 16, calendar: vnCal).id == "2026-11-01")
}
@Test func cutoffs() {
    #expect(key(16, .sang).cutoff(times: .standard, calendar: vnCal) == oct(16, 18, 30))
    #expect(key(16, .trua).cutoff(times: .standard, calendar: vnCal) == oct(16, 18, 30))
    #expect(key(16, .toi).cutoff(times: .standard, calendar: vnCal) == oct(17, 0, 0))
    #expect(key(16, .trua).start(times: .standard, calendar: vnCal) == oct(16, 12, 0))
}
@Test func keyOrdering() { #expect(key(16, .toi) < key(17, .sang)); #expect(key(16, .sang) < key(16, .trua)) }
@Test func timeText() { #expect(TimeOfDay(hour: 8, minute: 5).text == "8:05"); #expect(SlotTimes.standard.toi.text == "18:30") }
@Test func dayStampRejectsInvalidDates() { #expect(DayStamp(id: "2026-02-30") == nil); #expect(DayStamp(id: "2026-2-3") == nil) }
