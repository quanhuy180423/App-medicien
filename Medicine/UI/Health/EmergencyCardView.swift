import CoreImage.CIFilterBuiltins
import MedicineCore
import SwiftData
import SwiftUI

/// Thẻ y tế khẩn cấp: đưa cho người giúp đọc, gọi người thân, hoặc quét mã QR. Không cần mạng.
struct EmergencyCardView: View {
    let owner: HealthOwner
    @Environment(\.openURL) private var openURL
    @Query private var records: [CareRecord]
    @Query private var meds: [Medication]
    @Query private var courses: [Course]
    @State private var editing = false

    var body: some View {
        let _ = courses.count
        let card = records.card(of: owner.who) ?? EmergencyCard()
        let current = meds.filter { !$0.isGone && $0.person == owner.person && $0.course.map { !$0.isGone && $0.isOpen } == true }
            .map { "\($0.shownName) (\($0.scheduleText))" }.sorted()
        let relief = records.care(ReliefMed.self, of: owner.who).map { tr("\($0.value.name) (khi cần)") }
        let text = card.text(meds: current + relief)
        HealthScreen(title: tr("Thẻ khẩn cấp"), owner: owner) {
            if card.isEmpty {
                Text("Khi \(owner.person ?? tr("bạn")) mệt hoặc ngất, người giúp cần biết dị ứng gì, bệnh gì, đang uống thuốc gì và gọi cho ai.").font(.title3)
                BigButton(title: tr("Điền thẻ")) { editing = true }
            } else {
                ForEach(card.contacts.indices, id: \.self) { i in
                    let contact = card.contacts[i]
                    if let url = contact.url {
                        SecondaryButton(title: tr("Gọi \(contact.name.isEmpty ? contact.phone : contact.name)"), icon: "phone.fill") { openURL(url) }
                    }
                }
                SecondaryButton(title: tr("Gọi cấp cứu \(Emergency.number)"), color: .danger, icon: "phone.fill") { openURL(URL(string: "tel:\(Emergency.number)")!) }
                Card {
                    field(tr("Họ tên"), card.name)
                    field(tr("Năm sinh"), card.birthYear)
                    field(tr("Nhóm máu"), card.bloodType)
                    field(tr("Dị ứng"), card.allergies, strong: true)
                    field(tr("Bệnh nền"), card.conditions)
                    field(tr("Thuốc đang dùng"), (current + relief).joined(separator: "\n"))
                }
                if let image = Self.qr(text) {
                    Card {
                        Text("Quét mã để đọc thẻ này").font(.title3.weight(.semibold))
                        Image(uiImage: image).interpolation(.none).resizable().scaledToFit().frame(maxWidth: 260).frame(maxWidth: .infinity)
                            .accessibilityLabel("Mã QR chứa nội dung thẻ")
                        Text("Mã chứa thông tin sức khoẻ của \(owner.person ?? tr("bạn")). Chỉ đưa cho người bạn tin.").font(.title3).foregroundStyle(Color.ink2)
                    }
                }
                ShareLink(item: text) {
                    Label("Gửi thẻ cho người thân", systemImage: "square.and.arrow.up").font(.title2.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 68)
                        .background(Color.field, in: RoundedRectangle(cornerRadius: 34)).outlined(RoundedRectangle(cornerRadius: 34))
                }
                .buttonStyle(.plain)
                LinkButton(title: tr("Sửa thẻ")) { editing = true }
            }
        }
        .sheet(isPresented: $editing) { EmergencyCardSheet(card: card, owner: owner) }
    }

    @ViewBuilder private func field(_ title: String, _ value: String, strong: Bool = false) -> some View {
        if !value.isEmpty {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.title3).foregroundStyle(Color.ink2)
                Text(value).font(.title2.weight(.bold)).foregroundStyle(strong ? Color.danger : Color.ink)
            }
            .accessibilityElement(children: .combine)
        }
    }

    /// nil khi chữ dài quá sức chứa của mã QR (khoảng 2.900 byte): vẫn còn nút gửi.
    private static func qr(_ text: String) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "L"
        guard let output = filter.outputImage, let cg = CIContext().createCGImage(output, from: output.extent) else { return nil }
        return UIImage(cgImage: cg)
    }
}

private struct EmergencyCardSheet: View {
    let owner: HealthOwner
    @Environment(\.modelContext) private var modelContext
    @State private var card: EmergencyCard

    init(card: EmergencyCard, owner: HealthOwner) {
        self.owner = owner
        var card = card
        if card.name.isEmpty { card.name = owner.who }
        while card.contacts.count < 2 { card.contacts.append(.init()) }
        _card = State(initialValue: card)
    }

    private var problem: String? {
        card.contacts.contains { !($0.name + $0.phone).trimmingCharacters(in: .whitespaces).isEmpty && $0.url == nil } ? tr("Hãy xem lại số điện thoại người thân.") : nil
    }

    var body: some View {
        HealthSheet(title: owner.title(tr("Thẻ khẩn cấp")), problem: problem, save: {
            var clean = card
            clean.contacts.removeAll { $0.url == nil }
            return DoseService(context: modelContext).saveCard(clean, of: owner.who)
        }) {
            LabeledField(label: tr("Họ tên"), text: $card.name)
            LabeledField(label: tr("Năm sinh"), example: tr("Ví dụ: 1950"), text: $card.birthYear, keyboard: .numberPad)
            LabeledField(label: tr("Nhóm máu, bỏ trống nếu không chắc"), example: tr("Ví dụ: O+"), text: $card.bloodType)
            LabeledField(label: tr("Dị ứng"), example: tr("Ví dụ: Penicillin, hải sản"), text: $card.allergies)
            LabeledField(label: tr("Bệnh nền"), example: tr("Ví dụ: cao huyết áp, tiểu đường"), text: $card.conditions)
            ForEach(card.contacts.indices, id: \.self) { i in
                Text("Người thân \(i + 1)").font(.title2.weight(.bold)).padding(.top, 8)
                LabeledField(label: tr("Tên"), example: tr("Ví dụ: Con gái Lan"), text: $card.contacts[i].name)
                LabeledField(label: tr("Số điện thoại"), example: tr("Ví dụ: 0901234567"), text: $card.contacts[i].phone, keyboard: .phonePad)
            }
        }
    }
}
