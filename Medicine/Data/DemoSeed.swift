import Foundation
import MedicineCore
import SwiftData

enum DemoSeed {
    @MainActor
    static func seedIfRequested(context: ModelContext) {
        // Bản Release không bao giờ xoá dữ liệu thật, kể cả khi có cờ -seedDemo.
        #if DEBUG
        guard ProcessInfo.processInfo.arguments.contains("-seedDemo") else { return }
        do {
            try context.delete(model: Prescription.self)
            try context.delete(model: Course.self)
            try context.delete(model: Medication.self)
            try context.delete(model: IntakeRecord.self)
            try context.delete(model: DoseSnooze.self)
            try context.delete(model: SkipRecord.self)
            try context.delete(model: CareRecord.self)
        } catch { DoseService.report("seed wipe failed", error) }

        let cal = Calendar.current
        let times = AppSettings.load().times
        let now = Date.now
        let today = DayStamp(now, calendar: cal)
        func day(_ n: Int) -> DayStamp { today.adding(days: -n, calendar: cal) }
        func daysAgo(_ n: Int) -> Date { day(n).date(at: TimeOfDay(hour: 0, minute: 0), calendar: cal) }

        func group(_ name: String, start: Date, _ meds: [Medication]) -> Course {
            let rx = Prescription(name: name, startDate: start, createdAt: start)
            let course = Course(startDate: start)
            context.insert(rx)
            context.insert(course)
            course.group = rx
            for med in meds {
                context.insert(med)
                med.course = course
                med.prescription = rx
            }
            return course
        }
        func record(_ med: Medication, _ day: DayStamp, _ slot: Slot, hour: Int, minute: Int) {
            context.insert(IntakeRecord(medID: med.id, key: DoseKey(day: day, slot: slot),
                                        takenAt: day.date(at: TimeOfDay(hour: hour, minute: minute), calendar: cal),
                                        pills: med.plan(calendar: cal, times: times).pills(at: slot)))
        }
        /// Đợt đã kết thúc lúc `end`, uống đủ mọi cữ (đúng giờ) trong khoảng đó.
        func ended(_ course: Course, at end: Date, _ reason: CourseEnd) {
            course.endDate = end
            course.endReasonRaw = reason.rawValue
            for med in course.meds {
                let plan = med.plan(calendar: cal, times: times)
                var d = plan.effectiveStart.day
                while d <= plan.endKey!.day {
                    for slot in Slot.allCases where plan.slots.contains(slot) {
                        let k = DoseKey(day: d, slot: slot)
                        guard k >= plan.effectiveStart, k <= plan.endKey! else { continue }
                        record(med, d, slot, hour: times[slot].hour, minute: times[slot].minute)
                    }
                    d = d.adding(days: 1, calendar: cal)
                }
            }
        }

        // totalPills = số viên còn lại + số viên đã uống (8:05 hôm nay, 12:20 hôm qua).
        let omeprazol = Medication(name: "Omeprazol 20mg", slotDoses: [.sang: 1, .toi: 1], totalPills: 27, startDate: daysAgo(15))
        let metformin = Medication(name: "Metformin 500mg", slotDoses: [.sang: 1, .trua: 1, .toi: 1], totalPills: 43, startDate: daysAgo(15))
        let canxi = Medication(name: "Canxi D3", slotDoses: [.trua: 1], totalPills: 3, startDate: daysAgo(15))
        let xoang = Medication(name: "Thuốc xoang", slotDoses: [.sang: 2, .toi: 2], totalPills: 30, startDate: daysAgo(7))
        _ = group("Đau bao tử", start: daysAgo(15), [omeprazol, metformin])
        _ = group("Xoang", start: daysAgo(7), [xoang])
        _ = group("Bổ sung", start: daysAgo(15), [canxi])
        for med in [omeprazol, metformin, canxi, xoang] {
            let slots = med.plan(calendar: cal, times: times).slots
            if slots.contains(.sang) { record(med, today, .sang, hour: 8, minute: 5) }
            // Uống trễ: 12:20, sau giờ cữ Trưa 20 phút.
            if slots.contains(.trua) { record(med, day(1), .trua, hour: 12, minute: 20) }
        }

        // Uống mỗi tuần một lần, lần tới là ngày mai: hôm nay phải hiện "KHÔNG uống".
        let tomorrow = today.adding(days: 1, calendar: cal)
        let weekly = Medication(name: "Methotrexat 2,5mg", slotDoses: [.sang: 4], totalPills: 40, startDate: daysAgo(20),
                                rule: .weekdays([tomorrow.weekday]))
        _ = group("Khớp", start: daysAgo(20), [weekly])
        for n in [6, 13, 20] { record(weekly, day(n), .sang, hour: 8, minute: 0) }

        func care<T: CarePayload>(_ value: T, at: Date, id: UUID = UUID()) {
            guard let payload = try? JSONEncoder().encode(value) else { return }
            context.insert(CareRecord(id: id, typeRaw: T.type, at: at, payload: payload))
        }
        let relief = UUID()
        care(ReliefMed(name: "Hapacol 500mg", pills: 1, minHours: 6, maxPerDay: 3, stock: 12, stockAt: daysAgo(3)), at: daysAgo(10), id: relief)
        care(ReliefDose(medID: relief, name: "Hapacol 500mg", pills: 1), at: now.addingTimeInterval(-2 * 3600))
        let old = UUID()
        care(ReliefMed(name: "Loratadin 10mg", pills: 1, minHours: 24, maxPerDay: 1), at: daysAgo(9), id: old)
        care(MedExpiry(day: day(5)), at: now, id: MedExpiry.recordID(old))
        care(MedExpiry(day: day(-20)), at: now, id: MedExpiry.recordID(omeprazol.id))
        for (n, high, low) in [(0, 132, 82), (1, 128, 80), (2, 138, 86), (4, 141, 88), (6, 135, 84), (9, 146, 90), (13, 150, 92), (20, 148, 91)] {
            care(HealthReading(kind: .pressure, value: Double(high), low: Double(low), pulse: 70 + n % 5), at: now.addingTimeInterval(-Double(n) * 86400 - 1800))
        }
        care(HealthReading(kind: .glucose, value: 118, note: "Trước ăn sáng"), at: now.addingTimeInterval(-86400))
        care(HealthReading(kind: .symptom, note: "Chóng mặt khi đứng dậy"), at: now.addingTimeInterval(-3 * 86400))
        care(Visit(title: "Tái khám tim mạch", place: "Bệnh viện quận", note: "Mang sổ khám, nhịn ăn sáng"),
             at: day(-2).date(at: TimeOfDay(hour: 8, minute: 30), calendar: cal))
        var card = EmergencyCard()
        (card.name, card.birthYear, card.bloodType) = ("Người dùng thử", "1955", "O+")
        (card.allergies, card.conditions) = ("Penicillin", "Cao huyết áp, tiểu đường")
        card.contacts = [.init(name: "Con gái", phone: "0900000000")]
        care(card, at: now, id: EmergencyCard.recordID)

        // Uống lâu dài mà hết sạch: đợt tự đóng, app phải mời mua thêm.
        let pressure = group("Huyết áp", start: daysAgo(10), [
            Medication(name: "Amlodipin 5mg", slotDoses: [.sang: 1], totalPills: 9, startDate: daysAgo(10)),
        ])
        ended(pressure, at: DoseKey(day: day(2), slot: .sang).start(times: times, calendar: cal), .cured)
        pressure.autoClosed = true

        let cam = group("Thuốc cảm", start: daysAgo(12), [
            Medication(name: "Paracetamol 500mg", slotDoses: [.sang: 1, .toi: 1], totalPills: 10, startDate: daysAgo(12)),
            Medication(name: "Vitamin C", slotDoses: [.sang: 1], totalPills: 5, startDate: daysAgo(12)),
        ])
        ended(cam, at: DoseKey(day: day(8), slot: .toi).start(times: times, calendar: cal), .cured)
        cam.rating = 8
        cam.note = "Đỡ sau 3 ngày"

        let lung = group("Đau lưng", start: daysAgo(30), [
            Medication(name: "Myonal 50mg", slotDoses: [.sang: 1, .toi: 1], totalPills: 20, startDate: daysAgo(30)),
        ])
        ended(lung, at: DoseKey(day: day(27), slot: .sang).start(times: times, calendar: cal).addingTimeInterval(3600), .stopped)

        context.insert(SkipRecord(key: DoseKey(day: day(2), slot: .toi), at: daysAgo(2).addingTimeInterval(19 * 3600)))
        do { try context.save() } catch {
            DoseService.report("seed save failed", error)
        }
        #endif
    }
}
