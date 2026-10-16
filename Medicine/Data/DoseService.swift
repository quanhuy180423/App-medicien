import Foundation
import MedicineCore
import SwiftData

@MainActor
final class DoseService {
    let context: ModelContext

    init(context: ModelContext) {
        self.context = context
    }

    func snapshot(meds: [Medication]? = nil) -> Snapshot {
        let calendar = Calendar.current
        let meds = meds ?? ((try? context.fetch(FetchDescriptor<Medication>())) ?? [])
        let ids = Set(meds.map(\.id))
        let records = (try? context.fetch(FetchDescriptor<IntakeRecord>())) ?? []
        let intakes = records.compactMap { r -> Intake? in
            guard ids.contains(r.medID), let key = Self.key(dayID: r.dayID, slotRaw: r.slotRaw) else { return nil }
            return Intake(medID: r.medID, key: key, takenAt: r.takenAt, pills: r.pills)
        }
        var snoozes: [DoseKey: Date] = [:]
        for s in (try? context.fetch(FetchDescriptor<DoseSnooze>())) ?? [] {
            if let key = Self.key(dayID: s.dayID, slotRaw: s.slotRaw) { snoozes[key] = s.until }
        }
        return Snapshot(meds: meds.map { $0.plan(calendar: calendar) }, intakes: intakes, snoozes: snoozes,
                        times: AppSettings.load().times, calendar: calendar)
    }

    func confirm(_ key: DoseKey, medIDs: [UUID], at: Date = .now) {
        var seen = Set<UUID>()
        let unique = medIDs.filter { seen.insert($0).inserted }
        let toRecord = snapshot().medIDsToRecord(unique, at: key)
        let meds = (try? context.fetch(FetchDescriptor<Medication>())) ?? []
        for id in toRecord {
            guard let med = meds.first(where: { $0.id == id }) else { continue }
            context.insert(IntakeRecord(medID: id, key: key, takenAt: at, pills: med.plan().pillsPerDose))
        }
        deleteSnoozes(key)
        didChange()
    }

    /// Xoá ghi nhận của cả cữ; có `medIDs` thì chỉ xoá ghi nhận của các thuốc đó.
    func undo(_ key: DoseKey, medIDs: [UUID]? = nil) {
        let (day, slot) = (key.day.id, key.slot.rawValue)
        var descriptor = FetchDescriptor<IntakeRecord>(predicate: #Predicate { $0.dayID == day && $0.slotRaw == slot })
        if let medIDs {
            let ids = Set(medIDs)
            descriptor = FetchDescriptor<IntakeRecord>(predicate: #Predicate { $0.dayID == day && $0.slotRaw == slot && ids.contains($0.medID) })
        }
        fetchAndDelete(descriptor)
        didChange()
    }

    func snooze(_ key: DoseKey, from: Date = .now) {
        deleteSnoozes(key)
        context.insert(DoseSnooze(key: key, until: from.addingTimeInterval(snoozeInterval)))
        didChange()
    }

    func restock(_ med: Medication, pills: Int) {
        med.totalPills += pills
        didChange()
    }

    /// Lưu rồi đặt lại báo thức và thông báo sắp hết ở nền, không chặn giao diện.
    func didChange() {
        do { try context.save() } catch { Self.report("save failed", error) }
        Task { await refreshReminders() }
    }

    func refreshReminders() async {
        let meds = (try? context.fetch(FetchDescriptor<Medication>())) ?? []
        let snap = snapshot(meds: meds)
        let names = Dictionary(meds.map { ($0.id, $0.shownName) }, uniquingKeysWith: { a, _ in a })
        await AlarmScheduler.refresh(snap)
        await LowStockNotifier.refresh(snapshot: snap, thresholdDays: AppSettings.load().lowStockDays, names: names)
    }

    private func deleteSnoozes(_ key: DoseKey) {
        let (day, slot) = (key.day.id, key.slot.rawValue)
        fetchAndDelete(FetchDescriptor<DoseSnooze>(predicate: #Predicate { $0.dayID == day && $0.slotRaw == slot }))
    }

    private func fetchAndDelete<T: PersistentModel>(_ descriptor: FetchDescriptor<T>) {
        do { try context.fetch(descriptor).forEach(context.delete) } catch { Self.report("delete failed", error) }
    }

    static func report(_ what: String, _ error: Error) {
        #if DEBUG
        print("DoseService \(what): \(error)")
        #endif
        assertionFailure("DoseService \(what): \(error)")
    }

    static func key(dayID: String, slotRaw: String) -> DoseKey? {
        guard let day = DayStamp(id: dayID), let slot = Slot(rawValue: slotRaw) else { return nil }
        return DoseKey(day: day, slot: slot)
    }
}
