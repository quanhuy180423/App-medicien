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
        _ = (records.count, settingsBlob)
        return !DoseService(context: modelContext).snapshot(meds: meds)
            .lowStockMeds(days: AppSettings.load().lowStockDays, now: .now).isEmpty
    }

    var body: some View {
        TabView {
            Tab("Hôm nay", systemImage: "calendar") { TodayView() }
            Tab("Tủ thuốc", systemImage: "cross.case") { Text("Tủ thuốc") }
                .badge(hasLowStock ? Text("") : nil)
            Tab("Lịch sử", systemImage: "clock") { Text("Lịch sử") }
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
        .onChange(of: scenePhase, initial: true) { _, phase in
            guard phase == .active else { return }
            let service = DoseService(context: modelContext)
            // Tìm cữ đang reo trước khi refresh để không mất dấu báo thức đang reo.
            if let key = AlarmScheduler.alertingDose(snapshot: service.snapshot()) { router.presentedDose = key }
            Task { await service.refreshReminders() }
        }
    }
}
