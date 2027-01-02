import Foundation

/// Câu đọc thành tiếng: giờ đọc "8 giờ 5" thay vì "8:05".
private func spokenTime(_ date: Date, _ calendar: Calendar) -> String {
    let c = calendar.dateComponents([.hour, .minute], from: date)
    if AppLanguage.isEnglish { return clockText(c.hour!, c.minute!, padded: false) }
    return tr("\(c.hour!) giờ") + (c.minute! == 0 ? "" : " \(c.minute!)")
}

extension Snapshot {
    /// Trả lời "Hôm nay uống thuốc chưa" cho Siri. Không có tên thuốc vì người đứng cạnh cũng nghe được.
    public func spokenToday(now: Date) -> String {
        let today = DayStamp(now, calendar: calendar)
        let parts = keys(on: today, now: now).compactMap { key -> String? in
            guard let status = status(of: key, now: now) else { return nil }
            let slot = tr("Cữ \(key.slot.title.lowercased())")
            switch status {
            case .notYet: return tr("\(slot) chưa tới giờ, uống lúc \(spokenTime(key.start(times: times, calendar: calendar), calendar)).")
            case .due, .snoozed: return tr("\(slot) đã tới giờ mà chưa ghi uống.")
            case .taken(let at): return tr("\(slot) đã uống lúc \(spokenTime(at, calendar)).")
            case .partial(let taken, let of):
                let people = people(at: key, now: now)
                guard people.count > 1 else { return tr("\(slot) mới uống \(taken) trên \(of) loại.") }
                // Nói rõ từng người để người đã uống không tưởng mình chưa uống.
                return "\(slot): " + people.map { who in
                    let name = who.isEmpty ? tr("chủ máy") : who
                    return switch self.of(who).status(of: key, now: now) {
                    case .taken: tr("\(name) đã uống")
                    case .partial(let taken, let of): tr("\(name) mới uống \(taken) trên \(of) loại")
                    default: tr("\(name) chưa ghi uống")
                    }
                }.joined(separator: ", ") + "."
            case .skipped: return tr("\(slot) đã bỏ qua.")
            case .missed: return tr("\(slot) chưa ghi uống và đã quá giờ.")
            }
        }
        guard parts.isEmpty else { return parts.joined(separator: " ") }
        guard let next = nextKey(from: today, now: now) else { return tr("Hôm nay không có cữ thuốc nào.") }
        return tr("Hôm nay không có cữ thuốc nào. Lần tới là \(DayRule.weekdayName(next.day.weekday)) ngày \(next.day.dayMonth), cữ \(next.slot.title.lowercased()).")
    }

    /// Đọc to màn uống thuốc cho người khó nhìn chữ. `items` theo đúng thứ tự trên màn; `last`: lần uống gần đây đang bị cảnh báo.
    /// `late`: thuốc đã trễ nhiều, đọc lời khuyên thay cho số viên.
    public func spokenDose(_ key: DoseKey, of person: String? = nil, items: [(name: String, pills: Int, last: Date?)],
                           late: [(name: String, text: String)] = []) -> String {
        guard !items.isEmpty || !late.isEmpty else { return tr("Cữ \(key.slot.title.lowercased()) đã uống xong.") }
        // Cảnh báo đọc trước tên thuốc để không ai uống xong mới nghe thấy.
        let warned = items.compactMap { item in
            item.last.map { last -> String in
                let day = DayStamp(last, calendar: calendar)
                let on = day == key.day ? "" : tr(" ngày \(day.dayMonth)")
                return tr("Chú ý: \(item.name) mới uống lúc \(spokenTime(last, calendar))\(on). Đừng uống thêm khi chưa chắc.")
            }
        }
        let list = items.filter { $0.last == nil }.map { tr("\($0.name), \($0.pills) viên.") }
        return ([tr("Cữ \(key.slot.title.lowercased()).")] + (person.map { [People.title(tr("Thuốc"), of: $0) + "."] } ?? []) + warned + late.map { tr("Chú ý: \($0.name). \($0.text)") } + (list.isEmpty ? [] : [tr("Uống \(list.count) loại.")] + list)).joined(separator: " ")
    }
}
