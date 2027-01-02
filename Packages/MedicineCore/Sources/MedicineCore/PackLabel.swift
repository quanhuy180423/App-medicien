import CoreGraphics
import Foundation

/// Một dòng chữ đọc được trên ảnh.
public struct TextLine: Equatable, Sendable {
    public let string: String
    /// Bốn góc theo thứ tự đầu dòng trên, cuối dòng trên, cuối dòng dưới, đầu dòng dưới; chuẩn hoá 0…1, gốc trên bên trái.
    public let corners: [CGPoint]

    public init(string: String, corners: [CGPoint]) {
        self.string = string
        self.corners = corners
    }

    /// Bỏ các "viên" thật ra là chữ in trên hộp. `size` là cỡ ảnh, để đo bằng điểm ảnh.
    /// Viên có in chữ thì to hơn dòng chữ trên nó nên vẫn giữ. Hàng viên tròn bị đọc thành "OOO" có ít ký tự khác nhau nên không tính là chữ.
    public static func removeLetters(from marks: [CGRect], lines: [TextLine], in size: CGSize) -> [CGRect] {
        let texts = lines.filter { $0.corners.count == 4 && Set($0.string.lowercased().filter(\.isLetter)).count >= 3 }.map { line in
            let c = line.corners.map { CGPoint(x: $0.x * size.width, y: $0.y * size.height) }
            let path = CGMutablePath()
            path.addLines(between: c)
            path.closeSubpath()
            return (path: path, height: hypot(c[0].x - c[3].x, c[0].y - c[3].y))
        }
        return marks.filter { mark in
            let center = CGPoint(x: mark.midX * size.width, y: mark.midY * size.height)
            let side = min(mark.width * size.width, mark.height * size.height)
            return !texts.contains { side <= $0.height * 1.2 && $0.path.contains(center) }
        }
    }
}

/// "3 vỉ"; tên đồ đựng tiếng Anh ("strip", "bottle") đều chỉ thêm "s".
public func counted(_ n: Int, _ unit: String) -> String { "\(n) \(unit)\(AppLanguage.isEnglish && n != 1 ? "s" : "")" }

/// Quy cách ghi trên vỏ hộp ("Hộp 3 vỉ x 10 viên"), lấy từ chữ đọc được trên ảnh.
public struct PackLabel: Equatable, Sendable {
    /// Cách gọi khi hỏi "Có mấy … giống vậy?": hộp, chai hoặc lọ.
    public let container: String
    /// Phần đọc được, để mẹ đối chiếu với hộp thật.
    public let summary: String
    public let pills: Int

    public init(container: String, summary: String, pills: Int) {
        self.container = container
        self.summary = summary
        self.pills = pills
    }

    /// `lines` theo thứ tự đọc. Chỉ nhận câu ghi rõ quy cách: "Uống 1 viên x 2 lần" hay "Vỉ 10 viên" không phải số viên của hộp.
    /// Trong ảnh có hai số khác nhau (đọc sai một chỗ, hoặc hai loại hộp) thì trả nil, không đoán.
    /// ponytail: chỉ các mẫu câu thường gặp trên hộp thuốc Việt Nam và tiếng Anh; gặp mẫu mới thì thêm vào đây kèm test.
    public static func read(_ lines: [String]) -> PackLabel? {
        // Bỏ dấu: OCR hay sai dấu ("vĩ", "vi", "vien").
        let text = lines.joined(separator: " ").folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
        var found: [PackLabel] = []
        func add(_ container: String, outer: Substring?, _ outerUnit: String, strips: Substring?, perStrip: Substring) {
            let o = outer.flatMap { Int($0) } ?? 1, s = strips.flatMap { Int($0) } ?? 1, p = Int(perStrip) ?? 0
            let parts = [outer == nil ? nil : counted(o, outerUnit), strips == nil ? nil : tr("\(s) vỉ"), tr("\(p) viên")]
            found.append(PackLabel(container: container, summary: parts.compactMap(\.self).joined(separator: " x "), pills: o * s * p))
        }

        // "3 vỉ x 10 viên", "2 túi x 5 vỉ x 10 viên", "3 vỉ, mỗi vỉ 10 viên", "3 blisters x 10 tablets"
        for m in text.matches(of: /(?:(?:^|[^\d.,])(\d{1,3})\s*tui\s*[x×*]\s*|^|[^\d.,])(\d{1,3})\s*(?:vi|blisters?|strips?)\s*(?:[x×*]|,?\s*moi\s+vi)\s*(\d{1,3})\s*(?:film[- ]coated\s+)?(?:vien|tablets?|capsules?|caplets?)/) {
            add(tr("hộp"), outer: m.1, tr("túi"), strips: m.2, perStrip: m.3)
        }
        // "10 viên x 3 vỉ", "10 viên/vỉ x 3 vỉ"
        for m in text.matches(of: /(?:^|[^\d.,])(\d{1,3})\s*vien\s*(?:\/\s*vi\s*)?[x×*]\s*(\d{1,3})\s*vi\b/) {
            add(tr("hộp"), outer: nil, "", strips: m.2, perStrip: m.1)
        }
        // "Hộp 30 viên"
        for m in text.matches(of: /\bhop\s*[x×*:]?\s*(\d{1,3})\s*vien/) {
            add(tr("hộp"), outer: nil, "", strips: nil, perStrip: m.1)
        }
        // "Chai 100 viên", "Hộp 1 lọ x 60 viên"
        for m in text.matches(of: /(?:(?:^|[^\d.,])(\d{1,3})\s*)?\b(chai|lo)\s*[x×*:]?\s*(\d{1,3})\s*vien/) {
            let unit = m.2 == "lo" ? tr("lọ") : tr("chai")
            add(m.1 == nil ? unit : tr("hộp"), outer: m.1, unit, strips: nil, perStrip: m.3)
        }
        guard let first = found.first, found.allSatisfy({ $0.pills == first.pills }),
              (1...PillStrip.maxTotal).contains(first.pills) else { return nil }
        return first
    }
}
