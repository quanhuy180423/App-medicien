import CoreGraphics

/// Đếm viên thuốc trong vỉ từ ảnh. Thử hai cách:
/// 1. viên có màu rõ (đỏ, vàng, xanh…) nổi trên giấy bạc thành các đốm cùng tông;
/// 2. nếu không ra, viên trắng: vùng sáng và mịn, còn giấy bạc xám có vân, nền ngoài vỉ chạm mép khung nên bị bỏ.
/// ponytail: quy tắc mới thử trên 2 ảnh mẫu; ảnh tối, lóa hay viên trắng trên nền tối có thể lệch — mẹ sửa bằng +/−.
public enum PillBlobs {
    /// Hộp một đốm, toạ độ điểm ảnh, gốc trên bên trái.
    public struct Box: Hashable, Sendable {
        public var x, y, width, height: Int
    }

    /// `rgba`: 4 byte mỗi điểm ảnh, hàng đầu là phía trên ảnh.
    public static func find(rgba: [UInt8], width: Int, height: Int) -> [Box] {
        guard width > 0, height > 0, rgba.count >= width * height * 4 else { return [] }
        let colored = blobs(colorMask(rgba, width, height), width, height, dropBorder: false)
        if colored.count >= 2 { return colored }
        return blobs(brightSmoothMask(rgba, width, height), width, height, dropBorder: true)
    }

    /// Gộp kết quả của từng vật trong ảnh (hộp chuẩn hoá). Vật không thấy đốm nào bên trong chỉ được coi là một viên rời khi
    /// nó nhỏ và có vật khác cỡ tương đương; cả một vỉ đếm hỏng thì trả rỗng để người dùng nhập, không báo "1 viên".
    public static func combine(_ objects: [(region: CGRect, pills: [CGRect])]) -> [CGRect] {
        let counted = objects.filter { $0.pills.count >= 2 }.flatMap(\.pills)
        let area = { (r: CGRect) in r.width * r.height }
        let small = objects.filter { $0.pills.count < 2 && area($0.region) <= 0.12 }.map(\.region)
        guard !small.isEmpty else { return counted }
        let median = small.map(area).sorted()[small.count / 2]
        let loose = small.filter { area($0) >= median * 0.35 && area($0) <= median * 2.5 }
        return counted + (loose.count >= 2 ? loose : [])
    }

    /// Điểm có màu đậm và cùng tông với màu chiếm đa số (màu viên thuốc).
    static func colorMask(_ rgba: [UInt8], _ width: Int, _ height: Int) -> [Bool] {
        let n = width * height
        var hue = [Int](repeating: -1, count: n)
        var histogram = [Int](repeating: 0, count: 36)
        for i in 0..<n {
            let r = Int(rgba[i * 4]), g = Int(rgba[i * 4 + 1]), b = Int(rgba[i * 4 + 2])
            let mx = max(r, g, b), mn = min(r, g, b)
            guard mx >= 50, (mx - mn) * 100 >= mx * 45 else { continue }
            let h = hueDegrees(r, g, b, mx: mx, mn: mn)
            hue[i] = h
            histogram[h / 10] += 1
        }
        guard let mode = histogram.indices.max(by: { histogram[$0] < histogram[$1] }), histogram[mode] > 0 else {
            return [Bool](repeating: false, count: n)
        }
        let center = mode * 10 + 5
        return hue.map { (h: Int) -> Bool in
            guard h >= 0 else { return false }
            let d: Int = abs(h - center)
            return min(d, 360 - d) <= 20
        }
    }

    /// Điểm sáng hơn phần lớn khung và mịn (độ chênh trung bình 5×5 nhỏ): mặt viên trắng, không phải vân giấy bạc.
    static func brightSmoothMask(_ rgba: [UInt8], _ width: Int, _ height: Int) -> [Bool] {
        let n = width * height
        var lum = [Int](repeating: 0, count: n)
        for i in 0..<n {
            let r = Int(rgba[i * 4]) * 299, g = Int(rgba[i * 4 + 1]) * 587, b = Int(rgba[i * 4 + 2]) * 114
            lum[i] = (r + g + b) / 1000
        }
        // Độ chênh với điểm bên phải và bên dưới, rồi lấy trung bình 5×5 qua bảng cộng dồn.
        var grad = [Int](repeating: 0, count: n)
        for y in 0..<height {
            for x in 0..<width {
                let i = y * width + x
                if x + 1 < width { grad[i] += abs(lum[i] - lum[i + 1]) }
                if y + 1 < height { grad[i] += abs(lum[i] - lum[i + width]) }
            }
        }
        var sum = [Int](repeating: 0, count: (width + 1) * (height + 1))
        for y in 0..<height {
            for x in 0..<width {
                sum[(y + 1) * (width + 1) + x + 1] = grad[y * width + x] + sum[y * (width + 1) + x + 1]
                    + sum[(y + 1) * (width + 1) + x] - sum[y * (width + 1) + x]
            }
        }
        // Nền trắng có thể chiếm đa số khung nên chặn trên ở 240 để mặt viên (thường 240–250) vẫn qua.
        var levels = [Int](repeating: 0, count: 256)
        for v in lum { levels[min(max(v, 0), 255)] += 1 }
        var p60 = 0, seen = 0
        while p60 < 255, seen + levels[p60] <= n * 6 / 10 { seen += levels[p60]; p60 += 1 }
        let bright = min(240, max(160, p60))
        let r = 2
        var mask = [Bool](repeating: false, count: n)
        for y in 0..<height {
            for x in 0..<width where lum[y * width + x] >= bright {
                let x0 = max(0, x - r), x1 = min(width, x + r + 1), y0 = max(0, y - r), y1 = min(height, y + r + 1)
                let total = sum[y1 * (width + 1) + x1] - sum[y0 * (width + 1) + x1] - sum[y1 * (width + 1) + x0] + sum[y0 * (width + 1) + x0]
                mask[y * width + x] = total <= 6 * (x1 - x0) * (y1 - y0)
            }
        }
        return mask
    }

    /// Gom điểm thành đốm liền nhau (4 hướng), bỏ nhiễu, nét mảnh và đốm lệch cỡ so với trung vị.
    static func blobs(_ mask: [Bool], _ width: Int, _ height: Int, dropBorder: Bool) -> [Box] {
        var keep = mask
        let n = width * height
        var comps: [(box: Box, area: Int)] = []
        var stack: [Int] = []
        for start in 0..<n where keep[start] {
            keep[start] = false
            stack.append(start)
            var area = 0, x0 = width, y0 = height, x1 = 0, y1 = 0
            while let p = stack.popLast() {
                area += 1
                let x = p % width, y = p / width
                x0 = min(x0, x); x1 = max(x1, x); y0 = min(y0, y); y1 = max(y1, y)
                for q in [x > 0 ? p - 1 : -1, x < width - 1 ? p + 1 : -1, y > 0 ? p - width : -1, y < height - 1 ? p + width : -1]
                where q >= 0 && keep[q] {
                    keep[q] = false
                    stack.append(q)
                }
            }
            let box = Box(x: x0, y: y0, width: x1 - x0 + 1, height: y1 - y0 + 1)
            // Nền ngoài vỉ chạm mép khung; viên thuốc lấp đầy phần lớn hộp của nó (dây thun, vòng tròn thì không).
            if dropBorder && (x0 == 0 || y0 == 0 || x1 == width - 1 || y1 == height - 1) { continue }
            guard area >= max(12, n / 4000), area * 100 >= box.width * box.height * 35 else { continue }
            comps.append((box, area))
        }
        // Viên trong một vỉ cỡ gần bằng nhau: bỏ đốm quá to (tay, thùng giấy) hay quá nhỏ so với trung vị.
        guard !comps.isEmpty else { return [] }
        let median = comps.map(\.area).sorted()[comps.count / 2]
        return comps.filter { $0.area * 100 >= median * 35 && $0.area * 10 <= median * 25 }.map(\.box)
    }

    static func hueDegrees(_ r: Int, _ g: Int, _ b: Int, mx: Int, mn: Int) -> Int {
        let c = Double(mx - mn)
        var h: Double
        if mx == r { h = Double(g - b) / c } else if mx == g { h = Double(b - r) / c + 2 } else { h = Double(r - g) / c + 4 }
        h *= 60
        if h < 0 { h += 360 }
        return min(Int(h), 359)
    }
}
