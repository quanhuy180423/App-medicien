import MedicineCore
import SwiftData
import SwiftUI

/// "Thêm thuốc" 2 bước: ảnh và số viên, rồi chọn cữ. Lưu vào nhóm đang dùng mới nhất, bắt đầu từ cữ kế tiếp.
struct NewMedFlow: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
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
        return ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Bước 2 trên 2").font(.title3).foregroundStyle(Color.ink2)
                HStack(spacing: 14) {
                    MedPhoto(data: draft.photos.first, label: shownName).frame(width: 72, height: 72)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(shownName).font(.title2.weight(.bold))
                        Text("Có \(draft.count) viên").font(.title3).foregroundStyle(Color.ink2)
                    }
                }
                Text("Uống vào cữ nào?").font(.title2.weight(.bold))
                Card { SlotDosePicker(doses: $draft.doses) }
                Text(summary).font(.title3.weight(.semibold)).foregroundStyle(perDay == 0 ? Color.danger : Color.ink)
                BigButton(title: "Lưu thuốc", action: save).disabled(perDay == 0 || saved)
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
        let med = Medication(name: trimmedName.isEmpty ? nil : trimmedName, photo: draft.photos.first,
                             slotDoses: draft.doses, totalPills: draft.count, startDate: .now, spacingMinHours: 4)
        service.addMedication(med, to: targetCourse(service))
        dismiss()
    }

    // ponytail: tạm, Task 3 thay bằng NewMedFlow(course:)
    private func targetCourse(_ service: DoseService) -> Course {
        let groups = (try? modelContext.fetch(FetchDescriptor<Prescription>(sortBy: [SortDescriptor(\.createdAt, order: .reverse)]))) ?? []
        return groups.first(where: \.isActive)?.currentCourse ?? service.createGroup(name: "Tủ thuốc", start: .now).currentCourse!
    }
}
