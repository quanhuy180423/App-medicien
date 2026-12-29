import Foundation

/// Quy tắc quyền Medicine Plus (AC-122, 123, 128). App chỉ đưa vào đây giao dịch StoreKit đã xác minh.
public enum Plus {
    public static let monthlyID = "huytrinh.Medicine.plus.monthly"
    public static let yearlyID = "huytrinh.Medicine.plus.yearly"

    public struct Purchase: Equatable, Sendable {
        public let productID: String
        public let expires: Date?
        public let revoked: Bool

        public init(productID: String, expires: Date?, revoked: Bool) {
            (self.productID, self.expires, self.revoked) = (productID, expires, revoked)
        }
    }

    /// Hạn muộn nhất còn hiệu lực; nil = không có quyền. Gói tự gia hạn luôn có hạn, thiếu hạn thì không nhận.
    // ponytail: không tính thời gian ân hạn thanh toán; nếu bật Billing Grace Period trên App Store Connect thì phải đọc renewalInfo.
    public static func expiry(of purchases: [Purchase], now: Date) -> Date? {
        purchases
            .filter { [monthlyID, yearlyID].contains($0.productID) && !$0.revoked }
            .compactMap(\.expires)
            .filter { $0 > now }
            .max()
    }

    /// Đơn vị chu kỳ của StoreKit, để chữ về chu kỳ và dùng thử không ghi cứng.
    public enum Unit: Sendable { case day, week, month, year }

    /// "tháng", "năm", "3 tháng": đứng sau "Mua gói" và "mỗi".
    public static func cycle(_ value: Int, _ unit: Unit) -> String {
        let name = switch unit {
        case .day: "ngày"
        case .week: "tuần"
        case .month: "tháng"
        case .year: "năm"
        }
        return value == 1 ? name : "\(value) \(name)"
    }

    /// "Dùng thử 7 ngày"; tuần đổi ra ngày.
    public static func trial(_ value: Int, _ unit: Unit) -> String {
        switch unit {
        case .day: "Dùng thử \(value) ngày"
        case .week: "Dùng thử \(value * 7) ngày"
        case .month: "Dùng thử \(value) tháng"
        case .year: "Dùng thử \(value) năm"
        }
    }

    /// Trang Điều khoản/Quyền riêng tư từ cấu hình build: chỉ nhận https có tên miền.
    public static func pageURL(_ configured: String?) -> URL? {
        guard let text = configured?.trimmingCharacters(in: .whitespaces),
              let url = URL(string: text), url.scheme == "https", url.host()?.contains(".") == true else { return nil }
        return url
    }
}
