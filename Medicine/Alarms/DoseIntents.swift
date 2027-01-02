import AppIntents
import MedicineCore
import SwiftData

/// Nút "Đã uống" trên báo thức: ghi các thuốc của cữ mà màn hình khoá được phép ghi (bỏ thuốc bị cảnh báo khoảng cách, và thuốc
/// đã trễ tới mức có lời khuyên riêng vì màn hình khoá không hiện được lời khuyên đó).
struct MarkTakenIntent: nonisolated LiveActivityIntent {
    static let title: LocalizedStringResource = "Đã uống"
    static let openAppWhenRun = false

    @Parameter(title: "Ngày") var dayID: String
    @Parameter(title: "Cữ") var slotRaw: String

    init() {}

    init(key: DoseKey) {
        dayID = key.day.id
        slotRaw = key.slot.rawValue
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        guard let key = DoseService.key(dayID: dayID, slotRaw: slotRaw) else { return .result() }
        let service = DoseService(context: ModelContext(AppModel.container))
        let snap = service.snapshot()
        let late = snap.lateAdvice(at: key, names: (try? service.medNames()) ?? [:], now: .now)
        let ids = snap.lockScreenMedIDs(at: key, now: .now).filter { late[$0] == nil }
        let untaken = snap.scheduledMeds(at: key, now: .now).contains { m in
            !snap.intakes.contains { $0.medID == m.id && $0.key == key }
        }
        // Cữ còn thuốc của nhiều người: không biết ai vừa uống, ghi cả hai là có người mất liều. Hoãn rồi nhờ mở app.
        let people = snap.pendingPeople(at: key, now: .now)
        if people.count > 1 {
            service.snooze(key, promised: true)
            await LowStockNotifier.askWhoTook(people)
            await service.refreshReminders()
            return .result()
        }
        // Mọi thuốc còn lại đều bị cảnh báo: coi như Hoãn để mẹ tự quyết trong app, kể cả khi đã hết số lần nhắc.
        if ids.isEmpty && untaken { service.snooze(key, promised: true) } else { service.confirm(key, medIDs: ids) }
        // Người bấm tưởng đã ghi đủ: phải báo thuốc nào chưa ghi, không thì họ uống lại hoặc bỏ sót.
        let names = (try? service.medNames()) ?? [:], after = service.snapshot()
        let left = after.scheduledMeds(at: key, now: .now).filter { m in !after.intakes.contains { $0.medID == m.id && $0.key == key } }
        if !left.isEmpty { await LowStockNotifier.notRecorded(left.map { names[$0.id].flatMap { $0.isEmpty ? nil : $0 } ?? tr("Thuốc chưa đặt tên") }) }
        // Chờ đặt lại báo thức xong trước khi hệ thống có thể treo app.
        await service.refreshReminders()
        return .result()
    }
}

/// Nút "Mở app" trên báo thức của cữ có thuốc nhiều người: mở màn uống để chọn người.
struct OpenDoseIntent: nonisolated LiveActivityIntent {
    static let title: LocalizedStringResource = "Mở app"
    static let openAppWhenRun = true

    @Parameter(title: "Ngày") var dayID: String
    @Parameter(title: "Cữ") var slotRaw: String

    init() {}

    init(key: DoseKey) {
        dayID = key.day.id
        slotRaw = key.slot.rawValue
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        AppRouter.shared.presentedDose = DoseService.key(dayID: dayID, slotRaw: slotRaw)
        return .result()
    }
}

/// Nút Dừng của hệ thống: coi là Hoãn theo `reminder.interval`.
struct SnoozeIntent: nonisolated LiveActivityIntent {
    static let title: LocalizedStringResource = "Hoãn"
    static let openAppWhenRun = false

    @Parameter(title: "Ngày") var dayID: String
    @Parameter(title: "Cữ") var slotRaw: String

    init() {}

    init(key: DoseKey) {
        dayID = key.day.id
        slotRaw = key.slot.rawValue
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        guard let key = DoseService.key(dayID: dayID, slotRaw: slotRaw) else { return .result() }
        let service = DoseService(context: ModelContext(AppModel.container))
        service.snooze(key)
        await service.refreshReminders()
        return .result()
    }
}
