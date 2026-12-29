# Bổ sung v3 — các màn còn lại (theo Claude Design "App Nhac Uong Thuoc v3")

Ngày: 2026-10-16. Tài liệu này **thắng** cả [giao diện 2b](2026-10-16-nhac-uong-thuoc-giao-dien-design.md) lẫn [SRS](../../2026-10-15-medication-reminder-design.md) ở những điểm dưới đây. Những gì không nhắc tới thì giữ nguyên.

## Người dùng đã chốt (2026-10-16)

1. **Bỏ khái niệm đơn thuốc khỏi giao diện.**
   - Tủ thuốc là danh sách thuốc phẳng. Lịch sử gộp mọi thuốc theo ngày, không có chỗ chọn đơn.
   - Dữ liệu vẫn giữ model `Prescription` với một đơn mặc định tạo tự động, để sau này thêm lại được.
2. **Không làm "Báo cho con nếu vẫn chưa uống"** ở bản 1. App offline, không có server, và SRS đã ghi "không theo dõi từ xa".
3. **Mỗi cữ một số viên riêng**, ví dụ sáng 1, tối 2. Ngày hết thuốc tính theo tổng số viên các cữ.
4. **Có trạng thái "Bỏ qua".** Sau lần nhắc cuối, màn reo lại có nút "Bỏ qua cữ này". Bấm vào thì chuông dừng hẳn, cữ hiện "Bỏ qua" (đỏ), không trừ viên. "Bỏ lỡ" tự động vẫn giữ như cũ.

## Nhắc lại (thay quy tắc follow-up và Hoãn không giới hạn)

- Hai cài đặt mới: **Nhắc lại sau** (mặc định 10 phút, chọn 5 / 10 / 15) và **Nhắc tối đa** (mặc định 3 lần, chọn 2–5). Cả hai tính cả lần reo đầu.
- Chuỗi reo của một cữ:
  - Không có hoãn: reo lúc `start`, rồi cứ mỗi `interval` một lần, đến khi đủ `maxRings` lần.
  - Có hoãn (dùng bản ghi hoãn mới nhất, `until` = lúc hoãn + `interval`): tính các lần reo gốc xảy ra trước lúc hoãn, rồi thêm `until`, `until + interval`, … cho đến khi tổng số lần reo đủ `maxRings`.
  - Chỉ giữ những lần reo trước `cutoff`.
- **Lần nhắc thứ N** tại thời điểm `now` là số lần reo trong chuỗi đã tới (`≤ now`). Khi N = `maxRings` thì đó là lần nhắc cuối.
- Khi đã đủ `maxRings` mà mẹ vẫn chưa xác nhận: không reo nữa. Cữ vẫn "Chưa uống" tới `cutoff` rồi thành "Bỏ lỡ", trừ khi mẹ bấm "Bỏ qua".
- **Uống trễ**: thuốc được ghi nhận lúc `takenAt ≥ start + interval`. Lịch sử hiện "Uống trễ 12:20" (đồng hồ, hổ phách) thay cho "Đã uống …".

## Màn hình

Màu, cỡ chữ, nút lấy theo bảng token đã có. Màu mới: đỏ cảnh báo `#9E2119` trên nền `#F9E0DD`; nền hộp sắp hết `#FBEBCF`, chữ `#7A4A00`; chấm báo trên tab `#C77700`; nền ô nhập số và nút +/− `#F1E9DE`.

### Hôm nay (giữ 2b, sửa theo v3)

- Góc trên bên phải có nút chữ **"Cài đặt"** dạng viên kính, mở Cài đặt. Tủ thuốc không còn nút Cài đặt.
- Thẻ nổi bật: **một ảnh** cao 200pt (thuốc chưa uống đầu tiên của cữ), rồi "Tiếp theo · N loại thuốc", tên cữ, trạng thái đầy đủ, nút "Uống ngay".
- Mỗi dòng trong bảng cữ dùng nhãn ngắn:

  | Trạng thái | Nhãn | Icon | Màu |
  | --- | --- | --- | --- |
  | Đã uống | "Đã uống 7:05" | tích | xanh |
  | Đến giờ | "Đến giờ" | chuông | accent |
  | Đang hoãn, hoặc đang nhắc lại | "Chưa uống" | đồng hồ | hổ phách |
  | Uống thiếu | "Uống 1 trên 2" | đồng hồ | hổ phách |
  | Bỏ qua | "Bỏ qua" | x | đỏ |
  | Bỏ lỡ | "Bỏ lỡ" | x | đỏ |
  | Chưa tới | giờ cữ | vòng tròn | xám |

- Thẻ sắp hết thuốc vẫn giữ trên Hôm nay (SRS). Có thêm chấm cam trên tab Tủ thuốc khi có thuốc sắp hết.
- Chạm dòng "Bỏ qua" thì mở hộp "Bấm nhầm, chưa bỏ qua", huỷ ghi nhận bỏ qua.

### Báo thức (giữ nguyên) và Reo lại (mới)

- Mở màn báo thức khi đang ở lần nhắc ≥ 2 thì hiện biến thể **Reo lại**:
  - Nhãn đỏ dạng viên: "Đã trễ M phút", với M là số phút từ giờ cữ tới lúc này.
  - Tiêu đề "Mẹ chưa uống thuốc cữ trưa".
  - Dòng "Nhắc lần N trên K".
  - Ảnh thuốc xếp lưới 2 cột (ảnh 150pt, tên, liều). Vẫn chạm để bỏ tích và vẫn có cảnh báo khoảng cách như màn báo thức.
  - Ở lần nhắc cuối, thêm dòng "Đây là lần nhắc cuối." và nút phụ đổi thành **"Bỏ qua cữ này"**. Các lần trước, nút phụ là "Nhắc lại sau 10 phút".
  - Nút chính giữ nguyên ("Đã uống cả N loại" / "Đã uống K loại đã chọn").
- Nút Dừng của hệ thống trên màn hình khoá vẫn là Hoãn, nhưng vẫn bị giới hạn bởi `maxRings`.

### Tủ thuốc (phẳng)

- Thanh trên có tiêu đề "Tủ thuốc", dòng phụ "N loại thuốc", và nút chữ **"+ Thêm thuốc"** ở góc phải.
- Mỗi thuốc một thẻ:
  - Ảnh 84pt, tên.
  - Lịch, ví dụ "Trưa 1 viên, tối 1 viên".
  - Tích xanh "Còn N viên".
  - Khi sắp hết: hộp hổ phách "Còn N viên, đủ khoảng D ngày" và nút chính **"Đã mua thêm"**. Nút này mở luồng đếm viên ở chế độ mua thêm, đếm xong thì cộng vào số viên.
- Chạm thẻ để mở **Chi tiết thuốc**, giữ như spec 2b: sửa tên, cữ và liều; cài đặt "Khi uống gần nhau"; 10 lần uống gần nhất; xoá thuốc.

### Thêm thuốc: 2 bước

- **Bước 1 trên 2.** Nút "‹ Tủ thuốc", tiêu đề "Thuốc mới".
  - Ảnh vừa chụp cao 320pt, góc dưới trái có nhãn "Đếm được N viên".
  - Thẻ trắng gồm:
    - "Tên thuốc": ô nhập, không bắt buộc.
    - "Số viên": "N viên", kèm nút − / + (64×56pt).
  - "Chụp thêm vỉ khác" cộng dồn ảnh mới vào số viên.
  - Công tắc "Thuốc gói 7 viên": bật lên thì nút +/− tính theo gói (×7).
  - Nút chính "Tiếp tục", nút phụ "Chụp lại".
  - Chưa có ảnh thì màn này trước tiên hỏi: "Chụp ảnh vỉ thuốc" / "Chọn ảnh có sẵn" / "Không chụp, nhập tay".
- **Bước 2 trên 2.** Nút "‹ Quay lại".
  - Ảnh 72pt kèm tên, dòng "Có N viên".
  - Câu hỏi "Uống vào cữ nào?".
  - Ba dòng Sáng / Trưa / Tối kèm giờ: ô tích 34pt, khi bật thì có − / + (48pt) và "K viên", từ 1 đến 6.
  - Dòng tóm tắt "Mỗi ngày X viên. N viên đủ khoảng Y ngày.", hoặc "Chưa chọn cữ nào.".
  - Nút chính **"Lưu thuốc"**, khoá khi chưa chọn cữ nào. Lưu xong quay về Tủ thuốc.
  - Ngày bắt đầu là hôm nay.

### Lịch sử (phẳng)

- Tiêu đề "Lịch sử", dòng phụ "7 ngày qua: uống đủ X trên Y cữ".
  - Y là số cữ đã kết thúc (đã uống, uống thiếu, bỏ qua, bỏ lỡ) trong 7 ngày tính tới hôm nay.
  - X là số cữ trong đó đã uống đủ.
- Mỗi ngày một nhóm, ngày mới nhất ở trên ("Hôm nay, 15 tháng 10", "Hôm qua, 14 tháng 10", "Thứ Ba, 13 tháng 10"), lùi tối đa 14 ngày.
- Mỗi dòng là một cữ, dùng nhãn ngắn như Hôm nay, cộng thêm "Uống trễ 12:20".
- Chạm dòng đã uống hoặc bỏ qua để mở hộp "Bấm nhầm".

### Cài đặt (mở từ Hôm nay)

- Nút "‹ Hôm nay", tiêu đề "Cài đặt".
- Nhóm "Giờ các cữ": Sáng, Trưa, Tối, mỗi dòng một ô giờ màu `#F1E9DE`.
- Nhóm "Khi chưa uống": "Nhắc lại sau" (5 / 10 / 15 phút) và "Nhắc tối đa" (2–5 lần).
- Nhóm "Sắp hết thuốc": "Báo khi còn đủ N ngày" (1–10).
- Không có công tắc báo cho con.
