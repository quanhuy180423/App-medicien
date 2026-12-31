import MedicineCore
import SwiftUI
import WidgetKit

/// Chỉ xem, không nút ghi liều: chạm đâu cũng mở app, tới giờ thì app mở màn uống (AC-102).
@main
struct MedicineWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "MedicineWidget", provider: Provider()) { entry in
            WidgetView(content: entry.content)
                // Lớn hơn nữa thì cảnh báo trùng đẩy trạng thái ra khỏi khung cố định.
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                .containerBackground(Color.bg, for: .widget)
                .widgetURL(WidgetContent.tapURL)
        }
        .configurationDisplayName("Nhắc uống thuốc")
        .description("Xem cữ thuốc hôm nay.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryRectangular, .accessoryInline])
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
        switch family {
        case .accessoryInline: inline
        case .accessoryRectangular: lockScreen.padding(margins)
        default: home
        }
    }

    private var large: Bool { family == .systemLarge }
    /// Cỡ nhỏ và vừa có cảnh báo thì thiếu chỗ cho khối.
    private var tight: Bool { content.duplicate && !large }

    /// Dòng cạnh ngày giờ ở màn hình khoá: hệ thống chỉ cho một hình và một dòng chữ.
    private var inline: some View {
        Label(content.line, systemImage: inlineIcon)
            .accessibilityLabel((content.duplicate ? WidgetContent.duplicateText + ". " : "") + spokenHeadline)
    }

    private var inlineIcon: String {
        if content.duplicate { return "exclamationmark.triangle.fill" }
        return switch content.headline {
        case .dose(let row): look(row.status).icon
        case .note(let note): note.icon
        }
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

    /// Cỡ nhỏ: khối cữ nêu bật, cảnh báo trùng là dải riêng ở đáy để không chìm vào màu khối. Cỡ vừa và lớn: thêm các cữ còn lại.
    private var home: some View {
        let others = family == .systemSmall ? [] : content.rows.filter { content.headline != .dose($0) }
        let layout = large ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 0))
        return layout {
            VStack(spacing: 0) {
                // Cỡ lớn: khối chỉ lấy phần trên, chỗ còn lại cho danh sách chữ to. Đủ ba hàng là lúc khối chỉ có một câu.
                block.frame(maxHeight: !large || others.isEmpty ? .infinity : others.count > 2 ? 110 : 145)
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
                    if tight { title(row) } else { symbol(row.slot.icon) }
                    Spacer(minLength: 4)
                    symbol(look(row.status).icon)
                }
                if !tight { title(row) }
                Spacer(minLength: 0)
                Text(row.text).font(large ? .title.bold() : .title2.bold()).lineLimit(2).layoutPriority(1)
            case .note(let note):
                symbol(note.icon)
                Spacer(minLength: 0)
                Text(note.rawValue).font(large ? .title.bold() : .title3.bold()).lineLimit(3).layoutPriority(1)
            }
        }
        // Phần còn lại trên dải cảnh báo chỉ đủ hai dòng trạng thái ở cỡ này.
        .dynamicTypeSize(...(tight ? DynamicTypeSize.large : .xxxLarge))
        .foregroundStyle(tint(ink))
        .padding(.horizontal, 14)
        .padding(.vertical, tight ? 8 : 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(fill(background))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spokenHeadline)
    }

    private func title(_ row: WidgetContent.Row) -> some View { Text(row.title).font(large ? .title3.bold() : .headline).lineLimit(1) }

    /// Hình giữ nguyên cỡ để nhường chỗ cho chữ khi máy đặt chữ lớn.
    private func symbol(_ name: String) -> some View { Image(systemName: name).font(.title2.bold()).dynamicTypeSize(.large) }

    private func list(_ rows: [WidgetContent.Row]) -> some View {
        let font: Font = !large ? .subheadline : rows.count > 2 ? .title3 : .title2
        return VStack(alignment: .leading, spacing: 4) {
            ForEach(rows, id: \.slot) { row in
                HStack(spacing: 12) {
                    if large { symbol(row.slot.icon).frame(width: 32).foregroundStyle(tint(.ink)) }
                    VStack(alignment: .leading, spacing: 0) {
                        (large ? Text(row.title) : Text("\(Image(systemName: row.slot.icon)) \(row.title)"))
                            .font(font.bold()).foregroundStyle(tint(.ink))
                        status(row).font(font.weight(.medium)).layoutPriority(1)
                    }
                }
                .lineLimit(1)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(row.spoken)
            }
        }
        // `font` đã chọn vừa khít khung trên iPhone nhỏ; cỡ vừa cần chữ to hơn thì dùng cỡ lớn.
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
            .font((large ? Font.headline : .caption).bold()).foregroundStyle(tint(.danger))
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
