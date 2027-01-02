import MedicineCore
import SwiftData
import SwiftUI

/// Danh sách mua thuốc: mỗi thuốc cần thêm bao nhiêu viên, gửi cho người mua hộ qua Zalo, tin nhắn.
struct ShoppingListView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @State private var days = 30
    /// Thuốc người dùng đã đổi ý: thuốc đang dùng mặc định "Có mua", thuốc đã hết sạch mặc định "Không mua".
    @State private var toggled: Set<UUID> = []

    private struct Row {
        let med: Medication
        let item: RefillItem
        /// Đã hết sạch nên app dừng nhắc: có thể là thuốc uống lâu dài, cũng có thể là đợt ngắn đã xong.
        let ranOut: Bool
    }

    private func isOn(_ row: Row) -> Bool { toggled.contains(row.med.id) == row.ranOut }

    var body: some View {
        let rows = try? rows(now: .now)
        let using = (rows ?? []).filter { !$0.ranOut }, ranOut = (rows ?? []).filter(\.ranOut)
        let chosen = (rows ?? []).filter(isOn)
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("Danh sách mua thuốc").font(.largeTitle.weight(.bold)).padding(.top, 24)
                Text("Mua đủ uống bao lâu?").font(.title2.weight(.bold))
                CapsuleChoice(options: [(tr("2 tuần"), 14), (tr("1 tháng"), 30), (tr("3 tháng"), 90)], selection: $days)
                if rows == nil {
                    Label("Chưa đọc được dữ liệu. Hãy đóng app rồi mở lại.", systemImage: "exclamationmark.triangle.fill")
                        .font(.title2.weight(.bold)).foregroundStyle(Color.danger)
                } else if using.isEmpty {
                    Text("Thuốc đang uống theo lịch chưa cần mua thêm. Nhóm dùng lại theo đợt chỉ tính đủ hết đợt.").font(.title3)
                } else {
                    Text("Bấm vào thuốc để bỏ ra hoặc thêm lại. Nhớ bỏ ra thuốc bác sĩ chỉ cho uống một đợt ngắn.").font(.title3).foregroundStyle(Color.ink2)
                    ForEach(using, id: \.med.id) { row($0) }
                }
                if !ranOut.isEmpty {
                    Text("Đã uống hết").font(.title2.weight(.bold))
                    Text("Thuốc uống lâu dài thì bấm vào để mua tiếp. Mua về, bấm \"Đã mua thêm\" ở màn Hôm nay để app nhắc lại.").font(.title3).foregroundStyle(Color.ink2)
                    ForEach(ranOut, id: \.med.id) { row($0) }
                }
                if !chosen.isEmpty {
                    ShareLink(item: RefillItem.text(chosen.map(\.item), days: days)) {
                        Label("Gửi danh sách", systemImage: "square.and.arrow.up").font(.title2.weight(.bold)).foregroundStyle(.white)
                            .frame(maxWidth: .infinity, minHeight: 68).background(Color.accent, in: Capsule()).contentShape(Capsule())
                    }
                }
                LinkButton(title: tr("Đóng")) { dismiss() }
            }
            .padding(.horizontal, 16)
        }
        .background(Color.bg)
        .foregroundStyle(Color.ink)
        .preferredColorScheme(.light)
    }

    /// Thuốc còn thiếu, hết sớm nhất trước. Đợt "Dùng lại" đã có đúng số viên của đợt nên không cần mua thêm.
    private func rows(now: Date) throws -> [Row] {
        let service = DoseService(context: modelContext)
        let exact = service.refillFreeMedIDs(), meds = try modelContext.fetch(FetchDescriptor<Medication>())
        let open = try service.loadSnapshot(), all = try service.loadSnapshot(meds: meds)
        func row(_ plan: MedPlan, ranOut: Bool) -> Row? {
            let buy = all.pillsToBuy(plan, days: days, now: now)
            guard buy > 0, let med = meds.first(where: { $0.id == plan.id }) else { return nil }
            let unnamed = (med.name ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            return Row(med: med, item: RefillItem(name: med.taggedName + (unnamed ? tr(" (chưa ghi tên, hỏi lại trước khi mua)") : ""),
                                                  buy: buy, left: max(0, all.remaining(plan))), ranOut: ranOut)
        }
        let finished = Set(try service.ranOut(within: 30, now: now).map(\.id))
        return open.meds.filter { !exact.contains($0.id) }.sorted { open.daysCovered($0, now: now) < open.daysCovered($1, now: now) }
            .compactMap { row($0, ranOut: false) }
            // Bỏ cữ kết thúc của đợt đã đóng để tính như uống tiếp.
            + all.meds.filter { finished.contains($0.id) }.compactMap { var plan = $0; plan.endKey = nil; return row(plan, ranOut: true) }
    }

    private func row(_ row: Row) -> some View {
        let on = isOn(row), med = row.med, item = row.item
        return Button { toggled.formSymmetricDifference([med.id]) } label: {
            Card {
                AdaptiveRow(alignment: .leading, spacing: 14) {
                    MedPhoto(data: med.photo, label: med.shownName, compact: true).frame(width: 64, height: 64)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(item.name).font(.title3.weight(.bold))
                        Text("Mua \(item.buy) viên").font(.title2.weight(.bold)).foregroundStyle(Color.accent)
                        Text("Ở nhà còn \(item.left) viên").font(.title3).foregroundStyle(Color.ink2)
                    }
                    Spacer(minLength: 0)
                }
                Label(on ? "Có mua" : "Không mua", systemImage: on ? "checkmark.circle.fill" : "circle")
                    .font(.title3.weight(.semibold)).foregroundStyle(on ? Color.okGreen : Color.ink2)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(item.name), mua \(item.buy) viên, ở nhà còn \(item.left) viên")
        .accessibilityValue(on ? "Có mua" : "Không mua")
        .accessibilityAddTraits(.isButton)
    }
}
