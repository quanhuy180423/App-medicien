import Foundation

// Dữ liệu của tab Sức khoẻ. Mỗi loại là một `CarePayload` nằm trong cùng một loại bản ghi đồng bộ (`care_record`), nên thêm
// loại mới không phải đổi kho dữ liệu hay server. Tên trường đã lên server: chỉ được thêm trường tuỳ chọn, không đổi tên.

public protocol CarePayload: Codable, Equatable, Sendable {
    static var type: String { get }
}

/// Dữ liệu sức khoẻ của riêng một người; nil là của chủ máy (mọi bản ghi cũ).
public protocol PersonalCare: CarePayload {
    var person: String? { get }
}

extension PersonalCare {
    public func belongs(to who: String) -> Bool { (person ?? "") == who }
}

// MARK: - Thuốc uống khi cần

/// Thuốc chỉ uống khi có triệu chứng (giảm đau, hạ sốt, dị ứng...), không có giờ cố định nên không có báo thức.
public struct ReliefMed: PersonalCare {
    public static let type = "relief_med"
    public var name: String
    /// Số viên mỗi lần.
    public var pills: Int
    /// Khoảng cách dài nhất cho chọn; mọi nơi đọc "các lần vừa uống" phải nhìn lùi ít nhất chừng này.
    public static let maxGapHours = 48
    /// Khoảng cách tối thiểu giữa hai lần.
    public var minHours: Int
    /// Số lần tối đa trong 24 giờ bất kỳ.
    public var maxPerDay: Int
    /// Số viên đếm được và lúc đếm; nil khi người dùng không theo dõi số viên.
    public var stock: Int?
    public var stockAt: Date?
    public var person: String?

    public init(name: String, pills: Int, minHours: Int, maxPerDay: Int, stock: Int? = nil, stockAt: Date? = nil, person: String? = nil) {
        self.person = person
        self.name = name
        self.pills = pills
        self.minHours = minHours
        self.maxPerDay = maxPerDay
        self.stock = stock
        self.stockAt = stockAt
    }

    /// Số viên còn lại: số đã đếm trừ các lần uống sau lúc đếm. `doses` là các lần uống của chính thuốc này.
    public func left(after doses: [(date: Date, pills: Int)]) -> Int? {
        guard let stock, let stockAt else { return nil }
        return max(0, stock - doses.filter { $0.date > stockAt }.reduce(0) { $0 + $1.pills })
    }

    public var ruleText: String { tr("Mỗi lần \(pills) viên, cách nhau ít nhất \(minHours) giờ, tối đa \(maxPerDay) lần trong 24 giờ.") }
}

/// Một lần uống thuốc khi cần; giờ uống là ngày của bản ghi.
public struct ReliefDose: PersonalCare {
    public static let type = "relief_dose"
    public var medID: UUID
    /// Tên lúc uống: xoá thuốc rồi tạo lại vẫn tính được các lần vừa uống.
    public var name: String
    public var pills: Int
    public var person: String?

    public init(medID: UUID, name: String, pills: Int, person: String? = nil) {
        self.person = person
        self.medID = medID
        self.name = name
        self.pills = pills
    }
}

extension ReliefDose {
    /// Lần uống này có tính vào khoảng cách và mức tối đa của thuốc kia không. Người khác uống cùng loại thì không tính.
    public func counts(toward med: ReliefMed, id: UUID) -> Bool {
        medID == id || belongs(to: med.person ?? "") && sameMedicine(name, med.name)
    }
}

public enum ReliefCheck: Equatable, Sendable {
    /// Uống được; còn `left` lần trong 24 giờ này, tính cả lần sắp uống.
    case ok(left: Int)
    case tooSoon(last: Date, until: Date)
    case limitReached(count: Int, until: Date)

    /// `taken`: mọi lần đã uống, gồm cả thuốc cùng tên trong lịch hằng ngày.
    public static func of(_ med: ReliefMed, taken: [Date], now: Date) -> ReliefCheck {
        let day: TimeInterval = 24 * 3600
        // Giờ ở tương lai (vừa lùi đồng hồ máy) vẫn tính là đã uống: thà cảnh báo thừa.
        let recent = taken.filter { $0 > now.addingTimeInterval(-day) }.sorted()
        // Khoảng cách xét trên MỌI lần đã uống: thuốc cách 48 giờ thì lần 25 giờ trước vẫn còn quá gần.
        let last = taken.max()
        let gapEnd = last.map { $0.addingTimeInterval(Double(max(med.minHours, 0)) * 3600) } ?? .distantPast
        let limit = max(med.maxPerDay, 1)
        if recent.count >= limit {
            let free = recent[recent.count - limit].addingTimeInterval(day)
            return .limitReached(count: recent.count, until: max(free, gapEnd))
        }
        if let last, gapEnd > now { return .tooSoon(last: last, until: gapEnd) }
        return .ok(left: limit - recent.count)
    }
}

/// Thuốc trong lịch cũng đang được dùng khi cần: giới hạn của thuốc khi cần phải chặn cả cữ hằng ngày.
public struct ReliefLoad: Equatable, Sendable {
    public var med: ReliefMed
    /// Các lần uống khi cần.
    public var relief: [Date]
    /// Mọi lần uống cùng thuốc, gồm cả trong lịch.
    public var taken: [Date]

    public init(med: ReliefMed, relief: [Date], taken: [Date]) {
        self.med = med
        self.relief = relief
        self.taken = taken
    }

    /// Chỉ xét khi vừa có lần uống khi cần: lịch bác sĩ kê dày hơn mức ghi trên hộp thì không cảnh báo mỗi ngày.
    func blocks(now: Date) -> Bool {
        guard relief.contains(where: { $0 > now.addingTimeInterval(-Double(max(24, med.minHours)) * 3600) }) else { return false }
        if case .ok = ReliefCheck.of(med, taken: taken, now: now) { return false }
        return true
    }
}

// MARK: - Sổ sức khoẻ

public struct HealthReading: PersonalCare {
    public static let type = "reading"

    public enum Kind: String, Codable, CaseIterable, Sendable {
        case pressure, glucose, weight, symptom

        public var title: String {
            switch self {
            case .pressure: tr("Huyết áp")
            case .glucose: tr("Đường huyết")
            case .weight: tr("Cân nặng")
            case .symptom: tr("Triệu chứng")
            }
        }
    }

    public var kind: Kind
    /// Huyết áp: số trên. Đường huyết: mg/dL. Cân nặng: kg. Triệu chứng: 0.
    public var value: Double
    /// Huyết áp: số dưới.
    public var low: Double?
    /// Huyết áp: nhịp tim, có thể trống.
    public var pulse: Int?
    public var note: String?
    public var person: String?

    public init(kind: Kind, value: Double = 0, low: Double? = nil, pulse: Int? = nil, note: String? = nil, person: String? = nil) {
        self.person = person
        self.kind = kind
        self.value = value
        self.low = low
        self.pulse = pulse
        self.note = note
    }

    public static let mgPerMmol = 18.0182

    /// Số gõ vào có nghĩa trái ngược ở hai đơn vị: 25 mg/dL là hạ đường huyết nặng, 25 mmol/L là rất cao. Phải hỏi lại đơn vị,
    /// nếu không app sẽ khuyên người đang cao uống nước đường.
    public static func glucoseUnitDoubtful(_ typed: Double) -> Bool { (20..<36).contains(typed) }

    /// Câu lỗi khi số không thể đúng (gõ nhầm); nil là hợp lệ.
    public var problem: String? {
        switch kind {
        case .pressure:
            guard let low, (50...300).contains(value), (30...200).contains(low) else { return tr("Hãy xem lại hai số trên máy đo. Ví dụ: 130 và 80.") }
            guard value > low else { return tr("Số trên phải lớn hơn số dưới. Có thể bạn đã nhập ngược.") }
            if let pulse, !(30...250).contains(pulse) { return tr("Hãy xem lại nhịp tim.") }
            return nil
        case .glucose: return (20...600).contains(value) ? nil : tr("Hãy xem lại số và đơn vị đo.")
        case .weight: return (20...300).contains(value) ? nil : tr("Hãy xem lại số cân.")
        case .symptom: return (note ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? tr("Hãy ghi bạn thấy thế nào.") : nil
        }
    }

    /// Việc cần làm ngay với số đo nguy hiểm; nil với mọi số khác. App không chẩn đoán và không khuyên đổi thuốc.
    /// Nguồn: Hội Tim mạch Hoa Kỳ (trên 180/120), CDC Hoa Kỳ (đường huyết dưới 70, hoặc giữ từ 300 mg/dL).
    public var urgentAdvice: String? {
        switch kind {
        case .pressure where value > 180 || (low ?? 0) > 120:
            tr("""
            Huyết áp rất cao. Gọi \(Emergency.number) ngay nếu đau ngực, đau lưng, khó thở, yếu hay tê tay chân, nhìn mờ hoặc nói khó.
            Không có các dấu hiệu đó: ngồi nghỉ 5 phút rồi đo lại. Vẫn cao thì gọi bác sĩ ngay, đừng tự uống thêm thuốc.
            """)
        case .glucose where value < 70:
            tr("""
            Đường huyết thấp. Nếu còn tỉnh và nuốt được, hãy uống nước đường hoặc nước ngọt (khoảng 15 g đường), 15 phút sau đo lại.
            Gọi \(Emergency.number) nếu lơ mơ, co giật hoặc không nuốt được. Khi đó không cho ăn uống gì.
            """)
        case .glucose where value >= 300:
            tr("""
            Đường huyết rất cao. Gọi \(Emergency.number) ngay nếu nôn nhiều, khó thở, lơ mơ hoặc hơi thở có mùi trái cây.
            Không có các dấu hiệu đó: uống nước lọc rồi đo lại. Vẫn cao như vậy thì đi khám cấp cứu, đừng tự uống thêm thuốc.
            """)
        default: nil
        }
    }

    public func text(mmol: Bool) -> String {
        switch kind {
        case .pressure: "\(Int(value))/\(Int(low ?? 0))" + (pulse.map { tr(", nhịp tim \($0)") } ?? "")
        case .glucose: mmol ? "\(Self.one(value / Self.mgPerMmol)) mmol/L" : "\(Int(value.rounded())) mg/dL"
        case .weight: "\(Self.one(value)) kg"
        case .symptom: note ?? ""
        }
    }

    /// "5,6", bỏ phần lẻ khi tròn.
    public static func one(_ v: Double) -> String {
        let tenths = Int((v * 10).rounded())
        return tenths % 10 == 0 ? "\(tenths / 10)" : "\(tenths / 10)\(AppLanguage.isEnglish ? "." : ",")\(tenths % 10)"
    }

    /// Số người dùng gõ, nhận cả dấu phẩy lẫn dấu chấm.
    public static func number(_ text: String) -> Double? {
        Double(text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")).flatMap { $0.isFinite ? $0 : nil }
    }
}

/// Số đo lấy từ Apple Health; `id` là mã của chính mẫu đo nên lấy lại không thành hai bản.
public struct ImportedReading: Equatable, Sendable {
    public var id: UUID
    public var date: Date
    public var value: HealthReading

    public init(id: UUID, date: Date, value: HealthReading) {
        self.id = id
        self.date = date
        self.value = value
    }

    /// Bỏ số vô lý. Ngày nào có hơn `maxPerDay` số đường huyết (máy đo liên tục ghi 5 phút một lần) thì chỉ giữ số thấp nhất,
    /// cao nhất và mới nhất, để không làm đầy sổ. Huyết áp giữ hết: bỏ bớt là lệch trung bình và có thể mất lần có số dưới cao.
    public static func thinned(_ all: [ImportedReading], maxPerDay: Int = 10, calendar: Calendar) -> [ImportedReading] {
        Dictionary(grouping: all.filter { $0.value.problem == nil }) { "\($0.value.kind.rawValue)|\(DayStamp($0.date, calendar: calendar).id)" }
            .values.flatMap { day -> [ImportedReading] in
                guard day.count > maxPerDay, day[0].value.kind == .glucose else { return day }
                let sorted = day.sorted { $0.value.value < $1.value.value }
                let keep = Set([sorted.first!.id, sorted.last!.id, day.max { $0.date < $1.date }!.id])
                return day.filter { keep.contains($0.id) }
            }
            .sorted { $0.date > $1.date }
    }

    /// Các số đo cần khuyên ngay: số MỚI NHẤT của mỗi loại, đo trong 2 giờ qua. Đã có số mới bình thường thì không khuyên theo số cũ.
    /// Đường huyết đứng trước vì hạ đường huyết phải xử lý trong vài phút.
    public static func urgent(_ all: [ImportedReading], now: Date) -> [ImportedReading] {
        // Đồng hồ máy đo hay chạy nhanh vài phút. Đường huyết ngoài khoảng lưu được (620, 15) vẫn là số nguy hiểm thật.
        let valid = all.filter { ($0.value.problem == nil || $0.value.kind == .glucose && (5...1500).contains($0.value.value)) && $0.date <= now.addingTimeInterval(900) }
        return [HealthReading.Kind.glucose, .pressure].compactMap { kind in valid.filter { $0.value.kind == kind }.max { $0.date < $1.date } }
            .filter { $0.date > now.addingTimeInterval(-2 * 3600) && $0.value.urgentAdvice != nil }
    }
}

/// Trung bình huyết áp nhiều lần đo: một lần cao chưa nói lên gì, bác sĩ xem trung bình nhiều ngày.
public struct PressureAverage: Equatable, Sendable {
    public let high: Int, low: Int, count: Int

    public init?(_ readings: [(date: Date, value: HealthReading)], days: Int, now: Date, calendar: Calendar) {
        let first = DayStamp(now, calendar: calendar).adding(days: -(days - 1), calendar: calendar)
        let kept = readings.filter { $0.value.kind == .pressure && $0.value.low != nil && $0.date <= now && DayStamp($0.date, calendar: calendar) >= first }
        guard !kept.isEmpty else { return nil }
        high = Int((kept.reduce(0) { $0 + $1.value.value } / Double(kept.count)).rounded())
        low = Int((kept.reduce(0) { $0 + ($1.value.low ?? 0) } / Double(kept.count)).rounded())
        count = kept.count
    }

    public var text: String { "\(high)/\(low)" }
    /// Ngưỡng trung bình đo tại nhà theo Hội Tim mạch châu Âu 2024.
    public static let reference = tr("Mức tham khảo khi đo ở nhà: trung bình dưới 135/85. Bác sĩ có thể đặt mức khác cho bạn.")
}

// MARK: - Tái khám

/// Lịch tái khám; giờ hẹn là ngày của bản ghi.
public struct Visit: PersonalCare {
    public static let type = "visit"
    public var title: String
    public var place: String
    public var note: String
    public var person: String?

    public init(title: String, place: String = "", note: String = "", person: String? = nil) {
        self.person = person
        self.title = title
        self.place = place
        self.note = note
    }

    /// 19:00 tối hôm trước và 2 giờ trước giờ hẹn; mốc đã qua thì bỏ.
    public static func reminders(for date: Date, now: Date, calendar: Calendar) -> [Date] {
        let eve = DayStamp(date, calendar: calendar).adding(days: -1, calendar: calendar).date(at: TimeOfDay(hour: 19, minute: 0), calendar: calendar)
        return [eve, date.addingTimeInterval(-2 * 3600)].filter { $0 > now }
    }

    /// "Hôm nay", "Ngày mai", "Còn 5 ngày".
    public static func countdown(to date: Date, now: Date, calendar: Calendar) -> String {
        switch DayStamp(date, calendar: calendar).ordinal - DayStamp(now, calendar: calendar).ordinal {
        case ..<0: tr("Đã qua")
        case 0: date > now ? tr("Hôm nay") : tr("Đã qua")
        case 1: tr("Ngày mai")
        case let n: tr("Còn \(n) ngày")
        }
    }
}

// MARK: - Thẻ khẩn cấp

/// Mỗi tài khoản một thẻ: id cố định nên hai máy cùng sửa vẫn là một bản ghi.
public struct EmergencyCard: CarePayload {
    public static let type = "card"
    public static let recordID = UUID(uuidString: "00000000-0000-4000-8000-00000000CA2D")!

    public struct Contact: Codable, Equatable, Sendable {
        public var name: String
        public var phone: String

        public init(name: String = "", phone: String = "") {
            self.name = name
            self.phone = phone
        }

        /// nil khi chưa có số gọi được.
        public var url: URL? {
            let digits = phone.filter { $0.isASCII && $0.isNumber || $0 == "+" }
            return digits.filter(\.isNumber).count >= 3 ? URL(string: "tel:\(digits)") : nil
        }
    }

    public var name = ""
    public var birthYear = ""
    public var bloodType = ""
    public var allergies = ""
    public var conditions = ""
    public var contacts: [Contact] = []

    public init() {}

    public var isEmpty: Bool { self == EmergencyCard() }

    /// Mục dị ứng đã ghi mà tên thuốc có chứa; nil KHÔNG có nghĩa là an toàn, nên giao diện chỉ hiện khi khớp.
    public func allergy(in medicine: String) -> String? {
        let name = plainName(medicine), words = nameWords(medicine)
        return allergyItems.first { item in
            let own = nameWords(item)
            // "Cefixim nổi mẩn", "Cipro" với "Ciprofloxacin": chỉ cần một từ là tên thuốc trùng, hoặc là phần đầu của tên.
            // Từ tiếng Việt, tên hãng và gốc muối không tính: cùng hãng thì không phải cùng thuốc.
            return (item.count >= 4 && !own.allSatisfy(genericWords.contains) && name.contains(plainName(item)))
                || own.contains { word in
                    word.count >= 4 && word.first!.isLetter && !genericWords.contains(word) && !isVietnamese(word)
                        && words.contains { $0 == word || (word.count >= 5 && $0.hasPrefix(word)) || isTelexSlip($0, of: word) || isTelexSlip(word, of: $0) }
                }
        }
    }

    /// Mục dị ứng cùng hoạt chất hoặc cùng nhóm với thuốc này ("Paracetamol" và "Panadol", "Penicillin" và "Augmentin"), khi tên không khớp thẳng.
    public func relatedAllergy(in medicine: String) -> String? {
        guard allergy(in: medicine) == nil else { return nil }
        let groups = MedGroup.of(medicine), same = ingredients(medicine)
        return allergyItems.first { !MedGroup.of($0).isDisjoint(with: groups) || !ingredients($0).isDisjoint(with: same) }
    }

    /// Câu cảnh báo dị ứng cho thuốc này; nil khi không khớp. `who`: thẻ của ai, rỗng là chủ máy.
    public func allergyWarning(for medicine: String, of who: String = "") -> String? {
        if !who.isEmpty {
            if let item = allergy(in: medicine) { return tr("Thẻ khẩn cấp của \(who) ghi dị ứng \(item). Đừng cho \(who) uống \(medicine), hãy hỏi bác sĩ.") }
            return relatedAllergy(in: medicine).map {
                tr("\(medicine) cùng hoạt chất hoặc cùng nhóm với \($0) mà thẻ khẩn cấp của \(who) ghi dị ứng. Hãy hỏi bác sĩ trước khi uống.")
            }
        }
        if let item = allergy(in: medicine) {
            return tr("Bạn ghi dị ứng \(item) trong Thẻ khẩn cấp. Đừng uống \(medicine), hãy hỏi bác sĩ.")
        }
        return relatedAllergy(in: medicine).map {
            tr("\(medicine) cùng hoạt chất hoặc cùng nhóm với \($0) mà bạn ghi dị ứng trong Thẻ khẩn cấp. Hãy hỏi bác sĩ trước khi uống.")
        }
    }

    private var allergyItems: [String] {
        allergies.precomposedStringWithCanonicalMapping
            .replacingOccurrences(of: " và ", with: ",", options: .caseInsensitive)
            .replacingOccurrences(of: " and ", with: ",", options: .caseInsensitive)
            .split(whereSeparator: { ",;.:\n/+".contains($0) })
            .map { part in
                // "Dị ứng thuốc Penicillin" → "Penicillin".
                var words = part.split(whereSeparator: \.isWhitespace)
                while let first = words.first, ["bi", "di", "ung", "thuoc", "voi", "nhom", "khang", "sinh"].contains(plainName(String(first))) { words.removeFirst() }
                return words.joined(separator: " ")
            }
    }

    private static func blank(_ s: String) -> Bool { s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    static func union(_ a: String, _ b: String) -> String {
        blank(a) ? b : blank(b) || a.localizedCaseInsensitiveContains(b) ? a : "\(a), \(b)"
    }

    /// Lần đồng bộ đầu của một máy đã có thẻ: giữ thẻ trên server, chỉ thêm phần nó thiếu, để thẻ điền dở không xoá mất dị ứng và số gọi.
    public static func merged(server: EmergencyCard, local: EmergencyCard) -> EmergencyCard {
        func pick(_ a: String, _ b: String) -> String { blank(a) ? b : a }
        var card = server
        card.name = pick(server.name, local.name)
        card.birthYear = pick(server.birthYear, local.birthYear)
        card.bloodType = pick(server.bloodType, local.bloodType)
        card.allergies = union(server.allergies, local.allergies)
        card.conditions = union(server.conditions, local.conditions)
        card.contacts += local.contacts.filter { mine in !server.contacts.contains { $0.phone.filter(\.isNumber) == mine.phone.filter(\.isNumber) } }
        return card
    }

    /// Chữ thuần cho mã QR và chia sẻ: máy nào quét cũng đọc được, không cần mạng.
    public func text(meds: [String]) -> String {
        func line(_ title: String, _ value: String) -> String? {
            let v = value.trimmingCharacters(in: .whitespacesAndNewlines)
            return v.isEmpty ? nil : "\(title): \(v)"
        }
        return ([tr("THẺ Y TẾ KHẨN CẤP"), line(tr("Họ tên"), name), line(tr("Năm sinh"), birthYear), line(tr("Nhóm máu"), bloodType),
                 line(tr("Dị ứng"), allergies), line(tr("Bệnh nền"), conditions), line(tr("Thuốc đang dùng"), meds.joined(separator: "; "))]
            + contacts.map { line(tr("Gọi ") + ($0.name.isEmpty ? tr("người thân") : $0.name), $0.phone) })
            .compactMap(\.self).joined(separator: "\n")
    }
}

/// Thẻ khẩn cấp của người khác dùng chung máy. Loại riêng, không thêm trường vào `EmergencyCard`: bản app cũ gặp thẻ thứ hai
/// cùng loại sẽ hiện nhầm dị ứng của người này thành của chủ máy; gặp loại lạ thì bỏ qua.
public struct PersonCard: PersonalCare {
    public static let type = "person_card"
    public var person: String?
    public var card: EmergencyCard

    public init(person: String, card: EmergencyCard) {
        self.person = person
        self.card = card
    }

    /// Hai máy ngoại tuyến cùng lập thẻ cho một người thì có hai bản ghi: gộp lại khi đọc, không mất mục dị ứng nào.
    /// `keep` là bản ghi nhận lần sửa sau; chọn theo id để máy nào cũng chọn giống nhau.
    public static func combined(_ all: [(id: UUID, value: PersonCard)], of who: String) -> (keep: UUID, card: EmergencyCard)? {
        let mine = all.filter { $0.value.belongs(to: who) }.sorted { $0.id.uuidString < $1.id.uuidString }
        guard let first = mine.first else { return nil }
        return (first.id, mine.dropFirst().reduce(first.value.card) { .merged(server: $0, local: $1.value.card) })
    }
}
