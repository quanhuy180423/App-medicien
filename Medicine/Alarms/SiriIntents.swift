import AppIntents
import MedicineCore
import SwiftData

/// "Hôm nay uống thuốc chưa": chỉ đọc trạng thái, không ghi gì. Ghi liều bằng giọng nói dễ nghe nhầm thành uống trùng.
struct TodayDosesIntent: AppIntent {
    static let title: LocalizedStringResource = "Hôm nay uống thuốc chưa"
    static let description = IntentDescription("Đọc các cữ thuốc hôm nay: cữ nào đã uống, cữ nào chưa.")
    static let openAppWhenRun = false

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let snap: Snapshot, ranOut: Bool
        do {
            let service = DoseService(context: ModelContext(AppModel.container))
            snap = try service.loadSnapshot()
            ranOut = try !service.ranOut(within: 30).isEmpty
        } catch {
            // Không được trả lời "không có thuốc" khi chỉ là đọc lỗi.
            return .result(dialog: "Chưa đọc được dữ liệu. Hãy mở app để xem.")
        }
        guard !snap.meds.isEmpty else { 
            return .result(dialog: ranOut ? "Thuốc đã hết nên app dừng nhắc. Còn phải uống tiếp thì mua thêm, rồi mở app bấm Đã mua thêm."
                                          : "Không có thuốc nào đang uống trong app.")
        }
        return .result(dialog: "\(snap.spokenToday(now: .now))")
    }
}

struct MedicineShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: TodayDosesIntent(),
                    phrases: ["Hôm nay uống thuốc chưa \(.applicationName)", "\(.applicationName) hôm nay uống thuốc chưa",
                              "Kiểm tra thuốc bằng \(.applicationName)"],
                    shortTitle: "Uống thuốc chưa", systemImageName: "pills.fill")
    }
}
