import Foundation

/// Uống trễ quá 2 giờ thì làm gì với một thuốc. Theo hướng dẫn của Specialist Pharmacy Service (NHS), bản 04/03/2025.
/// Không có lời khuyên KHÔNG có nghĩa là an toàn: app chỉ im, không nói "uống được".
public enum LateAdvice: Equatable, Sendable {
    /// Thuốc có quy tắc trễ giờ riêng (động kinh, Parkinson, insulin, chống thải ghép, tránh thai): app không tự khuyên.
    case ask
    /// Thường thì bỏ liều này, đợi cữ `next`.
    case skip(next: DoseKey)

    public func text(times: SlotTimes, day: DayStamp) -> String {
        switch self {
        case .ask: tr("Thuốc này trễ giờ phải theo lời dặn riêng. Hãy gọi bác sĩ hoặc nhà thuốc ngay trước khi uống.")
        case .skip(let next):
            tr("Đã trễ nhiều. Thường thì bỏ liều này, đợi uống cữ \(next.slot.title.lowercased()) \(Self.dayText(next.day, from: day))lúc \(times[next.slot].text).")
        }
    }

    private static func dayText(_ next: DayStamp, from day: DayStamp) -> String {
        if next == day { return "" }
        return next == day.adding(days: 1, calendar: Calendar(identifier: .gregorian)) ? tr("ngày mai ") : tr("ngày \(next.dm) ")
    }
}

// ponytail: danh sách tên hay gặp, không phải danh mục thuốc; thuốc không có ở đây thì theo quy tắc chung.
private let ownLateRule = [
    "insulin", "lantus", "mixtard", "novorapid", "novomix", "humalog", "levemir", "toujeo", "tresiba", "ryzodeg", "basaglar", "fiasp",
    "carbamazepin", "tegretol", "phenytoin", "valproat", "valproic", "depakin", "levetiracetam", "keppra", "lamotrigin", "lamictal",
    "topiramat", "topamax", "phenobarbital", "gardenal", "oxcarbazepin", "trileptal", "dilantin", "depakot",
    "levodopa", "madopar", "sinemet", "syndopa", "stalevo", "pramipexol", "sifrol", "ropinirol", "requip",
    "tacrolimus", "prograf", "advagraf", "ciclosporin", "cyclosporin", "neoral", "mycophenolat", "cellcept", "myfortic", "azathioprin", "imurel", "everolimus", "certican",
    "tranh thai", "birth control", "contracepti",
]

// Cho cả tên 6 chữ ("Lantus" gõ thành "Lántu"): nhận nhầm ở đây chỉ làm app nhắc hỏi bác sĩ thừa một lần.
private func matches(_ name: String, _ reals: [String]) -> Bool {
    let plain = plainName(name), words = nameWords(name)
    return reals.contains { real in plain.contains(real) || words.contains { isTelexSlip($0, of: real, atLeast: 6) } }
}

extension Snapshot {
    /// Trễ tới mức này thì hầu hết thuốc vẫn uống được như thường (SPS).
    static let lateGrace: TimeInterval = 2 * 3600

    public func isVeryLate(_ key: DoseKey, now: Date) -> Bool {
        now.timeIntervalSince(key.start(times: times, calendar: calendar)) > Self.lateGrace
    }

    /// Lời khuyên cho từng thuốc chưa ghi uống ở cữ đã trễ hơn 2 giờ; thuốc không có lời khuyên thì vắng mặt.
    public func lateAdvice(at key: DoseKey, names: [UUID: String], now: Date) -> [UUID: LateAdvice] {
        guard isVeryLate(key, now: now) else { return [:] }
        var result: [UUID: LateAdvice] = [:]
        for med in scheduledMeds(at: key, now: now) where !index.has(med.id, at: key) {
            let name = names[med.id] ?? ""
            if matches(name, ownLateRule) { result[med.id] = .ask; continue }
            // Theo lịch, không theo số viên còn lại: sắp hết thuốc thì cữ sau vẫn là cữ sau.
            func slots(_ day: DayStamp) -> [DoseKey] {
                Slot.allCases.map { DoseKey(day: day, slot: $0) }.filter { med.contains($0) && pills(med, at: $0) > 0 }
            }
            let today = slots(key.day)
            // Thuốc cách ngày thì cữ sau không phải ngày mai. Cữ sau đã uống rồi thì không được bảo đợi uống nó nữa.
            var next: DoseKey?, wait: DoseKey?
            for offset in 0...DayRule.everyRange.upperBound where wait == nil {
                let later = offset == 0 ? today.filter { $0 > key } : slots(key.day.adding(days: offset, calendar: calendar))
                next = next ?? later.first
                wait = later.first { !index.has(med.id, at: $0) }
            }
            guard let next, let wait else { continue }
            // SPS chỉ ghi "trong vài giờ"; app lấy 4 giờ. Dabigatran: còn dưới 6 giờ thì bỏ (Medsafe).
            let near: TimeInterval = matches(name, ["dabigatran", "pradaxa"]) ? 6 * 3600 : 4 * 3600
            if today.count > 2 || next.start(times: times, calendar: calendar).timeIntervalSince(now) < near { result[med.id] = .skip(next: wait) }
        }
        return result
    }
}
