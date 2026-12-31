import CoreGraphics
import Foundation

/// Một vỉ (hoặc một hộp) trong luồng thêm thuốc: ảnh (nil khi nhập tay), các viên đã đánh dấu và số vỉ giống hệt.
/// Đếm thiếu làm báo thức tắt sớm (hết viên là thôi nhắc), nên mọi con số đều sửa được và luôn thấy tổng.
public struct PillStrip: Equatable, Identifiable, Sendable {
    public let id = UUID()
    public static let maxTotal = 999

    public var photo: Data?
    /// Đang đếm: chưa cho sửa, vì kết quả về sau sẽ cộng chồng lên số vừa sửa.
    public private(set) var detecting: Bool
    /// Hộp từng viên, chuẩn hoá 0…1 theo ảnh, gốc trên bên trái.
    public private(set) var marks: [CGRect] = []
    /// Quy cách đọc được trên vỏ hộp. Có thì lấy số này thay cho số viên đánh dấu.
    public private(set) var pack: PackLabel?
    /// Phần cộng/trừ bằng nút so với `base`.
    private var extra = 0
    /// Số vỉ giống hệt, tính cả vỉ này.
    public var copies = 1

    public init(photo: Data? = nil) {
        self.photo = photo
        detecting = photo != nil
    }

    private var base: Int { pack?.pills ?? marks.count }
    /// Số viên của một vỉ, hoặc một hộp.
    public var count: Int { base + extra }

    public mutating func finishDetecting(_ boxes: [CGRect], pack: PackLabel? = nil) {
        marks = boxes
        self.pack = pack
        detecting = false
    }

    public mutating func change(by delta: Int) { extra = max(0, count + delta) - base }

    /// Ảnh chụp vỉ mà lọt chữ trên hộp: bỏ số ghi trên hộp, quay về các viên đánh dấu.
    public mutating func countPillsInstead() {
        pack = nil
        extra = 0
    }

    /// Chạm lên ảnh cỡ `size`: trúng khung thì bỏ khung gần nhất, không thì thêm một viên.
    /// Đã cộng/trừ bằng nút rồi mới đánh dấu cho khớp thì số viên giữ nguyên, không tính hai lần.
    public mutating func tap(at point: CGPoint, in size: CGSize) {
        guard !detecting, pack == nil, size.width > 0, size.height > 0 else { return }
        let distance = { (r: CGRect) in hypot(r.midX * size.width - point.x, r.midY * size.height - point.y) }
        let hit = marks.indices.filter {
            let r = Self.outline(marks[$0], in: size)
            return r.insetBy(dx: min(0, (r.width - 28) / 2), dy: min(0, (r.height - 28) / 2)).contains(point)
        }
            .min { distance(marks[$0]) < distance(marks[$1]) }
        if let hit {
            marks.remove(at: hit)
            if extra < 0 { extra += 1 }
        } else {
            // Viên trong một vỉ cỡ gần bằng nhau: lấy cỡ trung vị của các khung đã có.
            let side = min(size.width, size.height) * 0.1
            let w = marks.isEmpty ? side / size.width : marks.map(\.width).sorted()[marks.count / 2]
            let h = marks.isEmpty ? side / size.height : marks.map(\.height).sorted()[marks.count / 2]
            marks.append(CGRect(x: point.x / size.width - w / 2, y: point.y / size.height - h / 2, width: w, height: h))
            if extra > 0 { extra -= 1 }
        }
    }

    /// Khung vẽ ôm quanh viên trên ảnh cỡ `size`.
    public static func outline(_ mark: CGRect, in size: CGSize) -> CGRect {
        CGRect(x: mark.minX * size.width, y: mark.minY * size.height, width: mark.width * size.width, height: mark.height * size.height)
            .insetBy(dx: -4, dy: -4)
    }

    /// Tổng số viên; thuốc gói 7 viên thì mỗi "vỉ" luôn là 7.
    public static func total(_ strips: [PillStrip], packOf7: Bool) -> Int {
        min(maxTotal, strips.reduce(0) { $0 + (packOf7 ? 7 : $1.count) * $1.copies })
    }
}
