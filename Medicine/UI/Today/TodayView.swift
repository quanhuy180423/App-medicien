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
    @Environment(\.openURL) private var openURL
    /// Cữ chờ hộp "Bấm nhầm"; `skipped` chọn huỷ bỏ qua thay vì huỷ ghi nhận uống.
    @State private var undo: (key: DoseKey, skipped: Bool)?
    // Chỉ để Hôm nay dựng lại khi Cài đặt đổi (giờ cữ, ngày báo sắp hết).
    @AppStorage("appSettings") private var settingsBlob: Data?
    @State private var adding = false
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
            .fullScreenCover(isPresented: $adding) { NewMedFlow() }
            .confirmationDialog(undo?.skipped == true ? "Cữ này đã bỏ qua" : "Cữ này đã uống rồi",
                                isPresented: Binding(get: { undo != nil }, set: { if !$0 { undo = nil } }),
                                titleVisibility: .visible, presenting: undo) { u in
                if u.skipped {
                    Button("Bấm nhầm, chưa bỏ qua", role: .destructive) { DoseService(context: modelContext).unskip(u.key) }
                } else {
                    Button("Bấm nhầm, chưa uống", role: .destructive) { DoseService(context: modelContext).undo(u.key) }
                }
            } message: { u in
                Text(u.skipped ? "Huỷ ghi nhận bỏ qua cữ \(u.key.slot.title.lowercased())."
                               : "Xoá ghi nhận cữ \(u.key.slot.title.lowercased()) và trả lại số viên.")
            }
        }
        .task { for await state in AlarmManager.shared.authorizationUpdates { alarmAuth = state } }
    }

    private func content(now: Date) -> some View {
        _ = (records.count, snoozes.count, settingsBlob)
        let snap = DoseService(context: modelContext).snapshot(meds: meds)
        let today = DayStamp(now, calendar: snap.calendar)
        return ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(dateText(now, calendar: snap.calendar)).font(.title2).foregroundStyle(Color.ink2)
                if alarmAuth != .authorized { alarmPermissionCard }
                if meds.isEmpty {
                    emptyState
                } else {
                    featuredCard(snap, today: today, now: now)
                    ForEach(lowStock(snap, now: now), id: \.id) { lowStockCard($0, snap: snap, now: now) }
                    scheduleTable(snap, today: today, now: now)
                }
            }
            .padding(16)
        }
    }

    // MARK: - Pieces

    private var emptyState: some View {
        VStack(spacing: 20) {
            Text("Chưa có thuốc nào").font(.title.weight(.bold)).padding(.top, 40)
            BigButton(title: "Thêm thuốc", icon: "plus") { adding = true }
        }
        .frame(maxWidth: .infinity)
    }

    /// Hiện cả khi chưa trả lời hộp xin quyền lẫn khi đã từ chối.
    private var alarmPermissionCard: some View {
        Card {
            Label("Chưa bật chuông báo thức", systemImage: "bell.slash.fill")
                .font(.title2.weight(.bold)).foregroundStyle(Color.waitAmber)
            Text("Không có chuông, app không nhắc được mẹ uống thuốc.").font(.title3).foregroundStyle(Color.ink2)
            BigButton(title: "Mở Cài đặt") {
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            }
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
        snap.lowStockMeds(days: AppSettings.load().lowStockDays, now: now)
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

    private func scheduleTable(_ snap: Snapshot, today: DayStamp, now: Date) -> some View {
        let keys = snap.keys(on: today, now: now)
        return VStack(spacing: 0) {
            ForEach(Array(keys.enumerated()), id: \.element) { i, key in
                if i > 0 { Divider().overlay(Color.divider).padding(.leading, 16) }
                let status = snap.status(of: key, now: now)
                let row = HStack {
                    Text(key.slot.title).font(.title2.weight(.semibold))
                    Spacer()
                    if let status {
                        StatusLabel(status: status, slot: key.slot, short: true, retrying: snap.ringNumber(of: key, now: now) >= 2)
                    }
                }
                .padding(16)
                .contentShape(Rectangle())
                switch status {
                case .taken, .partial: Button { undo = (key, false) } label: { row }.buttonStyle(.plain)
                case .skipped: Button { undo = (key, true) } label: { row }.buttonStyle(.plain)
                default: row
                }
            }
        }
        .background(.white, in: RoundedRectangle(cornerRadius: 20))
    }

    // MARK: - Helpers

    private func medication(_ id: UUID) -> Medication? { meds.first { $0.id == id } }

    private func name(_ id: UUID) -> String {
        guard let med = medication(id) else { return "Thuốc" }
        return med.displayName(index: med.prescription?.meds.firstIndex(of: med) ?? 0)
    }

    private func dateText(_ date: Date, calendar: Calendar) -> String {
        let weekdays = ["Chủ Nhật", "Thứ Hai", "Thứ Ba", "Thứ Tư", "Thứ Năm", "Thứ Sáu", "Thứ Bảy"]
        return weekdays[calendar.component(.weekday, from: date) - 1] + ", " + dayText(DayStamp(date, calendar: calendar))
    }
}
