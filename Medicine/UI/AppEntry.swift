import MedicineCore
import SwiftData
import SwiftUI

/// Cổng vào app: RootView luôn được dựng (báo thức vẫn tìm được cữ đang reo, AC-26..28); khi chưa đăng nhập,
/// LoginView phủ lên trên. Màn báo thức ở cửa sổ riêng (`AlarmWindowAnchor`) nên phủ lên cả LoginView.
struct AppEntry: View {
    @State private var router = AppRouter.shared
    @State private var account = AccountStore.shared
    /// Bước đang dở của luồng Email, trong bộ nhớ; xoá khi đăng nhập xong hoặc đăng xuất (AC-83).
    @State private var emailLogin = EmailLogin()

    var body: some View {
        let gated = account.mode == .signedOut
        ZStack {
            RootView()
                // Đổi cổng thì dựng lại RootView để bỏ stack Cài đặt còn nằm dưới lớp phủ (AC-18).
                .id(gated)
                .accessibilityHidden(gated)
                .allowsHitTesting(!gated)
            if gated {
                LoginView(email: emailLogin)
            }
        }
        .background(AlarmWindowAnchor(router: router))
        .environment(router)
        .environment(account)
        #if DEBUG
        .task { await DebugStress.run(router: router) }
        .task { await DebugStress.autoSync() }
        #endif
        .foregroundStyle(Color.ink)
        .preferredColorScheme(.light)
        .onChange(of: gated) { router.tab = .today }
        // Chạm widget: tới giờ thì mở thẳng màn uống. Màn uống đang mở (cữ đang reo) thì giữ nguyên.
        .onOpenURL { url in
            guard url == WidgetContent.tapURL, !gated, router.presentedDose == nil else { return }
            router.presentedDose = DoseService(context: AppModel.container.mainContext).snapshot().doseToTake(now: .now)
            router.openedFromWidget = true
        }
        // Vừa đăng nhập (kể cả "Đăng nhập lại"): đẩy dữ liệu đang có rồi kéo về (AC-33, AC-34, AC-43).
        .onChange(of: account.mode) { _, mode in
            emailLogin = EmailLogin()
            if mode == .signedIn { SyncEngine.shared.requestSync() }
        }
    }
}
