import MedicineCore
import SwiftUI

extension AccountStore {
    /// Token của phiên còn hạn; nil = mục "Người thân" chỉ hiện lời mời đăng nhập (AC-119).
    var viewingToken: String? { mode == .signedIn ? SessionKeychain.read() : nil }

    /// Server trả 401 cho đúng token đang dùng thì coi như hết phiên.
    func noteUnauthorized(_ error: Error, token: String) {
        if case AccountAPI.Failure.status(401, _, _) = error, SessionKeychain.read() == token { sessionRejected() }
    }
}

/// Lời mời đăng nhập của mục "Người thân", mở sheet đăng nhập [GĐ4].
struct RelativesLoginPrompt: View {
    let text: String
    @Environment(AccountStore.self) private var account
    @State private var login: EmailLogin?

    var body: some View {
        let bound = account.record.identity
        VStack(spacing: 16) {
            Text(text).font(.title3).multilineTextAlignment(.center).frame(maxWidth: .infinity)
            BigButton(title: bound == nil ? tr("Đăng nhập") : tr("Đăng nhập lại")) {
                login = EmailLogin(prefill: bound?.provider == .email ? bound?.id : nil)
            }
        }
        .sheet(isPresented: Binding(get: { login != nil }, set: { if !$0 { login = nil } })) {
            if let login {
                LoginView(email: login, onClose: { self.login = nil })
                    .foregroundStyle(Color.ink)
                    .preferredColorScheme(.light)
            }
        }
        .onChange(of: account.mode) { _, mode in if mode == .signedIn || mode == .noServer { login = nil } }
    }
}

struct LoadingLine: View {
    var text = tr("Đang tải...")

    var body: some View {
        Label { Text(text) } icon: { ProgressView() }
            .font(.title3.weight(.bold)).foregroundStyle(Color.ink2)
            .frame(maxWidth: .infinity)
    }
}

struct WarningLine: View {
    let text: String

    var body: some View {
        Label(text, systemImage: "exclamationmark.triangle.fill")
            .font(.title3.weight(.bold)).foregroundStyle(Color.danger)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

let relativesLoadFailed = tr("Chưa tải được. Hãy kiểm tra kết nối rồi thử lại.")

extension View {
    /// Nút quay lại có chữ (nút mặc định của iOS 26 chỉ có biểu tượng).
    func textBackButton(_ title: String) -> some View { modifier(TextBackButton(title: title)) }
}

private struct TextBackButton: ViewModifier {
    let title: String
    @Environment(\.dismiss) private var dismiss

    func body(content: Content) -> some View {
        content
            .navigationBarBackButtonHidden()
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { dismiss() } label: {
                        HStack(spacing: 4) { Image(systemName: "chevron.left"); Text(title) }
                            .font(.title3.weight(.semibold))
                    }
                }
            }
    }
}
