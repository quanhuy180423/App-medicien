import Foundation
import MedicineCore
import UserNotifications

enum LowStockNotifier {
    private static let prefix = "lowstock-"

    /// Thay mọi thông báo "lowstock-<medID>" bằng lịch mới theo `lowStockNotifyDate`; thuốc trong `excluding` không báo.
    static func refresh(snapshot: Snapshot, thresholdDays: Int, names: [UUID: String], excluding: Set<UUID>) async {
        let center = UNUserNotificationCenter.current()
        let old = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(prefix) }
        center.removePendingNotificationRequests(withIdentifiers: old)
        guard await center.notificationSettings().authorizationStatus == .authorized else { return }

        for med in snapshot.meds where !excluding.contains(med.id) {
            guard let date = snapshot.lowStockNotifyDate(med, now: .now, thresholdDays: thresholdDays) else { continue }
            let content = UNMutableNotificationContent()
            content.title = "Sắp hết thuốc"
            content.body = "\(names[med.id] ?? "Thuốc") còn đủ \(thresholdDays) ngày. Nhớ mua thêm."
            content.sound = .default
            let when = snapshot.calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
            let request = UNNotificationRequest(identifier: prefix + med.id.uuidString, content: content,
                                                trigger: UNCalendarNotificationTrigger(dateMatching: when, repeats: false))
            do { try await center.add(request) } catch UNError.notificationsNotAllowed {
                // Chưa có quyền thông báo là bình thường (mẹ từ chối hoặc chưa trả lời), không phải lỗi lập trình.
                return DoseService.log("low-stock notification not allowed", med.id)
            } catch { DoseService.report("low-stock notification failed", error) }
        }
    }
}
