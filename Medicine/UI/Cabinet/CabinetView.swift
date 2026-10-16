import MedicineCore
import SwiftData
import SwiftUI

/// Tủ thuốc phẳng: mỗi thuốc một thẻ, thuốc sắp hết có hộp hổ phách và nút "Đã mua thêm".
struct CabinetView: View {
    @Environment(\.modelContext) private var modelContext
    // Các @Query / @AppStorage này làm view dựng lại khi thuốc, ghi nhận hoặc Cài đặt đổi.
    @Query private var meds: [Medication]
    @Query private var records: [IntakeRecord]
    @AppStorage("appSettings") private var settingsBlob: Data?
    @State private var restocking: Medication?
    /// Task 13 nối luồng "Thêm thuốc" vào đây.
    var onAddMed: () -> Void = {}

    var body: some View {
        _ = (records.count, settingsBlob)
        let now = Date.now
        let snap = DoseService(context: modelContext).snapshot(meds: meds)
        let lowIDs = Set(snap.lowStockMeds(days: AppSettings.load().lowStockDays, now: now).map(\.id))
        let sorted = meds.sorted { $0.shownName.localizedStandardCompare($1.shownName) == .orderedAscending }
        return NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if sorted.isEmpty {
                        Text("Chưa có thuốc nào").font(.title2).foregroundStyle(Color.ink2).padding(.top, 40)
                    }
                    ForEach(sorted) { med in
                        medCard(med, snap: snap, now: now, low: lowIDs.contains(med.id))
                    }
                }
                .padding(16)
            }
            .background(Color.bg)
            .navigationTitle("Tủ thuốc")
            .navigationSubtitle("\(meds.count) loại thuốc")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("+ Thêm thuốc", action: onAddMed).font(.title3.weight(.semibold))
                }
            }
            .sheet(item: $restocking) { med in
                RestockSheet(name: med.shownName) { DoseService(context: modelContext).restock(med, pills: $0) }
            }
        }
    }

    private func medCard(_ med: Medication, snap: Snapshot, now: Date, low: Bool) -> some View {
        let plan = med.plan(calendar: snap.calendar)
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
                    BigButton(title: "Đã mua thêm") { restocking = med }
                }
                .padding(14)
                .background(Color.lowBg, in: RoundedRectangle(cornerRadius: 18))
            }
        }
    }
}
