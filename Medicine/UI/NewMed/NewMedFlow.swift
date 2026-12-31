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
            PillCountView(mode: .new, draft: $draft, closeTitle: "Tủ thuốc", onClose: { dismiss() }) { onStep2 = true }
                .navigationDestination(isPresented: $onStep2) { step2 }
        }
    }

    private var step2: some View {
        let perDay = draft.doses.values.reduce(0, +)
        let summary = perDay == 0 ? "Chưa chọn cữ nào."
            : "Mỗi ngày \(perDay) viên. \(draft.count) viên đủ khoảng \(draft.count / perDay) ngày."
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
                Text("Uống vào cữ nào?").font(.title2.weight(.bold))
                Card { SlotDosePicker(doses: $draft.doses) }
                Text(summary).font(.title3.weight(.semibold)).foregroundStyle(perDay == 0 ? Color.danger : Color.ink)
                if let days = draft.spoken?.days, let spare = draft.spare {
                    if spare < 0 {
                        WarningLine(text: "Bạn nói uống \(days) ngày, cần \(draft.count - spare) viên. Còn thiếu \(-spare) viên.")
                    } else if spare > 0 {
                        Text("Bạn nói uống \(days) ngày, chỉ cần \(draft.count - spare) viên. Nhắc đến khi nào?").font(.title2.weight(.bold))
                        CapsuleChoice(options: [("Đủ \(days) ngày", Optional(true)), ("Hết thuốc", Optional(false))], selection: $draft.onlySpokenDays)
                    }
                }
                NoteField(note: $draft.note)
                BigButton(title: "Lưu thuốc", action: save).disabled(perDay == 0 || saved || (choosing && draft.onlySpokenDays == nil))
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

    private var trimmedName: String { draft.name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var shownName: String { trimmedName.isEmpty ? "Thuốc mới" : trimmedName }

    private func save() {
        guard !saved else { return }
        saved = true
        let service = DoseService(context: modelContext)
        let med = Medication(name: trimmedName.isEmpty ? nil : trimmedName, photo: draft.photo,
                             slotDoses: draft.doses, totalPills: draft.pillsToTake, startDate: .now, spacingMinHours: 4,
                             note: NoteField.stored(draft.note))
        service.addMedication(med, to: course)
        dismiss()
    }

}
