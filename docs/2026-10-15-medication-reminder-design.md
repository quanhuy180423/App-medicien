# Thiết kế app nhắc uống thuốc

Ngày: 2026-10-15

## Mục đích

App iOS giúp mẹ uống đúng thuốc, đúng cữ, và không bao giờ uống trùng một liều. Mẹ uống nhiều loại thuốc cùng lúc (bao tử, đau lưng, xoang...), có đợt kéo dài 2–3 tháng liên tục.

Vấn đề thật không chỉ là quên uống, mà là không nhớ mình đã uống hay chưa, nên có lúc uống thêm một lần nữa. Uống trùng nguy hiểm hơn quên một liều, nên mọi quyết định trong app ưu tiên việc mẹ luôn biết rõ: cữ này xong chưa, xong lúc mấy giờ.

## Mục tiêu và giới hạn

Thành công là mẹ không còn uống trùng, và người con không phải gọi điện nhắc mỗi ngày.

**Mục tiêu**

- Mẹ tự tạo đơn thuốc và chụp hình thuốc trên điện thoại của mình.
- Đến giờ thì chuông reo như báo thức, kể cả khi máy để im lặng.
- Mỗi cữ hiện rõ thuốc nào, bao nhiêu viên, kèm hình để nhận ra.
- Mẹ xác nhận đã uống; app ghi giờ thật và trừ số viên còn lại.
- App tự tính thuốc đủ đến ngày nào và báo trước khi sắp hết.

**Không làm (bản đầu)**

- Không tài khoản, không server, không đồng bộ mạng.
- Không tự nhận diện tên thuốc hay đọc chữ trên đơn bác sĩ.
- Không có chế độ cho người con theo dõi từ xa.
- Không đưa lời khuyên y tế hay tự ý thay đổi lịch của bác sĩ.

**Coi là thất bại dù vẫn chạy đúng**

- Mẹ thấy khó dùng và bỏ không mở nữa.
- Chuông không reo vì máy để im lặng hoặc app bị tắt.
- Mẹ nhìn vào app mà vẫn không chắc cữ này đã uống chưa.
- Số viên còn lại lệch với thực tế, khiến báo hết thuốc sai.

## Người dùng và ràng buộc

Người dùng duy nhất là mẹ, người lớn tuổi chỉ quen dùng YouTube và Zalo, chưa từng dùng app nhắc thuốc nào. Mẹ tự chụp hình thuốc và nhập đơn; người con có thể chỉnh cài đặt giúp khi ghé thăm.

| Ràng buộc | Giá trị |
| --- | --- |
| Thiết bị | iPhone 16 Plus của mẹ |
| Nền tảng | iOS, viết bằng Swift; tối thiểu iOS 26 |
| Mạng | Hoàn toàn offline; mọi dữ liệu và hình ảnh lưu trong máy |
| Ngôn ngữ | Tiếng Việt |
| Thói quen uống | Sau bữa ăn; sáng khoảng 8:00 (có hôm trễ đến 12–13 giờ), tối khoảng 18:30 |
| Dạng thuốc | Đa số viên trong vỉ; một số đóng gói 7 viên cùng loại mỗi gói |

Vì chỉ lưu trong máy, nếu điện thoại hỏng hoặc mất thì dữ liệu mất theo.

## Tính năng

App xoay quanh một ý: mỗi cữ reo một lần cho tất cả thuốc của cữ đó, mẹ xác nhận, và app giữ sổ sách chính xác.

### Đơn thuốc và thuốc

- Một đơn thuốc có tên, ngày bắt đầu (mặc định hôm nay) và nhiều loại thuốc. Có thể có nhiều đơn cùng lúc.
- Mỗi loại thuốc có: hình chụp, tên (tuỳ chọn), tổng số viên, các cữ uống và số viên mỗi cữ, cài đặt xử lý uống trễ.
- Hình là cách nhận biết chính; tên chỉ là phụ, vì mẹ nhận ra vỉ thuốc bằng mắt nhanh hơn đọc tên.

### Chụp hình và đếm viên

- Mẹ chụp vỉ thuốc hoặc trải các viên cùng loại ra rồi chụp. App đếm viên ngay trên máy, đánh dấu từng viên đếm được trên ảnh.
- Mẹ xác nhận hoặc sửa số, vì nhận diện từ ảnh không phải lúc nào cũng đúng: chạm vào viên bị sót để thêm, chạm vào khung sai để bỏ, hoặc dùng nút cộng/trừ lớn.
- Nhiều vỉ giống nhau: chụp một vỉ rồi chọn số vỉ. Vỉ khác hoặc vỉ uống dở: chụp thêm ảnh, mỗi ảnh có khung đánh dấu và số riêng, app cộng dồn. Thuốc gói 7 viên: nhập số gói, app nhân 7.
- Hộp còn nguyên: chụp mặt hộp có ghi quy cách ("Hộp 3 vỉ x 10 viên", "Chai 100 viên"). App đọc chữ ngay trên máy, điền số viên của hộp và hiện câu đọc được để mẹ đối chiếu; mẹ chọn số hộp, bớt viên nếu hộp uống dở, hoặc bấm "Không phải, đếm viên trong ảnh". Đọc ra hai số khác nhau thì không đoán. Chữ in trên hộp không bị đếm thành viên.
- Đếm không ra thì app nói thẳng "Không đếm được", không đoán "1 viên": đếm thiếu làm báo thức tắt sớm. Vẫn nhập tay được.

### Nói cách uống

- Khi thêm thuốc, có thể bấm "Nói cách uống" và nói một câu, ví dụ "Thuốc ho uống 3 ngày, sáng 1 viên, tối 1 viên, sau ăn". Nhận giọng chạy ngay trên máy, không gửi lời nói đi. Không cho dùng micro hoặc máy không nghe được tiếng Việt thì gõ chữ.
- App hiện lại câu nghe được (sửa được) và điều app hiểu: tên thuốc, cữ kèm giờ, số ngày, lời dặn. Chỉ điền sẵn; mẹ xem lại ở bước 2 rồi mới lưu.
- Không đoán liều: câu không nói mấy viên thì hỏi. Câu có điều app không nhắc đúng được (nửa viên, thuốc uống khi cần, đổi liều giữa đợt, hai loại thuốc, có cả chiều lẫn tối, có chỗ nói lại) thì báo và để mẹ tự chọn cữ. Thuốc cách ngày hay theo thứ thì mẹ tự chọn ngày ở bước 2.
- Chỉ có khi app dùng tiếng Việt: bộ hiểu câu chưa biết tiếng Anh, hiểu sai là sai liều. Ô "Lời dặn" có ở cả hai ngôn ngữ.
- "Chiều" được xếp vào cữ Tối. Hàm lượng (mg) bị bỏ khỏi tên vì bộ nhận giọng hay nghe sai số.
- Số viên nhiều hơn số ngày đã nói thì hỏi "Đủ 3 ngày" hay "Hết thuốc"; ít hơn thì báo thiếu mấy viên.
- Lời dặn ("Sau ăn") là một ô riêng của thuốc, sửa được, hiện ở màn uống thuốc và chi tiết thuốc.

### Cữ uống

- Cữ là mốc giờ theo bữa ăn, đặt một lần cho cả app: Sáng 8:00, Trưa 12:00, Tối 18:30 (giá trị mặc định, sửa được).
- Mỗi thuốc chọn cữ nào và bao nhiêu viên mỗi cữ. Số cữ được chọn chính là số lần uống mỗi ngày.

### Chia lịch tự động

- Cách 1: mẹ nhập số viên mỗi lần. App tính số ngày đủ thuốc = tổng số viên ÷ (số viên mỗi lần × số lần mỗi ngày), rồi ra ngày hết thuốc.
- Cách 2: mẹ nhập số ngày uống theo đơn. App chia số viên mỗi lần = tổng số viên ÷ (số ngày × số lần mỗi ngày). Nếu chia không đều, app báo rõ để mẹ chỉnh, không tự làm tròn. (Cần xác nhận đây đúng là ý "thuốc tổng hợp".)
- App tạo nhắc từ ngày bắt đầu đến khi hết thuốc. Số viên còn lại trừ theo những lần mẹ xác nhận thật, nên bỏ lỡ một cữ thì ngày hết lùi lại tương ứng.

### Báo thức

- Dùng báo thức thật của iOS 26 (AlarmKit): reo cả khi máy im lặng, hiện toàn màn hình và trên màn hình khoá, có rung.
- Một báo thức cho mỗi cữ có thuốc, không phải cho từng thuốc.
- Hai nút: "Đã uống" và "Hoãn" (reo lại sau 10 phút). Chưa xác nhận thì tiếp tục reo lại theo khoảng đó.

### Xác nhận đã uống

- Bấm "Đã uống" ghi giờ thật cho tất cả thuốc của cữ. Trong app, mẹ có thể bỏ chọn thuốc nào chưa uống.
- Cữ đã xong hiện lớn "Đã uống lúc 8:05" cùng giờ cữ tiếp theo. Đây là cách chính để chống uống trùng.
- Ghi nhầm thì hoàn tác được, số viên còn lại cộng trả lại.

### Uống trễ

- Cài đặt theo từng loại thuốc, ba lựa chọn: vẫn reo cữ sau đúng giờ; dời cữ sau cho cách cữ trước một khoảng mẹ chọn; chỉ hiện cảnh báo để tự quyết.
- Mặc định là chỉ cảnh báo, để app không tự ý thay đổi lịch của bác sĩ. Nên hỏi bác sĩ hoặc dược sĩ khi chọn cách khác.

### Sắp hết thuốc

- Báo trên màn hình Hôm nay và bằng thông báo khi thuốc còn đủ 3 ngày (sửa được).
- Thêm thuốc mới cùng loại: chụp và cộng vào số còn lại, lịch kéo dài tiếp.

## Luồng màn hình

```mermaid
flowchart TD
    Today["Hôm nay<br/>Các cữ trong ngày, đã/chưa uống"]
    Today --> NewRx["Tạo đơn thuốc<br/>Tên đơn, ngày bắt đầu"]
    NewRx --> Photo["Chụp ảnh thuốc<br/>Vỉ hoặc gói 7 viên"]
    Photo --> Count["Xác nhận số viên<br/>App đếm, mẹ sửa"]
    Count --> Dose["Cữ uống, số viên<br/>Sáng, trưa, tối"]
    Dose --> Review["Xem lại và lưu<br/>Thuốc đủ đến ngày nào"]
    Review -->|thêm thuốc khác| Photo
    Review -->|xong| Today
    Today --> Detail["Chi tiết thuốc<br/>Số viên còn, lịch sử"]
    Today --> Settings["Cài đặt<br/>Giờ cữ, uống trễ"]
    Due["Đến giờ uống<br/>Theo cữ đã đặt"] --> Alarm["Chuông reo<br/>Toàn màn hình, rung"]
    Alarm --> DoseList["Thuốc cữ này<br/>Hình từng thuốc, số viên"]
    DoseList --> Taken["Đã uống / Hoãn<br/>Ghi giờ uống thật"]
    Taken -->|xong| Today
```

Nhánh tạo đơn là lúc mẹ thêm thuốc mới; nhánh báo thức do báo thức mở ra, mẹ không cần tự mở app. "Đã uống" bấm được ngay trên màn hình khoá; "Chi tiết thuốc" và "Cài đặt" ít khi dùng, người con có thể chỉnh giúp.

## Phong cách giao diện

Giao diện kiểu iOS gốc (thành phần SwiftUI quen thuộc), nhưng phóng to và đơn giản hoá cho người lớn tuổi. Tham khảo mục Thuốc trong app Sức khoẻ của Apple, nhưng to và ít thứ hơn.

- Chữ: nội dung khoảng 22pt trở lên, tiêu đề khoảng 30pt; hỗ trợ Dynamic Type theo cỡ chữ mẹ đặt.
- Nút: cao cỡ một ngón tay cái (khoảng 60pt), mỗi màn hình một nút chính nổi bật; không có nút chỉ có biểu tượng mà không có chữ.
- Hình thuốc là thứ to nhất trên màn hình cữ thuốc.
- Trạng thái luôn có đủ màu, biểu tượng và chữ (dấu tích xanh kèm "Đã uống lúc 8:05").
- Màu: tông ấm dịu, nền sáng, chữ tối đậm, một màu nhấn cho nút chính; tránh cảm giác y tế lạnh lẽo.
- Hiệu ứng kính (Liquid Glass) chỉ ở thanh điều hướng; nội dung nằm trên nền đặc để dễ đọc.
- Tạo đơn chia thành từng bước nhỏ, mỗi bước một câu hỏi, giống cách gửi ảnh trên Zalo: chụp, xem lại, bấm tiếp.

## Quyết định

Cột "Ai quyết" tách điều người dùng đã chốt với điều Claude tự chọn; các dòng của Claude cần kiểm tra.

| Quyết định | Ai quyết |
| --- | --- |
| App iOS viết bằng Swift | Người dùng |
| Hoàn toàn offline, lưu trong máy | Người dùng |
| Mẹ tự chụp hình thuốc | Người dùng |
| Cách xử lý uống trễ là một cài đặt | Người dùng |
| Use case và luồng màn hình như trên | Người dùng (đồng ý) |
| Phong cách iOS gốc phóng to | Người dùng (đồng ý) |
| Tối thiểu iOS 26 để dùng AlarmKit | Claude |
| Nhắc theo cữ, một báo thức cho cả cữ | Claude |
| Giờ cữ mặc định 8:00 / 12:00 / 18:30 | Claude |
| Uống trễ cài theo từng thuốc, mặc định chỉ cảnh báo | Claude |
| Hoãn 10 phút, báo sắp hết trước 3 ngày | Claude |
| Đếm viên bằng nhận diện trên máy, mẹ sửa được | Claude |
| Hai cách chia lịch (theo số viên mỗi lần hoặc theo số ngày) | Claude, cần xác nhận |
| Không đọc chữ trên đơn, không theo dõi từ xa ở bản đầu | Claude |

## Để lại cho người làm

Người làm tự quyết các chi tiết kỹ thuật sau, miễn giữ đúng mục tiêu và giới hạn ở trên.

- Cách lưu dữ liệu trong máy (ví dụ SwiftData) và cách lưu ảnh.
- Cách đếm viên từ ảnh (Vision hoặc Core ML), miễn chạy hoàn toàn trên máy và cho mẹ sửa kết quả.
- Cách lên lịch AlarmKit cho nhiều ngày và làm mới lịch khi đơn thay đổi.
- Câu chữ cụ thể trên từng màn hình, miễn ngắn, rõ và bằng tiếng Việt.
- Xuất file sao lưu offline không thuộc bản đầu; đã làm ở GĐ8 (AC-167..169); khôi phục rồi đăng nhập thì gộp theo từng trường.
- Nhiều người dùng chung một máy: mỗi nhóm thuốc ghi là của ai, mỗi lần chỉ ghi liều cho một người; sổ sức khoẻ, thuốc khi cần, tái khám và thẻ khẩn cấp cũng riêng từng người, màn người thân ghi rõ ai uống (GĐ8, AC-170..180, 184..186).
- Cữ trễ hơn 2 giờ: khuyên bỏ liều hoặc gọi hỏi theo hướng dẫn của NHS, không bao giờ nói "vẫn uống được" (GĐ8, AC-181..183).
