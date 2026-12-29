import Foundation
import Testing

/// AC-133. Palette nằm ở app target nên test đọc thẳng mã nguồn: giá trị thật, không chép bản màu thứ hai.
struct PaletteTests {
    static let root = URL(filePath: #filePath).appending(path: "../../../../..").standardizedFileURL

    static func palette() throws -> [String: Double] {
        let source = try String(contentsOf: root.appending(path: "Medicine/UI/Palette.swift"), encoding: .utf8)
        var luminance: [String: Double] = ["white": 1]
        for match in source.matches(of: /static let (\w+) = Color\(hex: 0x([0-9A-Fa-f]{6})\)/) {
            let hex = Int(match.2, radix: 16)!
            let c = [16, 8, 0].map { shift -> Double in
                let v = Double((hex >> shift) & 0xFF) / 255
                return v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
            }
            luminance[String(match.1)] = 0.2126 * c[0] + 0.7152 * c[1] + 0.0722 * c[2]
        }
        return luminance
    }

    static func ratio(_ a: String, _ b: String, _ l: [String: Double]) throws -> Double {
        let x = try #require(l[a], "thiếu màu \(a)"), y = try #require(l[b], "thiếu màu \(b)")
        return (max(x, y) + 0.05) / (min(x, y) + 0.05)
    }

    @Test func textAndOutlineContrast() throws {
        let l = try Self.palette()
        // Nền nhạt cùng loại của từng màu chữ.
        let tints: [String: [String]] = ["ink": ["field"], "ink2": ["field"], "accent": ["field"], "okGreen": ["okGreenBg"],
                     "danger": ["dangerBg"], "waitAmber": ["lowBg"], "lowInk": ["lowBg"]]
        for (text, own) in tints {
            for background in ["bg", "white"] + own {
                let r = try Self.ratio(text, background, l)
                #expect(r >= 7, "\(text) trên \(background): \(r)")
            }
        }
        #expect(try Self.ratio("white", "accent", l) >= 7)
        for background in ["bg", "white", "field", "okGreenBg", "dangerBg", "lowBg"] {
            let r = try Self.ratio("outline", background, l)
            #expect(r >= 3, "outline trên \(background): \(r)")
        }
    }

    /// Không màn nào ghi cứng mã màu ngoài Palette.swift (bản in PDF dùng đen/trắng có tên).
    @Test func noHardCodedColorOutsidePalette() throws {
        var checked = 0
        for folder in ["Medicine", "MedicineWidget"] {
            let files = try #require(FileManager.default.enumerator(at: Self.root.appending(path: folder), includingPropertiesForKeys: nil))
            for case let file as URL in files where file.pathExtension == "swift" && file.lastPathComponent != "Palette.swift" {
                let source = try String(contentsOf: file, encoding: .utf8)
                #expect(!source.contains(/0x[0-9A-Fa-f]{6}|Color\(hex:|Color\(red:|UIColor\(red:/), "\(file.lastPathComponent)")
                checked += 1
            }
        }
        #expect(checked > 10)
    }
}
