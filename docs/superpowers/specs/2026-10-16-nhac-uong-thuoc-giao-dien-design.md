# Thiết kế giao diện và luồng — App nhắc uống thuốc (bản 1)

Ngày: 2026-10-16

Tài liệu này **bổ sung** cho [SRS 2026-10-15](../../2026-10-15-medication-reminder-design.md). Mọi mục tiêu, giới hạn, tính năng và ràng buộc trong SRS vẫn giữ nguyên; ở đây chốt phần giao diện (theo prototype Claude Design "App Nhac Uong Thuoc v2", phương án **2b**) và các chỗ SRS để ngỏ. Khi hai tài liệu khác nhau, tài liệu này thắng.

Bản nháp SwiftUI dùng để chốt hướng nằm ở `Medicine/SpikeScreens.swift` (dữ liệu giả, sẽ xoá). Người dùng đã xem trên simulator và đồng ý "đúng ý". Có thể dùng nó làm tham chiếu bố cục, không dùng làm nền code.

## Vì sao

Mẹ uống nhiều thuốc cùng lúc và hay không nhớ mình đã uống chưa. Uống trùng nguy hiểm hơn quên. Vì vậy trên mọi màn hình, câu hỏi "cữ này xong chưa, xong lúc mấy giờ" phải trả lời được bằng một cái nhìn. Phương án 2b được chọn vì: ảnh **từng vỉ** để đối chiếu (khớp SRS), nhưng chỉ **bấm một lần** cho cả cữ.

## Cấu trúc app

Thanh tab dưới (Liquid Glass, chữ kèm biểu tượng), 3 tab:

| Tab | Mục đích |
| --- | --- |
| **Hôm nay** | Cữ sắp tới / đang chờ, và tình trạng cả ngày |
| **Tủ thuốc** | Các đơn thuốc; mỗi đơn có những thuốc gì |
| **Lịch sử** | Lịch uống của từng đơn: các ngày đã qua (giờ uống thật, bỏ lỡ), hôm nay, các ngày sắp tới đến khi hết thuốc |

Nội dung nằm trên nền đặc màu kem; chỉ thanh tab và thanh điều hướng dùng hiệu ứng kính.

## Màn Hôm nay (2b)

Từ trên xuống:

1. Tiêu đề lớn "Hôm nay" và ngày ("Thứ Sáu, 16 tháng 10").
2. **Thẻ cữ nổi bật** — cữ còn mở sớm nhất trong ngày (đến giờ, đang hoãn, uống thiếu, hoặc cữ kế tiếp nếu các cữ trước đã xong; xem "Uống trễ"):
   - Ảnh các thuốc trong cữ đặt cạnh nhau (là thứ to nhất trên thẻ).
   - "Tiếp theo · N loại thuốc", tên cữ và giờ ("Trưa · 12:00").
   - Trạng thái: "Đến giờ uống" (chuông, màu nhấn) / "Nhắc lại lúc 12:10" (đồng hồ, hổ phách) / "Chưa đến giờ" (vòng tròn, xám).
   - Nút chính "Uống ngay" khi cữ đã đến giờ hoặc đang hoãn → mở màn Báo thức trong app.
   - Hết cữ trong ngày: thẻ báo "Hôm nay đã uống xong" kèm cữ đầu tiên của ngày mai.
3. **Cảnh báo sắp hết thuốc** (khi có): "Canxi D3 chỉ còn đủ 1 ngày · Hết vào 17 tháng 10. Mua thêm rồi chụp để cộng vào." Chạm vào → màn thuốc đó trong Tủ thuốc.
4. **Bảng các cữ trong ngày** (Sáng / Trưa / Tối — chỉ các cữ hôm nay có thuốc): mỗi dòng có tên cữ và trạng thái: tích xanh "Đã uống lúc 8:05" / "Chưa uống" / "Bỏ lỡ" / giờ cữ nếu chưa đến.

Chưa có đơn nào: màn hình trống với một nút chính "Thêm đơn thuốc" (mở luồng tạo đơn).

## Báo thức

**Trên màn hình khoá / khi đang dùng máy** là giao diện báo thức hệ thống của AlarmKit — không hiện được ảnh thuốc. Nội dung: "Đến giờ uống thuốc · Cữ trưa 12:00", hai nút:

- **"Đã uống"**: ghi đã uống **tất cả** thuốc của cữ với giờ hiện tại, trừ số viên. Không cần mở app.
- **"Hoãn"**: reo lại sau 10 phút. Trạng thái cữ thành "Nhắc lại lúc …".

Chạm vào báo thức / mở máy → mở app vào **màn Báo thức trong app** (2b):

- "Đến giờ uống thuốc" (chuông), "Cữ trưa · 12:00", "Uống N loại dưới đây".
- Mỗi thuốc một thẻ: ảnh vỉ lớn, tên, số viên, ô tích. **Mặc định tích hết**; chạm thẻ để bỏ tích thuốc chưa uống (thẻ mờ đi). Đây là cách làm phần "bỏ chọn thuốc nào chưa uống" trong SRS.
- Nút chính: "Đã uống cả N loại", hoặc "Đã uống K loại đã chọn" khi có thuốc bị bỏ tích; khoá khi không tích thuốc nào.
- Nút phụ: "Nhắc lại sau 10 phút" → về Hôm nay, trạng thái hoãn.
- Thuốc bị bỏ tích: không trừ viên, thuốc đó trong cữ vẫn "Chưa uống" (rồi "Bỏ lỡ" khi hết cữ, xem dưới). Ghi nhận lưu **theo từng thuốc trong từng cữ**; trạng thái cữ suy ra từ đó.
- Cữ uống thiếu (còn thuốc bị bỏ tích): báo thức không reo lại nữa, nhưng trên Hôm nay cữ hiện **"Đã uống 1 trên 2 loại"** (hổ phách, không dùng tích xanh) và vẫn là thẻ nổi bật với nút "Uống nốt"; mở ra màn Báo thức chỉ còn các thuốc chưa uống.

## Màn Đã uống

Sau khi xác nhận (từ màn Báo thức trong app):

- Dấu tích lớn trong vòng tròn xanh nhạt, "Đã uống lúc 12:03".
- Danh sách thuốc vừa uống: "Cữ trưa: Metformin 1 viên, Canxi D3 1 viên".
- Ô "Cữ tiếp theo: Tối · 18:30" (hoặc cữ đầu ngày mai).
- Nút chính "Xong" → Hôm nay. Nút phụ "Bấm nhầm, chưa uống" → hoàn tác: xoá ghi nhận, cộng trả số viên, quay lại màn Báo thức.

Xác nhận từ màn hình khoá không hiện màn này; mở app sẽ thấy cữ đó trên Hôm nay ở trạng thái "Đã uống lúc …". Hoàn tác về sau làm được từ dòng cữ trên Hôm nay hoặc trong Lịch sử.

## Tủ thuốc

- Danh sách đơn: tên đơn (chữ lớn), "Bắt đầu 1 tháng 10 · 3 loại thuốc", hàng ảnh nhỏ các thuốc. Nút chính cuối danh sách: "Thêm đơn thuốc".
- Chạm đơn → **chi tiết đơn**: mỗi thuốc một thẻ: ảnh, tên, "1 viên mỗi cữ · Sáng, Tối", "Còn 26 viên · đủ đến 29 tháng 10" (màu hổ phách khi sắp hết). Nút "Thêm thuốc vào đơn" (mở luồng chụp ảnh từ bước Chụp ảnh).
- Chạm thuốc → **chi tiết thuốc** (SRS): số viên còn, cữ và liều, cài đặt uống trễ, nút "Mua thêm" (chụp/nhập để cộng viên), lịch sử uống của thuốc đó, sửa/xoá thuốc.
- Nút có chữ "Cài đặt" trên thanh điều hướng của Tủ thuốc → màn **Cài đặt** (SRS): giờ các cữ, ngưỡng báo sắp hết (mặc định 3 ngày). Đây là chỗ người con thỉnh thoảng chỉnh.

## Lịch sử

- Chọn đơn ở trên cùng (điều khiển phân đoạn khi ≤ 3 đơn; danh sách chọn khi nhiều hơn).
- Danh sách theo ngày, mới nhất ở gần "Hôm nay": vài ngày đã qua, hôm nay, các ngày sắp tới đến ngày hết thuốc của đơn.
- Mỗi ngày: các cữ có thuốc của đơn đó, trạng thái "Đã uống lúc 12:20" / "Bỏ lỡ" / giờ cữ (sắp tới).
- Mặc định cuộn tới hôm nay.

## Luồng tạo đơn

Giữ như SRS: Tên đơn + ngày bắt đầu → Chụp ảnh thuốc (vỉ hoặc gói 7 viên) → Xác nhận số viên (app đếm, mẹ sửa bằng nút +/− lớn) → Cữ uống và số viên mỗi cữ → Xem lại ("Thuốc đủ đến ngày …") → Lưu, hoặc "Thêm thuốc khác" quay lại bước chụp. Mỗi bước một câu hỏi, một nút chính "Tiếp". Chưa có prototype cho luồng này; dùng cùng ngôn ngữ thị giác bên dưới.

Chỉ làm **cách 1** của SRS: mẹ nhập số viên mỗi cữ, app tính số ngày đủ thuốc và ngày hết. **Cách 2** (nhập số ngày, app chia số viên) **không làm** ở bản 1.

## Trạng thái của một cữ

| Trạng thái | Khi nào | Hiển thị |
| --- | --- | --- |
| Chưa đến giờ | trước giờ cữ | vòng tròn xám + giờ cữ |
| Đến giờ | từ giờ cữ, chưa xác nhận | chuông, màu nhấn, "Đến giờ uống" |
| Đang hoãn | sau khi bấm Hoãn | đồng hồ, hổ phách, "Nhắc lại lúc …" |
| Đã uống | đã xác nhận tất cả thuốc của cữ | tích xanh, "Đã uống lúc …" |
| Uống thiếu | đã xác nhận một phần | hổ phách, "Đã uống 1 trên 2 loại" |
| Bỏ lỡ | Sáng, Trưa: tới giờ cữ Tối mà chưa xác nhận. Tối: hết ngày (0:00) mà chưa xác nhận | chữ "Bỏ lỡ", xám đậm |

Số viên chỉ trừ theo xác nhận thật, nên bỏ lỡ làm ngày hết thuốc lùi lại.

## Uống trễ (thay phần "Uống trễ" của SRS)

Mẹ có hôm uống cữ sáng tới 12–13 giờ. Đây là chỗ dễ uống trùng nhất.

- **Cữ còn mở tới cữ Tối.** Cữ Sáng và Trưa vẫn xác nhận được (ghi giờ thật) cho tới giờ cữ Tối mới thành "Bỏ lỡ". Cữ Tối mở tới hết ngày. Thẻ nổi bật trên Hôm nay luôn là cữ **còn mở sớm nhất**, nên lúc 12:00 mà Sáng chưa uống thì thẻ vẫn là Sáng; Trưa vẫn reo đúng giờ và hiện trong bảng.
- **Hoãn** reo lại sau mỗi 10 phút, không giới hạn số lần, dừng khi cữ được xác nhận hoặc thành "Bỏ lỡ".
- **Cảnh báo khoảng cách.** Khi mở màn Báo thức của một cữ, thuốc nào đã được uống ở cữ trước cách đây chưa đủ khoảng cách tối thiểu thì thẻ thuốc đó hiện cảnh báo hổ phách "Mới uống lúc 12:40" và **mặc định bỏ tích**. Mẹ vẫn tự tích lại được nếu muốn. Nút "Đã uống" trên màn hình khoá (không có ảnh, không có ô tích) cũng **bỏ qua** những thuốc này, và sau đó cữ hiện "Uống thiếu" để mẹ mở app tự quyết.
- **Cài đặt theo từng thuốc** (trong chi tiết thuốc), chỉ còn hai lựa chọn:
  - **Cảnh báo** (mặc định): như trên, khoảng cách tối thiểu mặc định 4 giờ, sửa được.
  - **Không cảnh báo**: luôn tích sẵn, cữ sau reo đúng giờ.
- **Bỏ** lựa chọn "dời cữ sau" của SRS: mỗi cữ vẫn chỉ một báo thức, app không tự đổi lịch.

## Ngôn ngữ thị giác (từ prototype)

| Token | Giá trị |
| --- | --- |
| Nền | `#F7F1E8` |
| Thẻ | trắng, bo 20–26pt |
| Chữ chính | `#241C16` |
| Chữ phụ | `#5E5148` |
| Màu nhấn (nút chính) | `#B4532A`, nhấn giữ `#96431F` |
| Đã uống | `#2E7D4F`, nền vòng tích `#E3F1E7` |
| Chờ / hoãn / sắp hết | `#8A5300` |
| Đường kẻ | `#EDE4D8` |

- Nút chính: hình viên thuốc (capsule), cao 68pt, chữ 24pt đậm, chữ trắng trên màu nhấn. Nút phụ: chỉ chữ màu nhấn, cao 56–60pt.
- Cỡ chữ: tiêu đề màn 34pt, tên cữ trên thẻ nổi bật 30pt, nội dung 22–24pt, phụ 19–21pt. Tất cả co giãn theo Dynamic Type.
- Trạng thái luôn có đủ biểu tượng + chữ + màu.
- Không có nút chỉ có biểu tượng.

## Quyết định

| Quyết định | Ai quyết |
| --- | --- |
| Phương án giao diện 2b (ảnh từng vỉ, bấm một lần cho cả cữ) | Người dùng |
| 3 tab Hôm nay / Tủ thuốc / Lịch sử | Người dùng (theo prototype) |
| Tủ thuốc = đơn → thuốc trong đơn; Lịch sử = lịch uống theo đơn | Người dùng (đồng ý sau khi xem bản nháp) |
| Màn hình khoá chỉ có giao diện hệ thống, "Đã uống" ghi cả cữ | Claude (giới hạn của AlarmKit) |
| Bỏ chọn thuốc bằng ô tích trên màn Báo thức trong app, mặc định tích hết | Claude |
| Cài đặt mở từ nút "Cài đặt" trong Tủ thuốc, không có tab riêng | Claude |
| Cữ Sáng/Trưa mở tới cữ Tối; cảnh báo khoảng cách và bỏ tích mặc định; bỏ lựa chọn "dời cữ" | Người dùng |
| Chỉ làm cách 1 chia lịch; cách 2 không làm ở bản 1 | Người dùng |
| Khoảng cách tối thiểu mặc định 4 giờ; nút "Đã uống" trên màn hình khoá bỏ qua thuốc bị cảnh báo | Claude |
| Hoãn reo lại không giới hạn số lần, dừng khi xác nhận hoặc bỏ lỡ | Claude |
| Ghi nhận theo từng thuốc; cữ uống thiếu có trạng thái riêng, không tích xanh | Claude |
| Thuốc thêm vào đơn sau bắt đầu tính lịch từ ngày thêm; ngày trước đó không tính "Bỏ lỡ" | Claude |
| Nhiều đơn có thuốc cùng cữ → gộp vào một báo thức của cữ đó | Claude |
| Hạ deployment target từ 26.5 xuống 26.0 (SRS: "tối thiểu iOS 26"; AlarmKit có từ 26.0) | Claude |

## Chưa chốt

- **Cách cài app lên máy mẹ** (tài khoản Apple Developer trả phí / TestFlight hay Apple ID miễn phí). Người dùng sẽ trả lời riêng. Ảnh hưởng: ký app, và có dùng được App Group + extension cho nút "Đã uống" trên màn hình khoá hay không. Apple ID miễn phí làm app hết hạn sau 7 ngày, trái với mục tiêu "chuông luôn reo".

## Để lại cho người làm

Như SRS (lưu trữ, đếm viên, lên lịch AlarmKit, câu chữ), cộng thêm:

- Cách nối nút "Đã uống" của AlarmKit với việc ghi nhận (App Intent) và cách mở app thẳng vào màn Báo thức của đúng cữ.
- Cách để báo thức tiếp tục reo lại khi mẹ không bấm gì, miễn đúng ý SRS ("chưa xác nhận thì tiếp tục reo lại").
- Bố cục khi một cữ có nhiều hơn 3 thuốc (thẻ nổi bật và màn Báo thức).
- Số ngày đã qua hiển thị trong Lịch sử.
- Xoá bản nháp `SpikeScreens.swift` và trả `MedicineApp` về màn gốc khi bắt đầu code thật.
