import MedicineCore
import StoreKit
import SwiftUI

/// Màn Medicine Plus (AC-120..123). Chỉ mở khi người dùng bấm tính năng Plus hoặc mục trong Cài đặt (AC-127).
struct PlusSheet: View {
    /// Mở từ báo cáo: mua hoặc khôi phục xong thì đóng về sheet báo cáo.
    var closeWhenBought = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.purchase) private var purchase
    @Environment(\.openURL) private var openURL
    @State private var load = Load.loading
    @State private var attempt = 0
    @State private var busy = false
    @State private var message: Message?
    @State private var managing = false
    private let store = PlusStore.shared

    private enum Load {
        case loading, failed
        case ready(plans: [Product], trial: String?)
    }

    private enum Message { case pending, nothingToRestore, noPage }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("Gói Plus").font(.largeTitle.weight(.bold)).padding(.top, 24).accessibilityAddTraits(.isHeader)
                LinkButton(title: tr("Đóng")) { dismiss() }
                VStack(alignment: .leading, spacing: 12) {
                    Label("Theo dõi thuốc của người thân", systemImage: "person.2.fill")
                    Label("Báo cáo cho bác sĩ 90 ngày", systemImage: "doc.text")
                }
                .font(.title2.weight(.semibold))
                Text("Nhắc thuốc, ghi liều, cảnh báo uống trùng, widget và báo cáo 7, 30 ngày luôn miễn phí.")
                    .font(.title3).foregroundStyle(Color.ink2)
                offer
                if let message, !(message == .pending && store.isPlus) { line(message) }
                Text("Gói tự gia hạn đến khi bạn huỷ.").font(.title3)
                VStack(spacing: 4) {
                    LinkButton(title: tr("Khôi phục giao dịch mua")) { Task { await restore() } }.disabled(busy)
                    LinkButton(title: tr("Quản lý gói")) { managing = true }
                    LinkButton(title: tr("Điều khoản")) { openPage("TermsURL") }
                    LinkButton(title: tr("Quyền riêng tư")) { openPage("PrivacyURL") }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .background(Color.bg.ignoresSafeArea())
        .foregroundStyle(Color.ink)
        .preferredColorScheme(.light)
        .manageSubscriptionsSheet(isPresented: $managing)
        .task(id: attempt) { await loadProducts() }
        .onChange(of: store.isPlus) { _, isPlus in
            guard isPlus else { return }
            AccessibilityNotification.Announcement(tr("Bạn đang dùng gói Plus.")).post()
            if closeWhenBought { dismiss() }
        }
    }

    @ViewBuilder private var offer: some View {
        if store.isPlus {
            Label("Bạn đang dùng gói Plus.", systemImage: "checkmark.circle")
                .font(.title2.weight(.bold)).foregroundStyle(Color.okGreen)
        } else {
            switch load {
            case .loading: LoadingLine(text: tr("Đang tải gói..."))
            case .failed:
                WarningLine(text: tr("Chưa tải được gói. Hãy thử lại."))
                LinkButton(title: tr("Thử lại")) {
                    load = .loading
                    attempt += 1
                }
            case .ready(let plans, let trial):
                ForEach(plans) { planButton($0, trial: $0.id == Plus.yearlyID ? trial : nil) }
            }
        }
    }

    /// Hai gói cùng một kiểu nút phụ, không gói nào chọn sẵn; chạm chỉ mở hộp xác nhận mua của Apple.
    @ViewBuilder private func planButton(_ product: Product, trial: String?) -> some View {
        if let period = product.subscription?.subscriptionPeriod {
            let cycle = Plus.cycle(period.value, period.plusUnit)
            let lines = [tr("Mua gói \(cycle): \(product.displayPrice) mỗi \(cycle)")]
                + (trial.map { [$0, tr("sau đó \(product.displayPrice) mỗi \(cycle)")] } ?? [])
            SecondaryButton(title: lines.joined(separator: "\n")) { Task { await buy(product) } }
                .disabled(busy)
                .opacity(busy ? 0.4 : 1)
                .accessibilityLabel(lines.joined(separator: ", "))
        }
    }

    private func line(_ message: Message) -> some View {
        Group {
            switch message {
            case .pending: Label("Đang chờ phê duyệt", systemImage: "clock").foregroundStyle(Color.waitAmber)
            case .nothingToRestore: Text("Không tìm thấy giao dịch để khôi phục.")
            case .noPage: Text("Trang này chưa sẵn sàng.")
            }
        }
        .font(.title3.weight(.bold))
    }

    private func show(_ new: Message) {
        message = new
        let spoken = switch new {
        case .pending: tr("Đang chờ phê duyệt")
        case .nothingToRestore: tr("Không tìm thấy giao dịch để khôi phục.")
        case .noPage: tr("Trang này chưa sẵn sàng.")
        }
        AccessibilityNotification.Announcement(spoken).post()
    }

    private func fail() {
        load = .failed
        AccessibilityNotification.Announcement(tr("Chưa tải được gói. Hãy thử lại.")).post()
    }

    private func loadProducts() async {
        do {
            let ids = [Plus.monthlyID, Plus.yearlyID]
            let found = try await Product.products(for: ids)
            let plans = ids.compactMap { id in found.first { $0.id == id } }
            guard !Task.isCancelled else { return }
            guard plans.count == ids.count else { return fail() }
            var trial: String?
            if let info = plans.last?.subscription, let intro = info.introductoryOffer, intro.paymentMode == .freeTrial,
               await info.isEligibleForIntroOffer {
                trial = Plus.trial(intro.period.value * intro.periodCount, intro.period.plusUnit)
            }
            load = .ready(plans: plans, trial: trial)
        } catch {
            guard !Task.isCancelled else { return }
            DoseService.log("plus products failed", error)
            fail()
        }
    }

    private func buy(_ product: Product) async {
        guard !busy else { return }
        busy = true
        message = nil
        defer { busy = false }
        do {
            switch try await purchase(product) {
            case .success(.verified(let transaction)):
                await transaction.finish()
                await store.refresh()
            case .success(.unverified): fail()
            case .pending: show(.pending)
            case .userCancelled: break
            @unknown default: fail()
            }
        } catch StoreKitError.userCancelled {
        } catch {
            DoseService.log("plus purchase failed", error)
            fail()
        }
    }

    private func restore() async {
        busy = true
        message = nil
        defer { busy = false }
        do {
            try await AppStore.sync()
        } catch StoreKitError.userCancelled {
            return
        } catch {
            DoseService.log("plus restore failed", error)
            await store.refresh()
            if !store.isPlus { fail() }
            return
        }
        await store.refresh()
        if !store.isPlus { show(.nothingToRestore) }
    }

    /// URL từ cấu hình build (TERMS_URL, PRIVACY_URL); chưa cấu hình thì báo, không mở trang nào.
    private func openPage(_ key: String) {
        if let url = Plus.pageURL(Bundle.main.object(forInfoDictionaryKey: key) as? String) {
            openURL(url)
        } else {
            show(.noPage)
        }
    }
}

private extension Product.SubscriptionPeriod {
    var plusUnit: Plus.Unit {
        switch unit {
        case .day: .day
        case .week: .week
        case .month: .month
        case .year: .year
        @unknown default: .month
        }
    }
}
