import Foundation

/// Nhiều người uống thuốc trên một điện thoại. Tên rỗng "" là chủ máy; nhóm thuốc không ghi tên thì của chủ máy.
public enum People {
    static let maxLength = 30

    /// Một cách viết duy nhất cho mỗi tên, để hai máy gõ "bà" và "Bà", "Cô Hòa" và "Cô Hoà" vẫn là một người.
    /// Không bỏ dấu: "Ba" và "Bà" là hai người.
    private static func canonical(_ name: String) -> String {
        name.lowercased().split(separator: " ").map { word in
            var w = String(word)
            for tone in ["\u{300}", "\u{301}", "\u{309}", "\u{303}", "\u{323}"] where !w.hasPrefix("qu") {
                for (a, b) in [("o", "a"), ("o", "e"), ("u", "y")] {
                    let new = a + (b + tone).precomposedStringWithCanonicalMapping
                    if w.hasSuffix(new) { w = w.dropLast(2) + (a + tone).precomposedStringWithCanonicalMapping + b }
                }
            }
            return w.prefix(1).uppercased() + w.dropFirst()
        }.joined(separator: " ")
    }

    /// Tên để lưu; nil = chủ máy. Gõ "bà" khi đã có "Bà" thì dùng lại "Bà", không thành hai người.
    public static func clean(_ raw: String, existing: [String] = []) -> String? {
        let name = canonical(String(SameNameMeds.clean(raw).prefix(maxLength)))
        guard !name.isEmpty, name.lowercased() != "tôi", !(AppLanguage.isEnglish && name.lowercased() == "me") else { return nil }
        return existing.first { $0.lowercased() == name.lowercased() } ?? name
    }

    public static func label(_ who: String) -> String { who.isEmpty ? tr("Tôi") : who }

    /// "Thuốc của tôi", "Lịch uống thuốc của Bà".
    public static func title(_ text: String, of who: String) -> String { who.isEmpty ? tr("\(text) của tôi") : tr("\(text) của \(who)") }

    /// "Metformin (Bà)"; thuốc của chủ máy giữ nguyên tên.
    public static func tag(_ name: String, _ person: String?) -> String { person.map { "\(name) (\($0))" } ?? name }

    /// Chủ máy trước, rồi theo tên.
    public static func sorted(_ people: some Sequence<String?>) -> [String] { Set(people.map { $0 ?? "" }).sorted() }
}

extension Snapshot {
    /// Chỉ thuốc của một người.
    public func of(_ who: String) -> Snapshot {
        var only = self
        only.meds = meds.filter { ($0.person ?? "") == who }
        return only
    }

    public func people(at key: DoseKey, now: Date) -> [String] { People.sorted(scheduledMeds(at: key, now: now).map(\.person)) }

    /// Người còn thuốc chưa ghi uống ở cữ.
    public func pendingPeople(at key: DoseKey, now: Date) -> [String] {
        People.sorted(scheduledMeds(at: key, now: now).filter { !index.has($0.id, at: key) }.map(\.person))
    }

    /// Trạng thái để quyết định chuông. Một người uống xong thì cữ là "uống một phần", nhưng người chưa uống gì vẫn phải được nhắc.
    /// Cữ của một người mà uống thiếu thì vẫn im như cũ.
    public func ringStatus(of key: DoseKey, now: Date) -> DoseStatus? {
        let status = status(of: key, now: now)
        guard case .partial = status else { return status }
        let scheduled = scheduledMeds(at: key, now: now)
        let started = Set(scheduled.filter { index.has($0.id, at: key) }.map(\.person))
        var rest = self
        rest.meds = scheduled.filter { !started.contains($0.person) }
        return rest.status(of: key, now: now) ?? status
    }

    /// Sau khi một người ghi uống: giờ nhắc lại cho người chưa uống; nil khi không còn ai phải chờ.
    /// Nhờ nó chuông đang reo tắt đi cho người vừa uống, rồi reo lại cho người kia.
    public func ringForOthers(after key: DoseKey, now: Date) -> Date? {
        guard case .partial = status(of: key, now: now), ringStatus(of: key, now: now) == .due else { return nil }
        let next = now.addingTimeInterval(reminder.interval)
        return next < key.cutoff(times: times, calendar: calendar) ? next : nil
    }
}
