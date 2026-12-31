import MedicineCore
import SwiftUI
import WidgetKit

/// Chỉ xem: không nút, không liên kết, chạm đâu cũng chỉ mở app (AC-102).
@main
struct MedicineWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "MedicineWidget", provider: Provider()) { entry in
            WidgetView(content: entry.content)
                // Lớn hơn nữa thì cảnh báo trùng đẩy trạng thái ra khỏi khung cố định.
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                .containerBackground(Color.bg, for: .widget)
        }
        .configurationDisplayName("Nhắc uống thuốc")
        .description("Xem cữ thuốc hôm nay.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular])
        // Khối màu tràn ra tận mép.
        .contentMarginsDisabled()
    }
}

struct Entry: TimelineEntry {
    var date: Date
    var content: WidgetContent
}

struct Provider: TimelineProvider {
    /// Hệ thống tự che (`.redacted`) ảnh giữ chỗ.
    func placeholder(in context: Context) -> Entry { Entry(date: .now, content: .openApp) }

    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
        completion(entries()[0])
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        // Các mốc đã đủ cho nhiều ngày; đọc lại vài giờ một lần chỉ để tự hồi phục (tệp chưa đọc được, đổi múi giờ).
        completion(Timeline(entries: entries(), policy: .after(.now.addingTimeInterval(3 * 3600))))
    }

    private func entries() -> [Entry] {
        let now = Date.now
        guard let data = WidgetData.fileURL.flatMap(WidgetData.read) else { return [Entry(date: now, content: .openApp)] }
        return data.timeline(from: now, calendar: .current).map { Entry(date: $0.date, content: $0.content) }
    }
}

struct WidgetView: View {
    let content: WidgetContent
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var mode
    @Environment(\.widgetContentMargins) private var margins

    var body: some View {
        if family == .accessoryRectangular { lockScreen.padding(margins) } else { home }
    }

    /// Màn hình khoá: cữ đang nêu bật, hệ thống tự tô màu nên không có khối nền.
    private var lockScreen: some View {
        VStack(alignment: .leading, spacing: 0) {
            switch content.headline {
            case .dose(let row):
                Text(row.title).lineLimit(1)
                status(row).lineLimit(2).layoutPriority(1)
            case .note(let note):
                Text(note.rawValue)
            }
            if content.duplicate { warning.lineLimit(1).layoutPriority(2) }
        }
        .font(.headline)
        .foregroundStyle(tint(.ink))
        .minimumScaleFactor(0.7)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel((content.duplicate ? WidgetContent.duplicateText + ". " : "") + spokenHeadline)
    }

    /// Cỡ nhỏ: khối cữ nêu bật, cảnh báo trùng là dải riêng ở đáy để không chìm vào màu khối. Cỡ vừa: thêm các cữ còn lại.
    private var home: some View {
        let others = family == .systemMedium ? content.rows.filter { content.headline != .dose($0) } : []
        return HStack(spacing: 0) {
            VStack(spacing: 0) {
                block
                if content.duplicate {
                    warning.lineLimit(2)
                        // Lớn hơn nữa thì cảnh báo đẩy trạng thái ra khỏi khung cố định.
                        .dynamicTypeSize(...DynamicTypeSize.xLarge)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 14).padding(.vertical, 6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(fill(.dangerBg))
                        .accessibilitySortPriority(1)
                }
            }
            if !others.isEmpty { list(others) }
        }
        .minimumScaleFactor(0.7)
        .accessibilityElement(children: .contain)
    }

    private var block: some View {
        let ink: Color, background: Color
        switch content.headline {
        case .dose(let row): (ink, background) = (look(row.status).blockInk, look(row.status).block)
        case .note(.allTaken): (ink, background) = (.okGreen, .okGreenBg)
        case .note: (ink, background) = (.ink, .field)
        }
        return VStack(alignment: .leading, spacing: 4) {
            switch content.headline {
            case .dose(let row):
                HStack {
                    // Có cảnh báo thì thiếu chỗ: tên cữ thế vào chỗ hình buổi.
                    if content.duplicate { title(row) } else { symbol(row.slot.icon) }
                    Spacer(minLength: 4)
                    symbol(look(row.status).icon)
                }
                if !content.duplicate { title(row) }
                Spacer(minLength: 0)
                Text(row.text).font(.title2.bold()).lineLimit(2).layoutPriority(1)
            case .note(let note):
                symbol(note.icon)
                Spacer(minLength: 0)
                Text(note.rawValue).font(.title3.bold()).lineLimit(3).layoutPriority(1)
            }
        }
        // Phần còn lại trên dải cảnh báo chỉ đủ hai dòng trạng thái ở cỡ này.
        .dynamicTypeSize(...(content.duplicate ? DynamicTypeSize.large : .xxxLarge))
        .foregroundStyle(tint(ink))
        .padding(.horizontal, 14)
        .padding(.vertical, content.duplicate ? 8 : 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(fill(background))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spokenHeadline)
    }

    private func title(_ row: WidgetContent.Row) -> some View { Text(row.title).font(.headline).lineLimit(1) }

    /// Hình giữ nguyên cỡ để nhường chỗ cho chữ khi máy đặt chữ lớn.
    private func symbol(_ name: String) -> some View { Image(systemName: name).font(.title2.bold()).dynamicTypeSize(.large) }

    private func list(_ rows: [WidgetContent.Row]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(rows, id: \.slot) { row in
                VStack(alignment: .leading, spacing: 0) {
                    Text("\(Image(systemName: row.slot.icon)) \(row.title)").font(.subheadline.bold()).foregroundStyle(tint(.ink))
                    status(row).font(.subheadline.weight(.medium)).layoutPriority(1)
                }
                .lineLimit(1)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(row.spoken)
            }
        }
        // ponytail: nửa khung trên iPhone nhỏ chỉ đủ "Đã uống lúc 08:06" ở cỡ này; muốn to hơn thì phải thêm cỡ widget lớn.
        .dynamicTypeSize(...DynamicTypeSize.large)
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity)
    }

    private func status(_ row: WidgetContent.Row) -> some View {
        Text("\(Image(systemName: look(row.status).icon)) \(row.text)").foregroundStyle(tint(look(row.status).ink))
    }

    /// `ink` là màu chữ trên nền widget; `block`, `blockInk` là màu khối nêu bật. Tới giờ mà chưa uống là khối đậm duy nhất.
    private func look(_ status: DoseStatus) -> (icon: String, ink: Color, block: Color, blockInk: Color) {
        switch status {
        case .notYet: ("circle", .ink2, .field, .ink)
        case .due, .missed: ("bell", .accent, .accent, .white)
        case .snoozed: ("clock", .waitAmber, .lowBg, .lowInk)
        case .taken: ("checkmark.circle", .okGreen, .okGreenBg, .okGreen)
        case .skipped: ("xmark.circle", .danger, .dangerBg, .danger)
        case .partial: ("circle.lefthalf.filled", .waitAmber, .lowBg, .lowInk)
        }
    }

    private var warning: some View {
        Text("\(Image(systemName: "exclamationmark.triangle.fill")) \(WidgetContent.duplicateText)")
            .font(.caption.weight(.bold)).foregroundStyle(tint(.danger))
    }

    private var spokenHeadline: String {
        switch content.headline {
        case .dose(let row): row.spoken
        case .note(let note): note.rawValue
        }
    }

    /// Màn hình khoá và màn hình chính nhuộm màu tự tô theo độ sáng: màu đậm của app sẽ mờ gần như mất.
    private func tint(_ color: Color) -> Color { mode == .fullColor ? color : .primary }
    /// Ở chế độ đó nền đặc sẽ nuốt mất chữ, chỉ để một lớp mờ.
    private func fill(_ color: Color) -> Color { mode == .fullColor ? color : .primary.opacity(0.12) }
}

private extension WidgetContent.Note {
    var icon: String {
        switch self {
        case .allTaken: "checkmark.circle.fill"
        case .dayOver, .noDoses: "moon.stars.fill"
        case .noMeds, .openApp: "pills.fill"
        }
    }
}

private extension Slot {
    var icon: String {
        switch self {
        case .sang: "sunrise.fill"
        case .trua: "sun.max.fill"
        case .toi: "moon.fill"
        }
    }
}
