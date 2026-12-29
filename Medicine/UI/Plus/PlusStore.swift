import MedicineCore
import Observation
import StoreKit
import UIKit

/// Quyền Medicine Plus theo StoreKit 2. Chỉ mở/khoá tính năng Plus; báo thức, ghi liều, widget, đồng bộ không đụng tới đây.
@MainActor @Observable
final class PlusStore {
    static let shared = PlusStore()

    private var purchases: [Plus.Purchase] = []
    /// Tăng khi quyền hết hạn để các màn đang mở dựng lại và khoá.
    private var expiredTicks = 0
    @ObservationIgnored private var started = false
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var expiryTask: Task<Void, Never>?

    var isPlus: Bool {
        _ = expiredTicks
        return Plus.expiry(of: purchases, now: .now) != nil
    }

    /// Gọi một lần lúc mở app; không chờ StoreKit.
    func start() {
        guard !started else { return }
        started = true
        Task {
            for await update in Transaction.updates {
                // Giao dịch chưa xác minh: không nhận, không `finish`.
                guard case .verified(let transaction) = update else { continue }
                await transaction.finish()
                Task { await refresh() }
            }
        }
        // Gia hạn hoặc hết hạn lúc app ở nền.
        Task {
            for await _ in NotificationCenter.default.notifications(named: UIApplication.didBecomeActiveNotification) {
                Task { await refresh() }
            }
        }
        Task { await refresh() }
    }

    /// `currentEntitlements` đọc được cả khi mất mạng (AC-128).
    func refresh() async {
        generation += 1
        let mine = generation
        var found: [Plus.Purchase] = []
        for await result in Transaction.currentEntitlements {
            guard case .verified(let transaction) = result else { continue }
            found.append(Plus.Purchase(productID: transaction.productID, expires: transaction.expirationDate,
                                       revoked: transaction.revocationDate != nil))
        }
        // Lượt đọc cũ về sau thì bỏ.
        guard mine == generation else { return }
        purchases = found
        expiryTask?.cancel()
        guard let expiry = Plus.expiry(of: found, now: .now) else { return }
        expiryTask = Task {
            try? await Task.sleep(for: .seconds(expiry.timeIntervalSinceNow + 1))
            guard !Task.isCancelled else { return }
            expiredTicks += 1
            // Task riêng: `refresh` huỷ chính task hẹn giờ này.
            Task { await refresh() }
        }
    }
}
