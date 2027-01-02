import MedicineCore
import SwiftUI

/// Chọn ngày uống lại của thuốc đang được bác sĩ cho nghỉ. `save` trả false khi chưa lưu được.
struct PauseSheet: View {
    let name: String
    let save: (DayStamp) -> Bool
    @State private var days: Int

    init(name: String, current: DayStamp?, save: @escaping (DayStamp) -> Bool) {
        self.name = name
        self.save = save
        let range = PastDoses.pauseDays, today = DayStamp(.now, calendar: .current)
        _days = State(initialValue: current.map { min(max(today.days(until: $0, calendar: .current), range.lowerBound), range.upperBound) } ?? 3)
    }

    /// Đếm từ hôm nay: nghỉ 1 ngày là mai uống lại.
    private var resume: DayStamp { DayStamp(.now, calendar: .current).adding(days: days, calendar: .current) }

    var body: some View {
        HealthSheet(title: tr("Tạm ngưng \(name)"), problem: nil, save: { save(resume) }) {
            Label("Chỉ tạm ngưng khi bác sĩ dặn. Tự ngưng thuốc huyết áp, tim, tiểu đường có thể nguy hiểm.", systemImage: "exclamationmark.triangle.fill")
                .font(.title3.weight(.bold)).foregroundStyle(Color.lowInk)
                .padding(14).frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.lowBg, in: RoundedRectangle(cornerRadius: 18))
            Text("Nghỉ mấy ngày, tính cả hôm nay?").font(.title2.weight(.bold))
            HStack(spacing: 12) {
                StepSquare(icon: "minus", label: tr("Bớt một ngày"), enabled: days > PastDoses.pauseDays.lowerBound) { days -= 1 }
                Text("\(days) ngày").font(.title.weight(.bold)).frame(maxWidth: .infinity).minimumScaleFactor(0.6).lineLimit(1)
                StepSquare(icon: "plus", label: tr("Thêm một ngày"), enabled: days < PastDoses.pauseDays.upperBound) { days += 1 }
            }
            Text("Từ bây giờ app không nhắc thuốc này. Uống lại từ \(weekdayDayText(resume, calendar: .current)).").font(.title3.weight(.semibold))
                .padding(16).frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.field, in: RoundedRectangle(cornerRadius: 16))
        }
    }
}
