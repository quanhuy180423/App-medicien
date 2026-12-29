import MedicineCore
import SwiftData
import SwiftUI

/// Màn uống nằm ở cửa sổ riêng, trên mọi sheet, cover và hộp thoại của cửa sổ chính, nên báo thức không
/// phải đóng (và làm mất) thứ đang mở bên dưới. View rỗng này neo ở cửa sổ chính để biết scene;
/// `router.presentedDose` là nguồn sự thật duy nhất.
struct AlarmWindowAnchor: UIViewRepresentable {
    let router: AppRouter

    func makeUIView(context: Context) -> AnchorView { AnchorView(router: router) }
    func updateUIView(_ view: AnchorView, context: Context) {}

    final class AnchorView: UIView {
        private let router: AppRouter
        // Giữ lại vì view này rời cửa sổ khi có fullScreenCover che lên.
        private weak var main: UIWindow?
        private var cover: UIWindow?
        private var shown: DoseKey?

        init(router: AppRouter) {
            self.router = router
            super.init(frame: .zero)
            isUserInteractionEnabled = false
            router.presentedDoseChanged = { [weak self] in self?.scheduleSync() }
            // Màn uống không có ô nhập: bàn phím bật lên lúc này là của màn bên dưới (vừa đổi bước), hạ đi.
            NotificationCenter.default.addObserver(self, selector: #selector(dropKeyboard),
                                                   name: UIResponder.keyboardWillShowNotification, object: nil)
        }

        required init?(coder: NSCoder) { fatalError() }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard let window else { return }
            main = window
            // Mở app từ báo thức: `presentedDose` có thể đã đặt trước khi có cửa sổ.
            scheduleSync()
        }

        /// Hoãn một nhịp: không đổi cửa sổ giữa lúc SwiftUI đang dựng. Cữ quá cutoff thì RootView đặt về nil, cửa sổ đóng.
        private func scheduleSync() {
            Task { self.sync() }
        }

        private func sync() {
            guard let key = router.presentedDose else { return close() }
            guard key != shown, let scene = main?.windowScene else { return }
            let content = AnyView(DoseAlarmView(key: key).id(key)
                .environment(router)
                .modelContainer(AppModel.container)
                .environment(\.locale, Locale(identifier: "vi_VN"))
                .tint(.accent)
                .foregroundStyle(Color.ink)
                .preferredColorScheme(.light))
            shown = key
            if let host = cover?.rootViewController as? UIHostingController<AnyView> {
                host.rootView = content
                return
            }
            main?.endEditing(true)
            let window = UIWindow(windowScene: scene)
            window.windowLevel = .alert + 1
            window.overrideUserInterfaceStyle = .light
            window.rootViewController = UIHostingController(rootView: content)
            window.accessibilityViewIsModal = true
            window.alpha = 0
            window.makeKeyAndVisible()
            cover = window
            // Đang hiện dần thì chưa nhận chạm, nên bấm đúp "Uống ngay" không rơi vào nút xác nhận.
            UIView.animate(withDuration: 0.25) { window.alpha = 1 } completion: { _ in
                UIAccessibility.post(notification: .screenChanged, argument: window)
            }
        }

        private func close() {
            guard let window = cover else { return }
            (cover, shown) = (nil, nil)
            window.isHidden = true
            window.rootViewController = nil
            main?.makeKey()
            UIAccessibility.post(notification: .screenChanged, argument: nil)
        }

        @objc private func dropKeyboard() {
            guard let cover else { return }
            main?.endEditing(true)
            cover.makeKey()
        }
    }
}
