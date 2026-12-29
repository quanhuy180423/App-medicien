import SwiftData
import SwiftUI

/// "Tạo nhóm mới": tên và ngày bắt đầu. Tạo xong tự đóng và báo nhóm mới cho nơi mở.
struct NewGroupView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    let onCreated: (Prescription) -> Void
    @State private var name = ""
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
                    Text("Bắt đầu từ").font(.title2.weight(.semibold))
                    DatePicker("Bắt đầu từ", selection: $start, in: Calendar.current.startOfDay(for: .now)..., displayedComponents: .date)
                        .labelsHidden()
                        // Ô ngày của hệ thống không xuống dòng: lớn hơn nữa thì rộng quá màn và đẩy tràn cả trang.
                        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
                    BigButton(title: "Tạo nhóm", action: create).disabled(trimmed.isEmpty || created)
                }
                .padding(16)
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
        let group = DoseService(context: modelContext).createGroup(name: trimmed, start: start)
        dismiss()
        onCreated(group)
    }
}
