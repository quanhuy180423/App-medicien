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
                let people = snap.people(at: key, now: now)
                let takenIDs = Set(intakes.map(\.medID))
                DoseRow(key: key, status: snap.status(of: key, now: now),
                        retrying: snap.ringNumber(of: key, now: now) >= 2,
                        late: showLate && intakes.contains(where: snap.isLate),
                        open: now < key.cutoff(times: snap.times, calendar: snap.calendar),
                        taken: meds.filter { takenIDs.contains($0.id) }.map { (id: $0.id, name: $0.taggedName, who: $0.person ?? "") },
                        people: people.count < 2 ? [] : people.map { ($0, snap.of($0).status(of: key, now: now)) })
                if showDuplicates {
                    ForEach(DuplicateDose.find(intakes), id: \.id) { dose in
                        let name = meds.first { $0.id == dose.medID }?.taggedName ?? tr("Thuốc")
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
    /// Thuốc đã ghi nhận ở cữ: ID, tên, của ai.
    let taken: [(id: UUID, name: String, who: String)]
    /// Cữ có thuốc của nhiều người: trạng thái từng người.
    let people: [(who: String, status: DoseStatus?)]

    @Environment(\.modelContext) private var modelContext
    @Environment(AppRouter.self) private var router
    @State private var asking = false

    var body: some View {
        let row = VStack(alignment: .leading, spacing: 8) {
            AdaptiveRow(alignment: .leading) {
                Text(key.slot.title).font(.title2.weight(.semibold))
                Spacer(minLength: 0)
                if let status { StatusLabel(status: status, slot: key.slot, short: true, retrying: retrying, late: late) }
            }
            if opens { Text("Bấm để ghi uống").font(.title3.weight(.semibold)).foregroundStyle(Color.accent) }
            ForEach(people, id: \.who) { person in
                AdaptiveRow(alignment: .leading) {
                    Text(People.label(person.who)).font(.title3).foregroundStyle(Color.ink2)
                    Spacer(minLength: 0)
                    if let status = person.status { StatusLabel(status: status, slot: key.slot, short: true) }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .contentShape(Rectangle())
        switch status {
        case .taken, .partial, .skipped:
            Button { asking = true } label: { row }
                .buttonStyle(.plain)
                .confirmationDialog(title, isPresented: $asking, titleVisibility: .visible) { actions } message: { Text(message) }
        // Hôm nay chỉ mở sẵn một cữ: hai cữ cùng chờ thì đây là đường duy nhất để ghi cữ còn lại.
        case .due, .snoozed:
            Button { router.presentedDose = key } label: { row }.buttonStyle(.plain).accessibilityHint("Mở màn uống thuốc")
        default: row
        }
    }

    private var opens: Bool {
        switch status { case .due, .snoozed: true; default: false }
    }
    private var service: DoseService { DoseService(context: modelContext) }
    private var slot: String { key.slot.title.lowercased() }

    private var title: String {
        switch status {
        case .skipped: tr("Cữ này đã bỏ qua")
        case .partial(let n, let of): tr("Cữ này mới uống \(n) trên \(of) loại")
        default: tr("Cữ này đã uống rồi")
        }
    }

    private var message: String {
        switch status {
        case .skipped: tr("Huỷ ghi nhận bỏ qua cữ \(slot).")
        case .partial: open ? tr("Uống nốt các thuốc còn lại, hoặc huỷ ghi nhận một thuốc đã bấm nhầm.") : tr("Huỷ ghi nhận một thuốc đã bấm nhầm.")
        // Kể tên thuốc (kèm của ai): người vừa uống viên cuối không còn ở dòng này, đừng để tưởng đang xoá liều của họ.
        default: people.isEmpty ? tr("Xoá ghi nhận cữ \(slot) và trả lại số viên: \(taken.map(\.name).joined(separator: ", ")).")
            : tr("Ai bị ghi nhầm? Chỉ xoá ghi nhận cữ \(slot) của người đó và trả lại số viên.")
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
        // Cữ của nhiều người: huỷ cả cữ là người đã uống thật cũng thành chưa uống, rồi uống lần nữa.
        case _ where !people.isEmpty:
            ForEach(people, id: \.who) { person in
                Button("Bấm nhầm: \(People.label(person.who)) chưa uống", role: .destructive) {
                    service.undo(key, medIDs: taken.filter { $0.who == person.who }.map(\.id))
                }
            }
        default:
            Button("Bấm nhầm, chưa uống", role: .destructive) {
                // Chỉ thuốc đang hiện ở dòng này: cữ có thể còn liều của người khác mà đợt của họ vừa đóng nên không hiện.
                service.undo(key, medIDs: taken.map(\.id))
            }
        }
    }
}
