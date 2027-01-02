import Foundation
import Testing
@testable import MedicineCore

struct ConflictTests {
    let med = UUID()

    func intake(_ day: Int, _ slot: Slot, _ h: Int, _ m: Int, med: UUID? = nil) -> Intake {
        Intake(medID: med ?? self.med, key: key(day, slot), takenAt: oct(day, h, m), pills: 1)
    }

    @Test func joinsListsInVietnamese() {
        #expect(joinVi(["a"]) == "a")
        #expect(joinVi(["a", "b"]) == "a và b")
        #expect(joinVi(["a", "b", "c", "d"]) == "a, b, c và d")
    }

    @Test func twoRecordsMessage() throws {
        let d = try #require(DuplicateDose.find([intake(15, .sang, 8, 3), intake(15, .sang, 7, 58)]).first)
        #expect(d.message(name: "Paracetamol", calendar: vnCal) == "Paracetamol cữ Sáng: đã ghi uống lúc 07:58 và 08:03. Có thể đã uống trùng.")
    }

    @Test func threeAndFourRecordsAreSortedAscending() throws {
        let three = try #require(DuplicateDose.find([intake(15, .sang, 7, 20), intake(15, .sang, 7, 5), intake(15, .sang, 7, 10)]).first)
        #expect(three.clockText(calendar: vnCal) == "lúc 07:05, 07:10 và 07:20")
        let four = try #require(DuplicateDose.find([intake(15, .sang, 7, 20), intake(15, .sang, 7, 5), intake(15, .sang, 7, 10), intake(15, .sang, 7, 30)]).first)
        #expect(four.clockText(calendar: vnCal) == "lúc 07:05, 07:10, 07:20 và 07:30")
    }

    @Test func singleRecordIsNotADuplicate() {
        #expect(DuplicateDose.find([intake(15, .sang, 7, 5)]).isEmpty)
        // Hai thuốc khác nhau cùng cữ không phải uống trùng.
        #expect(DuplicateDose.find([intake(15, .sang, 7, 5), intake(15, .sang, 7, 6, med: UUID())]).isEmpty)
    }

    @Test func dayFilterIgnoresOtherDays() {
        let intakes = [intake(14, .sang, 7, 5), intake(14, .sang, 7, 10), intake(15, .sang, 7, 5)]
        let today = DayStamp(oct(15, 12, 0), calendar: vnCal)
        #expect(DuplicateDose.find(intakes, day: today).isEmpty)
        #expect(DuplicateDose.find(intakes).count == 1)
    }

    @Test func separateSlotsAreSeparatePairsNewestFirst() {
        let found = DuplicateDose.find([intake(15, .sang, 7, 5), intake(15, .sang, 7, 10), intake(15, .toi, 19, 0), intake(15, .toi, 19, 5)])
        #expect(found.map(\.key.slot) == [.toi, .sang])
    }

    @Test func dismissalHidesUntilAnotherRecordArrives() throws {
        let today = DayStamp(oct(15, 12, 0), calendar: vnCal)
        let two = try #require(DuplicateDose.find([intake(15, .sang, 7, 5), intake(15, .sang, 7, 10)]).first)
        #expect(!two.isDismissed([:]))
        let dismissed = two.dismissing([:], today: today)
        #expect(two.isDismissed(dismissed))
        let three = try #require(DuplicateDose.find([intake(15, .sang, 7, 5), intake(15, .sang, 7, 10), intake(15, .sang, 7, 20)]).first)
        #expect(!three.isDismissed(dismissed))
    }

    @Test func dismissingDropsOtherDaysKeys() throws {
        let today = DayStamp(oct(15, 12, 0), calendar: vnCal)
        let old = try #require(DuplicateDose.find([intake(14, .sang, 7, 5), intake(14, .sang, 7, 10)]).first)
        let two = try #require(DuplicateDose.find([intake(15, .sang, 7, 5), intake(15, .sang, 7, 10)]).first)
        let result = two.dismissing(old.dismissing([:], today: DayStamp(oct(14, 12, 0), calendar: vnCal)), today: today)
        #expect(result == [two.id: 2])
    }

    @Test func overlappingCoursesNeedTwoOpen() {
        #expect(OverlappingCourses.openStarts([(oct(10, 8, 0), nil)]).isEmpty)
        #expect(OverlappingCourses.openStarts([(oct(10, 8, 0), oct(11, 8, 0)), (oct(12, 8, 0), nil)]).isEmpty)
        #expect(OverlappingCourses.openStarts([(oct(12, 8, 0), nil), (oct(10, 8, 0), nil)]) == [oct(10, 8, 0), oct(12, 8, 0)])
    }

    @Test func syncStatusPicksExactlyOneLine() {
        let at = oct(15, 8, 5)
        func line(_ syncing: Bool = false, failed: Bool = false, pending: Int = 0, last: Date? = at) -> SyncStatusLine {
            .of(syncing: syncing, failed: failed, pending: pending, lastSyncedAt: last)
        }
        #expect(line() == .upToDate(at))
        #expect(line(pending: 2) == .pending(2))
        #expect(line(true, failed: true, pending: 2) == .syncing)
        // Còn thay đổi chờ thì "Chờ đồng bộ" thắng, dù lỗi mạng hay 5xx (AC-31, AC-44, TC-361).
        #expect(line(failed: true, pending: 1) == .pending(1))
        #expect(line(failed: true, pending: 3) == .pending(3))
        // Không còn gì chờ mà lần gần nhất hỏng, kể cả bấm "Đồng bộ ngay" lúc backend dừng (AC-32, TC-86).
        #expect(line(failed: true) == .failed)
        #expect(line(last: nil) == .pending(0))
    }

    @Test func clockHasTwoDigitHour() {
        #expect(clockHHmm(oct(15, 8, 5), calendar: vnCal) == "08:05")
    }
}

struct SameNameMedsTests {
    private let a = UUID(), b = UUID(), c = UUID()

    @Test func matchesIgnoringSpacesCaseAndVietnameseComposition() {
        let found = SameNameMeds.find([
            (a, "  Thuốc   huyết áp ", [.sang, .toi]),
            (b, "THUỐC HUYẾT ÁP".decomposedStringWithCanonicalMapping, [.sang]),
        ])
        #expect(found.map(\.slot) == [.sang])
        #expect(found.first?.medIDs == [a, b])
    }

    @Test func blankNamesOtherSlotsAndDifferentNamesAreIgnored() {
        #expect(SameNameMeds.find([(a, nil, [.sang]), (b, "  ", [.sang]), (c, "", [.sang])]).isEmpty)
        #expect(SameNameMeds.find([(a, "A", [.sang]), (b, "A", [.trua]), (c, "B", [.sang])]).isEmpty)
    }

    @Test func messageCountsAndDismissalReappearsOnlyWithAnotherMed() throws {
        let two = try #require(SameNameMeds.find([(a, "Para", [.trua]), (b, "para", [.trua])]).first)
        #expect(two.message == "Có 2 thuốc cùng tên \"Para\" trong cữ Trưa. Hãy kiểm tra để tránh uống trùng.")
        let dismissed = two.dismissing([:])
        #expect(two.isDismissed(dismissed))
        let three = try #require(SameNameMeds.find([(a, "Para", [.trua]), (b, "para", [.trua]), (c, "Para", [.trua])]).first)
        #expect(three.message.hasPrefix("Có 3 thuốc"))
        #expect(!three.isDismissed(dismissed))
        #expect(two.isDismissed(three.dismissing(dismissed)))
    }
}

struct OverlapMedsTests {
    private let a = UUID(), b = UUID(), c = UUID()

    @Test func findsSameIngredientAndNSAIDPairsOnce() {
        let found = OverlapMeds.find([(a, "Panadol 500mg"), (b, "Hapacol"), (c, "Metformin 500mg")])
        #expect(found.map(\.medIDs) == [[a, b]])
        #expect(found.first?.message == "Hapacol và Panadol 500mg có cùng hoạt chất. Uống cả hai dễ quá liều. Hãy hỏi bác sĩ hoặc nhà thuốc.")
        #expect(OverlapMeds.find([(a, "Mobic 7.5"), (b, "Voltaren")]).first?.message.contains("kháng viêm") == true)
        // Thứ tự lưu không đổi khoá "Đã hiểu".
        #expect(OverlapMeds.find([(b, "Hapacol"), (a, "Panadol 500mg")]).first?.id == found.first?.id)
    }

    @Test func sameNameAndUnnamedAreLeftOut() {
        #expect(OverlapMeds.find([(a, "Panadol"), (b, " panadol "), (c, nil)]).isEmpty)
        #expect(OverlapMeds.find([(a, "Vitamin B6"), (b, "Vitamin B12")]).isEmpty)
    }
}
