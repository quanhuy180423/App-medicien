import MedicineCore
import SwiftData
import SwiftUI

/// Màn Báo thức trong app: mỗi thuốc chưa uống một thẻ, xác nhận một lần cho cả cữ.
struct DoseAlarmView: View {
    let key: DoseKey

    @Environment(\.modelContext) private var modelContext
    @Environment(AppRouter.self) private var router
    // Các @Query này làm view dựng lại khi dữ liệu đổi; `snapshot` đọc lại từ context.
    @Query private var meds: [Medication]
    @Query private var records: [IntakeRecord]
    // Chỉ tính một lần khi hiện (và sau khi hoàn tác), không tính lại mỗi phút.
    @State private var ticked: Set<UUID> = []
    @State private var warnings: [UUID: Date] = [:]
    @State private var done: DoseDoneView.Summary?

    var body: some View {
        Group {
            if let done {
                DoseDoneView(summary: done, onFinish: close, onUndo: undo)
            } else {
                alarm
            }
        }
        .foregroundStyle(Color.ink)
        .background(Color.bg.ignoresSafeArea())
        .preferredColorScheme(.light)
        .onAppear(perform: resetTicks)
    }

    private var service: DoseService { DoseService(context: modelContext) }

    /// Thuốc của cữ chưa được ghi nhận.
    private var pending: [(plan: MedPlan, med: Medication)] {
        _ = records.count
        let snap = service.snapshot(meds: meds)
        return snap.scheduledMeds(at: key, now: .now)
            .filter { p in !snap.intakes.contains { $0.medID == p.id && $0.key == key } }
            .compactMap { p in meds.first { $0.id == p.id }.map { (p, $0) } }
    }

    private var alarm: some View {
        let pending = pending
        let chosen = pending.filter { ticked.contains($0.plan.id) }
        return ScrollView {
            VStack(spacing: 16) {
                Label("Đến giờ uống thuốc", systemImage: "bell.fill")
                    .font(.title2.weight(.bold)).foregroundStyle(Color.accent)
                Text("\(key.slot.title) · \(AppSettings.load().times[key.slot].text)")
                    .font(.largeTitle.weight(.bold))
                Text("Uống \(pending.count) loại dưới đây").font(.title2).foregroundStyle(Color.ink2)
                if pending.isEmpty {
                    Text("Cữ này đã uống xong").font(.title2.weight(.bold)).foregroundStyle(Color.okGreen).padding(.top, 24)
                }
                ForEach(pending, id: \.plan.id) { card($0.med, plan: $0.plan) }
            }
            .padding(16)
        }
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 4) {
                if !pending.isEmpty {
                    BigButton(title: chosen.count == pending.count ? "Đã uống cả \(pending.count) loại" : "Đã uống \(chosen.count) loại đã chọn") {
                        confirm(chosen.map(\.plan.id))
                    }
                    .disabled(chosen.isEmpty)
                    LinkButton(title: "Nhắc lại sau 10 phút") {
                        service.snooze(key)
                        close()
                    }
                } else {
                    LinkButton(title: "Xong", action: close)
                }
            }
            .padding(.horizontal, 16).padding(.top, 8)
            .background(Color.bg)
        }
    }

    private func card(_ med: Medication, plan: MedPlan) -> some View {
        let on = ticked.contains(plan.id)
        return Button {
            if on { ticked.remove(plan.id) } else { ticked.insert(plan.id) }
        } label: {
            Card {
                MedPhoto(data: med.photo, label: med.shownName).frame(height: 170)
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(med.shownName).font(.title.weight(.bold))
                        Text("\(plan.pills(at: key.slot)) viên").font(.title2).foregroundStyle(Color.ink2)
                        if let last = warnings[plan.id] {
                            Label("Mới uống lúc \(hmm(last))", systemImage: "exclamationmark.triangle.fill")
                                .font(.title3.weight(.bold)).foregroundStyle(Color.waitAmber)
                        }
                    }
                    Spacer()
                    Image(systemName: on ? "checkmark.circle.fill" : "circle")
                        .font(.largeTitle).foregroundStyle(on ? Color.okGreen : Color.ink2)
                }
            }
            .opacity(on ? 1 : 0.4)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityValue(on ? "Đã chọn" : "Bỏ chọn")
    }

    private func resetTicks() {
        let snap = service.snapshot(meds: meds)
        warnings = snap.spacingWarnings(at: key, now: .now)
        ticked = Set(pending.map(\.plan.id)).subtracting(warnings.keys)
    }

    private func confirm(_ ids: [UUID]) {
        let now = Date.now
        let items = pending.filter { ids.contains($0.plan.id) }
        // Đã không còn thuốc chờ (xác nhận từ nơi khác, hoặc bấm đúp): không tạo màn Đã uống rỗng.
        guard !items.isEmpty else { return }
        service.confirm(key, medIDs: items.map(\.plan.id), at: now)
        done = .init(key: key, at: now, medIDs: items.map(\.plan.id),
                     items: items.map { "\($0.med.shownName) \($0.plan.pills(at: key.slot)) viên" })
    }

    private func undo() {
        guard let summary = done else { return }
        service.undo(summary.key, medIDs: summary.medIDs)
        done = nil
        resetTicks()
    }

    private func close() { router.presentedDose = nil }
}
