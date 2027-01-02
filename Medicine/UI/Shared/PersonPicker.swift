import MedicineCore
import SwiftData
import SwiftUI

/// "Thuốc của ai?": chủ máy, người đã có trên máy, hoặc gõ tên mới. `who` rỗng là chủ máy; nil = chọn "người khác" mà chưa ghi tên, nơi dùng phải khoá nút lưu.
struct PersonPicker: View {
    @Binding var who: String?
    @Query private var groups: [Prescription]
    @Query private var records: [CareRecord]
    @State private var typing = false
    @State private var typed = ""

    private var others: [String] { People.sorted(groups.filter { !$0.isGone }.map(\.person) + records.people + (typing ? [] : [who])).filter { !$0.isEmpty } }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            choice(tr("Của tôi"), on: !typing && who == "") { typing = false; who = "" }
            ForEach(others, id: \.self) { name in
                choice(tr("Của \(name)"), on: !typing && who == name) { typing = false; who = name }
            }
            choice(tr("Của người khác"), on: typing) { typing = true; typed = ""; who = nil }
            if typing {
                TextField("Tên người uống", text: $typed, prompt: Text("Ví dụ: Ông, Bà"))
                    .font(.title2)
                    .padding(16)
                    .frame(minHeight: 64)
                    .background(Color.field, in: RoundedRectangle(cornerRadius: 18))
                    .onChange(of: typed) { who = People.clean(typed, existing: others) }
                if who == nil { Text("Ghi tên để app biết thuốc này của ai.").font(.title3).foregroundStyle(Color.ink2) }
            }
        }
    }

    private func choice(_ title: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.title3.weight(.semibold)).padding(.horizontal, 12)
                .frame(maxWidth: .infinity, minHeight: 56)
                .chip(on: on, ink: .accent)
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// Đổi người uống của một nhóm đã có.
struct PersonSheet: View {
    let group: Prescription
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @State private var who: String?
    @State private var asking = false
    @State private var failed = false
    @Query private var groups: [Prescription]
    @Query private var records: [CareRecord]

    private var old: String { group.person ?? "" }
    private var newName: String? { who.flatMap { People.clean($0) } }

    /// Người cũ không còn nhóm thuốc nào khác mà còn sổ sức khoẻ: nhiều khả năng là đang sửa tên ghi nhầm.
    private var leavesCareBehind: Bool {
        !old.isEmpty && (newName ?? "") != old && records.people.contains(old)
            && !groups.contains { !$0.isGone && $0 != group && $0.person == old }
    }

    private func save() {
        DoseService(context: modelContext).setPerson(group, to: newName)
        dismiss()
    }

    init(group: Prescription) {
        self.group = group
        _who = State(initialValue: group.person ?? "")
    }

    var body: some View {
        GoneGuard(model: group) {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text("Thuốc của ai?").font(.largeTitle.weight(.bold)).padding(.top, 24)
                    Text("Nhiều người dùng chung máy này thì app tách thuốc từng người khi nhắc uống.").font(.title3).foregroundStyle(Color.ink2)
                    PersonPicker(who: $who)
                    LinkButton(title: tr("Huỷ")) { dismiss() }
                }
                .padding(.horizontal, 16)
            }
            // Ghim đáy để bàn phím không che mất nút lưu.
            .safeAreaInset(edge: .bottom) {
                BigButton(title: who.map { tr("Lưu: ") + People.title(tr("thuốc"), of: $0) } ?? tr("Lưu")) {
                    if leavesCareBehind { asking = true } else { save() }
                }
                .disabled(who == nil)
                .confirmationDialog("\(old) còn sổ sức khoẻ riêng trên máy này", isPresented: $asking, titleVisibility: .visible) {
                    Button("Chuyển cả sổ sức khoẻ") {
                        guard DoseService(context: modelContext).moveCare(from: old, to: newName ?? "") else { return failed = true }
                        save()
                    }
                    Button("Chỉ đổi nhóm thuốc này") { save() }
                    Button("Huỷ", role: .cancel) {}
                } message: {
                    Text("Nếu bạn đang sửa tên ghi nhầm thì hãy chuyển cả sổ, để dị ứng và các lần vừa uống vẫn được tính. Nếu là hai người khác nhau thì chỉ đổi nhóm thuốc.")
                }
                .alert("Chưa lưu được", isPresented: $failed) { Button("Đóng", role: .cancel) {} } message: { Text("Hãy bấm Lưu thêm lần nữa.") }
                .padding(.horizontal, 16).padding(.vertical, 8)
                .background(Color.bg)
                .dynamicTypeSize(...DynamicTypeSize.accessibility2)
            }
        }
        .background(Color.bg)
        .foregroundStyle(Color.ink)
        .preferredColorScheme(.light)
    }
}
