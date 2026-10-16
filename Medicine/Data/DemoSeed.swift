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
            try context.delete(model: Medication.self)
            try context.delete(model: IntakeRecord.self)
            try context.delete(model: DoseSnooze.self)
            try context.delete(model: SkipRecord.self)
        } catch { DoseService.report("seed wipe failed", error) }

        let cal = Calendar.current
        let now = Date.now
        let today = DayStamp(now, calendar: cal)
        func daysAgo(_ n: Int) -> Date { today.adding(days: -n, calendar: cal).date(at: TimeOfDay(hour: 0, minute: 0), calendar: cal) }

        // totalPills = số viên còn lại + số viên đã uống (8:05 hôm nay, 12:20 hôm qua).
        let rx = DoseService(context: context).defaultPrescription()
        rx.startDate = daysAgo(15)
        let meds = [
            Medication(name: "Omeprazol 20mg", slotDoses: [.sang: 1, .toi: 1], totalPills: 27, startDate: daysAgo(15)),
            Medication(name: "Metformin 500mg", slotDoses: [.sang: 1, .trua: 1, .toi: 1], totalPills: 43, startDate: daysAgo(15)),
            Medication(name: "Canxi D3", slotDoses: [.trua: 1], totalPills: 3, startDate: daysAgo(15)),
            Medication(name: "Thuốc xoang", slotDoses: [.sang: 2, .toi: 2], totalPills: 30, startDate: daysAgo(7)),
        ]
        func record(_ med: Medication, _ day: DayStamp, _ slot: Slot, hour: Int, minute: Int) {
            context.insert(IntakeRecord(medID: med.id, key: DoseKey(day: day, slot: slot),
                                        takenAt: day.date(at: TimeOfDay(hour: hour, minute: minute), calendar: cal),
                                        pills: med.plan(calendar: cal).pills(at: slot)))
        }
        let yesterday = today.adding(days: -1, calendar: cal)
        for med in meds {
            context.insert(med)
            med.prescription = rx
            let slots = med.plan(calendar: cal).slots
            if slots.contains(.sang) { record(med, today, .sang, hour: 8, minute: 5) }
            // Uống trễ: 12:20, sau giờ cữ Trưa 20 phút.
            if slots.contains(.trua) { record(med, yesterday, .trua, hour: 12, minute: 20) }
        }
        context.insert(SkipRecord(key: DoseKey(day: today.adding(days: -2, calendar: cal), slot: .toi),
                                  at: daysAgo(2).addingTimeInterval(19 * 3600)))
        do { try context.save() } catch {
            DoseService.report("seed save failed", error)
        }
        #endif
    }
}
