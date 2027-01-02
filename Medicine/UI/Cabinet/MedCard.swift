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
        // Thuốc vừa bị xoá: bỏ qua, đọc `slotDoses` của nó sẽ văng app.
        if med.isGone { EmptyView() } else { card }
    }

    private var card: some View {
        let plan = med.plan(calendar: snap.calendar, times: snap.times)
        let left = snap.remaining(plan)
        return Card {
            NavigationLink { MedicationDetailView(med: med) } label: {
                AdaptiveRow(alignment: .leading, spacing: 14) {
                    MedPhoto(data: med.photo, label: med.shownName, compact: true).frame(width: 84, height: 84)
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
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if low {
                VStack(alignment: .leading, spacing: 12) {
                    // Ghi ngày, không ghi số ngày: `daysCovered` tính cả hôm nay nên uống xong cữ cuối ngày sẽ dư một ngày.
                    Label(snap.lastCoveredDay(plan, now: now).map { "Còn \(left) viên, đủ đến ngày \(dayText($0))" } ?? "Đã hết thuốc",
                          systemImage: "exclamationmark.triangle.fill")
                        .font(.title3.weight(.bold)).foregroundStyle(Color.lowInk)
                    SecondaryButton(title: tr("Đã mua thêm"), action: onRestock)
                }
                .padding(14)
                .background(Color.lowBg, in: RoundedRectangle(cornerRadius: 18))
            }
        }
    }
}
