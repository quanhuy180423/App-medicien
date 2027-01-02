import MedicineCore
import SwiftUI

/// Nút − / + vuông bo góc, nền ô nhập số; `label` đọc cho VoiceOver vì nút chỉ có biểu tượng.
struct StepSquare: View {
    let icon: String
    let label: String
    var size = CGSize(width: 64, height: 56)
    var enabled = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.title2.weight(.bold))
                .dynamicTypeSize(...DynamicTypeSize.accessibility1) // ô cố định, lớn hơn thì dấu chạm viền
                .frame(width: size.width, height: size.height)
                .background(Color.field, in: RoundedRectangle(cornerRadius: 16))
                .outlined(RoundedRectangle(cornerRadius: 16))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.4)
        .accessibilityLabel(label)
    }
}

/// Ô "Lời dặn" của thuốc, dùng khi thêm và khi sửa.
struct NoteField: View {
    @Binding var note: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Lời dặn").font(.title3).foregroundStyle(Color.ink2)
            TextField("Ví dụ: Sau ăn", text: $note)
                .font(.title2.weight(.semibold)).padding(16).frame(minHeight: 60)
                .background(Color.field, in: RoundedRectangle(cornerRadius: 16))
        }
    }

    static func stored(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

/// Chọn cữ uống và số viên mỗi cữ (1…6). Cữ vắng trong `doses` là không uống.
struct SlotDosePicker: View {
    @Binding var doses: [Slot: Int]
    private let times = AppSettings.load().times

    var body: some View {
        VStack(spacing: 12) {
            ForEach(Slot.allCases, id: \.self) { slot in
                let n = doses[slot]
                AdaptiveRow(alignment: .leading, spacing: 12) {
                    Button { doses[slot] = n == nil ? 1 : nil } label: {
                        HStack(spacing: 12) {
                            Image(systemName: n == nil ? "square" : "checkmark.square.fill")
                                .font(.system(size: 34))
                                .foregroundStyle(n == nil ? Color.ink2 : Color.accent)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(slot.title).font(.title2.weight(.bold))
                                Text(times[slot].text).font(.title3).foregroundStyle(Color.ink2)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(n == nil ? [] : .isSelected)
                    Spacer(minLength: 0)
                    if let n {
                        HStack(spacing: 12) {
                            StepSquare(icon: "minus", label: tr("Bớt một viên cữ \(slot.title.lowercased())"),
                                       size: CGSize(width: 48, height: 48), enabled: n > 1) { doses[slot] = n - 1 }
                            Text("\(n) viên").font(.title3.weight(.bold)).frame(minWidth: 64)
                            StepSquare(icon: "plus", label: tr("Thêm một viên cữ \(slot.title.lowercased())"),
                                       size: CGSize(width: 48, height: 48), enabled: n < 6) { doses[slot] = n + 1 }
                        }
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
            }
        }
    }
}
