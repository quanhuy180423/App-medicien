import MedicineCore
import SwiftUI

/// Đồng ý rồi mới tạo mã (AC-108), hiện mã 8 số với hạn dùng (AC-109). Mã không lưu ở đâu.
struct InviteSheet: View {
    @Environment(AccountStore.self) private var account
    @Environment(\.dismiss) private var dismiss
    @State private var invite: (code: String, expires: Date)?
    @State private var creating = false
    @State private var failed = false

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                if account.viewingToken != nil, let invite {
                    codeStep(invite.code, expires: invite.expires)
                } else {
                    consent
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity)
        }
        .background(Color.bg.ignoresSafeArea())
        .foregroundStyle(Color.ink)
        .preferredColorScheme(.light)
        .onChange(of: account.mode) { invite = nil }
    }

    @ViewBuilder private var consent: some View {
        Text("Mời người thân").font(.largeTitle.weight(.bold)).multilineTextAlignment(.center)
        VStack(alignment: .leading, spacing: 14) {
            Text("Người được mời xem được tên thuốc, số viên còn, giờ uống, cữ bỏ qua, cữ chưa ghi uống của hôm nay và 7 ngày.")
            Text("Họ không sửa được gì.")
            Text("Bạn gỡ liên kết được bất cứ lúc nào.")
        }
        .font(.title3)
        .frame(maxWidth: .infinity, alignment: .leading)
        if account.viewingToken == nil {
            RelativesLoginPrompt(text: tr("Hãy đăng nhập để mời người thân."))
        } else {
            BigButton(title: creating ? tr("Đang tạo mã...") : tr("Đồng ý, tạo mã")) { Task { await create() } }
                .disabled(creating)
        }
        SecondaryButton(title: tr("Không")) { dismiss() }
        if failed { WarningLine(text: tr("Chưa tạo được mã. Hãy kiểm tra kết nối rồi thử lại.")) }
    }

    private func codeStep(_ code: String, expires: Date) -> some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            VStack(spacing: 20) {
                Text("Mã mời").font(.largeTitle.weight(.bold))
                if let left = InviteText.expiry(secondsLeft: expires.timeIntervalSince(context.date)) {
                    let groups = [String(code.prefix(4)), String(code.dropFirst(4))]
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 16) { digits(groups) }
                        VStack(spacing: 4) { digits(groups) }
                    }
                    Text(left).font(.title3.weight(.semibold)).foregroundStyle(Color.ink2)
                        .accessibilityAddTraits(.updatesFrequently)
                    Text("Gửi mã này cho người thân. Họ mở Cài đặt, Người thân, rồi bấm Nhập mã mời.")
                        .font(.title3).multilineTextAlignment(.center)
                    ShareLink(item: InviteText.share(code: code)) {
                        Label("Chia sẻ mã", systemImage: "square.and.arrow.up")
                            .font(.title2.weight(.bold)).foregroundStyle(.white)
                            .padding(.horizontal, 24).padding(.vertical, 8)
                            .frame(maxWidth: .infinity, minHeight: 68)
                            .background(Color.accent, in: RoundedRectangle(cornerRadius: 34))
                    }
                } else {
                    Text("Mã đã hết hạn.").font(.title2.weight(.bold))
                        .onAppear { AccessibilityNotification.Announcement(tr("Mã đã hết hạn.")).post() }
                    BigButton(title: creating ? tr("Đang tạo mã...") : tr("Tạo mã mới")) { Task { await create() } }
                        .disabled(creating)
                    if failed { WarningLine(text: tr("Chưa tạo được mã. Hãy kiểm tra kết nối rồi thử lại.")) }
                }
                SecondaryButton(title: tr("Xong")) { dismiss() }
            }
        }
    }

    private func digits(_ groups: [String]) -> some View {
        ForEach(Array(groups.enumerated()), id: \.offset) { _, group in
            Text(group).font(.largeTitle.weight(.bold).monospacedDigit()).lineLimit(1).fixedSize()
                .speechSpellsOutCharacters()
        }
    }

    private func create() async {
        guard let token = account.viewingToken else { return }
        creating = true
        failed = false
        defer { creating = false }
        do {
            let new = try await RelativesAPI.invite(token: token)
            guard account.viewingToken == token else { return }
            guard let expires = RelativeBoard.date(new.expires_at) else { throw AccountAPI.Failure.badResponse }
            invite = (new.code, expires)
        } catch {
            failed = true
            account.noteUnauthorized(error, token: token)
        }
    }
}

/// Người xem nhập mã 8 số và đặt tên gọi (AC-110..112).
struct RedeemSheet: View {
    @Environment(AccountStore.self) private var account
    @Environment(\.dismiss) private var dismiss
    @State private var code = ""
    @State private var name = ""
    @State private var lines: [String] = []
    @State private var linking = false

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                Text("Nhập mã mời").font(.largeTitle.weight(.bold)).multilineTextAlignment(.center)
                if account.viewingToken == nil {
                    RelativesLoginPrompt(text: tr("Hãy đăng nhập để xem thuốc của người thân."))
                } else {
                    form
                }
                LinkButton(title: tr("Quay lại")) { dismiss() }
            }
            .padding(16)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Color.bg.ignoresSafeArea())
        .foregroundStyle(Color.ink)
        .preferredColorScheme(.light)
    }

    @ViewBuilder private var form: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Mã mời").font(.title3.weight(.semibold))
            TextField("", text: $code)
                .onChange(of: code) { _, raw in
                    let clean = InviteText.sanitizedCode(raw)
                    if clean != raw { code = clean }
                }
                .font(.title.weight(.bold).monospacedDigit())
                .multilineTextAlignment(.center)
                .keyboardType(.numberPad)
                .modifier(FieldBox())
                .accessibilityLabel("Mã mời")
            Text("Tên gọi").font(.title3.weight(.semibold)).padding(.top, 8)
            TextField("", text: $name, prompt: Text("Ví dụ: Mẹ"))
                .font(.title2)
                .modifier(FieldBox())
                .accessibilityLabel("Tên gọi")
        }
        ForEach(Array(lines.enumerated()), id: \.offset) { i, line in
            if i == 0 { WarningLine(text: line) } else { Text(line).font(.title3.weight(.semibold)).foregroundStyle(Color.ink2) }
        }
        BigButton(title: linking ? tr("Đang liên kết...") : tr("Liên kết")) { Task { await redeem() } }
            .disabled(linking)
    }

    private struct FieldBox: ViewModifier {
        func body(content: Content) -> some View {
            content.padding(16).frame(maxWidth: .infinity, minHeight: 68)
                .background(Color.field, in: RoundedRectangle(cornerRadius: 16))
        }
    }

    private static let badCode = tr("Mã không đúng hoặc đã hết hạn. Hãy xin mã mới.")
    private static let badName = tr("Hãy nhập tên gọi từ 1 đến 30 ký tự.")

    private func redeem() async {
        guard let token = account.viewingToken else { return }
        guard code.count == InviteText.codeLength else { return show([Self.badCode]) }
        guard let name = InviteText.name(name) else { return show([Self.badName]) }
        lines = []
        linking = true
        defer { linking = false }
        do {
            try await RelativesAPI.redeem(code: code, name: name, token: token)
            dismiss()
        } catch AccountAPI.Failure.status(let status, let error, let retryAfter) {
            account.noteUnauthorized(AccountAPI.Failure.status(status, code: error, retryAfter: retryAfter), token: token)
            switch (status, error) {
            case (400, "invite_invalid"): show([Self.badCode])
            case (400, _): show([Self.badName])
            case (409, "own_invite"): show([tr("Đây là mã của chính bạn.")])
            case (409, "viewer_limit"): show([tr("Người này đã có đủ 5 người xem.")])
            case (429, _): show([EmailText.tooMany, EmailText.retryHint(seconds: retryAfter ?? 60)])
            default: show([tr("Chưa liên kết được. Hãy kiểm tra kết nối rồi thử lại.")])
            }
        } catch {
            show([tr("Chưa liên kết được. Hãy kiểm tra kết nối rồi thử lại.")])
        }
    }

    private func show(_ new: [String]) {
        lines = new
        AccessibilityNotification.Announcement(new.joined(separator: " ")).post()
    }
}
