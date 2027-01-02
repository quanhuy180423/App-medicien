import MedicineCore
import SwiftData
import SwiftUI
import UserNotifications

/// Lịch tái khám: nhắc 19:00 tối hôm trước và 2 giờ trước giờ hẹn.
struct VisitsView: View {
    let owner: HealthOwner
    @Query private var records: [CareRecord]
    @State private var adding = false
    @State private var editing: CareItem<Visit>?
    @State private var showReport = false
    @State private var muted = false
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        let all = records.care(Visit.self, of: owner.who)
        let coming = all.filter { $0.date > .now }.sorted { $0.date < $1.date }
        let past = all.filter { $0.date <= .now }.prefix(10)
        HealthScreen(title: tr("Tái khám"), owner: owner) {
            if muted {
                Card {
                    Label("Chưa bật thông báo", systemImage: "bell.slash.fill").font(.title2.weight(.bold)).foregroundStyle(Color.waitAmber)
                    Text("App không nhắc lịch hẹn được cho tới khi bạn bật thông báo.").font(.title3).foregroundStyle(Color.ink2)
                    SecondaryButton(title: tr("Mở Cài đặt")) { openURL(URL(string: UIApplication.openSettingsURLString)!) }
                }
            } else {
                Text("App nhắc lúc 19:00 tối hôm trước và 2 giờ trước giờ hẹn.").font(.title3).foregroundStyle(Color.ink2)
            }
            ForEach(coming) { card($0) }
            BigButton(title: tr("Thêm lịch hẹn"), icon: "plus") { adding = true }
            if !coming.isEmpty { SecondaryButton(title: tr("Báo cáo cho bác sĩ"), icon: "doc.text") { showReport = true } }
            if !past.isEmpty {
                Text("Đã qua").font(.title2.weight(.bold)).padding(.top, 8)
                ForEach(Array(past)) { card($0) }
            }
        }
        // Xem lại khi quay về từ Cài đặt.
        .task(id: scenePhase) { muted = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus != .authorized }
        .sheet(isPresented: $adding) { VisitSheet(item: nil, owner: owner) }
        .sheet(item: $editing) { VisitSheet(item: $0, owner: owner) }
        .sheet(isPresented: $showReport) { ReportSheet(start: owner.who) }
    }

    private func card(_ item: CareItem<Visit>) -> some View {
        Card {
            Text(Visit.countdown(to: item.date, now: .now, calendar: .current)).font(.title2.weight(.bold)).foregroundStyle(Color.accent)
            Text(item.value.title).font(.title2.weight(.bold))
            Text("\(hmm(item.date)), \(weekdayDayText(DayStamp(item.date, calendar: .current), calendar: .current))").font(.title3)
            if !item.value.place.isEmpty { Label(item.value.place, systemImage: "mappin.and.ellipse").font(.title3) }
            if !item.value.note.isEmpty { Text(item.value.note).font(.title3).foregroundStyle(Color.ink2) }
            LinkButton(title: tr("Sửa lịch hẹn")) { editing = item }
        }
    }
}

private struct VisitSheet: View {
    let item: CareItem<Visit>?
    let owner: HealthOwner
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @State private var title: String
    @State private var place: String
    @State private var note: String
    @State private var date: Date
    @State private var confirmDelete = false

    init(item: CareItem<Visit>?, owner: HealthOwner) {
        self.owner = owner
        self.item = item
        _title = State(initialValue: item?.value.title ?? tr("Tái khám"))
        _place = State(initialValue: item?.value.place ?? "")
        _note = State(initialValue: item?.value.note ?? "")
        // Mặc định 8:00 một tháng sau, khoảng tái khám hay gặp nhất.
        let month = Calendar.current.date(byAdding: .month, value: 1, to: .now) ?? .now
        _date = State(initialValue: item?.date ?? DayStamp(month, calendar: .current).date(at: TimeOfDay(hour: 8, minute: 0), calendar: .current))
    }

    var body: some View {
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        HealthSheet(title: owner.title(item == nil ? tr("Lịch hẹn mới") : tr("Sửa lịch hẹn")), problem: name.isEmpty ? tr("Hãy ghi khám gì.") : nil, save: {
            DoseService(context: modelContext).saveCare(
                Visit(title: name, place: place.trimmingCharacters(in: .whitespacesAndNewlines), note: note.trimmingCharacters(in: .whitespacesAndNewlines), person: owner.person),
                at: date, id: item?.id ?? UUID())
        }) {
            LabeledField(label: tr("Khám gì?"), example: tr("Ví dụ: Tái khám tim mạch"), text: $title)
            DatePicker(selection: $date) { Text("Ngày giờ").font(.title3.weight(.semibold)) }.frame(minHeight: 56)
            LabeledField(label: tr("Ở đâu? Có thể bỏ trống"), example: tr("Bệnh viện, phòng khám"), text: $place)
            LabeledField(label: tr("Ghi chú, có thể bỏ trống"), example: tr("Ví dụ: nhịn ăn sáng"), text: $note)
            if let item {
                SecondaryButton(title: tr("Xoá lịch hẹn"), color: .danger, icon: "trash") { confirmDelete = true }
                    .confirmationDialog("Xoá lịch hẹn này?", isPresented: $confirmDelete, titleVisibility: .visible) {
                        Button("Xoá lịch hẹn", role: .destructive) {
                            DoseService(context: modelContext).deleteCare(item.record)
                            dismiss()
                        }
                    }
            }
        }
    }
}
