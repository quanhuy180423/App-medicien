import AlarmKit
import MedicineCore
import SwiftData
import SwiftUI

struct TodayView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(AppRouter.self) private var router
    // Các @Query này làm view dựng lại khi dữ liệu đổi; `snapshot` đọc lại từ context.
    @Query private var meds: [Medication]
    @Query private var records: [IntakeRecord]
    @Query private var snoozes: [DoseSnooze]
    @Query private var courses: [Course]
    @Environment(\.openURL) private var openURL
    // Chỉ để Hôm nay dựng lại khi Cài đặt đổi (giờ cữ, ngày báo sắp hết).
    @AppStorage("appSettings") private var settingsBlob: Data?
    // "Đã hiểu" của biểu ngữ uống trùng: khoá (thuốc, ngày, cữ) → số ghi nhận lúc bấm; chỉ trên máy này, lưu qua lần mở lại.
    @AppStorage("duplicateDismissed") private var dismissedBlob: Data?
    @State private var creating = false
    @State private var alarmAuth = AlarmManager.shared.authorizationState

    var body: some View {
        NavigationStack {
            TimelineView(.everyMinute) { timeline in
                content(now: timeline.date)
            }
            .background(Color.bg)
            .navigationTitle("Hôm nay")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink("Cài đặt") { SettingsView() }.font(.title3.weight(.semibold))
                }
            }
            .navigationDestination(for: Medication.self) { MedicationDetailView(med: $0) }
            .sheet(isPresented: $creating) { NewGroupView { _ in router.tab = .cabinet } }
        }
        .task { for await state in AlarmManager.shared.authorizationUpdates { alarmAuth = state } }
    }

    private func content(now: Date) -> some View {
        _ = (records.count, snoozes.count, courses.count, settingsBlob, dismissedBlob)
        let snap = DoseService(context: modelContext).snapshot()
        let today = DayStamp(now, calendar: snap.calendar)
        return ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(dateText(now, calendar: snap.calendar)).font(.title2).foregroundStyle(Color.ink2)
                ForEach(duplicates(today: today, calendar: snap.calendar), id: \.id) { duplicateCard($0, today: today, calendar: snap.calendar) }
                SameNameWarnings()
                if snap.meds.isEmpty { emptyState } else { featuredCard(snap, today: today, now: now) }
                if alarmAuth != .authorized { alarmPermissionCard }
                if !snap.meds.isEmpty {
                    ForEach(lowStock(snap, now: now), id: \.id) { lowStockCard($0, snap: snap, now: now) }
                    DoseTable(snap: snap, keys: snap.keys(on: today, now: now), now: now, meds: meds)
                }
                ForEach(unratedCourses) { ratingCard($0) }
            }
            .padding(16)
        }
    }

    // MARK: - Pieces

    private var emptyState: some View {
        VStack(spacing: 20) {
            Text("Chưa có thuốc nào").font(.title.weight(.bold)).padding(.top, 40)
            BigButton(title: "Tạo nhóm thuốc", icon: "plus") { creating = true }
        }
        .frame(maxWidth: .infinity)
    }

    /// Chỉ ngày hôm nay, chưa "Đã hiểu"; thuốc đã xoá không hiện (DoseService bỏ ghi nhận của thuốc không còn).
    private func duplicates(today: DayStamp, calendar: Calendar) -> [DuplicateDose] {
        let dismissed = dismissedBlob.flatMap { try? JSONDecoder().decode([String: Int].self, from: $0) } ?? [:]
        return DuplicateDose.find(DoseService(context: modelContext).allMedsSnapshot().intakes, day: today).filter { !$0.isDismissed(dismissed) }
    }

    private func duplicateCard(_ dose: DuplicateDose, today: DayStamp, calendar: Calendar) -> some View {
        let text = dose.message(name: name(dose.medID), calendar: calendar)
        return Card(tint: .dangerBg) {
            Label(text, systemImage: "exclamationmark.triangle.fill")
                .font(.title3.weight(.bold)).foregroundStyle(Color.danger)
                .accessibilityLabel("Cảnh báo: \(text)")
            SecondaryButton(title: "Đã hiểu") {
                let old = dismissedBlob.flatMap { try? JSONDecoder().decode([String: Int].self, from: $0) } ?? [:]
                dismissedBlob = try? JSONEncoder().encode(dose.dismissing(old, today: today))
            }
        }
    }

    /// Hiện cả khi chưa trả lời hộp xin quyền lẫn khi đã từ chối.
    private var alarmPermissionCard: some View {
        Card {
            Label("Chưa bật chuông báo thức", systemImage: "bell.slash.fill")
                .font(.title2.weight(.bold)).foregroundStyle(Color.waitAmber)
            Text("Không có chuông, app không nhắc uống thuốc được.").font(.title3).foregroundStyle(Color.ink2)
            SecondaryButton(title: "Mở Cài đặt") {
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            }
        }
    }

    /// Đợt đã đóng chưa chấm và chưa bị "Bỏ qua", mới kết thúc ở trên.
    private var unratedCourses: [Course] {
        courses.filter { !$0.isGone && !$0.isOpen && $0.rating == nil && !$0.ratingDismissed }
            .sorted { $0.endDate! > $1.endDate! }
    }

    private func ratingCard(_ course: Course) -> some View {
        Card {
            Text("Nhóm \(course.group?.name ?? "") đã xong, chấm điểm nhé").font(.title2.weight(.bold))
            SecondaryButton(title: "Chấm điểm") { router.ratingCourse = course }
            LinkButton(title: "Bỏ qua") { DoseService(context: modelContext).dismissRating(course) }
        }
    }

    @ViewBuilder
    private func featuredCard(_ snap: Snapshot, today: DayStamp, now: Date) -> some View {
        if let key = snap.featured(now: now), let status = snap.status(of: key, now: now) {
            let pending = snap.scheduledMeds(at: key, now: now).filter { m in
                !snap.intakes.contains { $0.medID == m.id && $0.key == key }
            }
            Card {
                if let first = pending.first { MedPhoto(data: medication(first.id)?.photo, label: name(first.id)).frame(height: 200) }
                Text("Tiếp theo · \(pending.count) loại thuốc").font(.title3).foregroundStyle(Color.ink2)
                Text("\(key.slot.title) · \(snap.times[key.slot].text)").font(.title.weight(.bold))
                StatusLabel(status: status, slot: key.slot)
                switch status {
                case .due, .snoozed: BigButton(title: "Uống ngay") { router.presentedDose = key }
                case .partial: BigButton(title: "Uống nốt") { router.presentedDose = key }
                default: EmptyView()
                }
            }
        } else if !snap.keys(on: today, now: now).isEmpty {
            let allTaken = snap.keys(on: today, now: now).allSatisfy { if case .taken = snap.status(of: $0, now: now) { true } else { false } }
            Card {
                Label(allTaken ? "Hôm nay đã uống xong" : "Hôm nay đã hết cữ", systemImage: allTaken ? "checkmark.circle" : "moon.stars")
                    .font(.title2.weight(.bold)).foregroundStyle(allTaken ? Color.okGreen : Color.ink2)
                if let next = snap.keys(on: today.adding(days: 1, calendar: snap.calendar), now: now).first {
                    Text("Ngày mai: \(next.slot.title) · \(snap.times[next.slot].text)").font(.title3).foregroundStyle(Color.ink2)
                }
            }
        }
    }

    private func lowStock(_ snap: Snapshot, now: Date) -> [MedPlan] {
        DoseService(context: modelContext).lowStockMeds(snap, now: now)
    }

    @ViewBuilder
    private func lowStockCard(_ plan: MedPlan, snap: Snapshot, now: Date) -> some View {
        let days = snap.daysCovered(plan, now: now)
        let card = Card {
            Label(days == 0 ? "\(name(plan.id)) đã hết thuốc" : "\(name(plan.id)) chỉ còn đủ \(days) ngày",
                  systemImage: "exclamationmark.triangle.fill")
                .font(.title2.weight(.bold)).foregroundStyle(Color.waitAmber)
            if let end = snap.lastCoveredDay(plan, now: now) {
                Text("Đủ đến ngày \(dayText(end)). Mua thêm rồi bấm vào đây để cộng số viên.").font(.title3).foregroundStyle(Color.ink2)
            }
        }
        if let med = medication(plan.id) {
            // Theo giá trị, không theo nguồn: thẻ biến mất khi hết "sắp hết" mà màn chi tiết không bị đóng giữa chừng.
            NavigationLink(value: med) { card }.buttonStyle(.plain)
        } else {
            card
        }
    }

    // MARK: - Helpers

    private func medication(_ id: UUID) -> Medication? { meds.first { $0.id == id } }

    private func name(_ id: UUID) -> String { medication(id)?.shownName ?? "Thuốc" }

    private func dateText(_ date: Date, calendar: Calendar) -> String { weekdayDayText(DayStamp(date, calendar: calendar), calendar: calendar) }
}
