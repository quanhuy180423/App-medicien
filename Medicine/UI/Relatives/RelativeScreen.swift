import MedicineCore
import SwiftUI

/// Màn chỉ xem một người thân (AC-114..117). Không ghi gì, không đụng kho, báo thức hay đồng bộ của máy này (AC-119).
/// Không dùng `DoseTable`, `StatusLabel`, `hmm()`, `dmy()`: chúng theo lịch, giờ cữ của máy này và có chữ "Bỏ lỡ".
struct RelativeScreen: View {
    let link: RelativesAPI.Links.Watching
    @Environment(AccountStore.self) private var account
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dismiss) private var dismiss
    private let plus = PlusStore.shared
    @State private var phase = Phase.loading
    /// Đổi giá trị là tải lại. Chỉ tải khi mở màn, trở lại foreground hoặc bấm "Tải lại" (AC-117).
    @State private var attempt = 0
    @State private var stale = false

    private enum Phase {
        case loading, failed, unlinked, noData
        case ready(RelativeBoard)
    }

    private struct LoadKey: Equatable { let attempt: Int; let mode: AccountMode }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if account.viewingToken == nil {
                    Card { RelativesLoginPrompt(text: tr("Hãy đăng nhập để xem thuốc của người thân.")) }
                } else {
                    content
                }
            }
            .padding(16)
        }
        .background(Color.bg)
        .navigationTitle(link.name)
        .textBackButton(tr("Người thân"))
        .task(id: LoadKey(attempt: attempt, mode: account.mode)) { await load() }
        .onChange(of: account.mode) { phase = .loading }
        // Plus hết hạn lúc đang xem: xoá dữ liệu, về danh sách.
        .onChange(of: plus.isPlus, initial: true) { _, isPlus in
            if !isPlus { phase = .loading; dismiss() }
        }
        .onChange(of: scenePhase) { _, scene in
            // Xoá ngay khi vào nền: không để lại trong ảnh đa nhiệm, quay lại không thấy dữ liệu cũ.
            if scene == .background { (phase, stale) = (.loading, true) }
            if scene == .active && stale { stale = false; attempt += 1 }
        }
    }

    @ViewBuilder private var content: some View {
        switch phase {
        case .loading:
            LoadingLine()
            SecondaryButton(title: tr("Tải lại")) {}.disabled(true).opacity(0.4)
        case .failed:
            WarningLine(text: relativesLoadFailed)
            reloadButton
        case .unlinked:
            Text("Liên kết đã được gỡ.").font(.title2.weight(.bold))
        case .noData:
            readOnlyLabel
            Text("Chưa có dữ liệu từ máy người thân.").font(.title2.weight(.bold))
            reloadButton
        case .ready(let board):
            loaded(board)
        }
    }

    private var readOnlyLabel: some View {
        Label("Chỉ xem", systemImage: "lock.fill").font(.title3.weight(.bold)).foregroundStyle(Color.ink2)
    }

    private var reloadButton: some View {
        SecondaryButton(title: tr("Tải lại")) {
            phase = .loading
            attempt += 1
        }
    }

    @ViewBuilder private func loaded(_ board: RelativeBoard) -> some View {
        readOnlyLabel
        Text("Cập nhật lúc \(board.stamp(board.syncedAt))").font(.title2.weight(.bold))
        reloadButton
        ForEach(board.duplicates, id: \.self) { message in
            Card(tint: .dangerBg) {
                WarningLine(text: message).accessibilityLabel("Cảnh báo: \(message)")
            }
        }
        header(tr("Hôm nay"))
        if board.today.isEmpty { Text("Không có cữ thuốc nào.").font(.title3).foregroundStyle(Color.ink2) }
        ForEach(board.today) { dose in
            Card {
                Text("\(dose.key.slot.title) · \(clockHHmm(dose.start, calendar: board.calendar))").font(.title2.weight(.bold))
                if dose.people.isEmpty { statusRows(dose.status, board); medNames(dose.medNames) }
                ForEach(dose.people) { share in
                    personLabel(share.who)
                    statusRows(share.status, board)
                    medNames(share.medNames)
                }
            }
            .accessibilityElement(children: .combine)
        }
        header(tr("Thuốc sắp hết: \(board.lowStock.count)"))
        if board.lowStock.isEmpty {
            Text("Không có thuốc sắp hết.").font(.title3).foregroundStyle(Color.ink2)
        } else {
            Card {
                ForEach(board.lowStock) { item in
                    Label(item.text, systemImage: "exclamationmark.triangle.fill")
                        .font(.title3.weight(.bold)).foregroundStyle(Color.waitAmber)
                }
            }
        }
        header(tr("7 ngày gần nhất"))
        ForEach(board.past) { day in
            Card {
                Text(weekdayDayText(day.day, calendar: board.calendar)).font(.title2.weight(.bold)).accessibilityAddTraits(.isHeader)
                ForEach(day.doses) { dose in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(dose.key.slot.title).font(.title3.weight(.semibold))
                        if dose.people.isEmpty { statusRows(dose.status, board) }
                        ForEach(dose.people) { share in
                            personLabel(share.who)
                            statusRows(share.status, board)
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    private func medNames(_ names: [String]) -> some View {
        ForEach(Array(names.enumerated()), id: \.offset) { _, name in Text(name).font(.title3) }
    }

    /// Chủ máy thì gọi theo tên người xem đã đặt ("Mẹ").
    private func personLabel(_ who: String) -> some View {
        Label(who.isEmpty ? link.name : who, systemImage: "person.fill").font(.title3.weight(.bold)).foregroundStyle(Color.accent).padding(.top, 4)
    }

    private func header(_ text: String) -> some View {
        Text(text).font(.title2.weight(.bold)).padding(.top, 8).accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder private func statusRows(_ status: RelativeStatus, _ board: RelativeBoard) -> some View {
        let (icon, color): (String, Color) = switch status {
        case .taken: ("checkmark.circle", .okGreen)
        case .partial: ("circle.lefthalf.filled", .waitAmber)
        case .skipped: ("xmark.circle", .ink2)
        case .upcoming: ("circle", .ink2)
        case .notRecorded: ("clock", .waitAmber)
        case .noNews: ("questionmark.circle", .waitAmber)
        }
        Label(board.text(status), systemImage: icon).font(.title3.weight(.bold)).foregroundStyle(color)
        if status.needsAsking {
            Text(RelativeStatus.askFirst).font(.title3.weight(.semibold)).foregroundStyle(Color.waitAmber)
        }
    }

    private func load() async {
        phase = .loading
        guard plus.isPlus, let token = account.viewingToken else { return }
        do {
            let data = try await RelativesAPI.data(linkID: link.id, token: token)
            guard !Task.isCancelled, !stale, plus.isPlus, account.viewingToken == token else { return }
            phase = RelativeBoard(data).map(Phase.ready) ?? .noData
        } catch {
            guard !Task.isCancelled else { return }
            if case AccountAPI.Failure.status(404, _, _) = error {
                phase = .unlinked
            } else {
                phase = .failed
                account.noteUnauthorized(error, token: token)
            }
        }
    }
}
