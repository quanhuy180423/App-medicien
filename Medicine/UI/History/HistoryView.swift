import MedicineCore
import SwiftData
import SwiftUI

/// Lịch sử: "Theo ngày" (mỗi ngày một nhóm, mới nhất ở trên, lùi tối đa 14 ngày tính cả hôm nay) hoặc "Nhóm đã dùng".
struct HistoryView: View {
    @Environment(\.modelContext) private var modelContext
    // Các @Query / @AppStorage này làm view dựng lại khi dữ liệu hoặc Cài đặt đổi; `snapshot` đọc lại từ context.
    @Query private var meds: [Medication]
    @Query private var records: [IntakeRecord]
    @Query private var skips: [SkipRecord]
    @Query private var courses: [Course]
    @AppStorage("appSettings") private var settingsBlob: Data?
    @State private var showGroups = false
    @State private var showReport = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                CapsuleChoice(options: [(tr("Theo ngày"), false), (tr("Nhóm đã dùng"), true)], selection: $showGroups)
                    .padding(.horizontal, 16).padding(.vertical, 8)
                if showGroups {
                    PastGroupsView()
                } else {
                    TimelineView(.everyMinute) { content(now: $0.date) }
                }
            }
            .background(Color.bg)
            .navigationTitle("Lịch sử")
            .navigationBarTitleDisplayMode(showGroups ? .inline : .automatic)
            .navigationDestination(for: Prescription.self) { PastGroupDetailView(group: $0) }
            .sheet(isPresented: $showReport) { ReportSheet() }
        }
    }

    private func content(now: Date) -> some View {
        _ = (records.count, skips.count, courses.count, settingsBlob)
        // Mọi thuốc, kể cả của nhóm đã kết thúc, để các ngày cũ vẫn hiện đủ.
        let snap = DoseService(context: modelContext).allMedsSnapshot()
        let today = DayStamp(now, calendar: snap.calendar)
        let first = meds.filter { !$0.isGone }.map { DayStamp($0.startDate, calendar: snap.calendar) }.min()
        let days = (0..<14).map { today.adding(days: -$0, calendar: snap.calendar) }.filter { d in first.map { d >= $0 } ?? false }
        let summary = snap.adherence(days: 7, now: now)
        let streak = snap.fullDayStreak(now: now)
        return ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("7 ngày qua: uống đủ \(summary.taken) trên \(summary.total) cữ").font(.title3).foregroundStyle(Color.ink2)
                if streak >= 2 {
                    Label("\(streak) ngày liền uống đủ thuốc", systemImage: "flame.fill").font(.title3.weight(.bold)).foregroundStyle(Color.waitAmber)
                }
                SecondaryButton(title: tr("Báo cáo cho bác sĩ"), icon: "doc.text") { showReport = true }
                ForEach(Array(days.enumerated()), id: \.element) { back, day in
                    let keys = snap.keys(on: day, now: now)
                    if !keys.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(label(day, back: back, calendar: snap.calendar))
                                .font(.title3.weight(.semibold)).foregroundStyle(Color.ink2).padding(.leading, 8)
                            DoseTable(snap: snap, keys: keys, now: now, meds: meds, showLate: true, showDuplicates: true)
                        }
                    }
                }
            }
            .padding(16)
        }
    }

    /// "Hôm nay, 15 tháng 10", "Hôm qua, 14 tháng 10", "Thứ Ba, 13 tháng 10".
    private func label(_ day: DayStamp, back: Int, calendar: Calendar) -> String {
        switch back {
        case 0: tr("Hôm nay, ") + dayText(day)
        case 1: tr("Hôm qua, ") + dayText(day)
        default: weekdayDayText(day, calendar: calendar)
        }
    }
}
