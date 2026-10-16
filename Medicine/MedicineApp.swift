import SwiftUI
import MedicineCore
import SwiftData
import UserNotifications

@main
struct MedicineApp: App {
    var body: some Scene {
        WindowGroup {
            RootView()
                .task {
                    DemoSeed.seedIfRequested(context: AppModel.container.mainContext)
                    // Chỉ hỏi lần đầu; các lần sau trả về trạng thái hiện có.
                    _ = await AlarmScheduler.requestAuthorization()
                    do { _ = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) } catch {
                        DoseService.report("notification authorization failed", error)
                    }
                    await DoseService(context: AppModel.container.mainContext).refreshReminders()
                }
        }
        .modelContainer(AppModel.container)
    }
}
