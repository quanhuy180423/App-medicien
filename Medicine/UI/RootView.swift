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
            // Task 7 thay bằng DoseAlarmView.
            VStack(spacing: 24) {
                Text("Cữ \(router.presentedDose?.slot.title.lowercased() ?? "")").font(.largeTitle.weight(.bold))
                BigButton(title: "Đóng") { router.presentedDose = nil }
            }
            .padding(24)
            .background(Color.bg)
        }
    }
}
