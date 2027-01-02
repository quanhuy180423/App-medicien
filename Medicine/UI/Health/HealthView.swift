import MedicineCore
import SwiftData
import SwiftUI

/// Đang xem và ghi cho ai. `shared`: máy có từ hai người, nên màn nào cũng phải ghi rõ tên để không ghi nhầm người.
struct HealthOwner {
    let who: String
    let shared: Bool

    /// Giá trị lưu vào bản ghi; nil = chủ máy.
    var person: String? { who.isEmpty ? nil : who }
    func title(_ text: String) -> String { shared ? People.title(text, of: who) : text }
}

/// Tab Sức khoẻ: bốn mục, mỗi mục một thẻ có dòng tóm tắt; chạm để mở.
struct HealthView: View {
    @Environment(\.modelContext) private var modelContext
    @Query private var records: [CareRecord]
    // Để "Uống được" đổi ngay khi ghi một cữ có thuốc cùng tên.
    @Query private var intakes: [IntakeRecord]
    @Query private var groups: [Prescription]
    @AppStorage("glucoseMmol") private var mmol = false
    // Mở lại app là về chủ máy.
    @State private var chosen = ""

    var body: some View {
        NavigationStack {
            TimelineView(.everyMinute) { content(now: $0.date) }
                .background(Color.bg)
                .navigationTitle("Sức khoẻ")
        }
    }

    private func content(now: Date) -> some View {
        _ = intakes.count
        let people = People.sorted([""] + groups.filter { !$0.isGone }.map(\.person) + records.people)
        let who = people.contains(chosen) ? chosen : ""
        let owner = HealthOwner(who: who, shared: people.count > 1)
        let visit = records.care(Visit.self, of: who).filter { $0.date > now }.min { $0.date < $1.date }
        let latest = records.care(HealthReading.self, of: who).first
        let card = records.card(of: who)
        return ScrollView {
            VStack(spacing: 16) {
                if owner.shared {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Sổ của ai?").font(.title2.weight(.bold))
                        ForEach(people, id: \.self) { name in CapsuleChoice(options: [(People.label(name), name)], selection: Binding(get: { who }, set: { chosen = $0 })) }
                    }
                }
                NavigationLink { ReliefView(owner: owner) } label: {
                    row(tr("Thuốc khi cần"), "pills.fill", reliefLines(of: who, now: now))
                }
                NavigationLink { ReadingsView(owner: owner) } label: {
                    row(tr("Sổ sức khoẻ"), "heart.text.square.fill",
                        latest.map { ["\($0.value.kind.title): \($0.value.text(mmol: mmol))", whenText($0.date, now: now)] } ?? [tr("Ghi huyết áp, đường huyết, cân nặng, triệu chứng.")])
                }
                NavigationLink { VisitsView(owner: owner) } label: {
                    row(tr("Tái khám"), "calendar.badge.clock",
                        visit.map { [$0.value.title, tr("\(Visit.countdown(to: $0.date, now: now, calendar: .current)), \(hmm($0.date)) ngày \(dmy($0.date))")] } ?? [tr("Chưa có lịch hẹn.")])
                }
                NavigationLink { EmergencyCardView(owner: owner) } label: {
                    row(tr("Thẻ khẩn cấp"), "cross.case.fill",
                        [card.map { $0.isEmpty } ?? true ? tr("Ghi dị ứng, bệnh nền, số người thân để người khác giúp khi cần.") : tr("Đã điền. Bấm để mở hoặc gọi người thân.")])
                }
            }
            .buttonStyle(.plain)
            .padding(16)
        }
    }

    private func reliefLines(of who: String, now: Date) -> [String] {
        let meds = records.care(ReliefMed.self, of: who)
        guard !meds.isEmpty else { return [tr("Giảm đau, hạ sốt, dị ứng: xem đã uống lại được chưa.")] }
        let card = records.card(of: who), days = records.expiries, today = DayStamp(now, calendar: .current)
        return meds.prefix(3).map { med in
            // Đủ giờ mà hộp hết hạn hoặc thuốc nằm trong mục dị ứng thì không được ghi "uống được".
            let status = card?.allergyWarning(for: med.value.name) != nil ? tr("trùng mục dị ứng, đừng uống vội")
                : DoseService(context: modelContext).inflammatoryClash(med.value.name, of: who) != nil ? tr("đang uống thuốc cùng loại, hỏi bác sĩ trước")
                : days[med.id].map { $0 < today } == true ? tr("hộp đã hết hạn")
                : ReliefStatus.of(med, service: DoseService(context: modelContext), now: now).short
            return "\(med.value.name): \(status)"
        }
    }

    private func row(_ title: String, _ icon: String, _ lines: [String]) -> some View {
        Card {
            HStack(spacing: 12) {
                Label(title, systemImage: icon).font(.title2.weight(.bold)).foregroundStyle(Color.accent)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.title3.weight(.bold)).foregroundStyle(Color.ink2).accessibilityHidden(true)
            }
            ForEach(lines, id: \.self) { Text($0).font(.title3).foregroundStyle(Color.ink2).multilineTextAlignment(.leading) }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// "Hôm nay lúc 8:05", "Hôm qua lúc 20:10", "18/10/2026 lúc 7:00".
func whenText(_ date: Date, now: Date = .now) -> String {
    let calendar = Calendar.current
    let day = switch DayStamp(now, calendar: calendar).ordinal - DayStamp(date, calendar: calendar).ordinal {
    case 0: tr("Hôm nay")
    case 1: tr("Hôm qua")
    default: dmy(date)
    }
    return tr("\(day) lúc \(hmm(date))")
}

/// Khung chung của các màn con: nền, tiêu đề, nút "Quay lại" có chữ.
struct HealthScreen<Content: View>: View {
    let title: String
    /// nil: màn không thuộc về ai (Cài đặt).
    var owner: HealthOwner?
    @ViewBuilder let content: Content
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let owner, owner.shared { Label(owner.title(tr("Sổ")), systemImage: "person.fill").font(.title2.weight(.bold)).foregroundStyle(Color.accent) }
                content
            }
            .padding(16)
        }
        .background(Color.bg)
        .navigationTitle(title)
        .navigationBarBackButtonHidden()
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button { dismiss() } label: {
                    HStack(spacing: 4) { Image(systemName: "chevron.left"); Text("Quay lại") }.font(.title3.weight(.semibold))
                }
            }
        }
    }
}

/// Khung chung của các tờ nhập: tiêu đề, nội dung, "Lưu", "Huỷ".
struct HealthSheet<Content: View>: View {
    let title: String
    /// Câu lỗi; có lỗi thì không lưu được.
    var problem: String?
    /// false khi chưa lưu được vào máy.
    let save: () -> Bool
    @ViewBuilder let content: Content
    @Environment(\.dismiss) private var dismiss
    @State private var tried = false
    @State private var failed = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text(title).font(.largeTitle.weight(.bold)).padding(.top, 24)
                // Lỗi nằm trên cùng để không bị bàn phím che.
                // Chỉ hiện sau khi bấm "Lưu": đang gõ dở mà báo lỗi đỏ làm người lớn tuổi hoảng.
                if tried, let problem {
                    Label(problem, systemImage: "exclamationmark.triangle.fill").font(.title3.weight(.semibold)).foregroundStyle(Color.danger)
                }
                content
                LinkButton(title: tr("Huỷ")) { dismiss() }
            }
            .padding(.horizontal, 16)
        }
        // Ghim dưới đáy để bàn phím số (không có phím xong) đẩy nút lên thay vì che mất.
        .safeAreaInset(edge: .bottom) {
            BigButton(title: tr("Lưu")) {
                tried = true
                guard problem == nil else { return }
                if save() { dismiss() } else { failed = true }
            }
            .padding(.horizontal, 16).padding(.vertical, 8)
            .background(Color.bg)
            .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        }
        .scrollDismissesKeyboard(.interactively)
        .foregroundStyle(Color.ink)
        .background(Color.bg)
        .preferredColorScheme(.light)
        .alert("Chưa lưu được", isPresented: $failed) { Button("Đóng", role: .cancel) {} } message: { Text("Hãy thử lại.") }
    }
}

/// Ô nhập một dòng có nhãn phía trên.
struct LabeledField: View {
    let label: String
    var example = ""
    @Binding var text: String
    var keyboard = UIKeyboardType.default
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(.title3.weight(.semibold))
            TextField(example, text: $text, axis: keyboard == .default ? .vertical : .horizontal)
                .font(.title2.weight(.semibold)).keyboardType(keyboard).focused($focused)
                .padding(16).frame(minHeight: 60)
                .background(.white, in: RoundedRectangle(cornerRadius: 16))
                .outlined(RoundedRectangle(cornerRadius: 16), color: focused ? .accent : .outline, width: focused ? 3 : 1.5)
                // Chạm vào lề của ô cũng phải nhập được, không chỉ đúng dòng chữ.
                .contentShape(Rectangle()).onTapGesture { focused = true }
                .accessibilityLabel(label)
        }
    }
}

/// Số có nút − và +, giá trị ở giữa.
struct NumberStepper: View {
    let label: String
    let text: (Int) -> String
    let range: ClosedRange<Int>
    @Binding var value: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(.title3.weight(.semibold))
            HStack(spacing: 12) {
                StepSquare(icon: "minus", label: tr("Bớt, \(label)"), enabled: value > range.lowerBound) { value -= 1 }
                Text(text(value)).font(.title2.weight(.bold)).frame(maxWidth: .infinity)
                StepSquare(icon: "plus", label: tr("Thêm, \(label)"), enabled: value < range.upperBound) { value += 1 }
            }
        }
    }
}
