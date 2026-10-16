import Foundation
import MedicineCore
import SwiftData

enum DemoSeed {
    @MainActor
    static func seedIfRequested(context: ModelContext) {
        guard ProcessInfo.processInfo.arguments.contains("-seedDemo") else { return }
        do {
            try context.delete(model: Prescription.self)
            try context.delete(model: Medication.self)
            try context.delete(model: IntakeRecord.self)
            try context.delete(model: DoseSnooze.self)
        } catch { DoseService.report("seed wipe failed", error) }

        let cal = Calendar.current
        let now = Date.now
        let today = DayStamp(now, calendar: cal)
        func daysAgo(_ n: Int) -> Date { today.adding(days: -n, calendar: cal).date(at: TimeOfDay(hour: 0, minute: 0), calendar: cal) }

        // totalPills = số viên còn lại + số viên đã uống trong lần ghi 8:05 hôm nay.
        let bao = Prescription(name: "Đơn bao tử", startDate: daysAgo(15))
        let xoang = Prescription(name: "Đơn xoang", startDate: daysAgo(7))
        let meds: [(Prescription, Medication)] = [
            (bao, Medication(name: "Omeprazol 20mg", slots: [.sang, .toi], totalPills: 27, startDate: bao.startDate)),
            (bao, Medication(name: "Metformin 500mg", slots: [.sang, .trua, .toi], totalPills: 42, startDate: bao.startDate)),
            (bao, Medication(name: "Canxi D3", slots: [.trua], totalPills: 2, startDate: bao.startDate)),
            (xoang, Medication(name: "Thuốc xoang", pillsPerDose: 2, slots: [.sang, .toi], totalPills: 30, startDate: xoang.startDate)),
        ]
        context.insert(bao)
        context.insert(xoang)
        let takenAt = today.date(at: TimeOfDay(hour: 8, minute: 5), calendar: cal)
        for (rx, med) in meds {
            context.insert(med)
            med.prescription = rx
            if med.plan(calendar: cal).slots.contains(.sang) {
                context.insert(IntakeRecord(medID: med.id, key: DoseKey(day: today, slot: .sang), takenAt: takenAt, pills: med.pillsPerDose))
            }
        }
        do { try context.save() } catch {
            DoseService.report("seed save failed", error)
        }
    }
}
