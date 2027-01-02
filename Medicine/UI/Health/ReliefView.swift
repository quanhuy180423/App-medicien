import MedicineCore
import SwiftData
import SwiftUI

/// Có uống thuốc khi cần được chưa. `unknown`: không đọc được dữ liệu, không được đoán là uống được.
enum ReliefStatus {
    case known(ReliefCheck), unknown

    static func of(_ med: CareItem<ReliefMed>, service: DoseService, now: Date) -> ReliefStatus {
        (try? service.reliefTaken(med.value, id: med.id, now: now)).map { .known(.of(med.value, taken: $0, now: now)) } ?? .unknown
    }

    var canTake: Bool { if case .known(.ok) = self { true } else { false } }

    var short: String {
        switch self {
        case .known(.ok): tr("uống được")
        case .known(.tooSoon(_, let until)), .known(.limitReached(_, let until)): tr("đợi tới \(Self.time(until))")
        case .unknown: tr("chưa đọc được dữ liệu")
        }
    }

    /// Giờ, kèm ngày khi không phải hôm nay.
    static func time(_ date: Date) -> String {
        let calendar = Calendar.current
        return hmm(date) + (calendar.isDateInToday(date) ? "" : calendar.isDateInTomorrow(date) ? tr(" ngày mai") : tr(" ngày \(dmy(date))"))
    }
}

/// Thuốc chỉ uống khi có triệu chứng: cho biết đã đủ giờ và còn trong mức tối đa chưa, rồi ghi lại lần uống.
struct ReliefView: View {
    let owner: HealthOwner
    @Environment(\.modelContext) private var modelContext
    @Query private var records: [CareRecord]
    @Query private var intakes: [IntakeRecord]
    @State private var adding = false
    @State private var editing: CareItem<ReliefMed>?
    @State private var dating: CareItem<ReliefMed>?
    @State private var forcing: CareItem<ReliefMed>?
    @State private var removing: CareItem<ReliefDose>?
    @State private var failed = false

    private var service: DoseService { DoseService(context: modelContext) }

    var body: some View {
        let meds = records.care(ReliefMed.self, of: owner.who).sorted { $0.date < $1.date }
        HealthScreen(title: tr("Thuốc khi cần"), owner: owner) {
            Text("Cho thuốc chỉ uống khi đau, sốt, dị ứng. App không nhắc giờ, chỉ cho biết đã uống lại được chưa.")
                .font(.title3).foregroundStyle(Color.ink2)
            TimelineView(.everyMinute) { time in
                VStack(spacing: 16) { ForEach(meds) { card($0, now: time.date) } }
            }
            if meds.isEmpty {
                BigButton(title: tr("Thêm thuốc khi cần"), icon: "plus") { adding = true }
            } else {
                SecondaryButton(title: tr("Thêm thuốc khi cần"), icon: "plus") { adding = true }
            }
            history
        }
        .sheet(isPresented: $adding) { ReliefEditSheet(item: nil, left: nil, owner: owner) }
        .sheet(item: $editing) { ReliefEditSheet(item: $0, left: left($0), owner: owner) }
        .sheet(item: $dating) { med in
            ExpirySheet(current: records.expiries[med.id]) { service.saveExpiry($0, of: med.id) }
        }
        .alert("Chưa tới lúc uống lại", isPresented: Binding(get: { forcing != nil }, set: { if !$0 { forcing = nil } }), presenting: forcing) { med in
            Button(owner.person.map { "\($0) đã uống rồi, ghi lại" } ?? "Tôi đã uống rồi, ghi lại", role: .destructive) { record(med) }
            Button("Quay lại", role: .cancel) {}
        } message: { _ in
            Text("Nếu CHƯA uống thì đừng uống. Nếu đã lỡ uống, hãy ghi lại để app tính đúng, và gọi bác sĩ hoặc nhà thuốc khi uống quá liều.")
        }
        .confirmationDialog("Xoá lần uống này?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
                            titleVisibility: .visible, presenting: removing) { dose in
            Button("Xoá lần uống", role: .destructive) { service.deleteCare(dose.record) }
        } message: { _ in Text("Chỉ xoá khi bạn ghi nhầm. Xoá rồi app sẽ không tính lần này nữa.") }
        .alert("Chưa lưu được", isPresented: $failed) { Button("Đóng", role: .cancel) {} } message: {
            Text("Lần uống này chưa được ghi lại. Hãy thử lại, đừng uống thêm.")
        }
    }

    private func card(_ med: CareItem<ReliefMed>, now: Date) -> some View {
        let status = ReliefStatus.of(med, service: service, now: now)
        let left = left(med), day = records.expiries[med.id]
        let notice = day.flatMap { ExpiryNotice($0, today: DayStamp(now, calendar: .current)) }, expired = notice?.expired == true
        let clash = service.inflammatoryClash(med.value.name, of: owner.who)
        let allergy = records.card(of: owner.who)?.allergyWarning(for: med.value.name, of: owner.who)
        return Card(tint: status.canTake && !expired && allergy == nil && clash == nil ? .white : .dangerBg) {
            Text(med.value.name).font(.title.weight(.bold))
            if let allergy { stop(allergy) }
            if let clash { stop(clash) }
            if let notice { ExpiryLabel(notice: notice) }
            switch status {
            case .known(.ok) where allergy != nil || clash != nil: EmptyView()
            case .known(.ok) where expired:
                Text("Đã đủ giờ uống lại, nhưng chỉ uống từ hộp còn hạn.").font(.title3.weight(.semibold))
            case .known(.ok(let left)):
                Label("Uống được", systemImage: "checkmark.circle").font(.title2.weight(.bold)).foregroundStyle(Color.okGreen)
                Text("Còn \(left) lần trong 24 giờ này.").font(.title3).foregroundStyle(Color.ink2)
            case .known(.tooSoon(let last, let until)):
                stop(tr("Chưa uống được, đợi tới \(ReliefStatus.time(until))"))
                Text("Vừa uống lúc \(ReliefStatus.time(last)).").font(.title3)
            case .known(.limitReached(let count, let until)):
                stop(tr("Đã đủ mức tối đa, đợi tới \(ReliefStatus.time(until))"))
                Text("Đã uống \(count) lần trong 24 giờ qua. Vẫn khó chịu thì hãy hỏi bác sĩ.").font(.title3)
            case .unknown:
                stop(tr("Chưa đọc được dữ liệu, đừng uống vội"))
                Text("Hãy đóng app rồi mở lại.").font(.title3)
            }
            Text(med.value.ruleText).font(.title3).foregroundStyle(Color.ink2)
            if let left {
                Label(left == 0 ? "Đã hết thuốc, nhớ mua thêm" : left < med.value.pills * 3 ? "Còn \(left) viên, sắp hết" : "Còn \(left) viên", systemImage: "pills")
                    .font(.title3.weight(.semibold)).foregroundStyle(left < med.value.pills * 3 ? Color.lowInk : Color.ink2)
            }
            if let day { Text("Hạn dùng đến hết ngày \(day.dmy)").font(.title3).foregroundStyle(Color.ink2) }
            if status.canTake {
                SecondaryButton(title: tr("Ghi đã uống \(med.value.pills) viên"), icon: "checkmark") {
                    // Xét lại lúc chạm: bấm đúp hay ghi từ nơi khác không được thành hai lần.
                    if ReliefStatus.of(med, service: service, now: .now).canTake { record(med) } else { forcing = med }
                }
            } else {
                LinkButton(title: owner.person.map { tr("\($0) đã lỡ uống") } ?? tr("Tôi đã lỡ uống")) { forcing = med }
            }
            LinkButton(title: day == nil ? tr("Ghi hạn dùng") : tr("Đổi hạn dùng")) { dating = med }
            LinkButton(title: tr("Sửa thuốc này")) { editing = med }
        }
    }

    private func left(_ med: CareItem<ReliefMed>) -> Int? {
        med.value.left(after: records.care(ReliefDose.self).filter { $0.value.medID == med.id }.map { ($0.date, $0.value.pills) })
    }

    private func stop(_ text: String) -> some View {
        Label(text, systemImage: "hand.raised.fill").font(.title2.weight(.bold)).foregroundStyle(Color.danger)
    }

    private func record(_ med: CareItem<ReliefMed>) {
        failed = !service.saveCare(ReliefDose(medID: med.id, name: med.value.name, pills: med.value.pills, person: owner.person))
    }

    @ViewBuilder private var history: some View {
        let doses = records.care(ReliefDose.self, of: owner.who).prefix(20)
        if !doses.isEmpty {
            Card {
                Text("Các lần đã uống").font(.title2.weight(.bold))
                ForEach(doses) { dose in
                    Divider().overlay(Color.divider)
                    AdaptiveRow(alignment: .leading) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(dose.value.name), \(dose.value.pills) viên").font(.title3.weight(.semibold))
                            Text(whenText(dose.date)).font(.title3).foregroundStyle(Color.ink2)
                        }
                        Spacer(minLength: 0)
                        Button("Xoá") { removing = dose }
                            .font(.title3.weight(.semibold)).foregroundStyle(Color.danger).frame(minWidth: 56, minHeight: 56)
                            .accessibilityLabel("Xoá lần uống \(dose.value.name) \(whenText(dose.date))")
                    }
                }
            }
        }
    }
}

private struct ReliefEditSheet: View {
    let item: CareItem<ReliefMed>?
    let owner: HealthOwner
    /// Số viên còn lại lúc mở, để biết người dùng có sửa ô số viên không. State: liều đồng bộ về giữa chừng không được đổi số này.
    @State private var left: Int?
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var pills: Int
    @State private var hours: Int
    @State private var maxPerDay: Int
    @State private var stock: String
    @State private var confirmDelete = false

    init(item: CareItem<ReliefMed>?, left: Int?, owner: HealthOwner) {
        self.owner = owner
        self.item = item
        _left = State(initialValue: left)
        _stock = State(initialValue: left.map(String.init) ?? "")
        _name = State(initialValue: item?.value.name ?? "")
        _pills = State(initialValue: item?.value.pills ?? 1)
        _hours = State(initialValue: item?.value.minHours ?? 6)
        _maxPerDay = State(initialValue: item?.value.maxPerDay ?? 3)
    }

    /// Bỏ trống là không theo dõi; giữ nguyên số thì giữ mốc đếm cũ, đổi số là vừa đếm lại.
    private var counted: (stock: Int?, at: Date?) {
        let typed = Int(stock.trimmingCharacters(in: .whitespaces))
        return typed == left ? (item?.value.stock, item?.value.stockAt) : (typed, typed == nil ? nil : .now)
    }
    private var problem: String? {
        if trimmed.isEmpty { return tr("Hãy ghi tên thuốc.") }
        let text = stock.trimmingCharacters(in: .whitespaces)
        return text.isEmpty || Int(text).map((0...999).contains) == true ? nil : tr("Hãy xem lại số viên đang có.")
    }

    private var trimmed: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        HealthSheet(title: owner.title(item == nil ? tr("Thuốc khi cần") : tr("Sửa thuốc")), problem: problem, save: {
            DoseService(context: modelContext).saveCare(ReliefMed(name: trimmed, pills: pills, minHours: hours, maxPerDay: maxPerDay,
                                                                  stock: counted.stock, stockAt: counted.at, person: owner.person),
                                                        at: item?.date ?? .now, id: item?.id ?? UUID())
        }) {
            LabeledField(label: tr("Tên thuốc"), example: tr("Ví dụ: Paracetamol 500mg"), text: $name)
            MedicineWarnings(name: name, person: owner.person, editing: item?.id)
            NumberStepper(label: tr("Mỗi lần uống"), text: { tr("\($0) viên") }, range: 1...6, value: $pills)
            NumberStepper(label: tr("Hai lần cách nhau ít nhất"), text: { tr("\($0) giờ") }, range: 1...ReliefMed.maxGapHours, value: $hours)
            NumberStepper(label: tr("Tối đa trong 24 giờ"), text: { tr("\($0) lần") }, range: 1...12, value: $maxPerDay)
            LabeledField(label: tr("Số viên đang có, có thể bỏ trống"), example: tr("Ví dụ: 20"), text: $stock, keyboard: .numberPad)
            Label("Chép liều, khoảng cách và mức tối đa từ toa hoặc vỏ hộp. Không chắc thì hỏi bác sĩ hoặc nhà thuốc. Nhiều thuốc cảm cũng có paracetamol, uống chung dễ quá liều.",
                  systemImage: "info.circle")
                .font(.title3).foregroundStyle(Color.lowInk).padding(14).frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.lowBg, in: RoundedRectangle(cornerRadius: 18))
            if let item {
                SecondaryButton(title: tr("Xoá thuốc này"), color: .danger, icon: "trash") { confirmDelete = true }
                    .confirmationDialog("Xoá \(item.value.name)?", isPresented: $confirmDelete, titleVisibility: .visible) {
                        Button("Xoá thuốc", role: .destructive) {
                            DoseService(context: modelContext).deleteCare(item.record)
                            dismiss()
                        }
                    } message: { Text("Các lần đã uống vẫn được giữ.") }
            }
        }
    }
}
