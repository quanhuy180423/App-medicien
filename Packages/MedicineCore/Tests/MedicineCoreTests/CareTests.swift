import Foundation
import Testing
@testable import MedicineCore

@Suite struct CareTests {
    let para = ReliefMed(name: "Paracetamol", pills: 1, minHours: 4, maxPerDay: 4)

    @Test func reliefSpacingAndDailyLimit() {
        #expect(ReliefCheck.of(para, taken: [], now: oct(16, 8, 0)) == .ok(left: 4))
        #expect(ReliefCheck.of(para, taken: [oct(16, 8, 0)], now: oct(16, 10, 0)) == .tooSoon(last: oct(16, 8, 0), until: oct(16, 12, 0)))
        #expect(ReliefCheck.of(para, taken: [oct(16, 8, 0)], now: oct(16, 12, 0)) == .ok(left: 3))
        // Cửa sổ 24 giờ trượt: qua nửa đêm không được đếm lại từ đầu.
        let four = [oct(16, 10, 0), oct(16, 14, 0), oct(16, 18, 0), oct(16, 22, 0)]
        #expect(ReliefCheck.of(para, taken: four, now: oct(17, 3, 0)) == .limitReached(count: 4, until: oct(17, 10, 0)))
        #expect(ReliefCheck.of(para, taken: four, now: oct(17, 10, 0)) == .ok(left: 1))
        // Đã lỡ uống quá số lần: chờ tới khi còn dưới mức tối đa.
        #expect(ReliefCheck.of(para, taken: four + [oct(16, 23, 0)], now: oct(17, 3, 0)) == .limitReached(count: 5, until: oct(17, 14, 0)))
        // Lần uống ở tương lai (đồng hồ vừa bị lùi) vẫn chặn.
        #expect(ReliefCheck.of(para, taken: [oct(16, 9, 0)], now: oct(16, 8, 0)) == .tooSoon(last: oct(16, 9, 0), until: oct(16, 13, 0)))
    }

    @Test func limitNeverAllowsBeforeTheGap() {
        let one = ReliefMed(name: "x", pills: 1, minHours: 30, maxPerDay: 1)
        #expect(ReliefCheck.of(one, taken: [oct(16, 8, 0)], now: oct(16, 9, 0)) == .limitReached(count: 1, until: oct(17, 14, 0)))
    }

    @Test func gapLongerThanADayStillBlocks() {
        let med = ReliefMed(name: "x", pills: 1, minHours: 48, maxPerDay: 1)
        #expect(ReliefCheck.of(med, taken: [oct(16, 8, 0)], now: oct(17, 9, 0)) == .tooSoon(last: oct(16, 8, 0), until: oct(18, 8, 0)))
        #expect(ReliefCheck.of(med, taken: [oct(16, 8, 0)], now: oct(18, 8, 0)) == .ok(left: 1))
    }

    /// Đã đủ 3 lần Hapacol thì cữ Panadol 18:30 phải cảnh báo, dù đã qua 5 giờ và giãn cách của Panadol đã tắt.
    @Test func reliefLimitBlocksTheScheduledDose() {
        let id = UUID(), key = DoseKey(day: DayStamp(oct(16, 12, 0), calendar: vnCal), slot: .toi), now = oct(16, 18, 30)
        let plan = MedPlan(id: id, slotDoses: ["toi": 1], past: [], totalPills: 30, startDate: oct(10, 7, 0), endDate: nil, spacing: .off, calendar: vnCal, times: .standard)
        var snap = Snapshot(meds: [plan], intakes: [], snoozes: [:], times: .standard, calendar: vnCal)
        let rule = ReliefMed(name: "Hapacol", pills: 1, minHours: 4, maxPerDay: 3)
        let three = [oct(16, 1, 0), oct(16, 7, 0), oct(16, 13, 30)]
        snap.relief = [id: [ReliefLoad(med: rule, relief: three, taken: three)]]
        #expect(snap.spacingWarnings(at: key, now: now) == [id: oct(16, 13, 30)])
        #expect(snap.lockScreenMedIDs(at: key, now: now).isEmpty)
        // Còn trong mức cho phép thì không cảnh báo.
        snap.relief = [id: [ReliefLoad(med: rule, relief: [three[2]], taken: [three[2]])]]
        #expect(snap.spacingWarnings(at: key, now: now).isEmpty)
        // Không có lần uống khi cần nào gần đây: lịch bác sĩ kê dày không bị cảnh báo mỗi ngày.
        snap.relief = [id: [ReliefLoad(med: rule, relief: [], taken: three)]]
        #expect(snap.spacingWarnings(at: key, now: now).isEmpty)
    }

    @Test func weeklyMedicineAddedAgainStillWarns() {
        let id = UUID(), now = oct(20, 8, 0), key = DoseKey(day: DayStamp(now, calendar: vnCal), slot: .sang)
        let rule = DayRule.weekdays([key.day.weekday])
        let plan = MedPlan(id: id, slotDoses: DayRule.schedule([.sang: 4], rule), past: [], totalPills: 30, startDate: oct(20, 7, 0), endDate: nil,
                           spacing: .off, calendar: vnCal, times: .standard)
        var snap = Snapshot(meds: [plan], intakes: [], snoozes: [:], times: .standard, calendar: vnCal)
        #expect(snap.spacingWarnings(at: key, now: now).isEmpty)
        snap.twins = [id: [oct(19, 8, 0)]]
        #expect(snap.spacingWarnings(at: key, now: now) == [id: oct(19, 8, 0)])
        snap.twins = [id: [oct(13, 8, 0)]]
        #expect(snap.spacingWarnings(at: key, now: now).isEmpty)
    }

    @Test func mergingCardsNeverDropsAllergiesOrContacts() {
        var server = EmergencyCard(), local = EmergencyCard()
        server.name = "Lan"; server.allergies = "Penicillin"; server.contacts = [.init(name: "Con", phone: "0900 000 000")]
        local.allergies = "Aspirin"; local.bloodType = "O+"; local.contacts = [.init(name: "Con gái", phone: "0900000000"), .init(name: "Cháu", phone: "0911111111")]
        let card = EmergencyCard.merged(server: server, local: local)
        #expect(card.name == "Lan" && card.bloodType == "O+" && card.allergies == "Penicillin, Aspirin")
        #expect(card.contacts.map(\.name) == ["Con", "Cháu"])
        #expect(EmergencyCard.merged(server: card, local: local) == card)
    }

    @Test func unitIsAskedWhenTheNumberMeansOppositeThings() {
        #expect(HealthReading.glucoseUnitDoubtful(25) && HealthReading.glucoseUnitDoubtful(20))
        #expect(!HealthReading.glucoseUnitDoubtful(5.6) && !HealthReading.glucoseUnitDoubtful(36))
    }

    @Test func sameMedicineIgnoresStrengthAndCase() {
        #expect(sameMedicine("Paracetamol 500mg", " paracetamol "))
        #expect(sameMedicine("Vitamin C 1000", "vitamin c"))
        #expect(!sameMedicine("Vitamin C", "Vitamin D"))
        #expect(sameMedicine("Panadol Extra", "Decolgen Forte"))
        #expect(sameMedicine("Pândol", "Paracetamol") && sameMedicine("Pẩcetamol 500", "Hapacol"))
        #expect(!sameMedicine("Panadol", "Omeprazol"))
        #expect(!sameMedicine("Vitamin B6", "Vitamin B12"))
        #expect(!sameMedicine("", ""))
        #expect(!sameMedicine("500mg", "500mg")) // không còn tên để so
    }

    @Test func readingValidationAndAdvice() {
        func bp(_ a: Double, _ b: Double) -> HealthReading { HealthReading(kind: .pressure, value: a, low: b) }
        #expect(bp(130, 80).problem == nil && bp(130, 80).urgentAdvice == nil)
        #expect(bp(80, 130).problem?.contains("nhập ngược") == true)
        #expect(bp(13, 8).problem != nil)
        #expect(HealthReading(kind: .pressure, value: 130).problem != nil)
        #expect(bp(180, 120).urgentAdvice == nil)
        #expect(bp(181, 90).urgentAdvice?.contains("115") == true)
        #expect(bp(150, 121).urgentAdvice != nil)
        #expect(HealthReading(kind: .glucose, value: 69).urgentAdvice?.contains("115") == true)
        #expect(HealthReading(kind: .glucose, value: 70).urgentAdvice == nil)
        #expect(HealthReading(kind: .glucose, value: 299).urgentAdvice == nil)
        #expect(HealthReading(kind: .glucose, value: 300).urgentAdvice?.contains("nước đường") == false)
        #expect(HealthReading(kind: .glucose, value: 5.6).problem != nil) // gõ mmol/L khi đang chọn mg/dL
        #expect(HealthReading(kind: .symptom, note: "  ").problem != nil)
    }

    @Test func readingText() {
        #expect(HealthReading(kind: .pressure, value: 130, low: 80, pulse: 72).text(mmol: false) == "130/80, nhịp tim 72")
        #expect(HealthReading(kind: .glucose, value: 101).text(mmol: true) == "5,6 mmol/L")
        #expect(HealthReading(kind: .weight, value: 60).text(mmol: false) == "60 kg")
        #expect(HealthReading.number(" 5,6") == 5.6)
        #expect(HealthReading.number("abc") == nil && HealthReading.number("inf") == nil)
    }

    @Test func pressureAverageUsesWholeDays() {
        func r(_ d: Int, _ a: Double, _ b: Double) -> (date: Date, value: HealthReading) { (oct(d, 7, 0), HealthReading(kind: .pressure, value: a, low: b)) }
        let avg = PressureAverage([r(9, 200, 100), r(10, 130, 80), r(16, 141, 85)], days: 7, now: oct(16, 20, 0), calendar: vnCal)
        #expect(avg?.text == "136/83" && avg?.count == 2)
        #expect(PressureAverage([], days: 7, now: oct(16, 20, 0), calendar: vnCal) == nil)
    }

    @Test func visitRemindersAndCountdown() {
        #expect(Visit.reminders(for: oct(20, 9, 0), now: oct(16, 8, 0), calendar: vnCal) == [oct(19, 19, 0), oct(20, 7, 0)])
        #expect(Visit.reminders(for: oct(20, 9, 0), now: oct(20, 6, 0), calendar: vnCal) == [oct(20, 7, 0)])
        #expect(Visit.countdown(to: oct(20, 9, 0), now: oct(16, 23, 0), calendar: vnCal) == "Còn 4 ngày")
        #expect(Visit.countdown(to: oct(17, 0, 30), now: oct(16, 23, 0), calendar: vnCal) == "Ngày mai")
        #expect(Visit.countdown(to: oct(16, 9, 0), now: oct(16, 10, 0), calendar: vnCal) == "Đã qua")
    }

    @Test func emergencyText() {
        var card = EmergencyCard()
        #expect(card.isEmpty)
        card.name = "Nguyễn Thị Lan"
        card.allergies = "Penicillin"
        card.contacts = [.init(name: "Huy", phone: "090 123 4567")]
        #expect(card.text(meds: ["Metformin 500mg"]) == "THẺ Y TẾ KHẨN CẤP\nHọ tên: Nguyễn Thị Lan\nDị ứng: Penicillin\nThuốc đang dùng: Metformin 500mg\nGọi Huy: 090 123 4567")
        #expect(card.contacts[0].url?.absoluteString == "tel:0901234567")
        #expect(EmergencyCard.Contact(phone: "chưa có").url == nil)
    }

    @Test func reliefStockCountsOnlyDosesAfterCounting() throws {
        let med = ReliefMed(name: "Panadol", pills: 2, minHours: 6, maxPerDay: 3, stock: 10, stockAt: oct(16, 9, 0))
        #expect(med.left(after: [(oct(16, 8, 0), 2), (oct(16, 15, 0), 2), (oct(17, 8, 0), 1)]) == 7)
        #expect(med.left(after: [(oct(16, 15, 0), 20)]) == 0)
        // Bản ghi cũ chưa có hai trường này vẫn đọc được.
        let old = try JSONDecoder().decode(ReliefMed.self, from: Data(#"{"name":"A","pills":1,"minHours":6,"maxPerDay":3}"#.utf8))
        #expect(old.left(after: []) == nil)
    }

    @Test func allergyMatchesTheMedicineName() {
        var card = EmergencyCard()
        #expect(card.allergy(in: "Penicillin V") == nil)
        card.allergies = "hải sản, Penicillin; aspirin"
        #expect(card.allergy(in: "penicillin v 400mg") == "Penicillin")
        #expect(card.allergy(in: "Aspirin 81") == "aspirin")
        #expect(card.allergy(in: "Metformin") == nil && card.allergy(in: "") == nil)
        card.allergies = "Dị ứng thuốc Penicillin và Aspirin"
        #expect(card.allergy(in: "Penicillin V 500mg") == "Penicillin" && card.allergy(in: "aspirin 81") == "Aspirin")
    }

    @Test func spokenTexts() {
        let a = med(start: 16, slots: [.sang, .toi], total: 20)
        let s = Snapshot(meds: [a], intakes: [Intake(medID: a.id, key: key(16, .sang), takenAt: oct(16, 8, 5), pills: 1)], snoozes: [:], times: .standard, calendar: vnCal)
        #expect(s.spokenToday(now: oct(16, 9, 0)) == "Cữ sáng đã uống lúc 8 giờ 5. Cữ tối chưa tới giờ, uống lúc 18 giờ 30.")
        #expect(s.spokenToday(now: oct(16, 19, 0)).hasSuffix("Cữ tối đã tới giờ mà chưa ghi uống."))
        let weekly = MedPlan(id: UUID(), startDay: key(1, .sang).day, doses: [.sang: 1], rule: .weekdays([2]), totalPills: 5, spacing: .standard)
        let w = Snapshot(meds: [weekly], intakes: [], snoozes: [:], times: .standard, calendar: vnCal)
        #expect(w.spokenToday(now: oct(16, 9, 0)) == "Hôm nay không có cữ thuốc nào. Lần tới là Thứ Hai ngày 19 tháng 10, cữ sáng.")
        let speech = s.spokenDose(key(16, .toi), items: [("Omeprazol", 1, nil), ("Metformin", 2, oct(16, 17, 0))])
        #expect(speech == "Cữ tối. Chú ý: Metformin mới uống lúc 17 giờ. Đừng uống thêm khi chưa chắc. Uống 1 loại. Omeprazol, 1 viên.")
    }

    @Test func reportListsReadingsAndReliefDosesInRange() {
        let a = med(start: 10, slots: [.sang], total: 20)
        let s = Snapshot(meds: [a], intakes: [], snoozes: [:], times: .standard, calendar: vnCal)
        let bp = HealthReading(kind: .pressure, value: 130, low: 80, note: "sau ăn")
        let r = DoctorReport(snapshot: s, current: [(a.id, "A")], days: 7, now: oct(16, 20, 0),
                             readings: [(oct(16, 7, 0), bp), (oct(9, 7, 0), bp), (oct(12, 9, 0), HealthReading(kind: .symptom, note: "đau đầu"))],
                             relief: [(oct(12, 10, 0), ReliefDose(medID: UUID(), name: "Paracetamol", pills: 1))])
        #expect(r.pressure == "Huyết áp trung bình 1 lần đo: 130/80 mmHg")
        #expect(r.health.map(\.label) == ["12/10/2026 09:00", "12/10/2026 10:00", "16/10/2026 07:00"])
        #expect(r.health.map(\.cells) == [["Triệu chứng", "đau đầu"], ["Thuốc khi cần", "Paracetamol 1 viên"], ["Huyết áp", "130/80\nsau ăn"]])
    }
}
