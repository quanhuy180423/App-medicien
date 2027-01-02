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
    @Query private var care: [CareRecord]
    @Environment(\.openURL) private var openURL
    // Chỉ để Hôm nay dựng lại khi Cài đặt đổi (giờ cữ, ngày báo sắp hết).
    @AppStorage("appSettings") private var settingsBlob: Data?
    // "Đã hiểu" của biểu ngữ uống trùng: khoá (thuốc, ngày, cữ) → số ghi nhận lúc bấm; chỉ trên máy này, lưu qua lần mở lại.
    @AppStorage("duplicateDismissed") private var dismissedBlob: Data?
    @State private var creating = false
    @State private var restocking: Medication?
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
            .sheet(item: $restocking) { RestockView(med: $0) }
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
                // Đang có cữ phải uống thì nút uống đứng trước thẻ "hết thuốc", không để bị đẩy xuống dưới màn.
                let dueNow = snap.featured(now: now).flatMap { snap.status(of: $0, now: now) }.map { $0 == .due } ?? false
                if dueNow { featuredCard(snap, today: today, now: now) }
                ForEach(unratedCourses.filter(ranOut)) { ranOutCard($0) }
                if snap.meds.isEmpty {
                    // Đã có thẻ hết thuốc thì không mời tạo nhóm: dễ thành hai nhóm cùng một thuốc.
                    if !unratedCourses.contains(where: ranOut) { emptyState }
                } else if !dueNow { featuredCard(snap, today: today, now: now) }
                if alarmAuth != .authorized { alarmPermissionCard }
                visitCard(now: now)
                expiredCards(snap, today: today)
                if !snap.meds.isEmpty {
                    ForEach(lowStock(snap, now: now), id: \.id) { lowStockCard($0, snap: snap, now: now) }
                    DoseTable(snap: snap, keys: snap.keys(on: today, now: now), now: now, meds: meds)
                    offTodayCard(snap, today: today, now: now)
                }
                ForEach(unratedCourses.filter { !ranOut($0) }) { ratingCard($0) }
            }
            .padding(16)
        }
    }

    // MARK: - Pieces

    private var emptyState: some View {
        VStack(spacing: 20) {
            Text("Không có thuốc đang uống").font(.title.weight(.bold)).padding(.top, 40)
            BigButton(title: tr("Tạo nhóm thuốc"), icon: "plus") { creating = true }
            // Máy mới tinh: lối đi thẳng tới khôi phục, trước khi lỡ tạo thuốc rồi không khôi phục được nữa.
            if meds.isEmpty {
                NavigationLink { BackupView() } label: {
                    Text("Khôi phục từ file sao lưu").font(.title2.weight(.semibold)).foregroundStyle(Color.accent)
                        .frame(maxWidth: .infinity, minHeight: 56).contentShape(Rectangle())
                }
            }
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
            SecondaryButton(title: tr("Đã hiểu")) {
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
            SecondaryButton(title: tr("Mở Cài đặt")) {
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            }
        }
    }

    /// Đợt đã đóng chưa chấm và chưa bị "Bỏ qua", mới kết thúc ở trên.
    private var unratedCourses: [Course] {
        courses.filter { !$0.isGone && !$0.isOpen && $0.rating == nil && !$0.ratingDismissed }
            .sorted { $0.endDate! > $1.endDate! }
    }

    /// Đợt tự đóng vì hết viên, nhóm chưa dùng lại.
    private func ranOut(_ course: Course) -> Bool {
        guard let group = course.group else { return false }
        return course.autoClosed && course.plannedDoses == nil && !group.isActive && group.currentCourse == course
    }

    /// Hết viên không có nghĩa là hết bệnh: thuốc huyết áp, tiểu đường phải uống tiếp.
    private func ranOutCard(_ course: Course) -> some View {
        Card(tint: .lowBg) {
            Label("Nhóm \(course.group?.name ?? "") đã hết thuốc, app dừng nhắc", systemImage: "exclamationmark.triangle.fill")
                .font(.title2.weight(.bold)).foregroundStyle(Color.lowInk)
            Text("Thuốc uống lâu dài thì đừng tự ngưng. Mua thêm rồi bấm nút dưới đây, app sẽ nhắc tiếp theo lịch cũ.").font(.title3)
            ForEach(course.liveMeds) { med in
                SecondaryButton(title: tr("Đã mua thêm \(med.shownName)"), icon: "plus") { restocking = med }
            }
            SecondaryButton(title: tr("Đã uống xong, chấm điểm")) { router.ratingCourse = course }
            LinkButton(title: tr("button.skip", "Bỏ qua")) { DoseService(context: modelContext).dismissRating(course) }
        }
    }

    private func ratingCard(_ course: Course) -> some View {
        Card {
            Text("Nhóm \(course.group?.name ?? "") đã xong, chấm điểm nhé").font(.title2.weight(.bold))
            SecondaryButton(title: tr("Chấm điểm")) { router.ratingCourse = course }
            LinkButton(title: tr("button.skip", "Bỏ qua")) { DoseService(context: modelContext).dismissRating(course) }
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
                let waiting = snap.pendingPeople(at: key, now: now)
                if waiting != [""] { Text(tr("Còn thuốc của ") + joinVi(waiting.map { $0.isEmpty ? tr("tôi") : $0 })).font(.title3.weight(.semibold)) }
                // App đã khuyên bỏ các liều còn lại thì nút không được giục uống.
                let advice = snap.lateAdvice(at: key, names: (try? DoseService(context: modelContext).medNames()) ?? [:], now: now)
                let skipAll = pending.allSatisfy { if case .skip = advice[$0.id] { true } else { false } }
                switch status {
                case .due where skipAll, .snoozed where skipAll, .partial where skipAll: BigButton(title: tr("Xem lời dặn")) { router.presentedDose = key }
                case .due, .snoozed: BigButton(title: tr("Uống ngay")) { router.presentedDose = key }
                case .partial: BigButton(title: tr("Uống nốt")) { router.presentedDose = key }
                default: EmptyView()
                }
            }
        } else if !snap.keys(on: today, now: now).isEmpty {
            let allTaken = snap.keys(on: today, now: now).allSatisfy { if case .taken = snap.status(of: $0, now: now) { true } else { false } }
            Card {
                Label(allTaken ? "Hôm nay đã uống xong" : "Hôm nay đã hết cữ", systemImage: allTaken ? "checkmark.circle" : "moon.stars")
                    .font(.title2.weight(.bold)).foregroundStyle(allTaken ? Color.okGreen : Color.ink2)
                nextLine(snap, today: today, now: now)
                let streak = allTaken ? DoseService(context: modelContext).allMedsSnapshot().fullDayStreak(now: now) : 0
                if streak >= 2 {
                    Label("\(streak) ngày liền uống đủ thuốc", systemImage: "flame.fill").font(.title3.weight(.bold)).foregroundStyle(Color.waitAmber)
                }
            }
        } else {
            Card {
                Label("Hôm nay không có cữ thuốc", systemImage: "calendar").font(.title2.weight(.bold)).foregroundStyle(Color.ink2)
                nextLine(snap, today: today, now: now)
            }
        }
    }

    /// "Ngày mai: Sáng · 8:00" hoặc "Lần tới: Thứ Hai, 19 tháng 10 · Sáng · 8:00".
    @ViewBuilder
    private func nextLine(_ snap: Snapshot, today: DayStamp, now: Date) -> some View {
        let tomorrow = today.adding(days: 1, calendar: snap.calendar)
        if let next = snap.nextKey(from: tomorrow, now: now) {
            let day = next.day == tomorrow ? tr("Ngày mai: ") : tr("Lần tới: \(weekdayDayText(next.day, calendar: snap.calendar)) · ")
            Text("\(day)\(next.slot.title) · \(snap.times[next.slot].text)").font(.title3).foregroundStyle(Color.ink2)
        }
    }

    /// Thuốc không uống mỗi ngày mà hôm nay nghỉ: nói rõ để không ai uống thêm.
    @ViewBuilder
    private func offTodayCard(_ snap: Snapshot, today: DayStamp, now: Date) -> some View {
        let paused = snap.meds.compactMap { med in med.pausedUntil(today).map { (id: med.id, day: $0) } }
        let off = snap.meds.filter { med in
            med.pausedUntil(today) == nil && med.rule?.includes(today) == false && today >= med.effectiveStart.day
                && !Slot.allCases.contains { snap.pills(med, at: DoseKey(day: today, slot: $0)) > 0 }
        }
        if !off.isEmpty || !paused.isEmpty {
            Card(tint: .lowBg) {
                Label("Hôm nay KHÔNG uống", systemImage: "hand.raised.fill").font(.title2.weight(.bold)).foregroundStyle(Color.lowInk)
                ForEach(paused, id: \.id) { item in
                    Text("\(name(item.id)): đang tạm ngưng, uống lại từ \(weekdayDayText(item.day, calendar: snap.calendar))").font(.title3)
                }
                ForEach(off, id: \.id) { med in
                    let next = med.rule!.next(from: today)
                    Text("\(name(med.id)): lần tới \(weekdayDayText(next, calendar: snap.calendar))").font(.title3)
                }
            }
        }
    }

    /// Thuốc trong lịch mà hộp đã quá hạn.
    @ViewBuilder
    private func expiredCards(_ snap: Snapshot, today: DayStamp) -> some View {
        let days = care.expiries
        ForEach(snap.meds, id: \.id) { plan in
            if let day = days[plan.id], let notice = ExpiryNotice(day, today: today), notice.expired,
               let med = meds.first(where: { !$0.isGone && $0.id == plan.id }) {
                ExpiryLabel(notice: notice, name: med.taggedName)
            }
        }
    }

    /// Tái khám trong 3 ngày tới, lần gần nhất của mỗi người.
    @ViewBuilder
    private func visitCard(now: Date) -> some View {
        let soon = Dictionary(grouping: care.care(Visit.self).filter { $0.date > now && $0.date < now.addingTimeInterval(3 * 86400) }) { $0.value.person ?? "" }
        ForEach(soon.values.compactMap { $0.min { $0.date < $1.date } }.sorted { $0.date < $1.date }) { visit in
            Card {
                Label("\(Visit.countdown(to: visit.date, now: now, calendar: .current)) \(visit.value.person.map { "\($0) " } ?? "")đi khám lúc \(hmm(visit.date))", systemImage: "calendar.badge.clock")
                    .font(.title2.weight(.bold)).foregroundStyle(Color.accent)
                Text(visit.value.title + (visit.value.place.isEmpty ? "" : ", \(visit.value.place)")).font(.title3)
                if !visit.value.note.isEmpty { Text(visit.value.note).font(.title3).foregroundStyle(Color.ink2) }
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

    private func name(_ id: UUID) -> String { medication(id)?.taggedName ?? tr("Thuốc") }

    private func dateText(_ date: Date, calendar: Calendar) -> String { weekdayDayText(DayStamp(date, calendar: calendar), calendar: calendar) }
}
