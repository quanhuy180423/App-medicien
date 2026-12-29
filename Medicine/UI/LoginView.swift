import AuthenticationServices
import MedicineCore
import SwiftUI

/// Màn đăng nhập: lớp phủ đặc trên RootView khi chưa đăng nhập (AC-17).
struct LoginView: View {
    /// Trạng thái luồng Email do AppEntry giữ, để đóng màn báo thức xong vẫn về đúng bước đang dở (AC-83).
    let email: EmailLogin
    /// Có: sheet mở từ Cài đặt ("Quay lại"). Không: màn đăng nhập ("Để sau", AC-89).
    var onClose: (() -> Void)?
    @Environment(AccountStore.self) private var account
    @Environment(\.authorizationController) private var authorization
    @Environment(\.webAuthenticationSession) private var webSession
    /// Nhà cung cấp đang chạy đăng nhập; nil = rảnh.
    @State private var busy: AccountProvider?
    @State private var errorText: String?
    @State private var mismatch: AccountRecord.Decision?

    private static let failedText = "Chưa đăng nhập được. Hãy kiểm tra tài khoản Apple trên máy rồi thử lại."

    var body: some View {
        if email.flow.step == .choose { chooser } else { EmailSteps(model: email, onBack: { email.back() }) }
    }

    private var chooser: some View {
        ScrollView {
            VStack(spacing: 20) {
                Image(systemName: "pills.fill")
                    .font(.system(size: 56))
                    .foregroundStyle(.white)
                    .frame(width: 120, height: 120)
                    .background(Color.accent, in: Circle())
                    .accessibilityHidden(true)
                Text("Nhắc uống thuốc").font(.largeTitle.weight(.bold)).multilineTextAlignment(.center)
                Text("Đăng nhập để thuốc và lịch sử uống của bạn được lưu và đồng bộ giữa các máy.")
                    .font(.title3).foregroundStyle(Color.ink2).multilineTextAlignment(.center)
                if let errorText {
                    Label(errorText, systemImage: "exclamationmark.triangle.fill")
                        .font(.title3.weight(.bold)).foregroundStyle(Color.danger)
                }
                VStack(spacing: 14) {
                    providerButton(.apple, icon: "apple.logo", foreground: .white, background: .ink)
                    // Chưa có ảnh logo "G" chính thức (Q-21): tạm dùng `globe`.
                    providerButton(.google, icon: "globe", foreground: .ink, background: .white, border: .ink2)
                    BigButton(title: "Đăng nhập bằng Email", icon: "envelope.fill") { email.openEmail() }
                        .disabled(busy != nil)
                }
                if let onClose {
                    LinkButton(title: "Quay lại", action: onClose).disabled(busy != nil)
                } else {
                    // Không gọi mạng; máy đã gắn thì thành "Dùng tiếp trên máy này" (Q-31).
                    SecondaryButton(title: "Để sau, dùng không cần tài khoản") { account.continueLocally() }
                        .disabled(busy != nil)
                        .padding(.top, 4)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity)
        }
        .defaultScrollAnchor(.center, for: .alignment)
        .background(Color.bg.ignoresSafeArea())
        .otherAccountAlert($mismatch)
    }

    private func providerButton(_ provider: AccountProvider, icon: String, foreground: Color, background: Color, border: Color = .clear) -> some View {
        let running = busy == provider
        return Button { Task { await signIn(provider) } } label: {
            HStack(spacing: 10) {
                if running { ProgressView().tint(foreground) } else { Image(systemName: icon).accessibilityHidden(true) }
                Text(running ? "Đang đăng nhập..." : "Đăng nhập bằng \(provider.displayName)")
            }
            .font(.title2.weight(.bold))
            .foregroundStyle(foreground)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 24).padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 68)
            // Bo góc cố định như các nút khác: viên thuốc cao nhiều dòng thì góc cắt vào chữ.
            .background(background, in: RoundedRectangle(cornerRadius: 34))
            .overlay(RoundedRectangle(cornerRadius: 34).strokeBorder(border, lineWidth: 1.5))
            .opacity(busy != nil ? 0.4 : 1)
            .contentShape(RoundedRectangle(cornerRadius: 34))
        }
        .buttonStyle(.plain)
        .disabled(busy != nil)
    }

    private func signIn(_ provider: AccountProvider) async {
        busy = provider
        errorText = nil
        let outcome = provider == .google
            ? await account.signInGoogle { try await GoogleSignIn.credential(nonce: $0, session: webSession) }
            : await account.signIn { try await authorization.appleCredential(nonce: $0) }
        busy = nil
        switch outcome {
        case .failed: show(provider == .google ? GoogleSignIn.failedText : Self.failedText)
        case .notConfigured: show(GoogleSignIn.notReadyText)
        case .differentAccount(let decision): mismatch = decision
        case .success, .noServer, .cancelled: break
        }
    }

    private func show(_ text: String) {
        errorText = text
        AccessibilityNotification.Announcement(text).post()
    }
}

/// Hộp "Apple ID khác" (Apple khác Apple, AC-40) hoặc "Tài khoản khác" (mọi cặp còn lại, AC-80); cùng hai nút "Đóng" và
/// "Dùng tiếp trên máy này" (AC-52). Dùng ở LoginView và ở Cài đặt khi "Đăng nhập lại".
private struct OtherAccountAlert: ViewModifier {
    @Binding var mismatch: AccountRecord.Decision?
    let onContinue: () -> Void
    @Environment(AccountStore.self) private var account

    func body(content: Content) -> some View {
        content.alert(title, isPresented: Binding(get: { mismatch != nil }, set: { if !$0 { mismatch = nil } }), presenting: mismatch) { _ in
            Button("Đóng", role: .cancel) {}
            Button("Dùng tiếp trên máy này") {
                account.continueLocally()
                onContinue()
            }
        } message: { decision in
            Text(message(decision))
        }
    }

    private var title: String { mismatch == .otherAppleID ? "Apple ID khác" : "Tài khoản khác" }

    private func message(_ decision: AccountRecord.Decision) -> String {
        if case .otherAccount(let bound) = decision {
            return "Máy này đang dùng tài khoản khác (đã gắn với \(bound.displayName)). Hãy đăng nhập đúng tài khoản đó. Dữ liệu trên máy vẫn còn nguyên."
        }
        return "Máy này đang dùng Apple ID khác. Hãy đăng nhập bằng Apple ID đã dùng trước đó. Dữ liệu trên máy vẫn còn nguyên."
    }
}

extension View {
    func otherAccountAlert(_ mismatch: Binding<AccountRecord.Decision?>, onContinue: @escaping () -> Void = {}) -> some View {
        modifier(OtherAccountAlert(mismatch: mismatch, onContinue: onContinue))
    }
}
