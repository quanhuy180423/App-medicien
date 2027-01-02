import Foundation

// So tên thuốc. Nhầm về phía cảnh báo thừa thì người dùng hỏi lại nhà thuốc; nhầm về phía im lặng thì có thể uống trùng.

/// Chữ thường, bỏ dấu ("đ" không phải là "d" có dấu nên phải đổi riêng).
func plainName(_ s: String) -> String {
    s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).replacingOccurrences(of: "đ", with: "d")
}

/// Các từ trong tên, đã bỏ khác biệt cách viết: "Amlodipine" là "amlodipin", "Amlodipin-5mg" và "Amlodipin5mg" là "amlodipin 5mg".
func nameWords(_ s: String) -> [String] {
    plainName(s).replacingOccurrences(of: "\\b([a-z])-([0-9])", with: "$1$2", options: .regularExpression) // "B-6" là "b6"
        .replacingOccurrences(of: "([a-z]{4,})([0-9])", with: "$1 $2", options: .regularExpression)
        .split { !($0.isLetter || $0.isNumber || $0 == "," || $0 == ".") }
        .map { $0.trimmingCharacters(in: .punctuationCharacters) }.filter { !$0.isEmpty }
        .map { $0.count >= 6 && $0.hasSuffix("e") ? String($0.dropLast()) : $0 }
}

/// Một âm tiết tiếng Việt đã bỏ dấu ("huyet", "ap", "man"). Tên thuốc gần như không bao giờ có dạng này.
func isVietnamese(_ word: String) -> Bool {
    word.range(of: "^(ngh|ng|nh|ch|gh|gi|kh|ph|qu|th|tr|[bcdghklmnpqrstvx])?[aeiouy]{1,3}(ch|ng|nh|[cmnpt])?$", options: .regularExpression) != nil
}

/// Tên hãng, gốc muối, dạng bào chế: không làm thành thuốc khác, và trùng nhau cũng không có nghĩa là cùng thuốc.
let genericWords: Set = ["stada", "dhg", "boston", "domesco", "sandoz", "teva", "mylan", "hasan", "imexpharm", "savi", "pharma",
                         "hydrochlorid", "hydroclorid", "hcl", "besylat", "besilat", "maleat", "mesylat", "succinat", "tartrat", "fumarat",
                         "sodium", "natri", "potassium", "kali", "trihydrat", "dihydrat", "xr", "sr", "mr", "er", "retard", "vitamin", "forte", "extra"]

// ponytail: chỉ những hoạt chất hay bị uống trùng và vài tên quen ở Việt Nam; không phải danh mục thuốc. Không khớp KHÔNG có
// nghĩa là an toàn. Muốn đủ mọi hoạt chất thì cần nguồn dữ liệu thuốc có bản quyền.
private let ingredientNames: [(ingredient: String, names: [String])] = [
    ("paracetamol", ["paracetamol", "acetaminophen", "panadol", "efferalgan", "hapacol", "tylenol", "partamol", "doliprane",
                     "tatanol", "decolgen", "tiffy", "alaxan", "coldacmin", "panactol", "paralmax", "mypara", "ameflu", "ultracet", "acetaminofen", "tydol", "fervex", "excedrin", "dayquil", "nyquil", "theraflu", "percocet", "vicodin", "midol",
                     // Bàn phím Telex đổi "Panadol" thành "Pândol", "Paracetamol" thành "Pẩcetamol"... (đã bỏ dấu ở đây).
                     "pandol", "pacetamol", "parcetamol", "hapcol", "effealgan"]),
    ("ibuprofen", ["ibuprofen", "gofen", "alaxan", "hapacol prime", "hapacol dau nhuc", "hapacol eva", "hapcol prime", "hapcol dau nhuc", "hapcol eva", "nurofen", "brufen", "hagifen", "advil", "motrin", "ibuprofn"]),
    ("diclofenac", ["diclofenac", "voltaren", "cataflam"]),
    ("naproxen", ["naproxen", "aleve"]),
    ("meloxicam", ["meloxicam", "mobic"]),
    ("celecoxib", ["celecoxib", "celebrex"]),
    ("etoricoxib", ["etoricoxib", "arcoxia"]),
    ("piroxicam", ["piroxicam"]),
    ("ketoprofen", ["ketoprofen"]),
    ("aceclofenac", ["aceclofenac"]),
    ("tenoxicam", ["tenoxicam"]),
    ("lornoxicam", ["lornoxicam"]),
    ("mefenamic", ["mefenamic", "ponstan"]),
    ("etodolac", ["etodolac"]),
    ("indomethacin", ["indomethacin", "indometacin"]),
    ("ketorolac", ["ketorolac"]),
    ("loxoprofen", ["loxoprofen"]),
    ("nabumeton", ["nabumeton"]),
    ("aspirin", ["aspirin", "acetylsalicylic", "aspegic", "aspilets", "excedrin", "ecotrin", "alka-seltzer", "aspirn"]),
    // Không thêm "amox" trần: "Diamox" (thuốc tăng nhãn áp) sẽ khớp nhầm.
    ("amoxicillin", ["amoxicil", "amoxycil", "augmentin", "klamentin", "amoxiclav", "hagimox", "ospamox", "moxacin", "curam"]),
    ("ampicillin", ["ampicil", "unasyn", "sultamicil"]),
]

/// `typed` có phải là `real` bị bàn phím Telex nuốt mất một hai chữ không: dấu thanh (s, f, r, x, j, w) và chữ lặp thành mũ
/// (a, e, o, d). iOS đổi "aspirin" thành "ápirin", "efferalgan" thành "eferalgan", "losartan" thành "loảtan". Cả hai đã bỏ dấu.
func isTelexSlip(_ typed: String, of real: String, atLeast: Int = 7) -> Bool {
    let lost = real.count - typed.count
    guard real.count >= atLeast, (1...2).contains(lost) else { return false }
    var rest = Substring(typed), seen: Set<Character> = []
    for c in real {
        if rest.first == c { rest.removeFirst() } else if !("sfrxjw".contains(c) || "aeod".contains(c) && seen.contains(c)) { return false }
        seen.insert(c)
    }
    return rest.isEmpty
}

func ingredients(_ name: String) -> Set<String> {
    let plain = plainName(name), words = nameWords(name)
    return Set(ingredientNames.filter { $0.names.contains { real in plain.contains(real) || words.contains { isTelexSlip($0, of: real) } } }.map(\.ingredient))
}

/// Nhóm thuốc mà dị ứng hoặc uống chung trong nhóm là có vấn đề.
public enum MedGroup: Hashable, Sendable {
    case penicillin, antiInflammatory

    public static func of(_ name: String) -> Set<MedGroup> {
        let found = ingredients(name), plain = plainName(name)
        var groups: Set<MedGroup> = []
        // Mọi thuốc nhóm này đều kết thúc bằng "-cillin", toa Việt Nam hay viết "-cilin".
        if !found.isDisjoint(with: ["amoxicillin", "ampicillin"]) || ["cillin", "cilin"].contains(where: plain.contains) { groups.insert(.penicillin) }
        if !found.subtracting(["paracetamol", "amoxicillin", "ampicillin"]).isEmpty || plain.contains("nsaid") { groups.insert(.antiInflammatory) }
        return groups
    }
}

/// So tên thuốc: bỏ khoảng trắng thừa và hàm lượng phía sau ("Paracetamol 500mg" và "paracetamol" là một). Hai tên khác nhau
/// cùng một hoạt chất ("Panadol" và "Decolgen", "Augmentin" và "Klamentin") cũng coi là một, vì uống chung là quá liều.
public func sameMedicine(_ a: String, _ b: String) -> Bool {
    if !ingredients(a).isDisjoint(with: ingredients(b)) { return true }
    func key(_ s: String) -> String {
        // Phần trong ngoặc là ghi chú: "Losartan (huyết áp)".
        var words = nameWords(s.replacingOccurrences(of: "\\([^)]*\\)", with: " ", options: .regularExpression))
        if ["thuoc", "medicin"].contains(words.first) { words.removeFirst() }
        // Chỉ bỏ từ BẮT ĐẦU bằng số: "Vitamin B6" và "Vitamin B12" vẫn là hai thuốc.
        let name = words.prefix { !$0.first!.isNumber }
        guard !name.isEmpty else { return "" }
        // Tên tự đặt ("Thuốc huyết áp 1", "Thuốc huyết áp 2"): con số là thứ phân biệt, không phải hàm lượng.
        if name.allSatisfy(isVietnamese) { return words.joined(separator: " ") }
        return (name.prefix(1) + name.dropFirst().filter { !genericWords.contains($0) }).joined(separator: " ")
    }
    let (x, y) = (key(a), key(b))
    return !x.isEmpty && x == y || isTelexSlip(x, of: y) || isTelexSlip(y, of: x)
}

/// Hai hàm lượng của một thuốc uống xen kẽ theo ngày (Levothyroxin 50 và 75, Sintrom 1 và 2 mg): bác sĩ cố ý kê, không phải trùng.
/// Thuốc uống thưa hơn 3 ngày một lần thì không bao giờ được coi là xen kẽ: hai lịch methotrexat hằng tuần là uống gấp đôi.
public func isAlternating(_ a: (name: String, rule: DayRule?), _ b: (name: String, rule: DayRule?), from day: DayStamp) -> Bool {
    guard let x = a.rule, let y = b.rule, x.minGap <= 3, y.minGap <= 3, nameWords(a.name) != nameWords(b.name) else { return false }
    return (0..<42).map { DayStamp(ordinal: day.ordinal + $0) }.allSatisfy { !(x.includes($0) && y.includes($0)) }
}

/// Thuốc sắp thêm có đụng thuốc đang dùng không. Chỉ nhắc hỏi lại, không chặn: bác sĩ vẫn có khi kê cả hai.
public enum MedOverlap: Equatable, Sendable {
    /// Cùng một hoạt chất (hoặc cùng tên) với thuốc này.
    case same(String)
    /// Cùng là thuốc kháng viêm giảm đau (NSAID): uống chung dễ loét, chảy máu dạ dày (NHS).
    case antiInflammatory(String)

    /// Mọi thuốc đụng nhau, mỗi tên một lần: trùng hoạt chất với thuốc này không được che nguy cơ dạ dày với thuốc kia.
    public static func find(_ name: String, among others: [String]) -> [MedOverlap] {
        let inflammatory = MedGroup.of(name).contains(.antiInflammatory)
        return others.reduce(into: []) { found, other in
            let hit: MedOverlap? = sameMedicine(other, name) ? .same(other)
                : inflammatory && MedGroup.of(other).contains(.antiInflammatory) ? .antiInflammatory(other) : nil
            if let hit, !found.contains(hit) { found.append(hit) }
        }
    }

    public func message(for name: String) -> String {
        switch self {
        case .same(let other):
            tr("\(name) có cùng hoạt chất với \(other) bạn đang dùng. Uống cả hai dễ quá liều. Hãy hỏi bác sĩ hoặc nhà thuốc trước.")
        case .antiInflammatory(let other):
            tr("\(name) và \(other) cùng là thuốc kháng viêm, giảm đau. Uống chung dễ đau và chảy máu dạ dày. Đừng uống cùng nhau nếu bác sĩ chưa dặn.")
        }
    }
}
