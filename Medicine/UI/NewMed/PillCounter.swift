import CoreGraphics
import MedicineCore
import Vision

/// Đếm viên thuốc trên máy bằng Vision. Kết quả chỉ là gợi ý, mẹ sửa bằng +/−.
enum PillCounter {
    /// Hộp của từng viên, chuẩn hoá 0…1, gốc ở góc trên bên trái. Rỗng khi không đếm được.
    /// Vision tách vật (vỉ, viên rời); trong mỗi vật đếm các đốm màu cùng tông (`PillBlobs`), để một vỉ ra đúng số viên.
    /// ponytail: vỉ khó (viên trắng, bóc dở, loá) có thể đếm sai hoặc ra rỗng, mẹ chạm lên ảnh để sửa. Nếu sai nhiều thì đổi sang mô hình Core ML riêng.
    @concurrent
    static func detect(in image: CGImage) async throws -> [CGRect] {
        // Vision không chạy được (ví dụ trên simulator) thì vẫn đếm đốm màu trên cả ảnh.
        let objects = (try? instanceBoxes(in: image)) ?? []
        let regions = objects.isEmpty ? [CGRect(x: 0, y: 0, width: 1, height: 1)] : objects
        return PillBlobs.combine(regions.map { ($0, pillBoxes(in: image, region: $0)) })
    }

    /// Chữ trên ảnh, đọc ngay trên máy. Rỗng khi không có chữ.
    @concurrent
    static func readText(in image: CGImage) async -> [TextLine] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["vi-VT", "en-US"]
        // Sửa chính tả có thể đổi chữ số thành chữ khác.
        request.usesLanguageCorrection = false
        try? VNImageRequestHandler(cgImage: image).perform([request])
        return (request.results ?? []).compactMap { line in
            guard let string = line.topCandidates(1).first?.string else { return nil }
            // Vision đặt gốc ở góc dưới bên trái.
            let corners = [line.topLeft, line.topRight, line.bottomRight, line.bottomLeft].map { CGPoint(x: $0.x, y: 1 - $0.y) }
            return TextLine(string: string, corners: corners)
        }
    }

    /// Đốm màu của viên thuốc trong `region` (chuẩn hoá), trả về hộp chuẩn hoá theo cả ảnh.
    nonisolated static func pillBoxes(in image: CGImage, region: CGRect) -> [CGRect] {
        let W = CGFloat(image.width), H = CGFloat(image.height)
        let rect = CGRect(x: region.minX * W, y: region.minY * H, width: region.width * W, height: region.height * H).integral
        guard let crop = image.cropping(to: rect) else { return [] }
        let w = crop.width, h = crop.height
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        let drawn = bytes.withUnsafeMutableBytes { buf -> Bool in
            guard let ctx = CGContext(data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return false }
            ctx.draw(crop, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard drawn else { return [] }
        return PillBlobs.find(rgba: bytes, width: w, height: h).map {
            CGRect(x: (rect.minX + CGFloat($0.x)) / W, y: (rect.minY + CGFloat($0.y)) / H,
                   width: CGFloat($0.width) / W, height: CGFloat($0.height) / H)
        }
    }

    nonisolated static func instanceBoxes(in image: CGImage) throws -> [CGRect] {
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
