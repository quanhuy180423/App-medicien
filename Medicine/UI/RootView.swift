import MedicineCore
import SwiftData
import SwiftUI

struct RootView: View {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.modelContext) private var modelContext
    @State private var router = AppRouter()

    var body: some View {
        TabView {
            Tab("Hôm nay", systemImage: "calendar") { TodayView() }
            Tab("Tủ thuốc", systemImage: "cross.case") { Text("Tủ thuốc") }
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
