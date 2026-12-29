import MedicineCore
import SwiftData
import SwiftUI

/// Bảng cữ của một ngày (Hôm nay, Lịch sử): nhãn ngắn; chạm dòng đã uống, uống thiếu hoặc bỏ qua để mở hộp "Bấm nhầm".
struct DoseTable: View {
    let snap: Snapshot
    let keys: [DoseKey]
    let now: Date
    let meds: [Medication]
    /// Lịch sử: cữ uống đủ mà có thuốc uống trễ đọc "Uống trễ H:mm".
    var showLate = false
    /// Lịch sử: cữ có thuốc bị ghi uống từ hai lần (AC-36) liệt kê đủ giờ, vì dòng cữ chỉ hiện giờ muộn nhất.
    var showDuplicates = false

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(keys.enumerated()), id: \.element) { i, key in
                if i > 0 { Divider().overlay(Color.divider).padding(.leading, 16) }
                let intakes = snap.intakes(at: key)
                let takenIDs = Set(intakes.map(\.medID))
                DoseRow(key: key, status: snap.status(of: key, now: now),
                        retrying: snap.ringNumber(of: key, now: now) >= 2,
                        late: showLate && intakes.contains(where: snap.isLate),
                        open: now < key.cutoff(times: snap.times, calendar: snap.calendar),
                        taken: meds.filter { takenIDs.contains($0.id) }.map { (id: $0.id, name: $0.shownName) })
                if showDuplicates {
                    ForEach(DuplicateDose.find(intakes), id: \.id) { dose in
                        let name = meds.first { $0.id == dose.medID }?.shownName ?? "Thuốc"
                        Label("\(name): đã ghi uống \(dose.clockText(calendar: snap.calendar))", systemImage: "exclamationmark.triangle.fill")
                            .font(.title3.weight(.semibold)).foregroundStyle(Color.danger)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 16).padding(.bottom, 12)
                    }
                }
            }
        }
        .background(.white, in: RoundedRectangle(cornerRadius: 20))
    }
}

private struct DoseRow: View {
    let key: DoseKey
    let status: DoseStatus?
    let retrying: Bool
    let late: Bool
    /// Cữ còn mở (chưa tới cutoff): chỉ khi đó mới được "Uống nốt", cữ đã đóng chỉ huỷ ghi nhận.
    let open: Bool
    /// Thuốc đã ghi nhận ở cữ: ID → tên.
    let taken: [(id: UUID, name: String)]

    @Environment(\.modelContext) private var modelContext
    @Environment(AppRouter.self) private var router
    @State private var asking = false

    var body: some View {
        let row = AdaptiveRow(alignment: .leading) {
            Text(key.slot.title).font(.title2.weight(.semibold))
            Spacer(minLength: 0)
            if let status { StatusLabel(status: status, slot: key.slot, short: true, retrying: retrying, late: late) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .contentShape(Rectangle())
        switch status {
        case .taken, .partial, .skipped:
            Button { asking = true } label: { row }
                .buttonStyle(.plain)
                .confirmationDialog(title, isPresented: $asking, titleVisibility: .visible) { actions } message: { Text(message) }
        default: row
        }
    }

    private var service: DoseService { DoseService(context: modelContext) }
    private var slot: String { key.slot.title.lowercased() }

    private var title: String {
        switch status {
        case .skipped: "Cữ này đã bỏ qua"
        case .partial(let n, let of): "Cữ này mới uống \(n) trên \(of) loại"
        default: "Cữ này đã uống rồi"
        }
    }

    private var message: String {
        switch status {
        case .skipped: "Huỷ ghi nhận bỏ qua cữ \(slot)."
        case .partial: open ? "Uống nốt các thuốc còn lại, hoặc huỷ ghi nhận một thuốc đã bấm nhầm." : "Huỷ ghi nhận một thuốc đã bấm nhầm."
        default: "Xoá ghi nhận cữ \(slot) và trả lại số viên."
        }
    }

    /// Ruling W: cữ uống thiếu không có nút huỷ cả cữ, chỉ huỷ từng thuốc đã ghi.
    @ViewBuilder
    private var actions: some View {
        switch status {
        case .skipped:
            Button("Bấm nhầm, chưa bỏ qua", role: .destructive) { service.unskip(key) }
        case .partial:
            if open { Button("Uống nốt") { router.presentedDose = key } }
            ForEach(taken, id: \.id) { med in
                Button("Bấm nhầm: \(med.name) chưa uống", role: .destructive) { service.undo(key, medIDs: [med.id]) }
            }
        default:
            Button("Bấm nhầm, chưa uống", role: .destructive) { service.undo(key) }
        }
    }
}
