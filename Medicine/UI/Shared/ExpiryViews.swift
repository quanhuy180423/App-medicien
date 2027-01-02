import MedicineCore
import SwiftData
import SwiftUI

extension [CareRecord] {
    /// Hạn dùng đã ghi, theo id thuốc.
    var expiries: [UUID: DayStamp] {
        Dictionary(care(MedExpiry.self).compactMap { item in item.value.stamp.map { (MedExpiry.recordID(item.id), $0) } }, uniquingKeysWith: { a, _ in a })
    }
}

/// Câu nhắc hạn dùng: đỏ khi đã hết hạn, vàng khi sắp hết.
struct ExpiryLabel: View {
    let notice: ExpiryNotice
    /// Tên thuốc, khi đứng ngoài màn của chính thuốc đó.
    var name: String?

    var body: some View {
        Label((name.map { "\($0): " } ?? "") + notice.text, systemImage: notice.expired ? "xmark.octagon.fill" : "calendar.badge.exclamationmark")
            .font(.title3.weight(.bold)).foregroundStyle(notice.expired ? Color.danger : Color.lowInk)
            .padding(14).frame(maxWidth: .infinity, alignment: .leading)
            .background(notice.expired ? Color.dangerBg : Color.lowBg, in: RoundedRectangle(cornerRadius: 18))
    }
}

/// Chọn ngày hết hạn ghi trên hộp. `save` nhận nil khi người dùng bỏ hạn dùng; trả false khi chưa lưu được.
struct ExpirySheet: View {
    let current: DayStamp?
    let save: (DayStamp?) -> Bool
    @Environment(\.dismiss) private var dismiss
    @State private var date: Date

    init(current: DayStamp?, save: @escaping (DayStamp?) -> Bool) {
        self.current = current
        self.save = save
        // Để sẵn ngày 31: hộp thường chỉ ghi tháng và năm, cuộn sang tháng ngắn hơn thì bánh xe tự lùi về ngày cuối tháng.
        let start = current ?? DayStamp(id: "\(DayStamp(.now, calendar: .current).year + 1)-12-31")!
        _date = State(initialValue: start.date(at: TimeOfDay(hour: 12, minute: 0), calendar: .current))
    }

    var body: some View {
        HealthSheet(title: tr("Hạn dùng"), problem: nil, save: { save(DayStamp(date, calendar: .current)) }) {
            Text("Xem trên hộp hoặc vỉ, chỗ ghi HD, HSD hoặc EXP. Chỉ ghi tháng và năm thì chọn ngày cuối của tháng đó. Có nhiều hộp thì ghi hộp hết hạn sớm nhất.")
                .font(.title3).foregroundStyle(Color.ink2)
            DatePicker("Ngày hết hạn", selection: $date, displayedComponents: .date)
                .datePickerStyle(.wheel).labelsHidden().environment(\.locale, AppLanguage.locale)
            if current != nil {
                SecondaryButton(title: tr("Bỏ hạn dùng"), color: .danger, icon: "trash") { if save(nil) { dismiss() } }
            }
        }
    }
}
