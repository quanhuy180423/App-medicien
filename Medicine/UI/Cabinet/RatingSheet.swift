import MedicineCore
import SwiftData
import SwiftUI

/// Chấm điểm 1–10 kèm ghi chú cho một đợt đã kết thúc. Dùng từ Chi tiết nhóm, thẻ Hôm nay và Lịch sử.
struct RatingSheet: View {
    let course: Course
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var score: Int?
    @State private var note: String

    init(course: Course) {
        self.course = course
        _score = State(initialValue: course.rating)
        _note = State(initialValue: course.note ?? "")
    }

    var body: some View {
        GoneGuard(model: course) { content }
    }

    private var content: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text("Nhóm \(course.group?.name ?? "") có hiệu quả không?").font(.title.weight(.bold))
                    // Chữ cỡ trợ năng: 2 cột x 5 hàng để số "10" không bị cắt.
                    let rows = typeSize.isAccessibilitySize ? [1...2, 3...4, 5...6, 7...8, 9...10] : [1...5, 6...10]
                    Grid(horizontalSpacing: 8, verticalSpacing: 8) {
                        ForEach(rows, id: \.lowerBound) { row in
                            GridRow { ForEach(row, id: \.self) { scoreButton($0) } }
                        }
                    }
                    Text("Ghi chú (không bắt buộc)").font(.title3.weight(.semibold)).foregroundStyle(Color.ink2)
                    TextField("Viết ghi chú ở đây", text: $note, axis: .vertical)
                        .lineLimit(3...6)
                        .font(.title3)
                        .padding(14)
                        .background(Color.field, in: RoundedRectangle(cornerRadius: 16))
                    BigButton(title: tr("Lưu")) {
                        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
                        DoseService(context: modelContext).rate(course, rating: score, note: trimmed.isEmpty ? nil : trimmed)
                        dismiss()
                    }
                    .disabled(score == nil)
                    LinkButton(title: tr("Để sau")) { dismiss() }
                }
                .padding(16)
            }
            .background(Color.bg)
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private func scoreButton(_ n: Int) -> some View {
        let selected = score == n
        return Button { score = n } label: {
            Text("\(n)")
                .font(.title2.weight(.bold))
                .frame(maxWidth: .infinity, minHeight: 56)
                .chip(on: selected, ink: .accent, in: RoundedRectangle(cornerRadius: 16))
                .contentShape(Rectangle())
        }
        .accessibilityLabel("\(n) điểm")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
