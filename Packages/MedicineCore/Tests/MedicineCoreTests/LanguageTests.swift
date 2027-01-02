import Foundation
@testable import MedicineCore
import Testing

struct LanguageTests {
    /// `swift test` không có bản dịch: câu gốc tiếng Việt phải giữ nguyên.
    @Test func sourceIsVietnamese() {
        #expect(!AppLanguage.isEnglish)
        #expect(tr("Còn \(3) viên") == "Còn 3 viên")
        #expect(DayStamp(year: 2027, month: 1, day: 2).dmy == "2/1/2027")
    }

    @Test func twelveHourClock() {
        #expect(clockText(0, 5, padded: false, twelveHour: true) == "12:05 AM")
        #expect(clockText(12, 0, padded: true, twelveHour: true) == "12:00 PM")
        #expect(clockText(18, 30, padded: true, twelveHour: true) == "6:30 PM")
        #expect(clockText(8, 5, padded: false, twelveHour: false) == "8:05")
        #expect(clockText(8, 5, padded: true, twelveHour: false) == "08:05")
    }

    @Test func emergencyNumber() {
        // Máy ở Việt Nam để vùng Hoa Kỳ: bản tiếng Việt vẫn phải là 115.
        #expect(Emergency.number(english: false, region: "US") == "115")
        #expect(Emergency.number(english: true, region: "VN") == "115")
        #expect(Emergency.number(english: true, region: "US") == "911")
        #expect(Emergency.number(english: true, region: "AU") == "000")
        #expect(Emergency.number(english: true, region: nil) == "112")
    }

    /// Thiếu bản dịch thì người dùng tiếng Anh thấy câu tiếng Việt; lệch số ô trống thì câu sai hoặc app dừng.
    @Test func everySentenceIsTranslated() throws {
        let file = URL(filePath: #filePath).appending(path: "../../../../../Medicine/Localizable.xcstrings").standardized
        let json = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        let strings = try #require(json["strings"] as? [String: [String: Any]])
        #expect(strings.count > 800)
        for (key, entry) in strings where entry["shouldTranslate"] as? Bool != false {
            let en = (entry["localizations"] as? [String: [String: Any]])?["en"]
            let texts = en.map(values) ?? []
            #expect(!texts.isEmpty, "chưa dịch: \(key)")
            #expect(texts.allSatisfy { $0.range(of: "[À-ỹĐđ]", options: .regularExpression) == nil }, "còn chữ Việt: \(key)")
            let holes = (en?["stringUnit"] as? [String: String])?["value"] ?? texts.first ?? ""
            #expect(count(holes) == count(key), "lệch ô trống: \(key)")
        }
    }

    private func values(_ node: [String: Any]) -> [String] {
        node.flatMap { key, value -> [String] in
            if key == "value", let text = value as? String { return [text] }
            return (value as? [String: Any]).map(values) ?? []
        }
    }

    private func count(_ text: String) -> Int {
        text.matches(of: /%(?:\d+\$)?(?:lld|@|#@\w+@)/).count
    }
}
