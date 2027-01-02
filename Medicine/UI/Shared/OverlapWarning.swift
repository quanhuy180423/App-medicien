import MedicineCore
import SwiftUI

/// "Nhóm có 2 đợt đang dùng cùng lúc" (AC-39): hai máy cùng "Dùng lại" rồi gộp. Không hiện khi chỉ một đợt mở.
/// `detailed` (Chi tiết nhóm) thêm dòng ngày bắt đầu từng đợt. Gọi khi nhóm chưa bị xoá.
struct OverlapWarning: View {
    let group: Prescription
    var detailed = false

    var body: some View {
        let calendar = Calendar.current
        let starts = OverlappingCourses.openStarts(group.liveCourses.map { ($0.startDate, $0.endDate) })
        if !starts.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Label("Nhóm có 2 đợt đang dùng cùng lúc", systemImage: "exclamationmark.triangle.fill").font(.title3.weight(.bold))
                Text("Hãy kết thúc một đợt để khỏi uống trùng.").font(.title3)
                if detailed {
                    Text(tr("Đợt bắt đầu ") + joinVi(starts.map { tr("ngày ") + dayText(DayStamp($0, calendar: calendar)) }) + ".").font(.title3)
                }
            }
            .foregroundStyle(Color.lowInk)
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.lowBg, in: RoundedRectangle(cornerRadius: 18))
            .accessibilityElement(children: .combine)
        }
    }
}
