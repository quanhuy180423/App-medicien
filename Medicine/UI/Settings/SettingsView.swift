import AuthenticationServices
import MedicineCore
import SwiftData
import SwiftUI

/// Cài đặt, mở từ Hôm nay. Mỗi thay đổi lưu ngay rồi đặt lại báo thức qua `didChange`.
struct SettingsView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @State private var language = AppLanguage.code
    @State private var settings = AppSettings.load()
    @State private var editing: Slot?
    @Environment(AccountStore.self) private var account
    @Environment(\.authorizationController) private var authorization
    @Environment(\.webAuthenticationSession) private var webSession
    @State private var signingIn = false
    /// Dòng lỗi dưới nút "Đăng nhập lại"; nil = không có.
    @State private var signInError: String?
    @State private var mismatch: AccountRecord.Decision?
    @State private var confirmSignOut = false
    /// Sheet "Đăng nhập lại" bằng Email (AC-81); nil = đóng.
    @State private var emailSheet: EmailLogin?
    /// Sheet "Đăng nhập" khi máy chưa gắn tài khoản (AC-91); nil = đóng.
    @State private var loginSheet: EmailLogin?
    @State private var confirmDelete = false
    @State private var showingPlus = false
    @State private var deleteError: String?
    private let sync = SyncEngine.shared

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                group(tr("Tài khoản và đồng bộ")) { accountBlock.disabled(account.deletingAccount) }
                NavigationLink { RelativesView() } label: {
                    Card {
                        HStack(spacing: 12) {
                            Label("Người thân", systemImage: "person.2.fill").font(.title2.weight(.semibold))
                            Spacer()
                            Image(systemName: "chevron.right").foregroundStyle(Color.ink2).accessibilityHidden(true)
                        }
                        .frame(minHeight: 36)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                group(tr("Giờ các cữ")) {
                    ForEach(Slot.allCases, id: \.self) { slot in
                        HStack {
                            Text(slot.title).font(.title2.weight(.semibold))
                            Spacer()
                            timeField(slot)
                        }
                    }
                }
                group(tr("Khi chưa uống")) {
                    Text("Nhắc lại sau").font(.title2.weight(.semibold))
                    chips([5, 10, 15], selected: Int(settings.reminder.interval / 60), text: { tr("\($0) phút") }) { m in
                        change { $0.reminder.interval = TimeInterval(m * 60) }
                    }
                    Text("Nhắc tối đa").font(.title2.weight(.semibold)).padding(.top, 8)
                    chips([2, 3, 4, 5], selected: settings.reminder.maxRings, text: { tr("\($0) lần") }) { n in
                        change { $0.reminder.maxRings = n }
                    }
                }
                NavigationLink { AlarmCheckView() } label: {
                    Card {
                        HStack(spacing: 12) {
                            Label("Kiểm tra chuông", systemImage: "bell.badge").font(.title2.weight(.semibold))
                            Spacer()
                            Image(systemName: "chevron.right").foregroundStyle(Color.ink2).accessibilityHidden(true)
                        }
                        .frame(minHeight: 36)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                group(tr("Sắp hết thuốc")) {
                    Text("Báo khi còn đủ").font(.title2.weight(.semibold))
                    AdaptiveRow {
                        stepButton(tr("Bớt"), icon: "minus", enabled: settings.lowStockDays > 1) { change { $0.lowStockDays -= 1 } }
                        Text("\(settings.lowStockDays) ngày").font(.title2.weight(.bold)).frame(maxWidth: .infinity)
                        stepButton(tr("Thêm"), icon: "plus", enabled: settings.lowStockDays < 10) { change { $0.lowStockDays += 1 } }
                    }
                }
                NavigationLink { BackupView(onRestored: { settings = AppSettings.load() }) } label: {
                    Card {
                        HStack(spacing: 12) {
                            Label("Sao lưu dữ liệu", systemImage: "externaldrive").font(.title2.weight(.semibold))
                            Spacer()
                            Image(systemName: "chevron.right").foregroundStyle(Color.ink2).accessibilityHidden(true)
                        }
                        .frame(minHeight: 36)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                group("Ngôn ngữ · Language") {
                    CapsuleChoice(options: [("Tiếng Việt", "vi"), ("English", "en")], selection: $language)
                    if language != AppLanguage.code {
                        Text(verbatim: language == "en" ? "Close the app completely, then open it again to see English." : "Hãy đóng hẳn app rồi mở lại để app chuyển sang tiếng Việt.")
                            .font(.title3.weight(.semibold))
                    }
                }
                .onChange(of: language) { _, code in AppLanguage.choose(code) }
                plusRow
            }
            .padding(16)
        }
        .background(Color.bg)
        .navigationTitle("Cài đặt")
        .task { sync.refreshPending() }
        .sheet(item: $editing) { timeSheet($0) }
        .sheet(isPresented: $showingPlus) { PlusSheet() }
        .otherAccountAlert($mismatch)
        .sheet(isPresented: Binding(get: { emailSheet != nil }, set: { if !$0 { emailSheet = nil } })) {
            if let model = emailSheet {
                EmailSteps(model: model, onBack: { emailSheet = nil }, onSignedIn: { emailSheet = nil }, onContinueLocally: { emailSheet = nil })
                    .foregroundStyle(Color.ink)
                    .preferredColorScheme(.light)
            }
        }
        .sheet(isPresented: Binding(get: { loginSheet != nil }, set: { if !$0 { loginSheet = nil } })) {
            if let model = loginSheet {
                LoginView(email: model, onClose: { loginSheet = nil })
                    .foregroundStyle(Color.ink)
                    .preferredColorScheme(.light)
            }
        }
        // Đăng nhập xong (kể cả không liên lạc được máy chủ) thì đóng sheet (AC-92).
        .onChange(of: account.mode) { _, mode in if mode == .signedIn || mode == .noServer { loginSheet = nil } }
        .alert("Xoá tài khoản?", isPresented: $confirmDelete) {
            Button("Giữ lại", role: .cancel) {}
            Button("Xoá tài khoản", role: .destructive) { Task { await deleteAccount() } }
        } message: {
            Text("Tài khoản, dữ liệu đã đồng bộ trên máy chủ và mọi liên kết người thân sẽ bị xoá vĩnh viễn. Thuốc, lịch sử và báo thức trên máy này vẫn còn. Gói Plus không tự huỷ, hãy huỷ ở Quản lý gói.")
        }
        .alert("Đăng xuất?", isPresented: $confirmSignOut) {
            Button("Giữ lại", role: .cancel) {}
            Button("Đăng xuất", role: .destructive) { account.signOut() }
        } message: {
            Text("Thuốc và lịch sử vẫn còn trên máy này, báo thức vẫn reo. Bạn cần đăng nhập lại để đồng bộ.")
        }
        // Nút quay lại mặc định của iOS 26 chỉ có biểu tượng; cần chữ "Hôm nay".
        .navigationBarBackButtonHidden()
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button { dismiss() } label: {
                    HStack(spacing: 4) { Image(systemName: "chevron.left"); Text("Hôm nay") }
                        .font(.title3.weight(.semibold))
                }
            }
        }
    }

    private var plusRow: some View {
        Button { showingPlus = true } label: {
            Card {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Label("Gói Plus", systemImage: "star.circle").font(.title2.weight(.semibold))
                        if PlusStore.shared.isPlus { Text("Đang dùng").font(.title3).foregroundStyle(Color.ink2) }
                    }
                    Spacer()
                    Image(systemName: "chevron.right").foregroundStyle(Color.ink2).accessibilityHidden(true)
                }
                .frame(minHeight: 36)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// Tài khoản, đúng một dòng trạng thái phiên, dòng đồng bộ, MỘT nút ("Đồng bộ ngay" hoặc "Đăng nhập lại"), "Đăng xuất"
    /// (AC-21, 22, 29, 30, 44). Không chặn gì khác.
    @ViewBuilder private var accountBlock: some View {
        if account.record.identity == nil {
            statusLine(tr("Chưa đăng nhập"), icon: "person.crop.circle.badge.questionmark", color: .ink2)
            BigButton(title: tr("Đăng nhập")) { loginSheet = EmailLogin() }
        } else {
            boundAccountBlock
        }
    }

    @ViewBuilder private var boundAccountBlock: some View {
        let now = Date.now
        if let identity = account.record.identity, let line = account.record.accountLine {
            Label(line, systemImage: "person.crop.circle.fill").font(.title3.weight(.semibold))
                .accessibilityLabel(identity.spoken)
        }
        switch account.record.mode(now: now) {
        case .signedIn: statusLine(tr("Đã đăng nhập"), icon: "checkmark.circle", color: .okGreen)
        case .noServer: statusLine(tr("Chưa đăng nhập được máy chủ. Dữ liệu vẫn an toàn trên máy"), icon: "exclamationmark.triangle.fill", color: .waitAmber)
        case .expired: statusLine(tr("Cần đăng nhập lại để đồng bộ"), icon: "lock.fill", color: .waitAmber)
        case .localOnly: statusLine(tr("Chưa đăng nhập"), icon: "person.crop.circle.badge.questionmark", color: .ink2)
        case .signedOut: EmptyView()
        }
        if account.record.mode(now: now) == .signedIn {
            syncLine
            SecondaryButton(title: tr("Đồng bộ ngay")) { Task { await sync.syncNow() } }
                .disabled(sync.phase == .syncing)
        } else if account.record.showsReLogin(now: now) {
            BigButton(title: signingIn ? tr("Đang đăng nhập...") : tr("Đăng nhập lại")) { Task { await reSignIn() } }
                .disabled(signingIn)
            if let signInError { statusLine(signInError, icon: "exclamationmark.triangle.fill", color: .danger) }
        }
        if account.record.showsSignOut(now: now) {
            Divider().overlay(Color.divider)
            SecondaryButton(title: tr("Đăng xuất"), color: .danger) { confirmSignOut = true }
            Button {
                deleteError = nil
                confirmDelete = true
            } label: {
                HStack(spacing: 10) {
                    if account.deletingAccount { ProgressView() }
                    Text(account.deletingAccount ? "Đang xoá..." : "Xoá tài khoản")
                }
                .font(.title3.weight(.semibold)).foregroundStyle(Color.danger)
                .frame(maxWidth: .infinity, minHeight: 56)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if let deleteError { statusLine(deleteError, icon: "exclamationmark.triangle.fill", color: .danger) }
        }
    }

    /// Đúng một trong ba dòng của AC-44, cộng "Đang đồng bộ..." thoáng qua.
    @ViewBuilder private var syncLine: some View {
        let cal = Calendar.current
        switch SyncStatusLine.of(syncing: sync.phase == .syncing, failed: sync.phase == .failed, pending: sync.pendingCount, lastSyncedAt: sync.lastSyncedAt) {
        case .syncing:
            Label { Text("Đang đồng bộ...") } icon: { ProgressView() }
                .font(.title3.weight(.bold)).foregroundStyle(Color.ink2)
        case .upToDate(let at): statusLine(tr("Đã đồng bộ lúc \(clockHHmm(at, calendar: cal))"), icon: "checkmark.circle", color: .okGreen)
        case .pending(let n): statusLine(tr("Chờ đồng bộ (\(n) thay đổi)"), icon: "clock", color: .waitAmber)
        case .failed: statusLine(tr("Chưa đồng bộ được. Dữ liệu vẫn an toàn trên máy"), icon: "exclamationmark.triangle.fill", color: .waitAmber)
        }
    }

    private func statusLine(_ text: String, icon: String, color: Color) -> some View {
        Label(text, systemImage: icon).font(.title3.weight(.bold)).foregroundStyle(color)
    }

    /// "Đăng nhập lại" chạy đúng cách đã gắn (AC-81).
    private func reSignIn() async {
        let provider = account.record.identity?.provider ?? .apple
        if provider == .email {
            emailSheet = EmailLogin(prefill: account.record.identity?.id)
            return
        }
        signingIn = true
        signInError = nil
        let outcome = provider == .google
            ? await account.signInGoogle { try await GoogleSignIn.credential(nonce: $0, session: webSession) }
            : await account.signIn { try await authorization.appleCredential(nonce: $0) }
        signingIn = false
        switch outcome {
        case .failed:
            signInError = provider == .google ? GoogleSignIn.failedText
                : tr("Chưa đăng nhập được. Hãy kiểm tra tài khoản Apple trên máy rồi thử lại.")
        case .notConfigured: signInError = GoogleSignIn.notReadyText
        case .differentAccount(let decision): mismatch = decision
        case .success, .noServer, .cancelled: break
        }
        if let signInError { AccessibilityNotification.Announcement(signInError).post() }
    }

    private func deleteAccount() async {
        deleteError = await account.deleteAccount()
        AccessibilityNotification.Announcement(deleteError ?? tr("Chưa đăng nhập")).post()
    }

    private func change(_ edit: (inout AppSettings) -> Void) {
        edit(&settings)
        settings.save()
        DoseService(context: modelContext).didChange()
    }

    private func group<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.title3).foregroundStyle(Color.ink2).padding(.leading, 8)
            Card { content() }
        }
    }

    /// Chạm ô giờ mở bảng chọn giờ dạng bánh xe, đủ lớn cho tay run.
    private func timeField(_ slot: Slot) -> some View {
        Button { editing = slot } label: {
            Text(settings.times[slot].text)
                .font(.title.weight(.bold))
                .frame(minWidth: 112, minHeight: 56)
                .background(Color.field, in: RoundedRectangle(cornerRadius: 16))
                .outlined(RoundedRectangle(cornerRadius: 16))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Giờ cữ \(slot.title.lowercased()), \(settings.times[slot].text)")
    }

    private func timeSheet(_ slot: Slot) -> some View {
        // Ruling V: giờ Tối là hạn của Sáng và Trưa, nên chỉ lưu khi Sáng < Trưa < Tối.
        TimeSheet(slot: slot, initial: settings.times[slot], isValid: { times(slot, $0).isOrdered }) { t in
            change { $0.times = times(slot, t) }
        } done: { editing = nil }
    }

    private func times(_ slot: Slot, _ t: TimeOfDay) -> SlotTimes {
        var times = settings.times
        switch slot {
        case .sang: times.sang = t
        case .trua: times.trua = t
        case .toi: times.toi = t
        }
        return times
    }

    /// Hàng nút chọn một: mục đang chọn có viền nhấn dày và dấu tích.
    private func chips(_ values: [Int], selected: Int, text: @escaping (Int) -> String, pick: @escaping (Int) -> Void) -> some View {
        AdaptiveRow {
            ForEach(values, id: \.self) { v in
                let on = v == selected
                Button { pick(v) } label: {
                    Text(text(v)).font(.title3.weight(.bold))
                    .minimumScaleFactor(0.7).lineLimit(1).padding(.horizontal, 8)
                    .frame(maxWidth: .infinity, minHeight: 56)
                    .chip(on: on, ink: .ink)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }

    private func stepButton(_ title: String, icon: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.title3.weight(.bold)).padding(.horizontal, 12)
                .frame(minWidth: 96, minHeight: 56)
                .background(Color.field, in: Capsule())
                .outlined(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.4)
    }
}

extension Slot: @retroactive Identifiable { public var id: String { rawValue } }

/// Bảng chọn giờ: giữ giờ đang chọn trong state và chỉ lưu một lần khi đóng (nút tr("Xong") hoặc vuốt xuống),
/// để mỗi nấc cuộn không lưu và đặt lại báo thức. Giờ sai thứ tự thì không lưu, giữ giờ cũ.
private struct TimeSheet: View {
    let slot: Slot
    let initial: TimeOfDay
    let isValid: (TimeOfDay) -> Bool
    let commit: (TimeOfDay) -> Void
    let done: () -> Void

    @State private var picked: Date

    init(slot: Slot, initial: TimeOfDay, isValid: @escaping (TimeOfDay) -> Bool,
         commit: @escaping (TimeOfDay) -> Void, done: @escaping () -> Void) {
        self.slot = slot
        self.initial = initial
        self.isValid = isValid
        self.commit = commit
        self.done = done
        _picked = State(initialValue: Calendar.current.date(bySettingHour: initial.hour, minute: initial.minute, second: 0, of: .now)!)
    }

    private var time: TimeOfDay {
        let c = Calendar.current.dateComponents([.hour, .minute], from: picked)
        return TimeOfDay(hour: c.hour!, minute: c.minute!)
    }

    var body: some View {
        let ok = isValid(time)
        VStack(spacing: 8) {
            Text("Giờ cữ \(slot.title.lowercased())").font(.title.weight(.bold)).padding(.top, 24)
            DatePicker("Giờ cữ \(slot.title.lowercased())", selection: $picked, displayedComponents: .hourAndMinute)
                .datePickerStyle(.wheel).labelsHidden()
            if !ok {
                Label("Giờ cữ phải theo thứ tự Sáng, Trưa, Tối.", systemImage: "exclamationmark.triangle.fill")
                    .font(.title3.weight(.bold)).foregroundStyle(Color.danger)
                    .padding(.horizontal, 16)
            }
            BigButton(title: tr("Xong"), action: done).disabled(!ok).padding(.horizontal, 16)
        }
        .presentationDetents([.medium])
        .environment(\.locale, Locale(identifier: AppLanguage.twelveHour ? "en_US" : "en_GB")) // bánh xe khớp cách viết giờ của app
        .onDisappear {
            if time != initial, isValid(time) { commit(time) }
        }
    }
}
