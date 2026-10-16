import MedicineCore
import SwiftData
import SwiftUI

/// Lịch sử phẳng: mỗi ngày một nhóm, mới nhất ở trên, lùi tối đa 14 ngày tính cả hôm nay.
struct HistoryView: View {
    @Environment(\.modelContext) private var modelContext
    // Các @Query / @AppStorage này làm view dựng lại khi dữ liệu hoặc Cài đặt đổi; `snapshot` đọc lại từ context.
    @Query private var meds: [Medication]
    @Query private var records: [IntakeRecord]
    @Query private var skips: [SkipRecord]
    @AppStorage("appSettings") private var settingsBlob: Data?

    var body: some View {
        NavigationStack {
            TimelineView(.everyMinute) { content(now: $0.date) }
                .background(Color.bg)
                .navigationTitle("Lịch sử")
        }
    }

    private func content(now: Date) -> some View {
        _ = (records.count, skips.count, settingsBlob)
        let snap = DoseService(context: modelContext).snapshot(meds: meds)
        let today = DayStamp(now, calendar: snap.calendar)
        let first = meds.map { DayStamp($0.startDate, calendar: snap.calendar) }.min()
        let days = (0..<14).map { today.adding(days: -$0, calendar: snap.calendar) }.filter { d in first.map { d >= $0 } ?? false }
        let summary = snap.adherence(days: 7, now: now)
        return ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                ForEach(Array(days.enumerated()), id: \.element) { back, day in
                    let keys = snap.keys(on: day, now: now)
                    if !keys.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(label(day, back: back, calendar: snap.calendar))
                                .font(.title3.weight(.semibold)).foregroundStyle(Color.ink2).padding(.leading, 8)
                            DoseTable(snap: snap, keys: keys, now: now, meds: meds, showLate: true)
                        }
                    }
                }
            }
            .padding(16)
        }
        .navigationSubtitle("7 ngày qua: uống đủ \(summary.taken) trên \(summary.total) cữ")
    }

    /// "Hôm nay, 15 tháng 10", "Hôm qua, 14 tháng 10", "Thứ Ba, 13 tháng 10".
    private func label(_ day: DayStamp, back: Int, calendar: Calendar) -> String {
        switch back {
        case 0: "Hôm nay, " + dayText(day)
        case 1: "Hôm qua, " + dayText(day)
        default: weekdayDayText(day, calendar: calendar)
        }
    }
}
