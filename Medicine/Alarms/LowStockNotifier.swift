import Foundation
import MedicineCore
import UserNotifications

enum LowStockNotifier {
    private static let prefix = "lowstock-"
    private static let openAppPrefix = "openapp-"

    /// Thay mọi thông báo "lowstock-<medID>" bằng lịch mới theo `lowStockNotifyDate`; thuốc trong `excluding` không báo.
    /// Cùng lúc đặt lời nhắc mở app cho các ngày chưa có báo thức (`openAppReminders`).
    static func refresh(snapshot: Snapshot, thresholdDays: Int, names: [UUID: String], excluding: Set<UUID>) async {
        let center = UNUserNotificationCenter.current()
        let old = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(prefix) || $0.hasPrefix(openAppPrefix) }
        center.removePendingNotificationRequests(withIdentifiers: old)
        guard await center.notificationSettings().authorizationStatus == .authorized else { return }

        for (i, date) in snapshot.openAppReminders(now: .now).enumerated() {
            let content = UNMutableNotificationContent()
            content.title = "Đến giờ uống thuốc"
            content.body = "Đã lâu chưa mở app nên chuông đã dừng. Mở app để được nhắc tiếp."
            guard await add(openAppPrefix + "\(i)", content, at: date, calendar: snapshot.calendar) else { return }
        }
        for med in snapshot.meds where !excluding.contains(med.id) {
            guard let date = snapshot.lowStockNotifyDate(med, now: .now, thresholdDays: thresholdDays) else { continue }
            let content = UNMutableNotificationContent()
            content.title = "Sắp hết thuốc"
            content.body = "\(names[med.id] ?? "Thuốc") còn đủ \(thresholdDays) ngày. Nhớ mua thêm."
            guard await add(prefix + med.id.uuidString, content, at: date, calendar: snapshot.calendar) else { return }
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
