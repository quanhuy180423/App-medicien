import MedicineCore
import SwiftUI

struct RootView: View {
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
    }
}
