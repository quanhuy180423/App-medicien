import AlarmKit
import MedicineCore
import SwiftData
import SwiftUI

struct RootView: View {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.modelContext) private var modelContext
    // AppRouter nằm ở AppEntry vì cửa sổ màn uống (`AlarmWindowAnchor`) cũng dùng.
    @Environment(AppRouter.self) private var router
    // Các @Query / @AppStorage này làm chấm báo trên tab dựng lại khi thuốc, ghi nhận hoặc Cài đặt đổi.
    @Query private var meds: [Medication]
    @Query private var records: [IntakeRecord]
    @Query private var courses: [Course]
    @AppStorage("appSettings") private var settingsBlob: Data?

    init() {
        // Chấm báo trên tab Tủ thuốc màu cam đậm thay vì đỏ mặc định.
        let dot = UIColor(Color.badge)
        let appearance = UITabBarAppearance()
        appearance.configureWithDefaultBackground()
        for item in [appearance.stackedLayoutAppearance, appearance.inlineLayoutAppearance, appearance.compactInlineLayoutAppearance] {
            item.normal.badgeBackgroundColor = dot
            item.selected.badgeBackgroundColor = dot
        }
        UITabBar.appearance().standardAppearance = appearance
        UITabBar.appearance().scrollEdgeAppearance = appearance
    }

    private var hasLowStock: Bool {
        _ = (meds.count, records.count, courses.count, settingsBlob)
        let service = DoseService(context: modelContext)
        return !service.lowStockMeds(service.snapshot(), now: .now).isEmpty
    }

    var body: some View {
        @Bindable var router = router
        TabView(selection: $router.tab) {
            Tab("Hôm nay", systemImage: "calendar", value: AppTab.today) { TodayView() }
            Tab("Tủ thuốc", systemImage: "cross.case", value: AppTab.cabinet) { CabinetView() }
                .badge(hasLowStock ? Text("") : nil)
            Tab("Sức khoẻ", systemImage: "heart.text.square", value: AppTab.health) { HealthView() }
            Tab("Lịch sử", systemImage: "clock", value: AppTab.history) { HistoryView() }
        }
        .tint(.accent)
        .foregroundStyle(Color.ink)
        .preferredColorScheme(.light)
        .environment(\.locale, AppLanguage.locale)
        // Chặn mở màn uống cho cữ đã đóng (quá cutoff): ghi nhận lúc này là liều cũ mà kiểm tra giãn cách không thấy.
        .onChange(of: router.presentedDose) { _, key in
            let snap = DoseService(context: modelContext).snapshot()
            if let key, Date.now >= key.cutoff(times: snap.times, calendar: snap.calendar) { router.presentedDose = nil }
        }
        .sheet(item: $router.ratingCourse) { RatingSheet(course: $0) }
        // App đang hiện mà báo thức reo (chạm Dynamic Island không đổi scenePhase): tự mở màn uống.
        .task {
            for await alarms in AlarmManager.shared.alarmUpdates {
                // Ở nền thì để nhánh scenePhase bên dưới lo khi app trở lại.
                guard UIApplication.shared.applicationState != .background else { continue }
                let snap = DoseService(context: modelContext).snapshot()
                guard let ring = snap.alarmToOpen(existing: alarms.map(AlarmScheduler.existing),
                                                  opened: router.openedAlarms, now: .now) else { continue }
                router.openedAlarms.insert(ring.id)
                router.presentedDose = ring.key
            }
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            guard phase == .active else { return }
            let service = DoseService(context: modelContext)
            // Đóng nhóm đã hết cữ trước, để cữ đang reo và refresh thấy trạng thái mới.
            service.closeFinishedCourses()
            // Tìm cữ đang reo trước khi refresh để không mất dấu báo thức đang reo.
            if let key = AlarmScheduler.alertingDose(snapshot: service.snapshot()) { router.presentedDose = key }
            Task { await service.refreshReminders() }
            SyncEngine.shared.requestSync()
        }
    }
}
