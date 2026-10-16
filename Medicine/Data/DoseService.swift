import Foundation
import MedicineCore
import SwiftData

@MainActor
final class DoseService {
    let context: ModelContext

    init(context: ModelContext) {
        self.context = context
    }

    // ponytail: giao diện coi lỗi đọc là kho rỗng, không báo; đường đặt báo thức dùng `loadSnapshot` để dừng hẳn khi lỗi.
    func snapshot(meds: [Medication]? = nil) -> Snapshot {
        (try? loadSnapshot(meds: meds)) ?? {
            let settings = AppSettings.load()
            return Snapshot(meds: [], intakes: [], snoozes: [:], times: settings.times, calendar: .current, reminder: settings.reminder)
        }()
    }

    func loadSnapshot(meds: [Medication]? = nil) throws -> Snapshot {
        let calendar = Calendar.current
        let meds = try meds ?? context.fetch(FetchDescriptor<Medication>())
        let ids = Set(meds.map(\.id))
        let intakes = try context.fetch(FetchDescriptor<IntakeRecord>()).compactMap { r -> Intake? in
            guard ids.contains(r.medID), let key = Self.key(dayID: r.dayID, slotRaw: r.slotRaw) else { return nil }
            return Intake(medID: r.medID, key: key, takenAt: r.takenAt, pills: r.pills)
        }
        var snoozes: [DoseKey: Date] = [:]
        for s in try context.fetch(FetchDescriptor<DoseSnooze>()) {
            if let key = Self.key(dayID: s.dayID, slotRaw: s.slotRaw) { snoozes[key] = s.until }
        }
        let skips = try Set(context.fetch(FetchDescriptor<SkipRecord>()).compactMap { Self.key(dayID: $0.dayID, slotRaw: $0.slotRaw) })
        let settings = AppSettings.load()
        return Snapshot(meds: meds.map { $0.plan(calendar: calendar) }, intakes: intakes, snoozes: snoozes, skips: skips,
                        times: settings.times, calendar: calendar, reminder: settings.reminder)
    }

    func confirm(_ key: DoseKey, medIDs: [UUID], at: Date = .now) {
        var seen = Set<UUID>()
        let unique = medIDs.filter { seen.insert($0).inserted }
        // Đọc lỗi thì không ghi: bộ lọc chống xác nhận hai lần cần đủ ghi nhận cũ.
        let snap: Snapshot
        do { snap = try loadSnapshot() } catch { return Self.report("confirm fetch failed", error) }
        for id in snap.medIDsToRecord(unique, at: key) {
            guard let plan = snap.meds.first(where: { $0.id == id }) else { continue }
            context.insert(IntakeRecord(medID: id, key: key, takenAt: at, pills: plan.pills(at: key.slot)))
        }
        deleteSnoozes(key)
        deleteSkips(key) // bỏ qua cũ không còn đúng khi đã uống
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

    /// Chỉ hoãn cữ còn chờ và còn lần nhắc; `stop(id:)` có thể chạy SnoozeIntent cho cữ vừa uống xong.
    func snooze(_ key: DoseKey, from: Date = .now) {
        let snap = snapshot()
        switch snap.status(of: key, now: from) {
        case .due, .snoozed: break
        default: return
        }
        // Chuỗi nhắc đã hết: bản ghi hoãn sẽ hiện "Nhắc lại lúc …" mà không có gì reo.
        guard snap.ringNumber(of: key, now: from) < snap.reminder.maxRings else { return }
        deleteSnoozes(key)
        context.insert(DoseSnooze(key: key, until: from.addingTimeInterval(snap.reminder.interval)))
        didChange()
    }

    /// Chỉ bỏ qua cữ còn chờ; xoá hoãn của cữ để chuỗi nhắc không chạy tiếp.
    func skip(_ key: DoseKey, at: Date = .now) {
        switch snapshot().status(of: key, now: at) {
        case .due, .snoozed: break
        default: return
        }
        deleteSnoozes(key)
        deleteSkips(key)
        context.insert(SkipRecord(key: key, at: at))
        didChange()
    }

    func unskip(_ key: DoseKey) {
        deleteSkips(key)
        didChange()
    }

    /// Đơn duy nhất (ẩn khỏi giao diện) chứa mọi thuốc; chưa có thì tạo "Tủ thuốc". Người gọi lưu qua `didChange`.
    func defaultPrescription() -> Prescription {
        var descriptor = FetchDescriptor<Prescription>(sortBy: [SortDescriptor(\.createdAt)])
        descriptor.fetchLimit = 1
        if let existing = (try? context.fetch(descriptor))?.first { return existing }
        let rx = Prescription(name: "Tủ thuốc", startDate: .now)
        context.insert(rx)
        return rx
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

    /// Đọc lỗi thì không đụng tới báo thức: kế hoạch từ dữ liệu thiếu sẽ huỷ nhầm báo thức thật.
    func refreshReminders() async {
        let meds: [Medication], snap: Snapshot
        do {
            meds = try context.fetch(FetchDescriptor<Medication>())
            snap = try loadSnapshot(meds: meds)
        } catch { return Self.report("refresh fetch failed", error) }
        let names = Dictionary(meds.map { ($0.id, $0.shownName) }, uniquingKeysWith: { a, _ in a })
        await AlarmScheduler.refresh(snap)
        await LowStockNotifier.refresh(snapshot: snap, thresholdDays: AppSettings.load().lowStockDays, names: names)
    }

    private func deleteSnoozes(_ key: DoseKey) {
        let (day, slot) = (key.day.id, key.slot.rawValue)
        fetchAndDelete(FetchDescriptor<DoseSnooze>(predicate: #Predicate { $0.dayID == day && $0.slotRaw == slot }))
    }

    private func deleteSkips(_ key: DoseKey) {
        let (day, slot) = (key.day.id, key.slot.rawValue)
        fetchAndDelete(FetchDescriptor<SkipRecord>(predicate: #Predicate { $0.dayID == day && $0.slotRaw == slot }))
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

extension Snapshot {
    /// Thuốc còn đủ không quá `days` ngày.
    func lowStockMeds(days: Int, now: Date) -> [MedPlan] { meds.filter { daysCovered($0, now: now) <= days } }
}
