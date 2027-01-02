import MedicineCore
import SwiftData
import SwiftUI

/// "Thêm thuốc" 2 bước: ảnh và số viên, rồi chọn cữ. Lưu vào đợt `course`, bắt đầu từ cữ kế tiếp.
struct NewMedFlow: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    let course: Course
    @State private var draft = NewMedDraft()
    @State private var onStep2 = false
    @State private var saved = false

    var body: some View {
        NavigationStack {
            PillCountView(mode: .new, draft: $draft, closeTitle: tr("Tủ thuốc"), onClose: { dismiss() }) { onStep2 = true }
                .navigationDestination(isPresented: $onStep2) { step2 }
        }
    }

    private var step2: some View {
        let perDay = draft.doses.values.reduce(0, +)
        let summary = perDay == 0 ? tr("Chưa chọn cữ nào.")
            : draft.rule == nil ? tr("Mỗi ngày \(perDay) viên. \(draft.count) viên đủ khoảng \(draft.count / perDay) ngày.")
            : tr("Mỗi ngày có uống thuốc là \(perDay) viên. \(draft.count) viên đủ khoảng \(draft.count / perDay) ngày uống.")
        let choosing = (draft.spare ?? 0) > 0
        return ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Bước 2 trên 2").font(.title3).foregroundStyle(Color.ink2)
                AdaptiveRow(alignment: .leading, spacing: 14) {
                    MedPhoto(data: draft.photo, label: shownName, compact: true).frame(width: 72, height: 72)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(shownName).font(.title2.weight(.bold))
                        Text("Có \(draft.count) viên").font(.title3).foregroundStyle(Color.ink2)
                    }
                }
                ForEach(draft.spoken?.warnings ?? [], id: \.self) { WarningLine(text: $0) }
                MedicineWarnings(name: draft.name, person: course.group?.person)
                Text("Uống ngày nào?").font(.title2.weight(.bold))
                Card { DayRulePicker(rule: $draft.rule) }
                Text("Uống vào cữ nào?").font(.title2.weight(.bold))
                Card { SlotDosePicker(doses: $draft.doses) }
                Text(summary).font(.title3.weight(.semibold)).foregroundStyle(perDay == 0 ? Color.danger : Color.ink)
                if perDay > 0, let first = firstDose {
                    Text("Lần uống đầu: \(weekdayDayText(first.day, calendar: .current)) · \(first.slot.title)").font(.title3.weight(.semibold))
                    if let missed = missedToday(first) { Text(missed).font(.title3).foregroundStyle(Color.ink2) }
                }
                if let days = draft.spoken?.days, let spare = draft.spare {
                    if spare < 0 {
                        WarningLine(text: tr("Bạn nói uống \(days) ngày, cần \(draft.count - spare) viên. Còn thiếu \(-spare) viên."))
                    } else if spare > 0 {
                        Text("Bạn nói uống \(days) ngày, chỉ cần \(draft.count - spare) viên. Nhắc đến khi nào?").font(.title2.weight(.bold))
                        CapsuleChoice(options: [(tr("Đủ \(days) ngày"), Optional(true)), (tr("Hết thuốc"), Optional(false))], selection: $draft.onlySpokenDays)
                    }
                }
                NoteField(note: $draft.note)
                BigButton(title: tr("Lưu thuốc"), action: save)
                    .disabled(perDay == 0 || draft.rule?.isValid == false || saved || (choosing && draft.onlySpokenDays == nil))
            }
            .padding(16)
        }
        .background(Color.bg)
        .navigationTitle("Thuốc mới")
        .navigationBarBackButtonHidden()
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button { onStep2 = false } label: {
                    HStack(spacing: 4) { Image(systemName: "chevron.left"); Text("Quay lại") }.font(.title3.weight(.semibold))
                }
            }
        }
    }

    /// Cữ thật sự được nhắc đầu tiên: thêm thuốc buổi tối mà chọn "cách ngày, từ hôm nay" thì Sáng nay đã qua, phải thấy ngay.
    private var firstDose: DoseKey? {
        guard draft.rule?.isValid != false, draft.count > 0 else { return nil }
        let times = AppSettings.load().times, start = max(Date.now, course.startDate)
        let plan = MedPlan(id: UUID(), slotDoses: DayRule.schedule(draft.doses, draft.rule), past: [], totalPills: draft.count,
                           startDate: start, endDate: nil, spacing: .off, calendar: .current, times: times)
        return Snapshot(meds: [plan], intakes: [], snoozes: [:], times: times, calendar: .current)
            .nextKey(from: plan.effectiveStart.day, now: .now)
    }

    /// Hôm nay đúng là ngày uống nhưng mọi cữ đã chọn đều qua giờ: nói rõ, nếu không câu ở khung chọn ngày trông mâu thuẫn.
    private func missedToday(_ first: DoseKey) -> String? {
        let today = DayStamp(.now, calendar: .current)
        guard first.day > today, course.startDate <= .now, draft.rule?.includes(today) != false else { return nil }
        return tr("Cữ hôm nay đã qua giờ nên tính từ lần kế tiếp.")
    }

    private var trimmedName: String { draft.name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var shownName: String { trimmedName.isEmpty ? tr("Thuốc mới") : trimmedName }

    private func save() {
        guard !saved else { return }
        saved = true
        let service = DoseService(context: modelContext)
        let med = Medication(name: trimmedName.isEmpty ? nil : trimmedName, photo: draft.photo,
                             slotDoses: draft.doses, totalPills: draft.pillsToTake, startDate: .now, spacingMinHours: 4, rule: draft.rule,
                             note: NoteField.stored(draft.note))
        service.addMedication(med, to: course)
        dismiss()
    }

}
