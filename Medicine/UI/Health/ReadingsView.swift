import Charts
import MedicineCore
import SwiftData
import SwiftUI

/// Sổ sức khoẻ: ghi số đo, xem biểu đồ 30 ngày và các lần đo. Chỉ ghi lại, không chẩn đoán.
struct ReadingsView: View {
    let owner: HealthOwner
    @Environment(\.modelContext) private var modelContext
    @Environment(\.openURL) private var openURL
    @Query private var records: [CareRecord]
    @AppStorage("glucoseMmol") private var mmol = false
    @State private var kind = HealthReading.Kind.pressure
    @State private var adding = false
    @State private var advice: String?
    @State private var removing: CareItem<HealthReading>?
    @State private var importing = false
    /// Kết quả lần lấy số từ Apple Health.
    @State private var importNote: String?
    /// Nút lấy số nằm dưới xa, thẻ khuyên trên đầu màn không thấy được: bật thêm hộp thoại.
    @State private var alerting = false

    var body: some View {
        let all = records.care(HealthReading.self, of: owner.who).filter { $0.value.kind == kind }
        HealthScreen(title: tr("Sổ sức khoẻ"), owner: owner) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
                ForEach(HealthReading.Kind.allCases, id: \.self) { k in
                    Button { (kind, advice) = (k, nil) } label: {
                        Text(k.title).font(.title3.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7).padding(.horizontal, 8)
                            .frame(maxWidth: .infinity, minHeight: 56).chip(on: kind == k, ink: .accent)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(kind == k ? .isSelected : [])
                }
            }
            if let advice { urgentCard(advice) }
            BigButton(title: kind == .symptom ? tr("Ghi triệu chứng") : tr("Ghi số đo mới"), icon: "plus") { adding = true }
            if kind == .pressure { pressureCard(all) }
            if kind != .symptom { chart(all) }
            // Apple Health trên máy này là số đo của chủ máy, không lấy vào sổ người khác.
            if kind != .symptom, owner.person == nil, HealthImport.isAvailable { importCard }
            list(all)
        }
        .alert("Số đo vừa lấy đang ở mức nguy hiểm", isPresented: $alerting, presenting: advice) { _ in
            Button("Gọi \(Emergency.number)") { openURL(URL(string: "tel:\(Emergency.number)")!) }
            Button("Đã hiểu", role: .cancel) {}
        } message: { Text($0) }
        .sheet(isPresented: $adding) { ReadingSheet(kind: kind, owner: owner) { advice = $0.urgentAdvice } }
        .confirmationDialog("Xoá lần ghi này?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
                            titleVisibility: .visible, presenting: removing) { item in
            Button("Xoá", role: .destructive) { DoseService(context: modelContext).deleteCare(item.record) }
        }
    }

    private var importCard: some View {
        Card {
            Text("Máy đo có nối với iPhone?").font(.title2.weight(.bold))
            Text("Lấy huyết áp, đường huyết, cân nặng 30 ngày qua từ Apple Health, khỏi gõ tay. Số lấy về được lưu và đồng bộ như số bạn tự ghi.")
                .font(.title3).foregroundStyle(Color.ink2)
            if let importNote { Text(importNote).font(.title3.weight(.semibold)) }
            SecondaryButton(title: importing ? tr("Đang lấy...") : tr("Lấy từ Apple Health"), icon: "heart") {
                importing = true
                Task {
                    await importReadings()
                    importing = false
                }
            }
            .disabled(importing)
        }
    }

    private func importReadings() async {
        do {
            guard let saved = try await HealthImport.run(into: DoseService(context: modelContext)) else {
                importNote = tr("Chưa lưu được. Hãy thử lại.")
                return
            }
            var lines = [saved.count == 0 ? tr("Không có số đo mới.") : tr("Đã lấy \(saved.count) số đo.")]
            // iOS 26.5 bỏ sót dòng Huyết áp trong bảng xin quyền, và không cho app biết đã được phép hay chưa: chưa từng đọc được thì chỉ chỗ bật tay.
            if !HealthImport.hasReadPressure {
                lines.append(tr("Chưa đọc được huyết áp từ Apple Health. Nếu máy đo đã ghi vào đó, hãy mở Cài đặt của iPhone, vào Quyền riêng tư & Bảo mật, Sức khoẻ, DoseOnce, bật Huyết áp rồi lấy lại."))
            }
            importNote = lines.joined(separator: " ")
            // Số nguy hiểm vừa đo xong thì khuyên như khi tự ghi; số cũ hơn chỉ nằm trong sổ.
            if let first = saved.urgent.first {
                kind = first.kind
                advice = saved.urgent.compactMap(\.urgentAdvice).joined(separator: "\n\n")
                alerting = true
            }
        } catch {
            DoseService.log("health import failed", error)
            importNote = tr("Chưa đọc được Apple Health. Hãy thử lại.")
        }
    }

    private func urgentCard(_ text: String) -> some View {
        Card(tint: .dangerBg) {
            Label(text, systemImage: "exclamationmark.triangle.fill").font(.title3.weight(.bold)).foregroundStyle(Color.danger)
            SecondaryButton(title: tr("Gọi \(Emergency.number)"), color: .danger, icon: "phone.fill") { openURL(URL(string: "tel:\(Emergency.number)")!) }
            LinkButton(title: tr("Đã hiểu")) { advice = nil }
        }
    }

    @ViewBuilder private func pressureCard(_ all: [CareItem<HealthReading>]) -> some View {
        if let avg = PressureAverage(all.map { ($0.date, $0.value) }, days: 7, now: .now, calendar: .current) {
            Card {
                Text("Trung bình 7 ngày").font(.title3).foregroundStyle(Color.ink2)
                Text(avg.text).font(.largeTitle.weight(.bold))
                Text("\(avg.count) lần đo").font(.title3).foregroundStyle(Color.ink2)
                Text(PressureAverage.reference).font(.title3).foregroundStyle(Color.ink2)
            }
        }
        Text("Cách đo: ngồi nghỉ 5 phút, đo sáng và tối, mỗi lần đo 2 lượt cách nhau 1 đến 2 phút.").font(.title3).foregroundStyle(Color.ink2)
    }

    private func shown(_ v: Double) -> Double { kind == .glucose && mmol ? v / HealthReading.mgPerMmol : v }

    @ViewBuilder private func chart(_ all: [CareItem<HealthReading>]) -> some View {
        let from = Calendar.current.date(byAdding: .day, value: -30, to: .now)!
        let recent = all.filter { $0.date >= from }
        if recent.count >= 2 {
            Card {
                Text("30 ngày qua").font(.title2.weight(.bold))
                Chart(recent) { item in
                    let top = kind == .pressure ? tr("Số trên") : kind.title
                    LineMark(x: .value("Ngày", item.date), y: .value(top, shown(item.value.value)), series: .value("Loại", top))
                        .foregroundStyle(Color.accent)
                    PointMark(x: .value("Ngày", item.date), y: .value(top, shown(item.value.value))).foregroundStyle(Color.accent)
                    if let low = item.value.low {
                        LineMark(x: .value("Ngày", item.date), y: .value("Số dưới", low), series: .value("Loại", tr("Số dưới")))
                            .foregroundStyle(Color.waitAmber).lineStyle(StrokeStyle(lineWidth: 2, dash: [6, 4]))
                        // Hình khác nhau, không chỉ khác màu.
                        PointMark(x: .value("Ngày", item.date), y: .value("Số dưới", low)).foregroundStyle(Color.waitAmber).symbol(.square)
                    }
                }
                .chartYScale(domain: .automatic(includesZero: false))
                // Luôn trải đủ 30 ngày: vài lần đo trong một ngày không bị kéo giãn thành cả biểu đồ.
                .chartXScale(domain: Date.now.addingTimeInterval(-30 * 24 * 3600)...Date.now)
                .chartXAxis { AxisMarks(values: .automatic(desiredCount: 4)) { AxisGridLine(); AxisValueLabel(format: .dateTime.day().month(.defaultDigits)) } }
                .frame(height: 220)
                .accessibilityLabel("Biểu đồ \(kind.title.lowercased()) 30 ngày, \(recent.count) lần đo. Xem từng lần đo ở danh sách bên dưới.")
                if kind == .pressure {
                    AdaptiveRow(alignment: .leading, spacing: 20) {
                        Label("Số trên", systemImage: "circle.fill").foregroundStyle(Color.accent)
                        Label("Số dưới", systemImage: "square.fill").foregroundStyle(Color.waitAmber)
                    }
                    .font(.title3.weight(.semibold))
                }
            }
        }
    }

    @ViewBuilder private func list(_ all: [CareItem<HealthReading>]) -> some View {
        if all.isEmpty {
            Text("Chưa ghi lần nào.").font(.title3).foregroundStyle(Color.ink2)
        } else {
            Card {
                Text("Các lần đã ghi").font(.title2.weight(.bold))
                ForEach(all.prefix(30)) { item in
                    Divider().overlay(Color.divider)
                    AdaptiveRow(alignment: .leading) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.value.text(mmol: mmol)).font(.title3.weight(.bold))
                            if kind != .symptom, let note = item.value.note { Text(note).font(.title3) }
                            Text(whenText(item.date)).font(.title3).foregroundStyle(Color.ink2)
                        }
                        Spacer(minLength: 0)
                        Button("Xoá") { removing = item }
                            .font(.title3.weight(.semibold)).foregroundStyle(Color.danger).frame(minWidth: 56, minHeight: 56)
                            .accessibilityLabel("Xoá \(item.value.text(mmol: mmol)), \(whenText(item.date))")
                    }
                }
            }
        }
    }
}

private struct ReadingSheet: View {
    let kind: HealthReading.Kind
    let owner: HealthOwner
    let saved: (HealthReading) -> Void
    @Environment(\.modelContext) private var modelContext
    @AppStorage("glucoseMmol") private var mmol = false
    @State private var first = ""
    @State private var second = ""
    @State private var pulse = ""
    @State private var note = ""
    @State private var date = Date.now
    /// Số đã được người dùng xác nhận đúng đơn vị; đổi số hay đơn vị là phải xác nhận lại.
    @State private var sureUnit: String?

    private var typedUnit: String { "\(first) \(mmol ? "mmol/L" : "mg/dL")" }
    private var unitDoubt: Bool { kind == .glucose && sureUnit != typedUnit && HealthReading.number(first).map(HealthReading.glucoseUnitDoubtful) == true }

    /// nil khi ô số chưa đọc được.
    private var reading: HealthReading? {
        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
        let note = trimmed.isEmpty ? nil : trimmed
        if kind == .symptom { return HealthReading(kind: .symptom, note: note) }
        guard let value = HealthReading.number(first) else { return nil }
        switch kind {
        case .pressure:
            // Gõ chữ vào ô nhịp tim là lỗi, không được lặng lẽ bỏ.
            let beats = pulse.trimmingCharacters(in: .whitespaces)
            if !beats.isEmpty, Int(beats) == nil { return nil }
            return HealthReading(kind: .pressure, value: value, low: HealthReading.number(second), pulse: Int(beats), note: note)
        case .glucose: return HealthReading(kind: .glucose, value: mmol ? value * HealthReading.mgPerMmol : value, note: note)
        case .weight, .symptom: return HealthReading(kind: kind, value: value, note: note)
        }
    }

    var body: some View {
        HealthSheet(title: owner.title(kind.title), problem: reading.map { $0.problem ?? (unitDoubt ? tr("Hãy xem đơn vị ghi trên máy đo.") : nil) } ?? tr("Hãy ghi đủ số."), save: {
            guard var reading else { return false }
            reading.person = owner.person
            guard DoseService(context: modelContext).saveCare(reading, at: min(date, .now)) else { return false }
            saved(reading)
            return true
        }) {
            switch kind {
            case .pressure:
                LabeledField(label: tr("Số trên (tâm thu)"), example: tr("Ví dụ: 130"), text: $first, keyboard: .numberPad)
                LabeledField(label: tr("Số dưới (tâm trương)"), example: tr("Ví dụ: 80"), text: $second, keyboard: .numberPad)
                LabeledField(label: tr("Nhịp tim, có thể bỏ trống"), example: tr("Ví dụ: 72"), text: $pulse, keyboard: .numberPad)
            case .glucose:
                CapsuleChoice(options: [("mg/dL", false), ("mmol/L", true)], selection: $mmol)
                LabeledField(label: tr("Đường huyết"), example: mmol ? tr("Ví dụ: 5,6") : tr("Ví dụ: 100"), text: $first, keyboard: .decimalPad)
                if unitDoubt {
                    Card(tint: .lowBg) {
                        Text("Máy đo ghi đơn vị nào? \(first) mg/dL là rất thấp, còn \(first) mmol/L là rất cao.").font(.title3.weight(.semibold))
                        SecondaryButton(title: tr("Máy ghi mg/dL")) { mmol = false; sureUnit = typedUnit }
                        SecondaryButton(title: tr("Máy ghi mmol/L")) { mmol = true; sureUnit = typedUnit }
                    }
                }
            case .weight: LabeledField(label: tr("Cân nặng (kg)"), example: tr("Ví dụ: 60"), text: $first, keyboard: .decimalPad)
            case .symptom: EmptyView()
            }
            LabeledField(label: kind == .symptom ? owner.person.map { tr("\($0) thấy thế nào?") } ?? tr("Bạn thấy thế nào?") : tr("Ghi chú, có thể bỏ trống"),
                         example: kind == .symptom ? tr("Ví dụ: chóng mặt khi đứng dậy") : kind == .glucose ? tr("Ví dụ: trước ăn sáng") : "", text: $note)
            DatePicker(selection: $date, in: ...Date.now) { Text("Lúc").font(.title3.weight(.semibold)) }.frame(minHeight: 56)
        }
    }
}
