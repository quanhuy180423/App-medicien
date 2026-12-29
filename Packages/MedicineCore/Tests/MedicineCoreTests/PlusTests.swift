import Foundation
import Testing
@testable import MedicineCore

struct PlusTests {
    private let now = Date(timeIntervalSince1970: 1_000_000)

    private func buy(_ id: String, _ offset: TimeInterval?, revoked: Bool = false) -> Plus.Purchase {
        Plus.Purchase(productID: id, expires: offset.map { now.addingTimeInterval($0) }, revoked: revoked)
    }

    @Test func plusConHanThiCoQuyen() {
        #expect(Plus.expiry(of: [buy(Plus.monthlyID, 60)], now: now) == now.addingTimeInterval(60))
        #expect(Plus.expiry(of: [buy(Plus.monthlyID, 60), buy(Plus.yearlyID, 600)], now: now) == now.addingTimeInterval(600))
    }

    @Test func plusHetHanThuHoiHoacLaThiKhoa() {
        #expect(Plus.expiry(of: [], now: now) == nil)
        #expect(Plus.expiry(of: [buy(Plus.monthlyID, 0)], now: now) == nil)
        #expect(Plus.expiry(of: [buy(Plus.monthlyID, -1), buy(Plus.monthlyID, nil)], now: now) == nil)
        #expect(Plus.expiry(of: [buy(Plus.monthlyID, 60, revoked: true)], now: now) == nil)
        #expect(Plus.expiry(of: [buy("goi.khac", 60)], now: now) == nil)
    }

    @Test func plusChuKyVaDungThu() {
        #expect(Plus.cycle(1, .month) == "tháng")
        #expect(Plus.cycle(1, .year) == "năm")
        #expect(Plus.cycle(3, .month) == "3 tháng")
        #expect(Plus.trial(1, .week) == "Dùng thử 7 ngày")
        #expect(Plus.trial(7, .day) == "Dùng thử 7 ngày")
    }

    @Test func plusChiNhanURLHttps() {
        #expect(Plus.pageURL("https://vi.du/dieu-khoan") != nil)
        for bad in [nil, "", "  ", "$(TERMS_URL)", "http://vi.du", "https://", "https:vi.du", "https://localhost"] {
            #expect(Plus.pageURL(bad) == nil)
        }
    }
}
