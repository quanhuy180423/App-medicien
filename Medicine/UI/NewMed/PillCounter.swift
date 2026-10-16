import CoreGraphics
import Vision

/// Đếm viên thuốc trên máy bằng Vision. Kết quả chỉ là gợi ý, mẹ sửa bằng +/−.
enum PillCounter {
    /// Hộp của từng viên, chuẩn hoá 0…1, gốc ở góc trên bên trái. Rỗng khi Vision không thấy gì.
    /// ponytail: vỉ thuốc chưa tách thường bị đếm thành 1, mẹ sửa bằng +/−. Nếu sai nhiều thì đổi sang một mô hình Core ML riêng.
    @concurrent
    static func detect(in image: CGImage) async throws -> [CGRect] {
        // Dùng lớp VN*: Swift API mới không đưa ra bản đồ nhãn từng instance (chỉ có mặt nạ gộp).
        let request = VNGenerateForegroundInstanceMaskRequest()
        try VNImageRequestHandler(cgImage: image).perform([request])
        guard let observation = request.results?.first else { return [] }
        let mask = observation.instanceMask
        CVPixelBufferLockBaseAddress(mask, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(mask, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(mask) else { return [] }
        let height = CVPixelBufferGetHeight(mask)
        let bytesPerRow = CVPixelBufferGetBytesPerRow(mask)
        let labels = UnsafeBufferPointer(start: base.assumingMemoryBound(to: UInt8.self), count: bytesPerRow * height)
        return boxes(width: CVPixelBufferGetWidth(mask), height: height, bytesPerRow: bytesPerRow,
                     labels: labels, instances: Array(observation.allInstances))
    }

    /// Nhãn 0 là nền, 1…N là từng viên; hàng đầu của bộ đệm là phía trên ảnh. Nhãn không có điểm nào thì bỏ qua.
    nonisolated static func boxes(width: Int, height: Int, bytesPerRow: Int, labels: UnsafeBufferPointer<UInt8>, instances: [Int]) -> [CGRect] {
        guard width > 0, height > 0 else { return [] }
        var minX = [Int: Int](), minY = [Int: Int](), maxX = [Int: Int](), maxY = [Int: Int]()
        let wanted = Set(instances)
        for y in 0..<height {
            for x in 0..<width {
                let label = Int(labels[y * bytesPerRow + x])
                guard label != 0, wanted.contains(label) else { continue }
                minX[label] = min(minX[label] ?? x, x); maxX[label] = max(maxX[label] ?? x, x)
                minY[label] = min(minY[label] ?? y, y); maxY[label] = max(maxY[label] ?? y, y)
            }
        }
        return instances.sorted().compactMap { label in
            guard let x0 = minX[label], let x1 = maxX[label], let y0 = minY[label], let y1 = maxY[label] else { return nil }
            return CGRect(x: CGFloat(x0) / CGFloat(width), y: CGFloat(y0) / CGFloat(height),
                          width: CGFloat(x1 - x0 + 1) / CGFloat(width), height: CGFloat(y1 - y0 + 1) / CGFloat(height))
        }
    }
}
