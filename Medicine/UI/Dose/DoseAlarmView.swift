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
    // Chọn sẵn khi hiện (và sau khi hoàn tác); sau đó mỗi phút chỉ bỏ chọn thuốc vừa có cảnh báo mới (`refreshAdvice`).
    @State private var ticked: Set<UUID> = []
    @State private var warnings: [UUID: Date] = [:]
    @State private var lateAdvice: [UUID: LateAdvice] = [:]
    @State private var done: DoseDoneView.Summary?
    @State private var saveFailed = false
    /// Cữ có thuốc của nhiều người: người đang uống; nil = chưa chọn.
    @State private var who: String?

    var body: some View {
        Group {
            if let done {
                let next = service.snapshot().pendingPeople(at: key, now: done.at).first { $0 != done.who }
                DoseDoneView(summary: done, next: next, onFinish: { if let next { turn(to: next) } else { close() } }, onLater: close, onUndo: undo)
            } else {
                TimelineView(.everyMinute) { context in
                    alarm(now: context.date)
                        .onChange(of: context.date, refreshAdvice)
                        .onChange(of: records.count, refreshAdvice)
                }
            }
        }
        // Nền che vùng thanh trạng thái để nội dung cuộn không chạy xuống dưới giờ và pin.
        .safeAreaInset(edge: .top, spacing: 0) { Color.clear.frame(height: 0).background(Color.bg) }
        .foregroundStyle(Color.ink)
        .background(Color.bg.ignoresSafeArea())
        .preferredColorScheme(.light)
        .onAppear(perform: resetTicks)
        .onDisappear { Speaker.shared.stop() }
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
        // Thuốc có cảnh báo lên đầu để thấy ngay. Cảnh báo không đổi khi bấm chọn nên thẻ không nhảy chỗ.
        func warned(_ id: UUID) -> Bool { warnings[id] != nil || lateAdvice[id] != nil }
        return items.filter { warned($0.plan.id) } + items.filter { !warned($0.plan.id) }
    }

    /// Từ lần nhắc thứ 2 trở đi hiện biến thể "Reo lại": cùng logic chọn và xác nhận, chỉ khác bố cục.
    private func alarm(now: Date) -> some View {
        let all = pending
        let people = People.sorted(all.map(\.plan.person))
        // Chỉ hiện thuốc của một người mỗi lần: bày chung thì dễ uống nhầm thuốc của nhau.
        // Đang mở danh sách của một người mà máy khác vừa ghi người đó đã uống: về màn chọn người, không tự nhảy sang
        // thuốc của người kia ngay dưới ngón tay đang bấm.
        let person = who.map { people.contains($0) ? $0 : nil } ?? (people.count == 1 ? people[0] : nil)
        let choosing = !people.isEmpty && person == nil
        let pending = choosing ? [] : all.filter { ($0.plan.person ?? "") == person }
        let chosen = pending.filter { ticked.contains($0.plan.id) }
        let snap = service.snapshot()
        let ring = snap.ringNumber(of: key, now: now)
        // Cữ uống thiếu (mở từ "Uống nốt") im lặng: không reo, không hoãn, không bỏ qua, nên luôn dùng bố cục thường.
        let partial: Bool = { if case .partial = snap.ringStatus(of: key, now: now) { true } else { false } }()
        let reRing = ring >= 2 && !partial
        let last = reRing && ring >= snap.reminder.maxRings
        let late = max(0, Int(now.timeIntervalSince(key.start(times: snap.times, calendar: snap.calendar)) / 60))
        let veryLate = snap.isVeryLate(key, now: now)
        return ScrollView {
            VStack(spacing: 16) {
                if reRing {
                    Label("Đã trễ \(late < 60 ? "" : tr("\(late / 60) giờ "))\(late % 60) phút", systemImage: "clock.fill")
                        .font(.title2.weight(.bold)).foregroundStyle(Color.danger)
                        .padding(.horizontal, 16).padding(.vertical, 8)
                        .background(Color.dangerBg, in: RoundedRectangle(cornerRadius: 28))
                    Text("Chưa uống thuốc cữ \(key.slot.title.lowercased())")
                        .font(.largeTitle.weight(.bold)).multilineTextAlignment(.center)
                    // Trễ hơn 2 giờ: nhường chỗ cho lời khuyên và thẻ thuốc.
                    if !veryLate { Text("Nhắc lần \(ring) trên \(snap.reminder.maxRings)").font(.title2).multilineTextAlignment(.center).foregroundStyle(Color.ink2) }
                    if last && !veryLate { Text("Đây là lần nhắc cuối.").font(.title2.weight(.bold)).multilineTextAlignment(.center).foregroundStyle(Color.danger) }
                } else {
                    Label("Đến giờ uống thuốc", systemImage: "bell.fill")
                        .font(.title2.weight(.bold)).foregroundStyle(Color.accent)
                    Text("\(key.slot.title) · \(snap.times[key.slot].text)").font(.largeTitle.weight(.bold))
                    if !choosing { Text("Uống \(pending.count) loại dưới đây").font(.title2).foregroundStyle(Color.ink2) }
                }
                if !all.isEmpty && veryLate {
                    Card(tint: .lowBg) {
                        Text("Đã trễ hơn 2 giờ. Đừng uống gấp đôi để bù.").font(.title2.weight(.bold))
                        Text("Nếu đã uống từ trước rồi thì cứ chọn thuốc đó để ghi lại.").font(.title3)
                    }
                }
                if choosing {
                    Text("Ai uống thuốc?").font(.title.weight(.bold)).multilineTextAlignment(.center).padding(.top, 8)
                    ForEach(people, id: \.self) { name in
                        SecondaryButton(title: tr("\(People.label(name)) · \(all.filter { ($0.plan.person ?? "") == name }.count) loại"), icon: "person.fill") { who = name }
                    }
                } else if let person, !person.isEmpty || snap.people(at: key, now: now).count > 1 {
                    Label(People.title(tr("Thuốc"), of: person), systemImage: "person.fill").font(.title.weight(.bold)).foregroundStyle(Color.accent)
                    if people.count > 1 { LinkButton(title: tr("Chọn người khác")) { Speaker.shared.stop(); who = nil } }
                }
                if !pending.isEmpty, Speaker.shared.voice != nil {
                    SecondaryButton(title: Speaker.shared.speaking ? tr("Dừng đọc") : tr("Đọc to"),
                                    icon: Speaker.shared.speaking ? "stop.fill" : "speaker.wave.2.fill") {
                        Speaker.shared.toggle(snap.spokenDose(key, of: person.flatMap { $0.isEmpty ? nil : $0 }, items: pending.filter { warnings[$0.plan.id] != nil || lateAdvice[$0.plan.id] == nil }.map { ($0.med.shownName, $0.pills, warnings[$0.plan.id]) },
                                                          late: pending.compactMap { item in
                                                              guard warnings[item.plan.id] == nil, let advice = lateAdvice[item.plan.id] else { return nil }
                                                              return (item.med.shownName, advice.text(times: snap.times, day: key.day))
                                                          }))
                    }
                }
                if all.isEmpty {
                    Text("Cữ này đã uống xong").font(.title2.weight(.bold)).foregroundStyle(Color.okGreen).padding(.top, 24)
                }
                // Chữ cỡ trợ năng hoặc có lời khuyên dài: hai cột không đủ chỗ, dùng một cột như bố cục thường.
                if reRing && !typeSize.isAccessibilitySize && lateAdvice.isEmpty {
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
                if !all.isEmpty {
                    if !choosing { BigButton(title: chosen.count == pending.count ? tr("Đã uống cả \(pending.count) loại") : tr("Đã uống \(chosen.count) loại đã chọn")) {
                        confirm(chosen.map(\.plan.id))
                    }
                    .disabled(chosen.isEmpty) }
                    // Lần nhắc cuối: hết chuỗi nhắc nên không còn hoãn, chỉ bỏ qua.
                    // Cùng `now` với phần hiển thị: nút không được tính lại lần nhắc lúc chạm.
                    LinkButton(title: partial ? tr("Xong") : last && people.count > 1 ? tr("Để sau") : last ? tr("Bỏ qua cữ này") : tr("Nhắc lại sau \(Int(snap.reminder.interval / 60)) phút")) {
                        if partial || (last && people.count > 1) {} else if last { service.skip(key, at: now) } else { service.snooze(key, from: now) }
                        close()
                    }
                    // "Xong" của cữ uống thiếu và "Để sau" của cữ nhiều người đã không ghi gì.
                    if router.openedFromWidget, !partial, !(last && people.count > 1) { LinkButton(title: tr("Đóng, chưa ghi gì"), action: close) }
                } else {
                    LinkButton(title: tr("Xong"), action: close)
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
                Label(tr("Mới uống lúc \(hmm(last))") + (DayStamp(last, calendar: .current) == key.day ? "" : tr(", ngày \(dayText(DayStamp(last, calendar: .current)))")), systemImage: "exclamationmark.triangle.fill")
                    .font(.title3.weight(.bold)).foregroundStyle(Color.danger)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.dangerBg, in: RoundedRectangle(cornerRadius: 12))
            }
            if warnings[plan.id] == nil, let advice = lateAdvice[plan.id] {
                Label(advice.text(times: AppSettings.load().times, day: key.day), systemImage: "exclamationmark.triangle.fill")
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

    private func loadAdvice() {
        let snap = service.snapshot()
        warnings = snap.spacingWarnings(at: key, now: .now)
        lateAdvice = snap.lateAdvice(at: key, names: (try? service.medNames()) ?? [:], now: .now)
    }

    /// Màn mở từ lúc chuông reo rồi để đó vài giờ: thuốc thành quá trễ hoặc vừa uống ở cữ khác thì không được để chọn sẵn.
    /// Thuốc người dùng tự chọn sau khi đã thấy cảnh báo thì giữ nguyên.
    private func refreshAdvice() {
        let (oldWarnings, oldLate) = (Set(warnings.keys), Set(lateAdvice.keys))
        loadAdvice()
        ticked.subtract(Set(warnings.keys).subtracting(oldWarnings))
        ticked.subtract(Set(lateAdvice.keys).subtracting(oldLate))
    }

    private func resetTicks() {
        loadAdvice()
        // Thuốc có cảnh báo thì không chọn sẵn: phải tự tay chọn mới ghi.
        ticked = Set(pending.map(\.plan.id)).subtracting(warnings.keys).subtracting(lateAdvice.keys)
    }

    private func confirm(_ ids: [UUID]) {
        Speaker.shared.stop()
        // Vừa mở khoá máy là bấm ngay, màn chưa kịp tính lại: có cảnh báo mới thì dừng cho người dùng đọc.
        refreshAdvice()
        guard ticked.isSuperset(of: ids) else { return }
        let now = Date.now
        let items = pending.filter { ids.contains($0.plan.id) }
        // Đã không còn thuốc chờ (xác nhận từ nơi khác, hoặc bấm đúp): không tạo màn Đã uống rỗng.
        guard !items.isEmpty else { return }
        let snoozedUntil = service.snapshot().snoozes[key]
        guard service.confirm(key, medIDs: items.map(\.plan.id), at: now) else { return saveFailed = true }
        done = .init(key: key, at: now, medIDs: items.map(\.plan.id),
                     who: items[0].plan.person ?? "", items: items.map { tr("\($0.med.shownName) \($0.pills) viên") }, snoozedUntil: snoozedUntil)
    }

    private func undo() {
        guard let summary = done else { return }
        service.undo(summary.key, medIDs: summary.medIDs, snoozedUntil: summary.snoozedUntil)
        done = nil
        resetTicks()
    }

    private func turn(to next: String) {
        who = next
        done = nil
        resetTicks()
    }

    private func close() { router.presentedDose = nil }
}
