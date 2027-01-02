import SwiftUI
import MedicineCore
import SwiftData
import UserNotifications

@main
struct MedicineApp: App {
    var body: some Scene {
        WindowGroup {
            AppEntry()
                .task {
                    // Nghe giao dịch từ lúc mở app; trả về ngay, không chặn báo thức.
                    PlusStore.shared.start()
                    AppLanguage.shareWithWidget()
                    // App bị tắt lúc bảng chia sẻ đang mở thì file tạm có dữ liệu sức khoẻ còn lại.
                    ReportFile.remove()
                    DemoSeed.seedIfRequested(context: AppModel.container.mainContext)
                    // Chỉ hỏi lần đầu; các lần sau trả về trạng thái hiện có.
                    _ = await AlarmScheduler.requestAuthorization()
                    do { _ = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) } catch {
                        DoseService.log("notification authorization failed", error)
                    }
                    await DoseService(context: AppModel.container.mainContext).refreshReminders()
                }
        }
        .modelContainer(AppModel.container)
    }
}
