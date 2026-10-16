import SwiftData
import SwiftUI

/// "Hết bệnh" xanh hoặc "Ngưng thuốc" đỏ: luôn có biểu tượng, chữ và màu.
struct ReasonLabel: View {
    let course: Course

    var body: some View {
        if course.endReasonRaw == CourseEnd.stopped.rawValue {
            Label(CourseEnd.stopped.title, systemImage: "xmark.circle").foregroundStyle(Color.danger)
        } else {
            Label(CourseEnd.cured.title, systemImage: "checkmark.circle").foregroundStyle(Color.okGreen)
        }
    }
}

/// "8/10" hoặc "Chưa chấm".
struct RatingLabel: View {
    let course: Course

    var body: some View {
        if let rating = course.rating {
            Label("\(rating)/10", systemImage: "star.fill").foregroundStyle(Color.accent)
        } else {
            Label("Chưa chấm", systemImage: "circle.dashed").foregroundStyle(Color.waitAmber)
        }
    }
}

extension Course {
    /// "d/M/yyyy – d/M/yyyy"
    var rangeText: String { endDate.map { "\(dmy(startDate)) – \(dmy($0))" } ?? dmy(startDate) }
}

private extension String {
    /// Không phân biệt hoa thường và dấu; "đ" không có dạng tách dấu nên đổi riêng.
    var folded: String {
        folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).replacingOccurrences(of: "đ", with: "d")
    }
}

/// "Nhóm đã dùng": nhóm không còn đợt đang mở, có tìm theo tên hoặc ghi chú và lọc theo lý do của đợt gần nhất.
struct PastGroupsView: View {
    private enum Filter: CaseIterable {
        case all, cured, stopped

        var title: String {
            switch self {
            case .all: "Tất cả"
            case .cured: CourseEnd.cured.title
            case .stopped: CourseEnd.stopped.title
            }
        }
    }

    // Các @Query này làm danh sách dựng lại khi nhóm hoặc đợt (điểm, ghi chú, ngày kết thúc) đổi.
    @Query private var groups: [Prescription]
    @Query private var courses: [Course]
    @State private var search = ""
    @State private var filter = Filter.all

    private var shown: [Prescription] {
        _ = courses.count
        let needle = search.trimmingCharacters(in: .whitespacesAndNewlines).folded
        return groups
            .filter { g in !g.courses.isEmpty && !g.courses.contains(where: \.isOpen) }
            .filter { g in
                switch filter {
                case .all: true
                case .cured: g.currentCourse?.endReasonRaw == CourseEnd.cured.rawValue
                case .stopped: g.currentCourse?.endReasonRaw == CourseEnd.stopped.rawValue
                }
            }
            .filter { g in
                needle.isEmpty || g.name.folded.contains(needle) || g.courses.contains { ($0.note ?? "").folded.contains(needle) }
            }
            .sorted { ($0.currentCourse?.endDate ?? .distantPast) > ($1.currentCourse?.endDate ?? .distantPast) }
    }

    var body: some View {
        let list = shown
        return ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                TextField("Tìm theo tên hoặc ghi chú", text: $search)
                    .font(.title3)
                    .padding(14)
                    .background(Color.field, in: RoundedRectangle(cornerRadius: 16))
                    .submitLabel(.search)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                filters
                if list.isEmpty {
                    Text(search.isEmpty && filter == .all ? "Chưa có nhóm nào trong Lịch sử" : "Không tìm thấy nhóm nào")
                        .font(.title2).foregroundStyle(Color.ink2).padding(.top, 24)
                }
                ForEach(list) { group in
                    NavigationLink(value: group) { card(group) }.buttonStyle(.plain)
                }
            }
            .padding(16)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private var filters: some View {
        HStack(spacing: 8) {
            ForEach(Filter.allCases, id: \.self) { f in
                let selected = filter == f
                Button { filter = f } label: {
                    Text(f.title).font(.title3.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7).padding(.horizontal, 8)
                        .foregroundStyle(selected ? Color.white : Color.accent)
                        .frame(maxWidth: .infinity, minHeight: 56)
                        .background(selected ? Color.accent : Color.field, in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }

    private func card(_ group: Prescription) -> some View {
        let course = group.currentCourse!
        return Card {
            Text(group.name).font(.title.weight(.bold))
            Text(course.rangeText).font(.title3).foregroundStyle(Color.ink2)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 16) { ReasonLabel(course: course); RatingLabel(course: course) }
                VStack(alignment: .leading, spacing: 6) { ReasonLabel(course: course); RatingLabel(course: course) }
            }
            .font(.title3.weight(.bold))
            if let note = course.note, !note.isEmpty {
                Text(note).font(.title3).foregroundStyle(Color.ink2).lineLimit(1)
            }
        }
    }
}
