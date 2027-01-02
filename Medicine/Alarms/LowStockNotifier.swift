import Foundation
import MedicineCore
import UserNotifications

enum LowStockNotifier {
    private static let prefix = "lowstock-"
    private static let openAppPrefix = "openapp-"
    private static let visitPrefix = "visit-"
    private static let expiryPrefix = "expiry-"
    private static let emptyPrefix = "outofstock-"

    /// Thay mọi thông báo "lowstock-<medID>" bằng lịch mới theo `lowStockNotifyDate`; thuốc trong `excluding` không báo.
    /// Cùng lúc đặt lời nhắc mở app cho các ngày chưa có báo thức (`openAppReminders`).
    static func refresh(snapshot: Snapshot, thresholdDays: Int, names: [UUID: String], excluding: Set<UUID>,
                        visits: [CareItem<Visit>], boxes: [(id: UUID, name: String, day: DayStamp)],
                        empty: [(name: String, since: Date)]) async {
        let center = UNUserNotificationCenter.current()
        let old = await center.pendingNotificationRequests().map(\.identifier).filter { id in
            [prefix, openAppPrefix, visitPrefix, expiryPrefix, emptyPrefix].contains { id.hasPrefix($0) }
        }
        center.removePendingNotificationRequests(withIdentifiers: old)
        guard await center.notificationSettings().authorizationStatus == .authorized else { return }

        for (i, date) in snapshot.openAppReminders(now: .now).enumerated() {
            let content = UNMutableNotificationContent()
            content.title = tr("Đến giờ uống thuốc")
            content.body = tr("Đã lâu chưa mở app nên chuông đã dừng. Mở app để được nhắc tiếp.")
            guard await add(openAppPrefix + "\(i)", content, at: date, calendar: snapshot.calendar) else { return }
        }
        // Gộp mọi thuốc đã hết vào một loạt nhắc, tính từ lần uống hết gần nhất.
        if let since = empty.map(\.since).max() {
            for (i, date) in OutOfStock.reminders(since: since, now: .now, calendar: snapshot.calendar).enumerated() {
                let content = UNMutableNotificationContent()
                content.title = tr("Đã hết thuốc, app dừng nhắc")
                content.body = tr("\(empty.map(\.name).sorted().joined(separator: ", ")). Còn phải uống tiếp thì mua thêm, rồi mở app bấm Đã mua thêm.")
                guard await add(emptyPrefix + "\(i)", content, at: date, calendar: snapshot.calendar) else { return }
            }
        }
        // iOS chỉ giữ 64 thông báo chờ: 10 lịch hẹn gần nhất là đủ, lịch sau được đặt khi app chạy lại.
        for visit in visits.filter({ $0.date > .now }).sorted(by: { $0.date < $1.date }).prefix(10) {
            for (i, date) in Visit.reminders(for: visit.date, now: .now, calendar: snapshot.calendar).enumerated() {
                let day = Visit.countdown(to: visit.date, now: date, calendar: snapshot.calendar)
                let content = UNMutableNotificationContent()
                content.title = tr("\(day) \(visit.value.person.map { "\($0) " } ?? "")tái khám lúc \(hmm(visit.date))")
                // Không ghi tên bệnh hay nơi khám: thông báo hiện cả trên màn hình khoá.
                content.body = tr("Mở app xem nơi khám. Nhớ mang sổ khám và báo cáo uống thuốc.")
                guard await add(visitPrefix + "\(visit.id)-\(i)", content, at: date, calendar: snapshot.calendar) else { return }
            }
        }
        for med in snapshot.meds where !excluding.contains(med.id) {
            guard let date = snapshot.lowStockNotifyDate(med, now: .now, thresholdDays: thresholdDays) else { continue }
            let content = UNMutableNotificationContent()
            content.title = tr("Sắp hết thuốc")
            content.body = tr("\(names[med.id] ?? tr("Thuốc")) còn đủ \(thresholdDays) ngày. Nhớ mua thêm.")
            guard await add(prefix + med.id.uuidString, content, at: date, calendar: snapshot.calendar) else { return }
        }
        for (id, name, day) in boxes {
            guard let date = ExpiryNotice.reminder(for: day, now: .now, calendar: snapshot.calendar) else { continue }
            let content = UNMutableNotificationContent()
            content.title = tr("Thuốc sắp hết hạn")
            content.body = tr("\(name) hết hạn ngày \(day.dmy). Nhớ mua hộp mới.")
            guard await add(expiryPrefix + id.uuidString, content, at: date, calendar: snapshot.calendar) else { return }
        }
    }

    /// Bấm "Đã uống" ở màn hình khoá mà cữ có thuốc của nhiều người: app không ghi, nói ngay để không ai tưởng đã ghi.
    static func askWhoTook(_ people: [String]) async {
        await notRecorded(tr("Cữ này có thuốc của \(joinVi(people.map { $0.isEmpty ? tr("chủ máy") : $0 })). Mở app để ghi cho từng người."))
    }

    /// Bấm "Đã uống" ở màn khoá mà có thuốc bị giữ lại vì cảnh báo.
    static func notRecorded(_ meds: [String]) async {
        await notRecorded(tr("App chưa ghi: \(joinVi(meds)). Mở app đọc lời dặn trước khi uống thêm."))
    }

    private static func notRecorded(_ body: String) async {
        let content = UNMutableNotificationContent()
        content.title = tr("Chưa ghi uống thuốc")
        content.body = body
        content.sound = .default
        do { try await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "ask-who", content: content, trigger: nil)) } catch {
            DoseService.log("ask-who notification failed", error)
        }
    }

    /// false khi không có quyền thông báo: thôi đặt tiếp.
    private static func add(_ id: String, _ content: UNMutableNotificationContent, at date: Date, calendar: Calendar) async -> Bool {
        content.sound = .default
        let when = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        let request = UNNotificationRequest(identifier: id, content: content,
                                            trigger: UNCalendarNotificationTrigger(dateMatching: when, repeats: false))
        do { try await UNUserNotificationCenter.current().add(request) } catch UNError.notificationsNotAllowed {
            // Chưa có quyền thông báo là bình thường (mẹ từ chối hoặc chưa trả lời), không phải lỗi lập trình.
            DoseService.log("notification not allowed", id)
            return false
        } catch { DoseService.report("notification failed", error) }
        return true
    }
}
