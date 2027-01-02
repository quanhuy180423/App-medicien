import MedicineCore
import SwiftUI

/// Mục "Người thân": mời, ai đang xem, đang xem ai, gỡ liên kết. Danh sách chỉ ở trong bộ nhớ (AC-119).
struct RelativesView: View {
    @Environment(AccountStore.self) private var account
    @Environment(\.scenePhase) private var scenePhase
    @State private var links: RelativesAPI.Links?
    @State private var failed = false
    /// Đổi giá trị là tải lại; lượt đang chạy bị huỷ.
    @State private var attempt = 0
    @State private var stale = false
    @State private var inviting = false
    @State private var redeeming = false
    @State private var viewing: RelativesAPI.Links.Watching?
    @State private var unlinking: Unlink?
    @State private var removing: String?
    @State private var unlinkFailed: String?
    @State private var showingPlus = false
    private let plus = PlusStore.shared

    private struct Unlink { let id: String; let message: String }
    private struct LoadKey: Equatable { let attempt: Int; let mode: AccountMode }

    private enum Follow {
        case view(RelativesAPI.Links.Watching), enterCode
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if account.viewingToken == nil {
                    Card { RelativesLoginPrompt(text: tr("Hãy đăng nhập để dùng mục Người thân.")) }
                } else {
                    content
                }
            }
            .padding(16)
        }
        .background(Color.bg)
        .navigationTitle("Người thân")
        .textBackButton(tr("Cài đặt"))
        .task(id: LoadKey(attempt: attempt, mode: account.mode)) { await load() }
        .onChange(of: account.mode) { (links, viewing, unlinking) = (nil, nil, nil) }
        .onChange(of: scenePhase) { _, phase in
            // Ảnh đa nhiệm không giữ tên người thân.
            if phase == .background { (links, stale) = (nil, true) }
            if phase == .active && stale { stale = false; attempt += 1 }
        }
        .sheet(isPresented: $inviting) { InviteSheet() }
        .sheet(isPresented: $showingPlus) { PlusSheet() }
        .sheet(isPresented: $redeeming, onDismiss: { attempt += 1 }) { RedeemSheet() }
        .navigationDestination(item: $viewing) { RelativeScreen(link: $0) }
        .alert("Gỡ liên kết?", isPresented: Binding(get: { unlinking != nil }, set: { if !$0 { unlinking = nil } }),
               presenting: unlinking) { target in
            Button("Giữ lại", role: .cancel) {}
            Button("Gỡ liên kết", role: .destructive) { Task { await unlink(target.id) } }
        } message: { Text($0.message) }
    }

    @ViewBuilder private var content: some View {
        if failed {
            WarningLine(text: relativesLoadFailed)
            LinkButton(title: tr("Thử lại")) { attempt += 1 }
        } else if links == nil {
            LoadingLine()
        }
        header(tr("Người thân xem thuốc của bạn"))
        BigButton(title: tr("Mời người thân")) { inviting = true }
        if let links {
            Text("Ai đang xem").font(.title3).foregroundStyle(Color.ink2).accessibilityAddTraits(.isHeader)
            if links.viewers.isEmpty { emptyLine(tr("Chưa có ai xem.")) }
            ForEach(links.viewers) { viewerCard($0) }
        }
        header(tr("Bạn xem thuốc của người thân"))
        if let links {
            if links.watching.isEmpty { emptyLine(tr("Bạn chưa xem thuốc của ai.")) }
            ForEach(links.watching) { watchingCard($0) }
        }
        SecondaryButton(title: tr("Nhập mã mời")) { follow(.enterCode) }
        if !plus.isPlus {
            Text("Dành cho người theo dõi. Cần gói Plus.").font(.title3).foregroundStyle(Color.ink2)
        }
    }

    /// Chỗ chung của "Xem" và "Nhập mã mời": khoá Medicine Plus, chưa có thì không tải gì của người thân (AC-124).
    private func follow(_ target: Follow) {
        guard plus.isPlus else { return showingPlus = true }
        switch target {
        case .view(let link): viewing = link
        case .enterCode: redeeming = true
        }
    }

    private func header(_ text: String) -> some View {
        Text(text).font(.title2.weight(.bold)).padding(.top, 8).accessibilityAddTraits(.isHeader)
    }

    private func emptyLine(_ text: String) -> some View {
        Text(text).font(.title3).foregroundStyle(Color.ink2)
    }

    private func viewerCard(_ viewer: RelativesAPI.Links.Viewer) -> some View {
        // Server không lưu email nên người xem dùng Email không có phần che bớt (Q-39).
        let tail = viewer.account_label.map { $0.filter { $0 != "·" } }
        let title = tr("Tài khoản \(viewer.provider.displayName)") + (viewer.account_label.map { " \($0)" } ?? "")
        let spoken = tr("Tài khoản \(viewer.provider.displayName)") + (tail.map { tr(", kết thúc bằng \($0)") } ?? "")
        return Card {
            Text(title).font(.title2.weight(.bold)).accessibilityLabel(spoken)
            if let date = RelativeBoard.date(viewer.linked_at) {
                Text("Liên kết ngày \(dmy(date))").font(.title3).foregroundStyle(Color.ink2)
            }
            unlinkButton(viewer.id, spoken: tr("Gỡ liên kết với \(spoken)"), message: tr("Người này sẽ không còn xem được thuốc của bạn."))
        }
    }

    private func watchingCard(_ link: RelativesAPI.Links.Watching) -> some View {
        Card {
            Text(link.name).font(.title2.weight(.bold))
            SecondaryButton(title: tr("Xem")) { follow(.view(link)) }
                .accessibilityLabel("Xem thuốc của \(link.name)")
            unlinkButton(link.id, spoken: tr("Gỡ liên kết với \(link.name)"), message: tr("Bạn sẽ không còn xem được thuốc của \(link.name)."))
        }
    }

    @ViewBuilder private func unlinkButton(_ id: String, spoken: String, message: String) -> some View {
        Button {
            unlinkFailed = nil
            unlinking = Unlink(id: id, message: message)
        } label: {
            HStack(spacing: 10) {
                if removing == id { ProgressView() }
                Text("Gỡ liên kết")
            }
            .font(.title3.weight(.semibold)).foregroundStyle(Color.danger)
            .frame(maxWidth: .infinity, minHeight: 56)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(removing != nil)
        .accessibilityLabel(spoken)
        if unlinkFailed == id { WarningLine(text: tr("Chưa gỡ được liên kết. Hãy kiểm tra kết nối rồi thử lại.")) }
    }

    private func load() async {
        failed = false
        guard let token = account.viewingToken else { return links = nil }
        do {
            let fresh = try await RelativesAPI.links(token: token)
            guard !Task.isCancelled, !stale, account.viewingToken == token else { return }
            links = fresh
        } catch {
            guard !Task.isCancelled else { return }
            (links, failed) = (nil, true)
            account.noteUnauthorized(error, token: token)
        }
    }

    private func unlink(_ id: String) async {
        guard let token = account.viewingToken else { return }
        removing = id
        defer { removing = nil }
        do {
            try await RelativesAPI.unlink(id, token: token)
            links?.viewers.removeAll { $0.id == id }
            links?.watching.removeAll { $0.id == id }
            // Lượt tải đang dở có thể còn mang liên kết vừa gỡ.
            attempt += 1
        } catch {
            unlinkFailed = id
            AccessibilityNotification.Announcement(tr("Chưa gỡ được liên kết.")).post()
            account.noteUnauthorized(error, token: token)
        }
    }
}
