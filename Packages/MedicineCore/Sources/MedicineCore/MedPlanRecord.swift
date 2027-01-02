import Foundation

extension MedPlan {
    /// Lịch dựng từ các trường đã lưu của một thuốc, dùng chung cho app (`Medication.plan`) và màn người thân.
    /// Lịch bắt đầu từ cữ chưa tới giờ đầu tiên; đợt đã kết thúc thì dừng ở cữ cuối cùng đã tới giờ lúc kết thúc.
    public init(id: UUID, slotDoses: [String: Int], past: [PastDoses], totalPills: Int, startDate: Date, endDate: Date?,
                spacing: Spacing, person: String? = nil, calendar: Calendar, times: SlotTimes) {
        func slots(_ raw: [String: Int]) -> [Slot: Int] {
            Dictionary(uniqueKeysWithValues: raw.compactMap { key, n in Slot(rawValue: key).map { ($0, min(max(n, 0), 6)) } })
        }
        let phases = past.sorted { $0.until < $1.until }.map {
            Phase(until: $0.until, doses: slots($0.slotDoses), rule: DayRule(raw: $0.slotDoses), paused: $0.slotDoses[PastDoses.pauseKey].map { _ in true }, times: times, calendar: calendar)
        }
        self.init(id: id, startDay: DayStamp(startDate, calendar: calendar),
                  startKey: .firstStarting(atOrAfter: startDate, times: times, calendar: calendar),
                  endKey: endDate.map { .lastStarting(atOrBefore: $0, times: times, calendar: calendar) },
                  doses: slots(slotDoses), rule: DayRule(raw: slotDoses), totalPills: totalPills, spacing: spacing, past: phases.isEmpty ? nil : phases, person: person)
    }
}
