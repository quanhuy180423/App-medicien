import MedicineCore
import SwiftData
import SwiftUI

/// Màn Báo thức trong app: mỗi thuốc chưa uống một thẻ, xác nhận một lần cho cả cữ.
struct DoseAlarmView: View {
    let key: DoseKey

    @Environment(\.modelContext) private var modelContext
    @Environment(AppRouter.self) private var router
    @Environment(\.dynamicTypeSize) private var typeSize
    // Các @Query này làm view dựng lại khi dữ liệu đổi; `snapshot` đọc lại từ context.
    @Query private var meds: [Medication]
    @Query private var records: [IntakeRecord]
    // Chỉ tính một lần khi hiện (và sau khi hoàn tác), không tính lại mỗi phút.
    @State private var ticked: Set<UUID> = []
    @State private var warnings: [UUID: Date] = [:]
    @State private var done: DoseDoneView.Summary?
    @State private var saveFailed = false

    var body: some View {
        Group {
            if let done {
                DoseDoneView(summary: done, onFinish: close, onUndo: undo)
            } else {
                TimelineView(.everyMinute) { alarm(now: $0.date) }
            }
        }
        // Nền che vùng thanh trạng thái để nội dung cuộn không chạy xuống dưới giờ và pin.
        .safeAreaInset(edge: .top, spacing: 0) { Color.clear.frame(height: 0).background(Color.bg) }
        .foregroundStyle(Color.ink)
        .background(Color.bg.ignoresSafeArea())
        .preferredColorScheme(.light)
        .onAppear(perform: resetTicks)
        .alert("Chưa lưu được", isPresented: $saveFailed) { Button("Đóng", role: .cancel) {} } message: {
            Text("Lần uống này chưa được ghi lại. Hãy thử lại, đừng uống thêm.")
        }
        // Rung một lần khi ghi uống xong; hoàn tác (done về nil) thì không rung.
        .sensoryFeedback(trigger: done?.at) { _, at in at == nil ? nil : .success }
    }

    private var service: DoseService { DoseService(context: modelContext) }

    /// Thuốc của cữ chưa được ghi nhận.
    private var pending: [(plan: MedPlan, med: Medication, pills: Int)] {
        _ = records.count
        let snap = service.snapshot()
        let items: [(plan: MedPlan, med: Medication, pills: Int)] = snap.scheduledMeds(at: key, now: .now)
            .filter { p in !snap.intakes.contains { $0.medID == p.id && $0.key == key } }
            .compactMap { p in meds.first { $0.id == p.id }.map { (p, $0, snap.pills(p, at: key)) } }
        // Thuốc "Mới uống lúc" lên đầu để thấy ngay. `warnings` không đổi khi bấm chọn nên thẻ không nhảy chỗ.
        return items.filter { warnings[$0.plan.id] != nil } + items.filter { warnings[$0.plan.id] == nil }
    }

    /// Từ lần nhắc thứ 2 trở đi hiện biến thể "Reo lại": cùng logic chọn và xác nhận, chỉ khác bố cục.
    private func alarm(now: Date) -> some View {
        let pending = pending
        let chosen = pending.filter { ticked.contains($0.plan.id) }
        let snap = service.snapshot()
        let ring = snap.ringNumber(of: key, now: now)
        // Cữ uống thiếu (mở từ "Uống nốt") im lặng: không reo, không hoãn, không bỏ qua, nên luôn dùng bố cục thường.
        let partial: Bool = { if case .partial = snap.status(of: key, now: now) { true } else { false } }()
        let reRing = ring >= 2 && !partial
        let last = reRing && ring >= snap.reminder.maxRings
        let late = max(0, Int(now.timeIntervalSince(key.start(times: snap.times, calendar: snap.calendar)) / 60))
        return ScrollView {
            VStack(spacing: 16) {
                if reRing {
                    Label("Đã trễ \(late) phút", systemImage: "clock.fill")
                        .font(.title2.weight(.bold)).foregroundStyle(Color.danger)
                        .padding(.horizontal, 16).padding(.vertical, 8)
                        .background(Color.dangerBg, in: RoundedRectangle(cornerRadius: 28))
                    Text("Chưa uống thuốc cữ \(key.slot.title.lowercased())")
                        .font(.largeTitle.weight(.bold)).multilineTextAlignment(.center)
                    Text("Nhắc lần \(ring) trên \(snap.reminder.maxRings)").font(.title2).foregroundStyle(Color.ink2)
                    if last { Text("Đây là lần nhắc cuối.").font(.title2.weight(.bold)).foregroundStyle(Color.danger) }
                } else {
                    Label("Đến giờ uống thuốc", systemImage: "bell.fill")
                        .font(.title2.weight(.bold)).foregroundStyle(Color.accent)
                    Text("\(key.slot.title) · \(snap.times[key.slot].text)").font(.largeTitle.weight(.bold))
                    Text("Uống \(pending.count) loại dưới đây").font(.title2).foregroundStyle(Color.ink2)
                }
                if pending.isEmpty {
                    Text("Cữ này đã uống xong").font(.title2.weight(.bold)).foregroundStyle(Color.okGreen).padding(.top, 24)
                }
                // Chữ cỡ trợ năng: hai cột không đủ chỗ, dùng một cột như bố cục thường.
                if reRing && !typeSize.isAccessibilitySize {
                    // Grid (không phải LazyVGrid) để hai thẻ cùng hàng cao bằng nhau, xếp từ trên xuống.
                    Grid(horizontalSpacing: 12, verticalSpacing: 12) {
                        ForEach(Array(stride(from: 0, to: pending.count, by: 2)), id: \.self) { i in
                            GridRow(alignment: .top) {
                                card(pending[i].med, plan: pending[i].plan, pills: pending[i].pills, grid: true)
                                if i + 1 < pending.count { card(pending[i + 1].med, plan: pending[i + 1].plan, pills: pending[i + 1].pills, grid: true) } else { Color.clear }
                            }
                        }
                    }
                } else {
                    ForEach(pending, id: \.plan.id) { card($0.med, plan: $0.plan, pills: $0.pills, grid: false) }
                }
            }
            .padding(16)
        }
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 8) {
                if !pending.isEmpty {
                    BigButton(title: chosen.count == pending.count ? "Đã uống cả \(pending.count) loại" : "Đã uống \(chosen.count) loại đã chọn") {
                        confirm(chosen.map(\.plan.id))
                    }
                    .disabled(chosen.isEmpty)
                    // Lần nhắc cuối: hết chuỗi nhắc nên không còn hoãn, chỉ bỏ qua.
                    // Cùng `now` với phần hiển thị: nút không được tính lại lần nhắc lúc chạm.
                    LinkButton(title: partial ? "Xong" : last ? "Bỏ qua cữ này" : "Nhắc lại sau \(Int(snap.reminder.interval / 60)) phút") {
                        if partial {} else if last { service.skip(key, at: now) } else { service.snooze(key, from: now) }
                        close()
                    }
                    // "Xong" của cữ uống thiếu đã không ghi gì.
                    if router.openedFromWidget, !partial { LinkButton(title: "Đóng, chưa ghi gì", action: close) }
                } else {
                    LinkButton(title: "Xong", action: close)
                }
            }
            .padding(.horizontal, 16).padding(.top, 8)
            .background(Color.bg)
            // Nút đáy cố định: chặn ở cỡ này để không che mất thẻ thuốc và cảnh báo (AC-138).
            .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        }
    }

    private func card(_ med: Medication, plan: MedPlan, pills: Int, grid: Bool) -> some View {
        let on = ticked.contains(plan.id)
        let tick = Image(systemName: on ? "checkmark.circle.fill" : "circle")
            .font(.largeTitle).foregroundStyle(on ? Color.okGreen : Color.outline)
            .accessibilityHidden(true)
        let info = VStack(alignment: .leading, spacing: 4) {
            Text(med.shownName).font(grid ? .title2.weight(.bold) : .title.weight(.bold))
            if let last = warnings[plan.id] {
                Label("Mới uống lúc \(hmm(last))", systemImage: "exclamationmark.triangle.fill")
                    .font(.title3.weight(.bold)).foregroundStyle(Color.danger)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.dangerBg, in: RoundedRectangle(cornerRadius: 12))
            }
            Text("\(pills) viên").font(grid ? .title3 : .title2).foregroundStyle(Color.ink2)
            // VoiceOver đã đọc trạng thái qua `accessibilityValue`.
            Text(on ? "Sẽ ghi đã uống" : "Chưa chọn")
                .font(.title3.weight(.semibold)).foregroundStyle(on ? Color.okGreen : Color.ink2)
                .accessibilityHidden(true)
        }
        return Button {
            if on { ticked.remove(plan.id) } else { ticked.insert(plan.id) }
        } label: {
            Card {
                // Chỉ ảnh được mờ khi chưa chọn; tên, số viên và cảnh báo luôn rõ (AC-136).
                MedPhoto(data: med.photo, label: med.shownName).frame(height: grid ? 150 : 170)
                    .opacity(on ? 1 : 0.5)
                    .overlay(alignment: .topTrailing) {
                        if grid { tick.padding(4).background(.white, in: Circle()).padding(6) }
                    }
                if grid {
                    info
                } else if typeSize.isAccessibilitySize {
                    tick
                    info
                } else {
                    HStack { info; Spacer(); tick }
                }
            }
            .outlined(RoundedRectangle(cornerRadius: 24), color: on ? .okGreen : .outline, width: on ? 3 : 1.5)
            .frame(maxHeight: grid ? .infinity : nil, alignment: .top)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityValue(on ? "Đã chọn" : "Bỏ chọn")
    }

    private func resetTicks() {
        let snap = service.snapshot()
        warnings = snap.spacingWarnings(at: key, now: .now)
        ticked = Set(pending.map(\.plan.id)).subtracting(warnings.keys)
    }

    private func confirm(_ ids: [UUID]) {
        let now = Date.now
        let items = pending.filter { ids.contains($0.plan.id) }
        // Đã không còn thuốc chờ (xác nhận từ nơi khác, hoặc bấm đúp): không tạo màn Đã uống rỗng.
        guard !items.isEmpty else { return }
        let snoozedUntil = service.snapshot().snoozes[key]
        guard service.confirm(key, medIDs: items.map(\.plan.id), at: now) else { return saveFailed = true }
        done = .init(key: key, at: now, medIDs: items.map(\.plan.id),
                     items: items.map { "\($0.med.shownName) \($0.pills) viên" }, snoozedUntil: snoozedUntil)
    }

    private func undo() {
        guard let summary = done else { return }
        service.undo(summary.key, medIDs: summary.medIDs, snoozedUntil: summary.snoozedUntil)
        done = nil
        resetTicks()
    }

    private func close() { router.presentedDose = nil }
}
