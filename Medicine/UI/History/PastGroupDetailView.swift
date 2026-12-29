import SwiftData
import SwiftUI

/// Chi tiết nhóm đã dùng: các đợt (mới nhất ở trên) kèm điểm và ghi chú, thuốc của đợt gần nhất, "Dùng lại".
struct PastGroupDetailView: View {
    let group: Prescription
    @Environment(\.dismiss) private var dismiss
    @Environment(AppRouter.self) private var router
    // Làm view dựng lại khi đợt đổi (điểm, ghi chú, đợt mới do "Dùng lại").
    @Query private var courses: [Course]
    @State private var reusing = false

    var body: some View {
        _ = courses.count
        // Nhóm bị xoá ở máy khác (đồng bộ về): tự đóng, không đọc gì từ nhóm.
        return GoneGuard(model: group) { content }
    }

    private var content: some View {
        // Đợt đang mở trước, rồi kết thúc muộn nhất; không theo ngày bắt đầu (xem `currentCourse`).
        let ordered = group.liveCourses.sorted {
            $0.isOpen != $1.isOpen ? $0.isOpen : ($0.endDate ?? .distantPast) > ($1.endDate ?? .distantPast)
        }
        return ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(group.name).font(.largeTitle.weight(.bold))
                Text("Tạo ngày \(dmy(group.createdAt))").font(.title3).foregroundStyle(Color.ink2)
                ForEach(ordered) { courseCard($0) }
                if let latest = ordered.first {
                    Text("Thuốc lần trước").font(.title2.weight(.bold)).padding(.top, 8)
                    ForEach(latest.liveMeds) { med in
                        Card {
                            AdaptiveRow(alignment: .leading, spacing: 14) {
                                MedPhoto(data: med.photo, label: med.shownName, compact: true).frame(width: 84, height: 84)
                                VStack(alignment: .leading, spacing: 6) {
                                    Text(med.shownName).font(.title2.weight(.bold))
                                    Text(med.scheduleText).font(.title3).foregroundStyle(Color.ink2)
                                }
                                Spacer(minLength: 0)
                            }
                        }
                    }
                }
            }
            .padding(16)
        }
        .background(Color.bg)
        .safeAreaInset(edge: .bottom) {
            BigButton(title: "Dùng lại") { reusing = true }
                .padding(.horizontal, 16).padding(.vertical, 8)
                .background(Color.bg)
        }
        // "Dùng lại" mở đợt mới: nhóm sang Tủ thuốc, màn này không còn là lịch sử.
        .onChange(of: group.isActive) { _, active in if active { dismiss() } }
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $reusing) { ReuseSheet(group: group) }
    }

    private func courseCard(_ course: Course) -> some View {
        Card {
            Text(course.rangeText).font(.title3.weight(.semibold))
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 16) { ReasonLabel(course: course); RatingLabel(course: course) }
                VStack(alignment: .leading, spacing: 6) { ReasonLabel(course: course); RatingLabel(course: course) }
            }
            .font(.title3.weight(.bold))
            if let note = course.note, !note.isEmpty { Text(note).font(.title3).foregroundStyle(Color.ink2) }
            if !course.isOpen {
                LinkButton(title: course.rating == nil ? "Chấm điểm" : "Sửa điểm") { router.ratingCourse = course }
            }
        }
    }
}
