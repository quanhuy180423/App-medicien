import SwiftUI

/// "Đã mua thêm": nhập số viên mua thêm bằng tay. Task 13 thay bằng PillCountView(.restock).
struct RestockSheet: View {
    let name: String
    let add: (Int) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var pills = 30

    var body: some View {
        VStack(spacing: 20) {
            Text("Đã mua thêm \(name)").font(.title.weight(.bold)).multilineTextAlignment(.center).padding(.top, 24)
            Text("Mua thêm bao nhiêu viên?").font(.title3).foregroundStyle(Color.ink2)
            HStack(spacing: 16) {
                StepSquare(icon: "minus", label: "Bớt một viên", enabled: pills > 1) { pills -= 1 }
                Text("\(pills) viên").font(.largeTitle.weight(.bold)).frame(minWidth: 140)
                StepSquare(icon: "plus", label: "Thêm một viên", enabled: pills < 999) { pills += 1 }
            }
            BigButton(title: "Cộng vào") { add(pills); dismiss() }
        }
        .padding(.horizontal, 16)
        .presentationDetents([.medium])
        .presentationBackground(Color.bg)
    }
}
