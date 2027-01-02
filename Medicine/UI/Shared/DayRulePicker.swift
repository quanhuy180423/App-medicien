import MedicineCore
import SwiftUI

/// Chọn ngày uống: mỗi ngày, các thứ trong tuần, hoặc cách mấy ngày một lần. `rule == nil` là mỗi ngày.
/// Luôn ghi tên thứ đầy đủ và câu "các ngày khác KHÔNG uống": nhầm thuốc mỗi tuần thành mỗi ngày là lỗi gây chết người.
struct DayRulePicker: View {
    @Binding var rule: DayRule?

    private enum Mode { case daily, weekdays, every }

    private var mode: Mode {
        switch rule {
        case nil: .daily
        case .weekdays: .weekdays
        case .every: .every
        }
    }

    private static var today: DayStamp { DayStamp(.now, calendar: .current) }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(spacing: 12) {
                option(tr("Mỗi ngày"), .daily) { rule = nil }
                option(tr("Theo thứ trong tuần"), .weekdays) { rule = .weekdays([]) }
                option(tr("Cách ngày hoặc nhiều ngày một lần"), .every) { rule = .every(days: 2, from: Self.today) }
            }
            switch rule {
            case nil: EmptyView()
            case .weekdays(let days): weekdays(days)
            case .every(let days, let from): every(days, from)
            }
        }
    }

    private func option(_ title: String, _ value: Mode, pick: @escaping () -> Void) -> some View {
        let on = mode == value
        // Bấm lại mục đang chọn không được xoá các thứ đã chọn.
        return Button { if !on { pick() } } label: {
            Text(title).font(.title3.weight(.semibold)).multilineTextAlignment(.center)
                .padding(.horizontal, 12).padding(.vertical, 8)
                .frame(maxWidth: .infinity, minHeight: 56)
                .chip(on: on, ink: .ink, in: RoundedRectangle(cornerRadius: 28))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    @ViewBuilder private func weekdays(_ days: Set<Int>) -> some View {
        Text("Uống vào thứ mấy?").font(.title3.weight(.semibold))
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 12)], spacing: 12) {
            // Tuần bắt đầu từ Thứ Hai.
            ForEach([2, 3, 4, 5, 6, 7, 1], id: \.self) { day in
                let on = days.contains(day)
                Button { rule = .weekdays(days.symmetricDifference([day])) } label: {
                    Text(DayRule.weekdayName(day)).font(.title3.weight(.bold)).lineLimit(1).minimumScaleFactor(0.7)
                        .padding(.horizontal, 8).frame(maxWidth: .infinity, minHeight: 56)
                        .chip(on: on, ink: .ink)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        if days.isEmpty {
            Text("Chưa chọn thứ nào.").font(.title3).foregroundStyle(Color.danger)
        } else if days.count < 7 {
            notDaily(tr("Chỉ uống \(DayRule.weekdays(days).text). Các ngày khác KHÔNG uống."))
        }
    }

    @ViewBuilder private func every(_ days: Int, _ from: DayStamp) -> some View {
        let range = DayRule.everyRange
        HStack(spacing: 12) {
            StepSquare(icon: "minus", label: tr("Bớt một ngày"), enabled: days > range.lowerBound) { rule = .every(days: days - 1, from: from) }
            Text("\(days) ngày một lần").font(.title3.weight(.bold)).multilineTextAlignment(.center).frame(maxWidth: .infinity)
            StepSquare(icon: "plus", label: tr("Thêm một ngày"), enabled: days < range.upperBound) { rule = .every(days: days + 1, from: from) }
        }
        DatePicker(selection: Binding(get: { nextDate(days, from) }, set: { rule = .every(days: days, from: DayStamp($0, calendar: .current)) }),
                   in: Calendar.current.startOfDay(for: .now)..., displayedComponents: .date) {
            Text("Ngày uống tới").font(.title3.weight(.semibold))
        }
        .frame(minHeight: 56)
        let next = DayRule.every(days: days, from: from).next(from: Self.today)
        let after = DayStamp(ordinal: next.ordinal + days)
        notDaily(tr("Ngày uống: \(next.dm), \(after.dm), cứ thế tiếp. Các ngày ở giữa KHÔNG uống."))
    }

    private func nextDate(_ days: Int, _ from: DayStamp) -> Date {
        DayRule.every(days: days, from: from).next(from: Self.today).date(at: TimeOfDay(hour: 12, minute: 0), calendar: .current)
    }

    private func notDaily(_ text: String) -> some View {
        Label(text, systemImage: "calendar").font(.title3.weight(.semibold)).foregroundStyle(Color.lowInk)
            .padding(14).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.lowBg, in: RoundedRectangle(cornerRadius: 18))
    }
}
