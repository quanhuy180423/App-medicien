import AppIntents
import MedicineCore
import SwiftData

/// Nút "Đã uống" trên báo thức: ghi các thuốc của cữ mà màn hình khoá được phép ghi (bỏ thuốc bị cảnh báo khoảng cách).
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
        let ids = snap.lockScreenMedIDs(at: key, now: .now)
        let untaken = snap.scheduledMeds(at: key, now: .now).contains { m in
            !snap.intakes.contains { $0.medID == m.id && $0.key == key }
        }
        // Mọi thuốc còn lại đều bị cảnh báo khoảng cách: coi như Hoãn để mẹ tự quyết trong app.
        if ids.isEmpty && untaken { service.snooze(key) } else { service.confirm(key, medIDs: ids) }
        // Chờ đặt lại báo thức xong trước khi hệ thống có thể treo app.
        await service.refreshReminders()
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
