import MedicineCore
import Observation
import SwiftUI

/// Trạng thái luồng Email: chỉ trong bộ nhớ, do `AppEntry` (hoặc sheet Cài đặt) giữ để báo thức chen vào
/// không làm mất bước đang dở (AC-83). Không ghi log, không lưu mã/email ra đĩa (AC-88).
@MainActor @Observable
final class EmailLogin {
    enum Busy { case sending, verifying }

    var flow: EmailFlow
    private(set) var lines: [String] = []
    private(set) var notice: String?
    private(set) var busy: Busy?
    /// 429 ở màn email: có thể hiện "Nhập mã đã nhận" (nếu email trùng mã đã gửi).
    private(set) var offerResume = false
    var mismatch: AccountRecord.Decision?

    /// `prefill` = email đã gắn máy (luồng "Đăng nhập lại" ở Cài đặt): bắt đầu ngay ở màn email.
    init(prefill: String? = nil) {
        flow = prefill.map { EmailFlow(step: .email, emailInput: $0) } ?? EmailFlow()
    }

    func openEmail() { clear(); flow.openEmail() }
    func back() { clear(); flow.back() }
    func changeEmail() { clear(); flow.changeEmail() }
    func resumeCode() { clear(); flow.resumeCode() }

    func setCode(_ raw: String) {
        notice = nil
        flow.setCode(raw)
    }

    func sendCode(_ account: AccountStore) async {
        guard EmailAddress.isValid(flow.emailInput) else { return show([EmailText.invalidEmail]) }
        clear()
        busy = .sending
        let outcome = await account.requestEmailCode(flow.emailInput)
        busy = nil
        switch outcome {
        case .success: flow.codeSent(now: .now)
        case .differentAccount(let decision): mismatch = decision
        case .failed(let failure):
            show(failure.sendLines)
            if case .rateLimited = failure { offerResume = true }
        }
    }

    func resend(_ account: AccountStore) async {
        guard let email = flow.sentEmail else { return }
        clear()
        busy = .sending
        let outcome = await account.requestEmailCode(email)
        busy = nil
        switch outcome {
        case .success:
            flow.codeResent(now: .now)
            notice = EmailText.resent
            AccessibilityNotification.Announcement(EmailText.resent).post()
        case .differentAccount(let decision): mismatch = decision
        case .failed(let failure): show(failure.sendLines)
        }
    }

    /// true = đã vào phiên.
    func verify(_ account: AccountStore) async -> Bool {
        guard let email = flow.sentEmail, OTPCode.isComplete(flow.codeInput) else {
            show([EmailText.invalidCode])
            return false
        }
        clear()
        busy = .verifying
        let outcome = await account.verifyEmailCode(email, code: flow.codeInput)
        busy = nil
        switch outcome {
        case .success: return true
        case .differentAccount(let decision): mismatch = decision
        case .failed(let failure):
            show([failure.verifyLine])
            if failure == .otpExpired { flow.setCode("") }
        }
        return false
    }

    private func clear() {
        lines = []
        notice = nil
        offerResume = false
    }

    private func show(_ new: [String]) {
        lines = new
        AccessibilityNotification.Announcement(new.joined(separator: " ")).post()
    }
}

/// Hai màn con của luồng Email (nhập email, nhập mã), dùng chung cho LoginView (lớp phủ) và sheet "Đăng nhập lại" ở Cài đặt.
/// Không có biểu tượng lớn để nhường chỗ cho bàn phím.
struct EmailSteps: View {
    @Bindable var model: EmailLogin
    /// "Quay lại" ở màn email: LoginView về ba nút; sheet thì đóng.
    let onBack: () -> Void
    /// Xác nhận xong, đã có phiên.
    var onSignedIn: () -> Void = {}
    /// "Dùng tiếp trên máy này" ở hộp "Tài khoản khác".
    var onContinueLocally: () -> Void = {}

    @Environment(AccountStore.self) private var account
    @FocusState private var focus: Field?
    /// Chữ đang hiện trong ô mã, luôn được kéo về bản đã lọc (AC-74).
    @State private var codeText = ""
    private enum Field { case email, code }

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                if model.flow.step == .code { codeStep } else { emailStep }
            }
            .padding(16)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .defaultScrollAnchor(.center, for: .alignment)
        .background(Color.bg.ignoresSafeArea())
        .otherAccountAlert($model.mismatch, onContinue: onContinueLocally)
        .onChange(of: model.mismatch != nil) { _, shown in if shown { focus = nil } }
        // Bàn phím mở sẵn ở mỗi bước nhập (chờ một nhịp để ô đã lên màn).
        .task(id: model.flow.step) {
            try? await Task.sleep(for: .milliseconds(300))
            focus = model.flow.step == .code ? .code : .email
        }
    }

    // MARK: Màn nhập email

    @ViewBuilder private var emailStep: some View {
        Text("Đăng nhập bằng Email").font(.largeTitle.weight(.bold)).multilineTextAlignment(.center)
        Text("Nhập email của bạn, chúng tôi sẽ gửi một mã 6 số để đăng nhập.")
            .font(.title3).foregroundStyle(Color.ink2).multilineTextAlignment(.center)
        TextField("", text: $model.flow.emailInput, prompt: Text("ten@example.com"))
            .font(.title2)
            .keyboardType(.emailAddress)
            .textContentType(.emailAddress)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .submitLabel(.send)
            .focused($focus, equals: .email)
            .onSubmit { send() }
            .padding(16)
            .frame(maxWidth: .infinity, minHeight: 68)
            .background(Color.field, in: RoundedRectangle(cornerRadius: 16))
            .accessibilityLabel("Email")
        errorLines
        BigButton(title: model.busy == .sending ? tr("Đang gửi...") : tr("Gửi mã")) { send() }
            .disabled(model.busy != nil)
        if model.offerResume && model.flow.canResumeCode {
            LinkButton(title: tr("Nhập mã đã nhận")) { model.resumeCode() }
        }
        LinkButton(title: tr("Quay lại"), action: onBack).disabled(model.busy != nil)
    }

    // MARK: Màn nhập mã

    @ViewBuilder private var codeStep: some View {
        Text("Nhập mã").font(.largeTitle.weight(.bold)).multilineTextAlignment(.center)
        Text("Mã 6 số đã được gửi tới \(model.flow.sentDisplay ?? "")")
            .font(.title3).foregroundStyle(Color.ink2).multilineTextAlignment(.center)
        // Không dùng Binding(get:set:): giá trị sau lọc không đổi thì SwiftUI không vẽ lại ô.
        TextField("", text: $codeText)
            .onChange(of: model.flow.codeInput, initial: true) { _, code in codeText = code }
            .onChange(of: codeText) { _, raw in
                // Bỏ qua khi ô vừa đồng bộ từ model, kẻo xoá mất dòng "Đã gửi mã mới".
                guard raw != model.flow.codeInput else { return }
                model.setCode(raw)
                codeText = model.flow.codeInput
            }
            .font(.title.weight(.bold).monospacedDigit())
            .kerning(6)
            .multilineTextAlignment(.center)
            .lineLimit(1).minimumScaleFactor(0.6)
            .keyboardType(.numberPad)
            .textContentType(.oneTimeCode)
            .focused($focus, equals: .code)
            .padding(16)
            .frame(maxWidth: .infinity, minHeight: 68)
            .background(Color.field, in: RoundedRectangle(cornerRadius: 16))
            .accessibilityLabel("Mã 6 số")
        if let notice = model.notice {
            Label(notice, systemImage: "checkmark.circle").font(.title3.weight(.bold)).foregroundStyle(Color.okGreen)
        }
        errorLines
        BigButton(title: model.busy == .verifying ? tr("Đang xác nhận...") : tr("Xác nhận")) {
            focus = nil
            Task { if await model.verify(account) { onSignedIn() } }
        }
        .disabled(model.busy != nil)
        ResendRow(flow: model.flow, sending: model.busy == .sending, disabled: model.busy != nil) {
            Task { await model.resend(account) }
        }
        LinkButton(title: tr("Đổi email")) { model.changeEmail() }.disabled(model.busy != nil)
    }

    @ViewBuilder private var errorLines: some View {
        if !model.lines.isEmpty {
            VStack(spacing: 6) {
                ForEach(Array(model.lines.enumerated()), id: \.offset) { i, line in
                    if i == 0 {
                        Label(line, systemImage: "exclamationmark.triangle.fill").font(.title3.weight(.bold)).foregroundStyle(Color.danger)
                    } else {
                        Text(line).font(.title3.weight(.semibold)).foregroundStyle(Color.ink2).frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            .multilineTextAlignment(.leading)
            .accessibilityElement(children: .combine)
        }
    }

    private func send() {
        focus = nil
        Task { await model.sendCode(account) }
    }
}

/// Hàng "Gửi lại mã" cao 56 ở cả hai trạng thái để bố cục không nhảy (AC-75). N tính từ `resendAt`, cập nhật mỗi giây.
private struct ResendRow: View {
    let flow: EmailFlow
    let sending: Bool
    let disabled: Bool
    let resend: () -> Void
    @State private var wasCounting = false

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let left = flow.secondsUntilResend(now: context.date)
            if left > 0 {
                Label("Gửi lại mã sau \(left) giây", systemImage: "clock")
                    .font(.title3.weight(.semibold)).foregroundStyle(Color.ink2)
                    .frame(maxWidth: .infinity, minHeight: 56)
                    .accessibilityAddTraits(.updatesFrequently)
                    .onAppear { wasCounting = true }
            } else if sending {
                Label { Text("Đang gửi...") } icon: { ProgressView() }
                    .font(.title3.weight(.semibold)).foregroundStyle(Color.ink2)
                    .frame(maxWidth: .infinity, minHeight: 56)
            } else {
                LinkButton(title: tr("Gửi lại mã"), action: resend).disabled(disabled)
                    .onAppear {
                        if wasCounting { AccessibilityNotification.Announcement(tr("Có thể gửi lại mã")).post() }
                        wasCounting = false
                    }
            }
        }
    }
}
