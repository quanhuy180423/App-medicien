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
        service.confirm(key, medIDs: service.snapshot().lockScreenMedIDs(at: key, now: .now))
        // Chờ đặt lại báo thức xong trước khi hệ thống có thể treo app.
        await service.refreshReminders()
        return .result()
    }
}

/// Nút Dừng của hệ thống: coi là Hoãn 10 phút.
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
