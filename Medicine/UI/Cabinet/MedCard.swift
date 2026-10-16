import MedicineCore
import SwiftUI

/// Thẻ một thuốc của nhóm đang dùng: ảnh, tên, lịch, "Còn N viên"; sắp hết thì có hộp hổ phách và nút "Đã mua thêm".
struct MedCard: View {
    let med: Medication
    let snap: Snapshot
    let now: Date
    let low: Bool
    let onRestock: () -> Void

    var body: some View {
        let plan = med.plan(calendar: snap.calendar, times: snap.times)
        let left = snap.remaining(plan)
        let days = snap.daysCovered(plan, now: now)
        return Card {
            NavigationLink { MedicationDetailView(med: med) } label: {
                HStack(spacing: 14) {
                    MedPhoto(data: med.photo, label: med.shownName).frame(width: 84, height: 84)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(med.shownName).font(.title2.weight(.bold))
                        Text(med.scheduleText).font(.title3).foregroundStyle(Color.ink2)
                        if !low {
                            Label("Còn \(left) viên", systemImage: "checkmark.circle")
                                .font(.title3.weight(.bold)).foregroundStyle(Color.okGreen)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if low {
                VStack(alignment: .leading, spacing: 12) {
                    Label(days == 0 ? "Đã hết thuốc" : "Còn \(left) viên, đủ khoảng \(days) ngày",
                          systemImage: "exclamationmark.triangle.fill")
                        .font(.title3.weight(.bold)).foregroundStyle(Color.lowInk)
                    BigButton(title: "Đã mua thêm", action: onRestock)
                }
                .padding(14)
                .background(Color.lowBg, in: RoundedRectangle(cornerRadius: 18))
            }
        }
    }
}
