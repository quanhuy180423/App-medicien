import Foundation
import Testing
@testable import MedicineCore

struct MedNamesTests {
    @Test func sameIngredientUnderDifferentBrands() {
        #expect(sameMedicine("Augmentin 625mg", "Amoxicilin 500mg"))
        #expect(sameMedicine("Gofen 400", "Ibuprofen"))
        // Alaxan có cả hai hoạt chất.
        #expect(sameMedicine("Alaxan", "Panadol") && sameMedicine("Alaxan", "Ibuprofen"))
        #expect(!sameMedicine("Panadol", "Ibuprofen"))
        #expect(!sameMedicine("Ibuprofen", "Diclofenac"))
    }

    @Test func groups() {
        #expect(MedGroup.of("Ampicilin 500mg") == [.penicillin])
        #expect(MedGroup.of("Klamentin") == [.penicillin])
        #expect(MedGroup.of("Meloxicam 7,5mg") == [.antiInflammatory])
        for other in ["Amlodipin", "Cilnidipin", "Cilostazol", "Doxycyclin", "Paracetamol", "Omeprazol", "Metformin", ""] {
            #expect(MedGroup.of(other).isEmpty, "\(other)")
        }
    }

    @Test func overlapNamesTheOtherMedicine() {
        #expect(MedOverlap.find("Panadol", among: ["Omeprazol", "Hapacol 500mg"]) == [.same("Hapacol 500mg")])
        #expect(MedOverlap.find("Voltaren", among: ["Aspirin 81mg"]) == [.antiInflammatory("Aspirin 81mg")])
        #expect(MedOverlap.find("Voltaren", among: ["Panadol"]).isEmpty)
        #expect(MedOverlap.find("", among: ["", "Panadol"]).isEmpty)
        #expect(MedOverlap.find("Metformin 500mg", among: ["metformin 850mg"]) == [.same("metformin 850mg")])
    }

    /// Các chữ bên trái là kết quả gõ thật trên bàn phím tiếng Việt của iOS 26.5.
    @Test func namesMangledByTheTelexKeyboard() {
        for (typed, real) in [("pândol", "Panadol"), ("pẩcetamol", "Paracetamol"), ("hâpcol", "Hapacol"), ("eferalgan 500mg", "Efferalgan"),
                              ("ápirin 81mg", "Aspirin"), ("loảtadin", "Loratadin"), ("Loảtan 50mg", "Losartan")] {
            #expect(sameMedicine(typed, real) && sameMedicine(real, typed), "\(typed)")
        }
        #expect(MedGroup.of("ápirin") == [.antiInflammatory])
        // Hai thuốc khác nhau thật thì không được nhận nhầm.
        for (a, b) in [("Prednison", "Prednisolon"), ("Loratadin", "Desloratadin"), ("Omeprazol", "Esomeprazol"), ("Fluoxetin", "Fluvoxetin"),
                       ("Cetirizin", "Levocetirizin"), ("Losartan", "Valsartan"), ("Nifedipin", "Nimodipin"), ("Cefixim", "Cefuroxim"), ("Metoprolol", "Propranolol"),
                       ("Atenolol", "Metoprolol"), ("Lansoprazol", "Pantoprazol"), ("Clarithromycin", "Erythromycin"), ("Enalapril", "Ramipril"), ("Lorazepam", "Oxazepam")] {
            #expect(!sameMedicine(a, b) && !sameMedicine(b, a), "\(a) / \(b)")
        }
    }

    @Test func everyOverlapIsReportedOnce() {
        // Alaxan có paracetamol và ibuprofen: trùng Panadol không được che nguy cơ dạ dày với Voltaren.
        #expect(MedOverlap.find("Alaxan", among: ["Panadol", "Voltaren", "Panadol"]) == [.same("Panadol"), .antiInflammatory("Voltaren")])
    }

    @Test func commonVietnameseBrands() {
        for name in ["Panactol 650", "Ultracet", "Ameflu", "Acetaminofen", "Mypara 500"] { #expect(sameMedicine(name, "Panadol"), "\(name)") }
        for name in ["Amoxycilin 500mg", "Hagimox", "Ospamox", "Moxacin", "Curam 625mg"] { #expect(sameMedicine(name, "Augmentin 625mg"), "\(name)") }
        #expect(MedGroup.of("Unasyn 375mg") == [.penicillin])
        #expect(MedGroup.of("Hapacol Đau Nhức") == [.antiInflammatory] && MedGroup.of("Ponstan 500") == [.antiInflammatory])
        #expect(MedGroup.of("Diamox").isEmpty && MedGroup.of("Moxifloxacin").isEmpty)
    }

    @Test func spellingVariantsAreTheSameMedicine() {
        for (a, b) in [("Methotrexat 2,5mg", "Methotrexate 2.5mg"), ("Amlodipin", "Amlodipine"), ("Amlodipin-5mg", "Amlodipin"),
                       ("Amlodipin5mg", "Amlodipin 10mg"), ("Metformin Stada 850mg", "Metformin 850mg"), ("Bổ phế", "Bo phe")] {
            #expect(sameMedicine(a, b), "\(a) / \(b)")
        }
        #expect(!sameMedicine("Vitamin B6", "Vitamin B12") && !sameMedicine("Vitamin B-6", "Vitamin C"))
        #expect(!sameMedicine("Cefixim", "Cefuroxim"))
        for (a, b) in [("Amlodipine besylate 5mg", "Amlodipin 5mg"), ("Metformin hydrochlorid", "Metformin"), ("Losartan (huyết áp)", "Losartan 50mg"),
                       ("Thuốc Losartan", "Losartan"), ("Diamicron MR 60", "Diamicron"), ("Tydol 500", "Panadol"), ("Thuốc xoang", "thuốc  xoang")] {
            #expect(sameMedicine(a, b), "\(a) / \(b)")
        }
        #expect(!sameMedicine("Thuốc huyết áp 1", "Thuốc huyết áp 2") && !sameMedicine("Thuốc (xanh)", "Thuốc (đỏ)"))
        #expect(!sameMedicine("Vitamin B-6", "Vitamin B-12") && !sameMedicine("Amlodipin Stada", "Losartan Stada"))
    }

    @Test func alternatingStrengthsAreNotADuplicate() {
        let day = key(1, .sang).day
        let odd = DayRule.weekdays([2, 4, 6]), even = DayRule.weekdays([3, 5, 7])
        #expect(isAlternating(("Levothyroxin 50mcg", odd), ("Levothyroxin 75mcg", even), from: day))
        #expect(isAlternating(("Sintrom 1mg", .every(days: 2, from: day)), ("Sintrom 2mg", .every(days: 2, from: DayStamp(ordinal: day.ordinal + 1))), from: day))
        // Cùng hàm lượng, trùng ngày, uống mỗi ngày, hoặc thuốc hằng tuần: vẫn là uống trùng.
        #expect(!isAlternating(("Prednisolon 5mg", odd), ("Prednisolon 5mg", even), from: day))
        #expect(!isAlternating(("Levothyroxin 50mcg", odd), ("Levothyroxin 75mcg", odd), from: day))
        #expect(!isAlternating(("Levothyroxin 50mcg", nil), ("Levothyroxin 75mcg", even), from: day))
        #expect(!isAlternating(("Methotrexat 2,5mg", .weekdays([2])), ("Methotrexat 10mg", .weekdays([5])), from: day))
    }

    @Test func allergyWrittenNaturally() {
        for (written, medicine) in [("Paracetamol (nổi mẩn)", "Paracetamol 500mg"), ("Paracetamol 500mg", "Paracetamol"),
                                    ("kháng sinh Cefixim", "Cefixim 200mg"), ("Bị dị ứng Cefuroxim", "Cefuroxim 500mg"),
                                    ("Cefuroxime", "Cefuroxim 500mg"), ("Cefixim nổi mẩn khắp người", "Cefixim 200mg"),
                                    ("Paracetamol", "Panadol Extra"), ("Panadol", "Efferalgan"), ("Penicillin", "Hagimox"),
                                    ("Cefixim: nổi mẩn", "Cefixim"), ("Cefixim-nổi mẩn", "Cefixim"), ("\"Cefixim\"", "Cefixim"),
                                    ("Cipro nổi mẩn", "Cipro 500mg"), ("- Cipro", "Cipro 500mg"), ("Dị ứng: Cipro", "Ciprofloxacin 500mg"),
                                    ("Sulfa gây ngứa", "Sulfamethoxazol")] {
            var card = EmergencyCard()
            card.allergies = written
            #expect(card.allergyWarning(for: medicine) != nil, "\(written) / \(medicine)")
        }
        var card = EmergencyCard()
        card.allergies = "hải sản, đậu phộng, phấn hoa, vitamin B1"
        for medicine in ["Metformin 500mg", "Vitamin C", "Amlodipin", "Thuốc phong thấp", ""] { #expect(card.allergyWarning(for: medicine) == nil, "\(medicine)") }
    }

    @Test func sameMakerOrSaltIsNotAnAllergy() {
        var card = EmergencyCard()
        card.allergies = "Cefixim Domesco, Metformin hydrochlorid, Panadol Boston"
        for medicine in ["Amlodipin Domesco", "Diltiazem hydrochlorid", "Losartan Boston"] { #expect(card.allergyWarning(for: medicine) == nil, "\(medicine)") }
    }

    @Test func relatedAllergyByGroup() {
        var card = EmergencyCard()
        card.allergies = "Dị ứng thuốc Penicillin, Aspirin"
        #expect(card.relatedAllergy(in: "Augmentin 625mg") == "Penicillin")
        #expect(card.relatedAllergy(in: "Diclofenac 50mg") == "Aspirin")
        #expect(card.relatedAllergy(in: "Penicillin V") == nil) // đã khớp thẳng, câu mạnh hơn
        #expect(card.relatedAllergy(in: "Paracetamol") == nil)
        #expect(EmergencyCard().relatedAllergy(in: "Augmentin") == nil)
    }
}

struct RefillTests {
    private func snap(_ med: MedPlan, taken: [Intake] = []) -> Snapshot {
        Snapshot(meds: [med], intakes: taken, snoozes: [:], times: .standard, calendar: vnCal)
    }
    private func plan(_ doses: [String: Int], pills: Int, end: Date? = nil) -> MedPlan {
        MedPlan(id: UUID(), slotDoses: doses, past: [], totalPills: pills, startDate: oct(1, 0, 0), endDate: end, spacing: .off,
                calendar: vnCal, times: .standard)
    }

    @Test func buysOnlyWhatIsMissing() {
        // Cần 2 viên mỗi ngày × 10 ngày = 20, còn 5.
        let med = plan(["sang": 1, "toi": 1], pills: 5)
        #expect(snap(med).pillsToBuy(med, days: 10, now: oct(1, 6, 0)) == 15)
        #expect(snap(plan(["sang": 1], pills: 50)).pillsToBuy(plan(["sang": 1], pills: 50), days: 10, now: oct(1, 6, 0)) == 0)
    }

    @Test func takenDoseIsNotBoughtAgain() {
        let med = plan(["sang": 1], pills: 5)
        let taken = Intake(medID: med.id, key: key(1, .sang), takenAt: oct(1, 8, 0), pills: 1)
        // Còn 4 viên, còn 9 cữ.
        #expect(snap(med, taken: [taken]).pillsToBuy(med, days: 10, now: oct(1, 9, 0)) == 5)
    }

    @Test func weeklyMedicineCountsOnlyDosingDays() {
        let rule = DayRule.weekdays([DayStamp(oct(1, 0, 0), calendar: vnCal).weekday])
        let med = plan(DayRule.schedule([.sang: 4], rule), pills: 0)
        #expect(snap(med).pillsToBuy(med, days: 28, now: oct(1, 6, 0)) == 16)
    }

    @Test func outOfStockRemindersStopAfterThreeDays() {
        #expect(OutOfStock.reminders(since: oct(1, 18, 40), now: oct(1, 18, 41), calendar: vnCal) == [oct(1, 19, 10), oct(2, 9, 0), oct(4, 9, 0)])
        #expect(OutOfStock.reminders(since: oct(1, 18, 40), now: oct(4, 9, 1), calendar: vnCal).isEmpty)
    }

    @Test func negativeStockIsNotBoughtBack() {
        let med = plan(["sang": 1], pills: 0)
        let twice = [1, 1].map { Intake(medID: med.id, key: key(1, .sang), takenAt: oct(1, 8, 0), pills: $0) }
        #expect(snap(med, taken: twice).pillsToBuy(med, days: 30, now: oct(1, 9, 0)) == 29)
    }

    @Test func messageListsNameAndCount() {
        let text = RefillItem.text([RefillItem(name: "Omeprazol 20mg", buy: 35, left: 5)], days: 30)
        #expect(text.contains("đủ uống 30 ngày") && text.contains("- Omeprazol 20mg: 35 viên (ở nhà còn 5 viên)"))
    }
}

struct ImportedReadingTests {
    @Test func pressureIsNeverThinned() {
        let many = (0..<11).map { ImportedReading(id: UUID(), date: oct(1, 8, $0), value: HealthReading(kind: .pressure, value: Double(130 + $0), low: $0 == 5 ? 125 : 80)) }
        #expect(ImportedReading.thinned(many, calendar: vnCal).count == 11)
    }

    @Test func urgentLooksAtTheNewestReadingOfEachKind() {
        func glucose(_ value: Double, _ h: Int, _ m: Int) -> ImportedReading { .init(id: UUID(), date: oct(1, h, m), value: HealthReading(kind: .glucose, value: value)) }
        #expect(ImportedReading.urgent([glucose(52, 3, 0), glucose(60, 8, 55)], now: oct(1, 9, 0)).map(\.value.value) == [60])
        #expect(ImportedReading.urgent([glucose(60, 7, 30), glucose(110, 8, 50)], now: oct(1, 9, 0)).isEmpty)
        #expect(ImportedReading.urgent([glucose(52, 3, 0)], now: oct(1, 9, 0)).isEmpty)
        let high = ImportedReading(id: UUID(), date: oct(1, 8, 30), value: HealthReading(kind: .pressure, value: 187, low: 105))
        #expect(ImportedReading.urgent([glucose(110, 8, 50), high], now: oct(1, 9, 0)).map(\.value.kind) == [.pressure])
        // Cả hai cùng nguy hiểm: không che nhau, hạ đường huyết đứng trước.
        #expect(ImportedReading.urgent([high, glucose(50, 8, 40)], now: oct(1, 9, 0)).map(\.value.kind) == [.glucose, .pressure])
        // Đồng hồ máy đo nhanh 3 phút; số vượt khoảng lưu được.
        #expect(ImportedReading.urgent([glucose(620, 9, 3)], now: oct(1, 9, 0)).count == 1)
    }

    @Test func continuousSensorKeepsLowestAndHighestOfTheDay() {
        let many = (0..<20).map { ImportedReading(id: UUID(), date: oct(1, 0, $0), value: HealthReading(kind: .glucose, value: Double(100 + $0))) }
        let few = [ImportedReading(id: UUID(), date: oct(2, 8, 0), value: HealthReading(kind: .glucose, value: 65)),
                   ImportedReading(id: UUID(), date: oct(2, 9, 0), value: HealthReading(kind: .glucose, value: 5))] // vô lý
        let kept = ImportedReading.thinned(many + few, calendar: vnCal)
        #expect(kept.map(\.value.value) == [65, 119, 100])
    }
}
