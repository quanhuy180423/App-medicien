import Foundation

/// Ngôn ngữ app đang hiện: tiếng Việt hoặc tiếng Anh. Câu chữ gốc trong mã là tiếng Việt, bản dịch ở `Localizable.xcstrings` của app.
// ponytail: chỉ hai ngôn ngữ; thêm ngôn ngữ thứ ba thì thay `isEnglish` ở các chỗ viết ngày giờ.
public enum AppLanguage {
    static let group = "group.huytrinh.Medicine", key = "appLanguage"

    /// Widget là tiến trình riêng, không biết người dùng chọn tiếng gì trong app nên đọc ở App Group.
    public static let code: String = {
        // `swift test` không có bản dịch: luôn là tiếng Việt.
        guard Bundle.main.localizations.contains("vi") else { return "vi" }
        let system = Bundle.main.preferredLocalizations.first ?? "en"
        let chosen = Bundle.main.bundlePath.hasSuffix(".appex") ? UserDefaults(suiteName: group)?.string(forKey: key) : nil
        return (chosen ?? system).hasPrefix("vi") ? "vi" : "en"
    }()

    public static var isEnglish: Bool { code == "en" }

    /// Cho `\.locale` của SwiftUI. Tiếng Anh thì theo vùng của máy (giờ 12 hay 24, tuần bắt đầu thứ mấy).
    public static let locale = isEnglish ? Locale(identifier: "en_\(Locale.current.region?.identifier ?? "US")") : Locale(identifier: "vi_VN")

    /// Người đọc tiếng Việt quen giờ 24; tiếng Anh thì theo cài đặt của máy.
    public static let twelveHour = isEnglish && [.oneToTwelve, .zeroToEleven].contains(Locale.current.hourCycle)

    fileprivate static let bundle = Bundle.main.path(forResource: code, ofType: "lproj").flatMap(Bundle.init(path:)) ?? .main

    /// App gọi lúc mở để widget nói cùng thứ tiếng.
    public static func shareWithWidget() { UserDefaults(suiteName: group)?.set(code, forKey: key) }

    /// Đổi tiếng cho app; có hiệu lực từ lần mở sau.
    public static func choose(_ code: String) { UserDefaults.standard.set([code], forKey: "AppleLanguages") }
}

/// Câu cho người dùng đọc, theo ngôn ngữ của app. Chữ trong `Text("...")` thì SwiftUI tự dịch, không cần hàm này.
public func tr(_ text: String.LocalizationValue) -> String {
    String(localized: text, bundle: AppLanguage.bundle, locale: AppLanguage.locale)
}

/// Cho câu tiếng Việt giống nhau mà tiếng Anh khác nhau: "Bỏ qua" trên nút là "Skip", ở trạng thái là "Skipped".
public func tr(_ key: StaticString, _ text: String.LocalizationValue) -> String {
    String(localized: key, defaultValue: text, bundle: AppLanguage.bundle, locale: AppLanguage.locale)
}

/// Số gọi cấp cứu. App tiếng Việt luôn là 115: nhiều máy ở Việt Nam để vùng là Hoa Kỳ.
public enum Emergency {
    public static let number = number(english: AppLanguage.isEnglish, region: Locale.current.region?.identifier)

    // ponytail: vài nước nói tiếng Anh; nơi khác dùng 112, số chung của mạng di động GSM.
    static func number(english: Bool, region: String?) -> String {
        guard english else { return "115" }
        return switch region {
        case "VN": "115"
        case "US", "CA", "PH": "911"
        case "GB", "SG", "MY", "HK": "999"
        case "AU": "000"
        case "NZ": "111"
        default: "112"
        }
    }
}
