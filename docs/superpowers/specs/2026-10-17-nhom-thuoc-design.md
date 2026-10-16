# Nhóm thuốc theo bệnh, lịch sử đợt dùng, chấm điểm, dùng lại

Ngày: 2026-10-17. Tài liệu này bổ sung [v3](2026-10-16-v3-giao-dien-con-lai.md) và thay quyết định "bỏ đơn khỏi giao diện" của v3. Tủ thuốc không còn là danh sách phẳng nữa mà gồm các **nhóm** do mẹ tự đặt tên. Những gì không nhắc tới thì giữ như v3.

## Vì sao

Mẹ hay có nhiều đợt thuốc chồng nhau (thuốc cảm, đau lưng, bao tử…), mỗi đợt một bịch thuốc riêng. Mẹ cần thấy thuốc được xếp theo bệnh. Khi khỏi hoặc phải ngưng, đợt đó cần được cất vào lịch sử kèm cảm nhận của mẹ, để lần sau bị lại mẹ tìm được "lần trước uống gì, có hợp không" và **dùng lại** mà không phải chụp lại từ đầu.

## Người dùng đã chốt

1. **Nhóm thuốc**: tên do mẹ tự đặt và sửa bất cứ lúc nào. Không có danh sách tên đặt sẵn.
2. **Tạo nhóm trước, thêm thuốc sau**: mẹ bấm "Tạo nhóm mới", nhập tên, rồi vào nhóm đó chụp từng thuốc bỏ vào. Luồng thêm thuốc giữ nguyên như hiện tại: mỗi thuốc tự chọn cữ và số viên.
3. **Mỗi nhóm có ngày tạo, ngày bắt đầu, ngày kết thúc.**
4. **Hai nút kết thúc trong mỗi nhóm**: **"Hết bệnh"** và **"Ngưng thuốc"**. Bấm nút nào thì nhóm cũng chuyển sang Lịch sử.
5. **Kết thúc tự động**: khi mọi thuốc trong nhóm đều hết viên mà mẹ chưa bấm nút nào, app tự đóng nhóm với lý do "Hết bệnh".
6. **Chấm điểm và ghi chú cho cả nhóm**: chấm trên thang 10, ghi chú tuỳ ý. Mẹ chấm khi nhóm kết thúc.
7. **Tìm và lọc lại** được các nhóm cũ trong Lịch sử.
8. **Dùng lại**: ở một nhóm trong Lịch sử, mẹ bấm "Dùng lại" và chọn một trong hai cách nhập:
   - **số ngày uống**, rồi chọn "2 liều/ngày" hoặc "3 liều/ngày";
   - **số liều**, rồi chọn "2 liều/ngày" hoặc "3 liều/ngày".

   App tự tính phần còn lại, và nhóm quay lại Tủ thuốc.

## Khái niệm

- **Nhóm** là đơn thuốc cũ (model `Prescription`) được đổi nghĩa: có tên, ngày tạo, và các thuốc bên trong. Mỗi thuốc thuộc đúng một nhóm.
- **Đợt dùng** là một lần nhóm được dùng, gồm:
  - ngày bắt đầu;
  - ngày kết thúc (trống nếu đang dùng);
  - lý do kết thúc: "Hết bệnh", "Ngưng thuốc", hoặc "Hết bệnh" tự động khi hết thuốc;
  - điểm (trống nếu chưa chấm) và ghi chú;
  - số liều dự định (chỉ có ở đợt tạo bằng "Dùng lại").

  Nhóm mới tạo có đợt đầu tiên. Mỗi lần "Dùng lại" thêm một đợt mới.
- Nhóm **đang dùng** là nhóm có đợt mới nhất chưa kết thúc. Chỉ thuốc của nhóm đang dùng mới được xếp lịch, đặt báo thức, hiện trên Hôm nay và được tính sắp hết.
- Báo thức và màn Hôm nay **vẫn gộp theo cữ** như hiện tại: mỗi cữ một báo thức cho mọi thuốc của mọi nhóm đang dùng. *(Claude quyết, giữ đúng SRS.)*

## Màn hình

Màu, cỡ chữ và nút theo bảng token của v3. Mọi nút đều có chữ.

### Tủ thuốc: danh sách nhóm đang dùng

- Thanh trên có tiêu đề "Tủ thuốc", dòng phụ "N nhóm thuốc", và nút chữ **"+ Tạo nhóm mới"** ở góc phải.
- Mỗi nhóm một thẻ:
  - tên nhóm (chữ lớn);
  - dòng "N loại thuốc · bắt đầu d tháng M";
  - hàng ảnh nhỏ của các thuốc;
  - dòng "Đủ đến ngày d tháng M" (ngày muộn nhất trong các thuốc).
- Nếu có thuốc sắp hết: hộp cam "Có thuốc sắp hết". Chấm cam trên tab Tủ thuốc giữ như cũ.
- Chưa có nhóm nào: chữ "Chưa có nhóm thuốc nào" và nút chính "Tạo nhóm mới".

### Tạo nhóm mới

- Một màn duy nhất với câu hỏi "Nhóm thuốc này tên gì?". Ô nhập lớn, gợi ý mờ "Ví dụ: Thuốc cảm".
- Dòng "Bắt đầu từ", mặc định hôm nay, đổi được.
- Nút chính "Tạo nhóm", khoá khi tên trống.
- Tạo xong thì vào thẳng **Chi tiết nhóm**, và luồng "Thêm thuốc" tự mở ngay để mẹ chụp thuốc đầu tiên.

### Chi tiết nhóm (đang dùng)

- Tên nhóm có nút chữ "Sửa tên".
- Dòng "Tạo ngày d/M/yyyy · Bắt đầu d/M/yyyy". Ngày bắt đầu sửa được.
- Danh sách thuốc dùng thẻ thuốc hiện có (ảnh, tên, lịch, "Còn N viên", hộp sắp hết với "Đã mua thêm"). Chạm thẻ mở **Chi tiết thuốc** như hiện tại.
- Nút **"+ Thêm thuốc"** mở luồng 2 bước hiện có; thuốc được lưu vào nhóm này.
- Cuối màn có hai nút lớn:
  - **"Hết bệnh"**: nút chính.
  - **"Ngưng thuốc"**: nút phụ.

  Bấm nút nào cũng hỏi lại một lần. Hộp xác nhận: "Mẹ đã khỏi bệnh, cất nhóm Thuốc cảm vào Lịch sử?" hoặc "Ngưng uống nhóm Thuốc cảm và cất vào Lịch sử?". Đồng ý thì mở màn **Chấm điểm**.

### Chấm điểm

- Tiêu đề "Nhóm Thuốc cảm có hiệu quả không?".
- Mười nút số lớn từ 1 đến 10, xếp 2 hàng × 5. Chọn một nút thì nút đó tô màu nhấn.
- Ô "Ghi chú (không bắt buộc)", nhiều dòng.
- Nút chính "Lưu". Nút phụ "Để sau": vẫn đóng nhóm nhưng chưa chấm.
- *(Claude quyết)* Thang điểm là 1–10.

### Thẻ mời chấm điểm trên Hôm nay

Khi một nhóm tự đóng vì hết thuốc, hoặc mẹ bấm "Để sau", màn Hôm nay hiện thẻ "Nhóm Thuốc cảm đã xong, mẹ chấm điểm nhé" với nút "Chấm điểm". Thẻ biến mất khi mẹ đã chấm, hoặc khi mẹ bấm "Bỏ qua" trên thẻ. *(Claude quyết)*

### Lịch sử

Phía trên có điều khiển phân đoạn **"Theo ngày" | "Nhóm đã dùng"**.

- **Theo ngày**: màn Lịch sử hiện tại, giữ nguyên. Các ngày đã qua vẫn hiện cả thuốc của nhóm đã kết thúc, trong khoảng ngày nhóm còn dùng.
- **Nhóm đã dùng**:
  - Ô tìm kiếm "Tìm theo tên hoặc ghi chú".
  - Hàng nút lọc: "Tất cả", "Hết bệnh", "Ngưng thuốc".
  - Danh sách xếp theo ngày kết thúc, mới nhất ở trên. Mỗi thẻ gồm:
    - tên nhóm;
    - dòng "d/M/yyyy – d/M/yyyy" (đợt gần nhất);
    - nhãn lý do: "Hết bệnh" màu xanh hoặc "Ngưng thuốc" màu đỏ;
    - điểm ("8/10") hoặc "Chưa chấm";
    - một dòng ghi chú (cắt bớt nếu dài).
- **Chi tiết nhóm đã dùng**:
  - Tên nhóm và ngày tạo.
  - Danh sách **các đợt**, mới nhất ở trên. Mỗi đợt có ngày bắt đầu và kết thúc, lý do, điểm, ghi chú. Đợt chưa chấm có nút "Chấm điểm"; điểm và ghi chú sửa được.
  - Các thuốc của nhóm (ảnh, tên, lịch lần trước). Chỉ để xem.
  - Nút chính **"Dùng lại"**.

### Dùng lại

- Bước 1 hỏi "Uống lại bao lâu?":
  - lựa chọn "Theo số ngày" hoặc "Theo số liều";
  - ô số có nút −/+;
  - lựa chọn **"2 liều/ngày"** hoặc **"3 liều/ngày"**.
- App tính và hiện tóm tắt, ví dụ: "10 liều, uống đến hết ngày 21/10. Cần: Paracetamol 10 viên, Vitamin C 10 viên."
  - 2 liều/ngày là cữ Sáng + Tối; 3 liều/ngày là Sáng + Trưa + Tối, theo giờ cữ trong Cài đặt. *(Claude quyết)*
  - Mỗi thuốc giữ số viên mỗi liều như lần trước. Nếu lần trước các cữ có số viên khác nhau thì lấy số lớn nhất. *(Claude quyết)*
  - Nhập theo số ngày: số liều = số ngày × số liều mỗi ngày. Nhập theo số liều: số ngày = số liều ÷ số liều mỗi ngày, làm tròn lên; ngày cuối có thể uống ít cữ hơn.
- Nút chính "Bắt đầu dùng lại". Bấm vào thì:
  - mỗi thuốc được đặt lịch mới (cữ theo 2 hoặc 3 liều/ngày) và **số viên còn = đúng số viên cần cho đợt mới**, coi như mẹ đã mua đủ;
  - thêm một đợt mới bắt đầu hôm nay, nhóm quay lại Tủ thuốc.
- Đợt kết thúc khi uống đủ số liều, vì số viên cũng hết đúng lúc đó, và áp dụng quy tắc tự đóng "Hết bệnh". Mẹ vẫn bấm "Hết bệnh" hoặc "Ngưng thuốc" sớm hơn được, và "Đã mua thêm" vẫn kéo dài đợt như cũ.

## Dữ liệu và tương thích

- Dữ liệu hiện có (đơn mặc định "Tủ thuốc" chứa mọi thuốc) trở thành **một nhóm đang dùng** tên "Tủ thuốc". Mẹ đổi tên được. Ngày bắt đầu của đợt đầu lấy ngày `startDate` của đơn.
- Thuốc của nhóm đã kết thúc vẫn được lưu kèm ảnh, nhưng không xếp lịch và không đặt báo thức.
- Các lần uống cũ không bị xoá. Vì "Dùng lại" tạo bản sao mới của thuốc (mục "Quy tắc thời gian"), mỗi bản sao có ID riêng, nên "Còn N viên" của đợt mới bắt đầu sạch, không lẫn các lần uống của đợt trước.
- Có thay đổi cấu trúc SwiftData, nên cần lộ trình chuyển đổi dữ liệu (VersionedSchema) hoặc ghi rõ là phải xoá app trên simulator.
  - Đã kiểm ngày 17/10/2026: cài bản nhánh này đè lên bản `main` (123f5e4, đã chạy `-seedDemo`) trên simulator, không xoá app — SwiftData tự chuyển đổi nhẹ, không lỗi, Tủ thuốc có đúng một nhóm "Tủ thuốc" đủ 4 thuốc và báo thức vẫn được đặt (24), nên không cần VersionedSchema.

## Quy tắc thời gian (Claude quyết, sau khi người đọc độc lập soát)

- **Mỗi đợt giữ lịch riêng của nó.** "Dùng lại" không sửa thuốc cũ. Thay vào đó, app tạo **bản sao mới của từng thuốc** (cùng ảnh, cùng tên) gắn vào đợt mới, với lịch và số viên mới. Thuốc của đợt cũ giữ nguyên, nên Lịch sử theo ngày của đợt cũ vẫn đúng và "lịch lần trước" vẫn còn để đọc.
- **Ngày bắt đầu** của một đợt chỉ chọn được từ hôm nay trở đi.
  - Nếu là ngày sau: nhóm hiện trong Tủ thuốc nhưng chưa có cữ nào, chưa reo, cho tới ngày đó.
  - Ngày bắt đầu chỉ sửa được khi đợt chưa có lần uống nào. Thuốc thêm vào sau thì bắt đầu từ ngày muộn hơn trong hai ngày: ngày thêm và ngày bắt đầu của đợt.
- **Bắt đầu từ cữ kế tiếp.** Thuốc mới thêm và đợt dùng lại đều chỉ tính từ cữ chưa tới giờ đầu tiên. Ví dụ bấm "Dùng lại" lúc 15:00 thì đợt bắt đầu từ cữ Tối. Các cữ đã qua trong ngày không bị tính là "Bỏ lỡ". Cách này cần sửa phần lõi để lịch bắt đầu từ một cữ cụ thể, không chỉ từ một ngày.
- **Liều bỏ lỡ làm đợt kéo dài.** Đợt dùng lại kết thúc khi đã uống đủ số liều (lúc đó số viên cũng hết). Ngày "uống đến hết ngày …" chỉ là dự tính, bỏ lỡ một liều thì lùi ra sau.
- **Ngày kết thúc:**
  - Mẹ bấm nút: ngày kết thúc là ngày bấm. Các cữ sau lúc bấm trong ngày đó không còn hiện.
  - Tự đóng: ngày kết thúc là ngày uống liều cuối cùng. Nếu chưa uống liều nào thì là ngày hết phủ thuốc. Ngày kết thúc được tính là một ngày trong đợt.

## Không làm

- Không có tên nhóm đặt sẵn, không gợi ý bệnh, không đưa lời khuyên y tế.
- Không cho một thuốc thuộc nhiều nhóm.
- Không đồng bộ, không chia sẻ, không báo cho con.
- Không xoá nhóm khỏi Lịch sử ở bản này. *(Claude quyết, YAGNI.)*

## Để lại cho người làm

- Cách mô hình hoá đợt dùng (model riêng, hoặc thêm trường vào `Prescription`), miễn đủ các trường ở trên.
- Tự đóng nhóm vào lúc nào: khi app mở hoặc khi dữ liệu thay đổi, dựa trên việc mọi thuốc trong nhóm không còn liều nào được phủ và không còn cữ đang mở.
- Cách lọc thuốc của nhóm đã kết thúc khỏi snapshot dùng cho báo thức và Hôm nay, và cách đưa chúng vào Lịch sử theo ngày.
- Bố cục chi tiết, miễn theo token v3 và đúng các câu chữ ở trên.
