import MedicineCore
import SwiftData
import SwiftUI

struct RootView: View {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.modelContext) private var modelContext
    @State private var router = AppRouter()
    // Các @Query / @AppStorage này làm chấm báo trên tab dựng lại khi thuốc, ghi nhận hoặc Cài đặt đổi.
    @Query private var meds: [Medication]
    @Query private var records: [IntakeRecord]
    @Query private var courses: [Course]
    @AppStorage("appSettings") private var settingsBlob: Data?

    init() {
        // Chấm báo trên tab Tủ thuốc màu cam đậm thay vì đỏ mặc định.
        let dot = UIColor(Color(hex: 0xC77700))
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
        return !DoseService(context: modelContext).snapshot()
            .lowStockMeds(days: AppSettings.load().lowStockDays, now: .now).isEmpty
    }

    var body: some View {
        TabView(selection: $router.tab) {
            Tab("Hôm nay", systemImage: "calendar", value: AppTab.today) { TodayView() }
            Tab("Tủ thuốc", systemImage: "cross.case", value: AppTab.cabinet) { CabinetView() }
                .badge(hasLowStock ? Text("") : nil)
            Tab("Lịch sử", systemImage: "clock", value: AppTab.history) { HistoryView() }
        }
        .tint(.accent)
        .foregroundStyle(Color.ink)
        .preferredColorScheme(.light)
        .environment(router)
        .environment(\.locale, Locale(identifier: "vi_VN"))
        .fullScreenCover(isPresented: Binding(get: { router.presentedDose != nil },
                                              set: { if !$0 { router.presentedDose = nil } })) {
            if let key = router.presentedDose { DoseAlarmView(key: key).id(key).environment(router) }
        }
        // Chặn mở màn uống cho cữ đã đóng (quá cutoff): ghi nhận lúc này là liều cũ mà kiểm tra giãn cách không thấy.
        .onChange(of: router.presentedDose) { _, key in
            // Báo thức hơn Chấm điểm: sheet đang mở sẽ chặn màn báo thức. Thẻ Hôm nay vẫn còn nên không mất gì.
            if key != nil { router.ratingCourse = nil }
            let snap = DoseService(context: modelContext).snapshot()
            if let key, Date.now >= key.cutoff(times: snap.times, calendar: snap.calendar) { router.presentedDose = nil }
        }
        .sheet(item: $router.ratingCourse) { RatingSheet(course: $0) }
        .onChange(of: scenePhase, initial: true) { _, phase in
            guard phase == .active else { return }
            let service = DoseService(context: modelContext)
            // Đóng nhóm đã hết cữ trước, để cữ đang reo và refresh thấy trạng thái mới.
            service.closeFinishedCourses()
            // Tìm cữ đang reo trước khi refresh để không mất dấu báo thức đang reo.
            if let key = AlarmScheduler.alertingDose(snapshot: service.snapshot()) { router.presentedDose = key }
            Task { await service.refreshReminders() }
        }
    }
}
