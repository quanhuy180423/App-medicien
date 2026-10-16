import MedicineCore
import SwiftData
import SwiftUI

/// Cài đặt, mở từ Hôm nay. Mỗi thay đổi lưu ngay rồi đặt lại báo thức qua `didChange`.
struct SettingsView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @State private var settings = AppSettings.load()
    @State private var editing: Slot?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                group("Giờ các cữ") {
                    ForEach(Slot.allCases, id: \.self) { slot in
                        HStack {
                            Text(slot.title).font(.title2.weight(.semibold))
                            Spacer()
                            timeField(slot)
                        }
                    }
                }
                group("Khi chưa uống") {
                    Text("Nhắc lại sau").font(.title2.weight(.semibold))
                    chips([5, 10, 15], selected: Int(settings.reminder.interval / 60), text: { "\($0) phút" }) { m in
                        change { $0.reminder.interval = TimeInterval(m * 60) }
                    }
                    Text("Nhắc tối đa").font(.title2.weight(.semibold)).padding(.top, 8)
                    chips([2, 3, 4, 5], selected: settings.reminder.maxRings, text: { "\($0) lần" }) { n in
                        change { $0.reminder.maxRings = n }
                    }
                }
                group("Sắp hết thuốc") {
                    Text("Báo khi còn đủ").font(.title2.weight(.semibold))
                    HStack(spacing: 12) {
                        stepButton("Bớt", icon: "minus", enabled: settings.lowStockDays > 1) { change { $0.lowStockDays -= 1 } }
                        Text("\(settings.lowStockDays) ngày").font(.title2.weight(.bold)).frame(maxWidth: .infinity)
                        stepButton("Thêm", icon: "plus", enabled: settings.lowStockDays < 10) { change { $0.lowStockDays += 1 } }
                    }
                }
            }
            .padding(16)
        }
        .background(Color.bg)
        .navigationTitle("Cài đặt")
        .sheet(item: $editing) { timeSheet($0) }
        // Nút quay lại mặc định của iOS 26 chỉ có biểu tượng; cần chữ "Hôm nay".
        .navigationBarBackButtonHidden()
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button { dismiss() } label: {
                    HStack(spacing: 4) { Image(systemName: "chevron.left"); Text("Hôm nay") }
                        .font(.title3.weight(.semibold))
                }
            }
        }
    }

    private func change(_ edit: (inout AppSettings) -> Void) {
        edit(&settings)
        settings.save()
        DoseService(context: modelContext).didChange()
    }

    private func group<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.title3).foregroundStyle(Color.ink2).padding(.leading, 8)
            Card { content() }
        }
    }

    /// Chạm ô giờ mở bảng chọn giờ dạng bánh xe, đủ lớn cho tay run.
    private func timeField(_ slot: Slot) -> some View {
        Button { editing = slot } label: {
            Text(settings.times[slot].text)
                .font(.title.weight(.bold))
                .frame(minWidth: 112, minHeight: 56)
                .background(Color.field, in: RoundedRectangle(cornerRadius: 16))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Giờ cữ \(slot.title.lowercased()), \(settings.times[slot].text)")
    }

    private func timeSheet(_ slot: Slot) -> some View {
        // Ruling V: giờ Tối là hạn của Sáng và Trưa, nên chỉ lưu khi Sáng < Trưa < Tối.
        TimeSheet(slot: slot, initial: settings.times[slot], isValid: { times(slot, $0).isOrdered }) { t in
            change { $0.times = times(slot, t) }
        } done: { editing = nil }
    }

    private func times(_ slot: Slot, _ t: TimeOfDay) -> SlotTimes {
        var times = settings.times
        switch slot {
        case .sang: times.sang = t
        case .trua: times.trua = t
        case .toi: times.toi = t
        }
        return times
    }

    /// Hàng nút chọn một: mục đang chọn có nền cam, chữ trắng và dấu tích.
    private func chips(_ values: [Int], selected: Int, text: @escaping (Int) -> String, pick: @escaping (Int) -> Void) -> some View {
        HStack(spacing: 8) {
            ForEach(values, id: \.self) { v in
                let on = v == selected
                Button { pick(v) } label: {
                    HStack(spacing: 4) {
                        if on { Image(systemName: "checkmark") }
                        Text(text(v))
                    }
                    .font(.title3.weight(.bold))
                    .minimumScaleFactor(0.7).lineLimit(1)
                    .foregroundStyle(on ? Color.white : Color.ink)
                    .frame(maxWidth: .infinity, minHeight: 56)
                    .background(on ? Color.accent : Color.field, in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }

    private func stepButton(_ title: String, icon: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.title3.weight(.bold))
                .frame(minWidth: 96, minHeight: 56)
                .background(Color.field, in: Capsule())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.4)
    }
}

extension Slot: @retroactive Identifiable { public var id: String { rawValue } }

/// Bảng chọn giờ: giữ giờ đang chọn trong state và chỉ lưu một lần khi đóng (nút "Xong" hoặc vuốt xuống),
/// để mỗi nấc cuộn không lưu và đặt lại báo thức. Giờ sai thứ tự thì không lưu, giữ giờ cũ.
private struct TimeSheet: View {
    let slot: Slot
    let initial: TimeOfDay
    let isValid: (TimeOfDay) -> Bool
    let commit: (TimeOfDay) -> Void
    let done: () -> Void

    @State private var picked: Date

    init(slot: Slot, initial: TimeOfDay, isValid: @escaping (TimeOfDay) -> Bool,
         commit: @escaping (TimeOfDay) -> Void, done: @escaping () -> Void) {
        self.slot = slot
        self.initial = initial
        self.isValid = isValid
        self.commit = commit
        self.done = done
        _picked = State(initialValue: Calendar.current.date(bySettingHour: initial.hour, minute: initial.minute, second: 0, of: .now)!)
    }

    private var time: TimeOfDay {
        let c = Calendar.current.dateComponents([.hour, .minute], from: picked)
        return TimeOfDay(hour: c.hour!, minute: c.minute!)
    }

    var body: some View {
        let ok = isValid(time)
        VStack(spacing: 8) {
            Text("Giờ cữ \(slot.title.lowercased())").font(.title.weight(.bold)).padding(.top, 24)
            DatePicker("Giờ cữ \(slot.title.lowercased())", selection: $picked, displayedComponents: .hourAndMinute)
                .datePickerStyle(.wheel).labelsHidden()
            if !ok {
                Label("Giờ cữ phải theo thứ tự Sáng, Trưa, Tối.", systemImage: "exclamationmark.triangle.fill")
                    .font(.title3.weight(.bold)).foregroundStyle(Color.danger)
                    .padding(.horizontal, 16)
            }
            BigButton(title: "Xong", action: done).disabled(!ok).padding(.horizontal, 16)
        }
        .presentationDetents([.medium])
        .environment(\.locale, Locale(identifier: "en_GB")) // bánh xe 24 giờ, khớp "18:30"
        .onDisappear {
            if time != initial, isValid(time) { commit(time) }
        }
    }
}
