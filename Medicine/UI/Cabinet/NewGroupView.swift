import MedicineCore
import SwiftData
import SwiftUI

/// "Tạo nhóm mới": tên và ngày bắt đầu. Tạo xong tự đóng và báo nhóm mới cho nơi mở.
struct NewGroupView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    let onCreated: (Prescription) -> Void
    @State private var name = ""
    @State private var who: String? = ""
    @State private var start = Date.now
    @State private var created = false

    private var trimmed: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text("Nhóm thuốc này tên gì?").font(.title.weight(.bold))
                    TextField("Tên nhóm", text: $name, prompt: Text("Ví dụ: Thuốc cảm"))
                        .font(.title2)
                        .padding(16)
                        .frame(minHeight: 64)
                        .background(Color.field, in: RoundedRectangle(cornerRadius: 18))
                    Text("Thuốc của ai?").font(.title2.weight(.semibold))
                    PersonPicker(who: $who)
                    Text("Bắt đầu từ").font(.title2.weight(.semibold))
                    DatePicker("Bắt đầu từ", selection: $start, in: Calendar.current.startOfDay(for: .now)..., displayedComponents: .date)
                        .labelsHidden()
                        // Ô ngày của hệ thống không xuống dòng: lớn hơn nữa thì rộng quá màn và đẩy tràn cả trang.
                        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
                }
                .padding(16)
            }
            .safeAreaInset(edge: .bottom) {
                BigButton(title: tr("Tạo nhóm"), action: create).disabled(trimmed.isEmpty || who == nil || created)
                    .padding(.horizontal, 16).padding(.vertical, 8)
                    .background(Color.bg)
                    .dynamicTypeSize(...DynamicTypeSize.accessibility2)
            }
            .background(Color.bg)
            .navigationTitle("Nhóm mới")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Huỷ") { dismiss() }.font(.title3.weight(.semibold))
                }
            }
        }
    }

    private func create() {
        guard !created else { return }
        created = true
        let group = DoseService(context: modelContext).createGroup(name: trimmed, person: who.flatMap { People.clean($0) }, start: start)
        dismiss()
        onCreated(group)
    }
}
