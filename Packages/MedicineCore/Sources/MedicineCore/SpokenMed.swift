import Foundation

/// Cách uống hiểu được từ câu nói ("thuốc ho uống 3 ngày, sáng 1 viên, tối 1 viên, sau ăn").
/// Chỉ để điền sẵn: phần nào không nói rõ thì để trống cho người dùng chọn, không đoán liều.
public struct SpokenMed: Equatable, Sendable {
    /// Tên thuốc, đã bỏ hàm lượng: bộ nhận giọng hay nghe "5 mg" thành "50 mg".
    public var name: String?
    /// Các cữ nghe được. Rỗng khi chưa rõ, hoặc khi câu nói có điều app không nhắc đúng được.
    public var slots: Set<Slot> = []
    /// Số viên của những cữ nói rõ; cữ có trong `slots` mà vắng ở đây thì phải hỏi.
    public var doses: [Slot: Int] = [:]
    public var days: Int?
    /// "Sau ăn", "Trước ăn 30 phút"...
    public var note: String?
    /// Điều người dùng cần biết trước khi lưu.
    public var warnings: [String] = []

    /// Không hiểu được gì trong câu.
    public var isEmpty: Bool { self == SpokenMed() }
    public var missingDose: Bool { slots.contains { doses[$0] == nil } }

    /// Số viên cần cho cả đợt.
    public static func pillsNeeded(days: Int, doses: [Slot: Int]) -> Int { days * doses.values.reduce(0, +) }

    /// ponytail: quy tắc theo mẫu câu thường gặp, mỗi lần nói một loại thuốc; gặp câu mới thì thêm vào đây kèm test.
    public static func read(_ raw: String) -> SpokenMed {
        var med = SpokenMed()
        let original = raw.precomposedStringWithCanonicalMapping
        // Xét trước khi bỏ dấu câu: "1,5 viên" mất dấu sẽ thành 5 viên.
        let decimal = original.lowercased().contains(#/\d\s*[.,/]\s*\d+\s*viên|½/#)
        let words = digits(original.split { $0.isWhitespace || ".,;:!?\"“”()".contains($0) }.map(String.init))
        let w = words.map { $0.lowercased() }
        let t = " " + w.joined(separator: " ") + " "

        med.name = name(words, w)
        med.days = days(w)
        let notes = notes(t)
        med.note = notes.count == 1 ? notes.first : nil
        if notes.count > 1 { med.warnings.append("Nghe được nhiều lời dặn khác nhau về bữa ăn. Hãy tự ghi ở bước 2.") }

        // Những điều app không nhắc đúng được: không điền cữ nào, để người dùng tự quyết.
        let events = events(w)
        let times = (t.firstMatch(of: #/ ngày (?:uống )?(\d+) (?:lần|liều|cữ|bữa) /#)?.1
            ?? t.firstMatch(of: #/ (\d+) (?:lần|liều|cữ|bữa) (?:mỗi|1|trên|trong) ngày /#)?.1).flatMap { Int($0) }
        var blocks: [String] = []
        if decimal || t.contains(#/ (?:nửa (?!tiếng|tháng|giờ|tuần|đêm)|viên rưỡi |rưỡi viên )/#) {
            blocks.append("App chưa nhắc được nửa viên.")
        }
        if t.contains(#/ (?:cách (?:\d+ )?ngày|cách nhật|mỗi [2-9] ngày|(?:[2-9]|\d\d+) ngày (?:uống )?1 lần|(?:mỗi|1|hằng|hàng) tuần (?:uống )?\d+ (?:lần|viên)|thứ (?:\d|hai|ba|tư|năm|sáu|bảy)|chủ nhật) /#) {
            blocks.append("Thuốc không uống mỗi ngày: hãy tự chọn ngày và cữ ở bước 2.")
        }
        if t.contains(#/ \d+ (?:ml|muỗng|thìa|giọt|ống|gói) /#) { blocks.append("App chỉ đếm thuốc theo viên.") }
        if t.contains(#/ (?:[1-9] (?:- |đến |tới |hoặc |hay )?[1-9]|\d+[-–]\d+) viên /#) { blocks.append("Câu nói có hai số viên cho một lần uống.") }
        if t.contains(#/ (?:à không|nhầm|không phải) | (?:không|đừng|khỏi|bỏ) (?:cần )?(?:uống )?(?:cữ |buổi )?(?:sáng|trưa|chiều|tối) | (?:sáng|trưa|chiều|tối) (?:thì )?(?:không|đừng|khỏi|bỏ|nghỉ) /#) {
            blocks.append("Câu nói có chỗ sửa lại hoặc bỏ cữ. Hãy nói lại một câu cho rõ.")
        }
        if t.contains(#/ (?:khi|lúc|nếu) (?:nào )?(?:bị |còn |thấy )?(?:sốt|đau|ho|cần|nhức|khó|mệt|ngứa|chóng) /#) {
            blocks.append("Thuốc chỉ uống khi cần thì đừng đặt nhắc ở đây. Hãy ghi ở tab Sức khoẻ, mục Thuốc khi cần.")
        }
        if Set(w.indices.filter { slot(w, $0) == .toi }.map { w[$0] }).count > 1 {
            blocks.append("App chỉ có 3 cữ Sáng, Trưa, Tối, chưa tách được chiều và tối.")
        }
        if w.count(where: { $0 == "thuốc" }) > 1 { blocks.append("Mỗi lần chỉ nói một loại thuốc.") }
        if t.contains(#/ (?:ngày đầu|sau đó|ngày sau|giảm còn|giảm xuống|tăng lên) /#) { blocks.append("App chưa nhắc được liều thay đổi giữa đợt.") }
        if t.contains(#/ (?:mỗi|cách|cách nhau) \d+ (?:tiếng|giờ) /#), !w.indices.contains(where: { slot(w, $0) != nil }) {
            blocks.append("App nhắc theo cữ Sáng, Trưa, Tối, chưa nhắc được theo số tiếng.")
        }
        if let times, times > Slot.allCases.count { blocks.append("App chỉ nhắc được tối đa 3 lần mỗi ngày.") }
        guard blocks.isEmpty else {
            med.warnings += blocks
            return med
        }

        med.slots = Set(events.compactMap { if case .slot(let s) = $0 { s } else { nil } })
        // Ngày 3 lần thì chỉ có một cách xếp vào 3 cữ.
        if med.slots.isEmpty, times == Slot.allCases.count { med.slots = Set(Slot.allCases) }
        med.doses = doses(events, slots: med.slots)
        if let times, times != med.slots.count {
            med.warnings.append(med.slots.isEmpty ? "Bạn nói ngày \(times) lần. Hãy chọn \(times) cữ ở bước 2."
                : "Bạn nói ngày \(times) lần nhưng app nghe được \(med.slots.count) cữ. Hãy xem lại.")
        }
        return med
    }

    // MARK: - Cữ và số viên

    private enum Event {
        case slot(Slot), pills(Int)
        /// "mỗi lần 2 viên": áp cho mọi cữ.
        case each(Int)
        /// "ngày 2 viên": tổng cả ngày.
        case perDay(Int)
    }

    private static let turns: Set = ["lần", "liều", "cữ", "bữa"]

    private static func slot(_ w: [String], _ i: Int) -> Slot? {
        switch w[i] {
        case "sáng": .sang
        case "trưa": .trua
        case "chiều", "đêm": .toi
        case "tối": i + 1 < w.count && w[i + 1] == "đa" ? nil : .toi // "tối đa 4 viên"
        default: nil
        }
    }

    private static func events(_ w: [String]) -> [Event] {
        w.indices.compactMap { i in
            if let s = slot(w, i) { return .slot(s) }
            guard let n = Int(w[i]), i + 1 < w.count, w[i + 1] == "viên" else { return nil }
            let before = Array(w[..<i].filter { $0 != "uống" }.suffix(2))
            if let last = before.last {
                if turns.contains(last) || last == "buổi" { return .each(n) }
                // "uống 5 ngày 1 viên": 5 ngày là thời hạn, không phải "mỗi ngày".
                if last == "ngày" { return before.count == 2 && (Int(before[0]) ?? 0) > 1 ? .pills(n) : .perDay(n) }
            }
            if i + 3 < w.count, w[i + 2] == "mỗi" || w[i + 2] == "1" {
                if turns.contains(w[i + 3]) { return .each(n) }
                if w[i + 3] == "ngày" { return .perDay(n) }
            }
            return .pills(n)
        }
    }

    /// Trả rỗng (để hỏi) khi không chắc số viên nào thuộc cữ nào.
    private static func doses(_ events: [Event], slots: Set<Slot>) -> [Slot: Int] {
        var each: Set<Int> = [], perDay: Set<Int> = [], line: [(slot: Slot?, pills: Int)] = []
        for event in events {
            switch event {
            case .slot(let s): line.append((s, 0))
            case .pills(let n): line.append((nil, n))
            case .each(let n): each.insert(n)
            case .perDay(let n): perDay.insert(n)
            }
        }
        guard each.count <= 1, perDay.count <= 1 else { return [:] }
        let pills = line.filter { $0.slot == nil }.map(\.pills)
        var result: [Slot: Int] = [:]
        func assign(_ s: Slot, _ n: Int) -> Bool { result.updateValue(n, forKey: s).map { $0 == n } ?? true }

        if pills.count == 1, line.first?.slot == nil || line.last?.slot == nil {
            // "1 viên sáng và tối", "sáng tối 1 viên"
            for s in slots { result[s] = pills[0] }
        } else if !pills.isEmpty, line[0].slot != nil {
            // "sáng 1 viên, tối 2 viên"
            var waiting: [Slot] = []
            for item in line {
                if let s = item.slot { waiting.append(s); continue }
                guard !waiting.isEmpty, waiting.allSatisfy({ assign($0, item.pills) }) else { return [:] }
                waiting = []
            }
        } else if !pills.isEmpty {
            // "1 viên buổi sáng, 2 viên buổi tối"
            for (i, item) in line.enumerated() {
                if item.slot == nil {
                    guard i + 1 < line.count, line[i + 1].slot != nil else { return [:] }
                } else if let s = item.slot, let n = line[...i].last(where: { $0.slot == nil })?.pills {
                    guard assign(s, n) else { return [:] }
                }
            }
        } else if each.isEmpty, slots.count == 1, let n = perDay.first {
            result[slots.first!] = n
        }
        if let n = each.first { for s in slots where result[s] == nil { result[s] = n } }
        // "ngày 2 viên" mà cộng các cữ không ra 2 thì có chỗ nghe sai.
        if let total = perDay.first, result.count == slots.count, result.values.reduce(0, +) != total { return [:] }
        return result.filter { (1...6).contains($0.value) }
    }

    // MARK: - Số ngày, lời dặn, tên

    private static func days(_ w: [String]) -> Int? {
        var found: Set<Int> = []
        for i in w.indices.dropLast() {
            guard let unit = ["ngày": 1, "tuần": 7, "tháng": 30][w[i + 1]] else { continue }
            if w[i] == "nửa", unit == 30 { found.insert(15) }
            guard let n = Int(w[i]), n <= 365 else { continue }
            // "sau 3 ngày tái khám", "thứ 2 ngày 5", "ngày 3 tháng 10", "3 đến 5 ngày"
            if i > 0, ["sau", "thứ", "ngày", "mùng", "mồng", "mỗi", "cách", "đến", "tới", "hoặc", "hay", "-"].contains(w[i - 1]) { continue }
            if unit == 1, n == 1 { continue } // "1 ngày 2 lần"
            if unit == 30, i + 2 < w.count, Int(w[i + 2]) != nil { continue }
            found.insert(n * unit)
        }
        guard found.count == 1, let n = found.first, (1...365).contains(n) else { return nil }
        return n
    }

    private static func notes(_ t: String) -> Set<String> {
        var found: Set<String> = []
        for m in t.matches(of: #/ (?:(?<lead>\d+|nửa) (?<leadUnit>phút|tiếng|giờ) )?(?<side>sau|trước) (?:khi |lúc )?(?:bữa )?(?:ăn|cơm)(?: no)?(?: (?<n>\d+|nửa) (?<unit>phút|tiếng|giờ))?(?= )/#) {
            var text = m.side == "sau" ? "Sau ăn" : "Trước ăn"
            if let n = m.n ?? m.lead, let unit = m.unit ?? m.leadUnit { text += " \(n) \(unit)" }
            found.insert(text)
        }
        if t.contains(#/ (?:trong|cùng) (?:khi |lúc )?(?:bữa|bữa ăn|ăn) /#) { found.insert("Trong bữa ăn") }
        if t.contains(#/ (?:bụng|khi|lúc) đói /#) { found.insert("Lúc bụng đói") }
        if t.contains(#/ trước (?:khi |lúc )?(?:đi )?ngủ /#) { found.insert("Trước khi ngủ") }
        return found
    }

    /// Phần trước chữ "uống", cữ, số ngày...; có chữ "thuốc" thì bắt đầu từ đó.
    private static func name(_ words: [String], _ w: [String]) -> String? {
        let leads: Set = ["tôi", "mẹ", "ba", "bố", "bà", "ông", "con", "cho", "thêm", "bác", "sĩ", "dặn", "kê", "uống", "cần", "phải", "đang", "à", "ừ", "ờ"]
        let stops: Set = ["uống", "ngày", "mỗi", "sáng", "trưa", "chiều", "tối", "đêm", "buổi", "sau", "trước", "trong", "khi", "lúc", "nếu",
                          "lần", "cách", "hằng", "hàng", "cùng", "nửa", "này", "đó"]
        guard let start = w.firstIndex(of: "thuốc") ?? w.firstIndex(where: { !leads.contains($0) }) else { return nil }
        let end = w.indices[start...].first { i in
            stops.contains(w[i]) || w[i].contains(#/^\d+(?:mg|g|mcg|ml)$/#)
                || (Int(w[i]) != nil && i + 1 < w.count && units.contains(w[i + 1]))
        } ?? w.endIndex
        let name = words[start..<end].joined(separator: " ")
        guard !name.isEmpty, name.lowercased() != "thuốc" else { return nil }
        return name.prefix(1).uppercased() + name.dropFirst()
    }

    // MARK: - Số viết bằng chữ

    private static let units: Set = ["viên", "ngày", "tuần", "tháng", "lần", "liều", "cữ", "bữa", "buổi", "giờ", "tiếng", "phút", "rưỡi",
                                     "ml", "muỗng", "thìa", "giọt", "ống", "gói", "mg", "miligam", "gam", "g", "mcg",
                                     "đến", "tới", "hoặc", "hay", "-"]
    private static let ones = ["một": 1, "mốt": 1, "hai": 2, "ba": 3, "bốn": 4, "tư": 4, "năm": 5, "lăm": 5, "sáu": 6, "bảy": 7, "bẩy": 7, "tám": 8, "chín": 9]

    /// "hai mươi mốt ngày" thành "21 ngày", "02 liều" thành "2 liều". Chỉ đổi khi ngay sau là đơn vị, để không đụng tên thuốc.
    /// "hai ba viên" (khoảng chừng) thì giữ nguyên, không lấy số sau.
    private static func digits(_ words: [String]) -> [String] {
        let w = words.map { $0.lowercased() }
        func at(_ i: Int) -> Int? { i < w.count ? ones[w[i]] : nil }
        var out: [String] = [], i = 0
        while i < w.count {
            var value: Int?, length = 1
            if w[i] == "mười" {
                (value, length) = at(i + 1).map { (10 + $0, 2) } ?? (10, 1)
            } else if let tens = at(i), i + 1 < w.count, w[i + 1] == "mươi" {
                (value, length) = at(i + 2).map { (tens * 10 + $0, 3) } ?? (tens * 10, 2)
            } else {
                value = at(i) ?? Int(w[i])
            }
            let next = i + length
            if let value, next < w.count, units.contains(w[next]), i == 0 || ones[w[i - 1]] == nil {
                out.append(String(value))
                i = next
            } else {
                out.append(words[i])
                i += 1
            }
        }
        return out
    }
}

/// Ghép chữ mà bộ nhận giọng trả về dần. Người nói nghỉ lâu thì bộ của Apple có thể bắt đầu lại từ câu trống;
/// không ghép thì mất phần đầu ("thuốc ho uống 3 ngày").
public struct Dictation: Equatable, Sendable {
    private var done: [String] = []
    private var current = ""
    private var closed = false

    public init() {}

    public var text: String { (done + [current]).filter { !$0.isEmpty }.joined(separator: " ") }

    /// `endsUtterance`: bộ nhận giọng báo đã chốt câu này.
    public mutating func update(_ new: String, endsUtterance: Bool) {
        guard !new.isEmpty else { return }
        // Cùng một câu thì bản mới bắt đầu giống bản cũ; ngắn hẳn đi và mở đầu khác là câu mới.
        let sameStart = new.lowercased().hasPrefix(current.lowercased().split(separator: " ").prefix(2).joined(separator: " "))
        if !current.isEmpty, !sameStart, closed || new.count * 2 < current.count { done.append(current) }
        current = new
        closed = endsUtterance
    }
}
