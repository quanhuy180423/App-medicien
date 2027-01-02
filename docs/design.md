# Thiết kế: Tài khoản (Sign in with Apple) và đồng bộ, phần giao diện iOS

Phạm vi: chỉ AC [SIM] có phần giao diện. GĐ1 = AC-17..30, 35, 40, 52, 53. GĐ2 = AC-36, 39, 44, 45 (cộng AC-31..34, 37, 38, 43, 50, 55 là hành vi, không có màn mới). AC-26, 41, 53 là hành vi/cấu hình, không có màn mới. Bỏ AC [API]. Mỗi phần dưới đây gắn nhãn [GĐ1] hoặc [GĐ2]; Dev làm hết GĐ1 trước, GĐ2 chỉ bắt đầu khi GĐ1 qua. Phong cách giữ nguyên `Medicine/UI/Theme.swift`: nền `Color.bg`, thẻ `Card` bo 24, nút `BigButton` cao 68, chữ `.title2/.title3` đậm, không nút chỉ có biểu tượng, mọi thông báo có biểu tượng + chữ (không chỉ dựa vào màu).

## Luồng
1. [GĐ1] Mở app, chưa đăng nhập → thấy Màn đăng nhập (che toàn màn, không thấy tab) (AC-17).
2. [GĐ1] Màn đăng nhập → bấm "Đăng nhập bằng Apple" → hộp thoại Apple → xong → Màn đăng nhập biến mất, RootView ở tab "Hôm nay" (AC-18). Mở lại sau khi vuốt tắt, hoặc lúc ngoại tuyến → vào thẳng RootView (AC-19, AC-20).
3. [GĐ1] Màn đăng nhập → huỷ hộp thoại Apple → ở lại, không báo lỗi (AC-24). Apple báo lỗi → ở lại + dòng lỗi tiếng Việt (AC-24).
4. [GĐ1] Apple xong nhưng backend không liên lạc được → vào RootView; mở lại app vẫn vào RootView; Cài đặt > Tài khoản hiện "Chưa đăng nhập được máy chủ. Dữ liệu vẫn an toàn trên máy" + nút "Đăng nhập lại" → bấm → hộp thoại Apple → xong thì dòng đổi thành "Đã đăng nhập" (AC-25, AC-29).
5. [GĐ1] Màn đăng nhập → Apple ID khác tài khoản đã gắn → hộp thông báo "Máy này đang dùng Apple ID khác..." với hai nút (AC-40):
   - "Đóng" → ở lại Màn đăng nhập; chưa lưu cờ nào, nên thoát hẳn rồi mở lại vẫn là Màn đăng nhập (AC-52).
   - "Dùng tiếp trên máy này" → lưu cờ chế độ; RootView không có phiên; Cài đặt hiện "Chưa đăng nhập" + nút "Đăng nhập lại", không có "Đăng xuất". Thoát hẳn rồi mở lại vẫn vào RootView ở chế độ này (AC-52).
   - Từ chế độ này, "Đăng nhập lại" bằng Apple ID khác → hộp "Apple ID khác" hiện lại, vẫn ở chế độ này; bằng Apple ID của A → "Đã đăng nhập", thoát chế độ, có "Đăng xuất" (AC-40, AC-52).
6. [GĐ1] Hôm nay > Cài đặt > Tài khoản > "Đăng xuất" → hộp xác nhận → "Giữ lại" (ở lại, vẫn đăng nhập) hoặc "Đăng xuất" → Màn đăng nhập (AC-21, AC-22, AC-23).
7. [GĐ1] Chưa đăng nhập, bấm báo thức đang reo để mở app → DoseAlarmView hiện trước → đóng (nút Xong/Đã uống/Hoãn như cũ) → Màn đăng nhập (AC-28).
8. [GĐ1] Phiên hết hạn → vẫn vào RootView; chỉ Cài đặt hiện "Cần đăng nhập lại để đồng bộ" + "Đăng nhập lại" → Apple → "Đã đăng nhập", không qua Màn đăng nhập (AC-30).
9. [GĐ2] Cài đặt > "Đồng bộ ngay" (hoặc "Đăng nhập lại" nếu chưa có phiên hợp lệ) → trạng thái đồng bộ cập nhật tại chỗ (AC-44).
10. [GĐ2] Hai máy đồng bộ ra hai bản ghi uống cùng cữ → tab Hôm nay hiện biểu ngữ "... Có thể đã uống trùng." → "Đã hiểu" ẩn biểu ngữ (AC-36).
11. [GĐ2] Hai máy cùng "Dùng lại" một nhóm → Tủ thuốc hiện "Nhóm có 2 đợt đang dùng cùng lúc" → người dùng kết thúc một đợt (luồng sẵn có trong chi tiết nhóm) → cảnh báo biến mất (AC-39).

## Chế độ tài khoản trên máy [GĐ1] (AC-19, 20, 25, 29, 30, 52)
Dev lưu cục bộ một giá trị chế độ (không cần màn riêng) để cổng, Cài đặt và nút hiểu cùng một nguồn. "Gắn Apple ID" = đã lưu Apple `sub` (giữ sau Đăng xuất, AC-40).

| Chế độ | Khi nào | Cổng | Cài đặt: dòng trạng thái | Nút hành động | "Đăng xuất" |
|---|---|---|---|---|---|
| `chưaĐăngNhập` | cài mới, hoặc vừa Đăng xuất | hiện LoginView | (không vào được Cài đặt) | | |
| `đãĐăngNhập` | có token phiên, chưa hết hạn (so `expiresAt` lưu lúc đăng nhập với `now`) | vào RootView | "Đã đăng nhập" | (GĐ1: không có; GĐ2: "Đồng bộ ngay") | có |
| `hếtHạn` | có token nhưng quá hạn | vào RootView | "Cần đăng nhập lại để đồng bộ" | "Đăng nhập lại" | có |
| `khôngCóMáyChủ` | Apple xong nhưng backend không liên lạc được, chưa có token (AC-25) | vào RootView, kể cả sau khi mở lại | "Chưa đăng nhập được máy chủ. Dữ liệu vẫn an toàn trên máy" | "Đăng nhập lại" | có |
| `dùngTrênMáyNày` | bấm "Dùng tiếp trên máy này" (AC-52) | vào RootView, kể cả sau khi mở lại (cờ lưu trên máy, đã chốt Q-19, AC-52) | "Chưa đăng nhập" | "Đăng nhập lại" | KHÔNG |

- Đăng nhập thành công (kể cả bằng "Đăng nhập lại") → `đãĐăngNhập`. Đăng xuất → `chưaĐăngNhập` (xoá token và cờ chế độ, giữ `sub` gắn máy, giữ dữ liệu).
- Đã chốt (Q-19, AC-29, AC-52): "Đăng xuất" chỉ ẩn ở `dùngTrênMáyNày`; hiện ở mọi chế độ khác khi máy gắn Apple ID (kể cả `khôngCóMáyChủ`, `hếtHạn`, chưa có token).
- Cờ `dùngTrênMáyNày` lưu qua lần mở app, được xoá khi đăng nhập thành công bằng Apple ID của A. "Đóng" ở hộp AC-40 không lưu cờ nào.
- [GĐ3] Bảng chế độ giữ nguyên nhưng "gắn Apple ID" nay là "gắn cặp (nhà cung cấp, định danh)" (Apple/Google/Email, AC-80). "Đăng nhập lại" chạy đúng cách đã gắn (Apple: hộp thoại Apple; Google: hộp thoại Google; Email: màn nhập email, AC-81). Chế độ `khôngCóMáyChủ` chỉ xảy ra với Apple/Google (Email không vào app khi chưa xác nhận mã, AC-76). Hộp thông báo khi khác cặp: xem mục "[GĐ3] Hộp Tài khoản khác".

## Màn hình

### Cổng đăng nhập (khung chứa, không có giao diện riêng) [GĐ1] (AC-17, AC-19, AC-20, AC-26, AC-28)
- Mới: `AppEntry` bao ngoài `RootView`. `AppRouter` chuyển lên `AppEntry` (hiện nằm trong RootView) để cổng đọc được `router.presentedDose`.
- Cấu trúc: `ZStack { RootView(); if mode == .chưaĐăngNhập { LoginView } }`. LoginView là lớp phủ đặc (nền `Color.bg`, ignoresSafeArea), không dùng `fullScreenCover`. DoseAlarmView nằm ở cửa sổ riêng (xem dưới) nên phủ lên cả lớp phủ này.
- RootView vẫn dựng sẵn bên dưới khi chưa đăng nhập (để `onChange(scenePhase)` vẫn tìm báo thức đang reo, đặt lại báo thức, AC-26/27/28) nhưng bị `.accessibilityHidden(true)` và `.allowsHitTesting(false)` để VoiceOver và chạm không lọt xuống tab. `-seedDemo` và `refreshReminders()` không phụ thuộc đăng nhập (AC-26).
- Chế độ đọc đồng bộ từ Keychain/lưu trữ cục bộ lúc khởi tạo, để người đã vào app không thấy màn đăng nhập nháy lên (AC-19, AC-20, AC-30). Không gọi mạng lúc mở app. Hết hạn token không đẩy người dùng về LoginView (AC-30).
- [T-27] Màn uống: `AlarmWindowAnchor` (UI/Dose/AlarmWindow.swift) hiện DoseAlarmView trong một `UIWindow` riêng trên cùng `UIWindowScene`, `windowLevel` trên `.alert`, điều khiển bằng `router.presentedDose` (nguồn sự thật duy nhất). Không phải `fullScreenCover`, nên sheet, cover và hộp thoại đang mở không bị đóng và giữ nguyên phần đã gõ. Khi mở: hạ bàn phím, VoiceOver chỉ thấy màn uống; khi đóng: bỏ cửa sổ, trả key window.
- AC-28: LoginView vẫn nằm dưới, DoseAlarmView phủ lên trên; đóng màn uống thì thấy lại màn đăng nhập.

### Màn đăng nhập `LoginView` [GĐ1] (AC-17, AC-18, AC-24, AC-35, AC-40, AC-52, AC-53)
- Bố cục: `ScrollView` (để Dynamic Type lớn nhất vẫn cuộn được), một cột canh giữa theo chiều dọc khi đủ chỗ, lề 16. Từ trên xuống: biểu tượng app cỡ 120, bo góc như trên màn hình chính (ảnh `AppMark`; trang trí, ẩn khỏi VoiceOver) → tiêu đề → đoạn mô tả → (dòng lỗi, nếu có) → nút đăng nhập.
- Thành phần:
  - Nút: mới, kiểu `BigButton` nhưng nền đen (`Color.ink`), chữ trắng, kèm `apple.logo`, cao tối thiểu 68, chữ `.title2.weight(.bold)`, tự xuống dòng khi chữ lớn. Làm tay (không dùng `SignInWithAppleButton`) vì nút hệ thống không co theo Dynamic Type; vẫn theo kiểu Apple (nền đen, logo + chữ). Rủi ro nhỏ: App Review có thể đòi dùng nút hệ thống, khi đó đổi sang `SignInWithAppleButton` cao 68.
  - Dòng lỗi: `Label` biểu tượng + chữ, không cần thẻ.
  - Hộp thông báo Apple ID khác: `.alert` (xem mục riêng dưới).
- Chữ hiển thị:
  - Tiêu đề: "Nhắc uống thuốc"
  - Mô tả: "Đăng nhập bằng Apple để thuốc và lịch sử uống của bạn được lưu và đồng bộ giữa các máy." ([GĐ3] đổi thành "Đăng nhập để thuốc và lịch sử uống của bạn được lưu và đồng bộ giữa các máy.", vì có ba cách; mục "[GĐ3] Màn chọn cách đăng nhập")
  - Nút: "Đăng nhập bằng Apple"
  - Đang xử lý (nút bị khoá, mờ 40% như `PressedAccentStyle`, kèm `ProgressView` trước chữ): "Đang đăng nhập..."
- Huỷ hộp thoại Apple (AC-24): quay về trạng thái ban đầu, không có dòng lỗi, nút bấm lại được.
- Apple báo lỗi (AC-24): hiện trên nút một dòng `Label(..., systemImage: "exclamationmark.triangle.fill")`, chữ `.title3.weight(.bold)`, màu `Color.danger`: "Chưa đăng nhập được. Hãy kiểm tra tài khoản Apple trên máy rồi thử lại." Nút vẫn bấm lại được.
- Apple đăng nhập xong nhưng backend không liên lạc được: KHÔNG hiện lỗi ở đây, vào RootView luôn ở chế độ `khôngCóMáyChủ` (AC-25).
- Apple ID khác: hiện hộp thông báo, không hiện dòng lỗi (AC-40, mục dưới).
- Dòng lỗi chỉ một cái tại một thời điểm; thay thế cái cũ khi bấm nút lại.
- Đăng nhập thử Debug (AC-53): không có giao diện riêng, không biểu ngữ "Debug" (để bản Release không chứa chuỗi liên quan). Khi chạy Debug với `-fakeAppleSub <tên>`, bấm "Đăng nhập bằng Apple" bỏ qua hộp thoại Apple và đi tiếp luồng nonce/token như thật (vẫn phải bấm nút, không tự đăng nhập lúc mở app, để AC-17 và AC-40 kiểm được). Tham số thiếu giá trị, rỗng hoặc chỉ khoảng trắng thì bỏ qua, hiện hộp thoại Apple thật; mọi giá trị không rỗng khác dùng nguyên văn làm `sub` (đã chốt Q-19). Bản Release bỏ qua tham số, luôn hiện hộp thoại Apple thật.
- [GĐ3] LoginView trở thành màn chọn cách đăng nhập có ba nút (Apple, Google, Email) và hai bước con (nhập email, nhập mã); nút Apple, dòng lỗi Apple và đăng nhập thử Apple giữ nguyên như trên. Chi tiết ở mục "[GĐ3] Màn chọn cách đăng nhập".

### Hộp thông báo "Apple ID khác" [GĐ1] (AC-40, AC-52, AC-35)
- Dùng `.alert` hiện trên LoginView (hoặc trên Cài đặt khi bấm "Đăng nhập lại" ở chế độ `khôngCóMáyChủ`/`hếtHạn`/`dùngTrênMáyNày` mà chọn Apple ID khác). Không dùng `confirmationDialog` (lý do như hộp đăng xuất).
- Chữ hiển thị:
  - Tiêu đề: "Apple ID khác"
  - Nội dung (đúng chữ AC-40): "Máy này đang dùng Apple ID khác. Hãy đăng nhập bằng Apple ID đã dùng trước đó. Dữ liệu trên máy vẫn còn nguyên."
  - Nút (theo thứ tự): "Đóng" (role `.cancel`, nút an toàn, là nút mặc định), "Dùng tiếp trên máy này" (role mặc định, không `.destructive` vì không mất dữ liệu).
- "Đóng": đóng hộp, ở lại màn đang đứng (LoginView), không đổi chế độ, nút "Đăng nhập bằng Apple" bấm lại được (AC-52).
- "Dùng tiếp trên máy này": đặt chế độ `dùngTrênMáyNày`, lớp phủ biến mất, vào RootView ở tab "Hôm nay" (AC-52). Dữ liệu và báo thức không đổi. Nếu hộp đang hiện ở Cài đặt (đã trong app), nút này chỉ đóng hộp và đặt chế độ `dùngTrênMáyNày`.
- Tiêu đề "Apple ID khác" là bắt buộc (đã chốt Q-19, AC-40).
- Không gửi gì lên server, không tạo tài khoản B, không lưu `sub` của B, không xoá dữ liệu (AC-40). Không có tính năng xoá dữ liệu hay đổi tài khoản trong app (AC-52).
- Sau đó đăng nhập bằng Apple ID của A (qua "Đăng nhập lại") thì bình thường, chế độ về `đãĐăngNhập` (AC-40).
- [GĐ3] Hộp này CHỈ dùng khi máy gắn Apple và người dùng đăng nhập bằng Apple ID khác (AC-80a), chữ giữ nguyên. Mọi cặp khác dùng hộp "Tài khoản khác" (mục "[GĐ3] Hộp Tài khoản khác"); hai hộp cùng hai nút, cùng hành vi.

### Cài đặt: mục "Tài khoản và đồng bộ" (AC-21, AC-22, AC-25, AC-29, AC-30, AC-35, AC-44, AC-45, AC-52)
- Bố cục: thêm một `group("Tài khoản và đồng bộ")` ở ĐẦU cột trong `Medicine/UI/Settings/SettingsView.swift` (trước "Giờ các cữ") để tình trạng cần đăng nhập/đồng bộ không bị chôn dưới cuối. Bên trong một `Card`, từ trên xuống, cách nhau 12:
  1. [GĐ1] Dòng tài khoản.
  2. [GĐ1] Dòng trạng thái phiên (đúng một dòng, theo bảng chế độ).
  3. [GĐ2] Dòng trạng thái đồng bộ (chỉ khi chế độ `đãĐăngNhập`).
  4. Nút hành động: [GĐ1] "Đăng nhập lại" khi không có phiên còn hạn; [GĐ2] "Đồng bộ ngay" khi `đãĐăngNhập`. Đây là MỘT nút duy nhất ở cùng một vị trí, đổi chữ và hành động theo chế độ (AC-44); không bao giờ hiện hai nút cùng lúc. GĐ1 ở chế độ `đãĐăngNhập` không có nút này.
  5. Đường kẻ `Color.divider` (chỉ khi có "Đăng xuất").
  6. [GĐ1] Nút "Đăng xuất" (ẩn ở `dùngTrênMáyNày`).
- Thành phần: tái dùng `group(_:content:)` và `Card` trong SettingsView; nút hành động dùng `BigButton`; "Đăng xuất" làm nút capsule nền `Color.field`, chữ `Color.danger` `.title2.weight(.semibold)`, cao tối thiểu 56, rộng hết thẻ (kiểu `stepButton` nhưng `maxWidth: .infinity`).
- Dòng tài khoản [GĐ1]: `Label("Tài khoản Apple ····XXXX", systemImage: "person.crop.circle.fill")`, `.title3.weight(.semibold)`; XXXX = 4 ký tự cuối của Apple `sub` đã gắn máy; nếu `sub` ngắn hơn 4 ký tự thì hiện toàn bộ `sub` sau "····" (đã chốt Q-19, AC-29). Không hiện email hay tên (không lưu). Dấu "····" là bốn dấu chấm giữa (U+00B7).
  - [GĐ3] Dòng này theo nhà cung cấp đã gắn: "Tài khoản Google ····XXXX", "Tài khoản Email h····@gmail.com" (AC-82); chi tiết ở mục "[GĐ3] Cài đặt: tài khoản theo nhà cung cấp".
- Dòng trạng thái phiên [GĐ1] (mỗi dòng là một `Label` biểu tượng + chữ, `.title3.weight(.bold)`, theo kiểu `StatusLabel`; đúng một dòng):
  - `đãĐăngNhập`: `checkmark.circle`, `Color.okGreen`: "Đã đăng nhập".
  - `khôngCóMáyChủ` (AC-25): `exclamationmark.triangle.fill`, `Color.waitAmber` (không đỏ, dữ liệu không mất): "Chưa đăng nhập được máy chủ. Dữ liệu vẫn an toàn trên máy".
  - `hếtHạn` (AC-30): `lock.fill`, `Color.waitAmber`: "Cần đăng nhập lại để đồng bộ". Chỉ hiện trong khối này, không hiện ở tab khác.
  - `dùngTrênMáyNày` (AC-52): `person.crop.circle.badge.questionmark` (hoặc `lock.open`), `Color.ink2`: "Chưa đăng nhập".
- Nút "Đăng nhập lại" [GĐ1]: `BigButton`, chữ "Đăng nhập lại". Bấm → hộp thoại Apple (hoặc đăng nhập thử Debug) → thành công thì dòng đổi thành "Đã đăng nhập", không qua LoginView (AC-25, AC-30); huỷ thì ở nguyên trạng thái, không báo lỗi; backend vẫn chưa liên lạc được thì ở `khôngCóMáyChủ`; Apple ID khác thì hiện hộp thông báo ở trên. Đang chạy: nút khoá mờ 40%, "Đang đăng nhập...".
  - [GĐ3] Nút này chạy đúng cách đã gắn (Apple như trên; Google: hộp thoại Google; Email: mở màn nhập email dạng `.sheet`, xem mục "[GĐ3] Cài đặt: tài khoản theo nhà cung cấp"). Dòng lỗi dưới nút theo nhà cung cấp.
- Trạng thái đồng bộ [GĐ2] (thêm dưới dòng "Đã đăng nhập", cùng kiểu `Label`; đúng một dòng, AC-44):
  - Đã đồng bộ: `checkmark.circle`, `Color.okGreen`: "Đã đồng bộ lúc HH:mm" (dùng `hmm(date)`, ví dụ "Đã đồng bộ lúc 8:05").
  - Chờ đồng bộ: `clock`, `Color.waitAmber`: "Chờ đồng bộ (N thay đổi)", N = số thay đổi trong hàng đợi, ví dụ "Chờ đồng bộ (1 thay đổi)" (AC-31).
  - Chưa đồng bộ được (backend 5xx/Mongo dừng, AC-32): `exclamationmark.triangle.fill`, `Color.waitAmber`: "Chưa đồng bộ được. Dữ liệu vẫn an toàn trên máy".
  - Đang đồng bộ (trạng thái thoáng qua, để nút không bị bấm đúp): `ProgressView` + "Đang đồng bộ...", nút "Đồng bộ ngay" khoá (mờ 40%).
  - Nút ở cả ba trạng thái trên: "Đồng bộ ngay". Ở `khôngCóMáyChủ`/`hếtHạn` nút này là "Đăng nhập lại" (chạy Apple rồi đồng bộ), không có dòng đồng bộ (AC-44).
- Mỗi lần bấm xong, trạng thái cập nhật tại chỗ; không dùng cửa sổ báo.
- Nút "Đăng xuất" và các nút khác không bị khoá khi ngoại tuyến.

### Hộp xác nhận đăng xuất [GĐ1] (AC-21, AC-22, AC-23, AC-35)
- Dùng `.alert` (không dùng `confirmationDialog`): theo ghi chú ở `Medicine/UI/Cabinet/GroupDetailView.swift`, iOS 26 hiện `confirmationDialog` dạng popover không có nút huỷ nhìn thấy.
- Chữ hiển thị:
  - Tiêu đề: "Đăng xuất?"
  - Nội dung: "Thuốc và lịch sử vẫn còn trên máy này, báo thức vẫn reo. Bạn cần đăng nhập lại để dùng app và đồng bộ."
  - [GĐ2] khi N > 0 thay đổi chưa đồng bộ, thêm đầu nội dung: "Còn N thay đổi chưa đồng bộ. " (GĐ1 không có hàng đợi nên luôn dùng câu trên).
  - Nút (theo thứ tự): "Giữ lại" (role `.cancel`), "Đăng xuất" (role `.destructive`).
- "Giữ lại": đóng hộp, vẫn đăng nhập, không đổi gì (AC-21).
- "Đăng xuất": xoá token phiên cục bộ, lớp phủ LoginView hiện (AC-22). Nếu có mạng thì gọi đăng xuất phía server; ngoại tuyến thì vẫn xong như thường, không báo lỗi, không thử lại (AC-22). Không xoá dữ liệu cục bộ, không xoá hàng đợi (AC-23, AC-43).

### Biểu ngữ "có thể đã uống trùng" ở tab Hôm nay [GĐ2] (AC-36, AC-45)
- Vị trí: trong `VStack` của `TodayView.content`, ĐẦU danh sách, trước `alarmPermissionCard` và các thẻ chấm điểm (nguy cơ uống trùng quan trọng nhất). Một thẻ cho mỗi cặp (thuốc, cữ) của ngày hôm nay có từ 2 bản ghi `IntakeRecord` khác id mà chưa bấm "Đã hiểu" trên máy này; sắp xếp mới nhất trước. Chỉ xét bản ghi của ngày hôm nay; ngày cũ không hiện biểu ngữ (chỉ thấy ở Lịch sử) (đã chốt Q-19, AC-36).
- Thành phần: `Card` với nền `Color.dangerBg` (thêm tham số nền, xem "Thành phần chung"); nút `BigButton`.
- Chữ hiển thị (mỗi thẻ), một câu liền trong một `Label(..., systemImage: "exclamationmark.triangle.fill")`, `.title3.weight(.bold)`, `Color.danger`:
  - "{Tên thuốc} cữ {Sáng|Trưa|Tối}: đã ghi uống lúc HH:mm và HH:mm. Có thể đã uống trùng." Giờ 24 giờ, hai chữ số (ví dụ "Paracetamol cữ Sáng: đã ghi uống lúc 07:58 và 08:03. Có thể đã uống trùng."), mỗi bản ghi một giờ, sắp theo thứ tự tăng. Không dùng `hmm()` (hmm bỏ số 0 đầu) mà định dạng riêng `HH:mm`.
  - Từ 3 bản ghi: ngăn bằng ", " và " và " trước giờ cuối, tăng dần, liệt kê đủ: "{Tên thuốc} cữ {Sáng|Trưa|Tối}: đã ghi uống lúc 07:05, 07:10 và 07:20. Có thể đã uống trùng." (đã chốt Q-19, AC-36).
  - Nút: "Đã hiểu"
- "Đã hiểu" chỉ ẩn thẻ của cặp (thuốc, cữ) đó trên máy này, không xoá bản ghi nào; trạng thái ẩn lưu qua lần mở lại. Ghi kèm số bản ghi lúc bấm; nếu sau đó số bản ghi cùng thuốc + cữ tăng thì thẻ hiện lại và liệt kê đủ các giờ (AC-36; việc của Dev).
- Lưu ý cho Dev/PM: tab Lịch sử phải hiển thị được hai bản ghi cùng thuốc + cữ (AC-36 "đủ hai bản ghi"); cần Dev kiểm `HistoryView`/`DoseTable` hiện có có gộp hay bỏ bản ghi thứ hai không. Thiết kế này không đổi giao diện Lịch sử.
- Bỏ so với bản trước: tiêu đề riêng "Có thể đã uống trùng" và dòng "Đừng uống thêm..." (không có trong AC-36, câu AC đã nói "Có thể đã uống trùng.").

### Cảnh báo "Nhóm có 2 đợt đang dùng cùng lúc" ở Tủ thuốc [GĐ2] (AC-39, AC-45)
- Thẻ nhóm trong `CabinetView.groupCard`: thêm một hộp ở cuối thẻ, ngay trên hộp "Có thuốc sắp hết" nếu cả hai cùng có, cùng kiểu hộp đó (nền `Color.lowBg`, bo 18, padding 14, chữ `.title3.weight(.bold)` `Color.lowInk`, biểu tượng `exclamationmark.triangle.fill`).
  - Dòng 1 (đúng chữ AC-39): "Nhóm có 2 đợt đang dùng cùng lúc"
  - Dòng 2, `.title3` `Color.lowInk`: "Hãy kết thúc một đợt để khỏi uống trùng."
- Chi tiết nhóm (`GroupDetailView`): lặp lại hộp này ở đầu màn, vì kết thúc đợt làm ở đây. Thêm dòng 3: "Đợt bắt đầu ngày {dayText} và ngày {dayText}." (ví dụ "Đợt bắt đầu ngày 10 tháng 10 và ngày 12 tháng 10.").
- Hộp biến mất ngay khi chỉ còn một đợt mở, ở cả hai máy sau đồng bộ. Không thêm chấm báo trên tab Tủ thuốc (ngoài AC).
- Luồng kết thúc đợt dùng lại hộp thoại "Cất vào Lịch sử"/"Ngưng thuốc" sẵn có, không đổi chữ. Lưu ý Dev/PM: luồng hiện tại kết thúc `group.currentCourse`; khi có hai đợt mở người dùng không chọn được đợt nào bị kết thúc. Thiết kế chấp nhận cách này (đủ AC-39: kết thúc một đợt thì cảnh báo mất); nếu muốn chọn đợt thì cần thêm bước ngoài yêu cầu.

### Hành vi sau đồng bộ, không có màn mới [GĐ2] (AC-37, AC-38, AC-50, AC-55)
- Sau mỗi lần kéo, Hôm nay/Tủ thuốc/Lịch sử đọc lại SwiftData và báo thức đặt lại (đã có `refreshReminders()`); cữ có bản "Đã uống" hiện "Đã uống", không hiện "Hoãn" (AC-37, AC-50, dùng sẵn logic `status`).
- Máy kia xoá nhóm (AC-55) thì màn chi tiết nhóm đang mở của nhóm đó phải tự đóng về Tủ thuốc, không văng.
- AC-55: bản ghi liều của thuốc đã xoá (ví dụ máy ngoại tuyến vừa ghi uống trước khi đồng bộ) không hiện ở tab nào (Hôm nay, Tủ thuốc, Lịch sử, kể cả biểu ngữ trùng liều), không bị xoá khỏi máy và vẫn được đẩy lên. Không có giao diện báo về chúng (đã chốt Q-19).

## Thành phần chung
- `Card` trong `Medicine/UI/Theme.swift`: [GĐ2] thêm tham số `tint: Color = .white` thay cho nền trắng cố định, dùng cho biểu ngữ uống trùng (`Color.dangerBg`). Không thêm component khác.
- [GĐ1] Mới: `AppEntry`, `LoginView`, hàng "Tài khoản và đồng bộ" trong SettingsView, hộp thông báo Apple ID khác (`.alert`), giá trị chế độ tài khoản.
- [GĐ2] Mới: hàng trạng thái đồng bộ + nút "Đồng bộ ngay" (cùng chỗ với nút "Đăng nhập lại"), `DuplicateDoseCard` (hàm riêng trong TodayView như `lowStockCard`), hộp cảnh báo hai đợt (hàm riêng dùng chung cho Cabinet và GroupDetail).

## Trạng thái
- Rỗng: không có trạng thái rỗng mới. Không có biểu ngữ trùng thì không hiện thẻ; không có đợt chồng thì không hiện hộp.
- Đang tải: [GĐ1] Màn đăng nhập và nút "Đăng nhập lại" "Đang đăng nhập..." (nút khoá); [GĐ2] Cài đặt "Đang đồng bộ..." (nút "Đồng bộ ngay" khoá). Mở app không có màn chờ, vào thẳng theo chế độ đã lưu (AC-19, AC-20).
- Lỗi:
  - [GĐ1] Apple báo lỗi → "Chưa đăng nhập được. Hãy kiểm tra tài khoản Apple trên máy rồi thử lại." (AC-24)
  - [GĐ1] Huỷ Apple → không báo gì (AC-24)
  - [GĐ1] Apple ID khác → hộp "Máy này đang dùng Apple ID khác. Hãy đăng nhập bằng Apple ID đã dùng trước đó. Dữ liệu trên máy vẫn còn nguyên." (AC-40)
  - [GĐ1] Backend không liên lạc được lúc đăng nhập → vào RootView, chỉ Cài đặt: "Chưa đăng nhập được máy chủ. Dữ liệu vẫn an toàn trên máy" + "Đăng nhập lại"; không hiện cửa sổ lỗi, không báo lỗi mạng khi mở app (AC-20, AC-25)
  - [GĐ1] Phiên hết hạn → "Cần đăng nhập lại để đồng bộ" chỉ ở Cài đặt (AC-30)
  - [GĐ2] Đồng bộ lỗi → "Chưa đồng bộ được. Dữ liệu vẫn an toàn trên máy" (AC-32)
- Thành công: [GĐ1] đăng nhập xong thì lớp phủ biến mất, vào tab "Hôm nay" (AC-18); "Đăng nhập lại" xong thì "Đã đăng nhập"; [GĐ2] đồng bộ xong thì "Đã đồng bộ lúc HH:mm".

## Trợ năng
- Dynamic Type lớn nhất: mọi chữ dùng kiểu hệ thống (`.title`, `.title2`, `.title3`) và xuống dòng, không `lineLimit(1)` ở nút/thông báo. LoginView, Cài đặt và Hôm nay đều trong `ScrollView`. Hàng nút giữ `minHeight` (68 hoặc 56) và nở theo chữ. Chỉ biểu tượng trang trí ở LoginView dùng cỡ cố định.
  - [GĐ1] AC-35: "Đăng nhập bằng Apple", "Đăng xuất", "Đăng nhập lại", khối tài khoản và dòng trạng thái ở Cài đặt (chuỗi "Chưa đăng nhập được máy chủ..." dài nhất, phải xuống dòng), dòng lỗi đăng nhập, hộp đăng xuất, hộp "Apple ID khác" (alert hệ thống tự cuộn và xếp dọc hai nút ở cỡ chữ lớn).
  - [GĐ2] AC-45: nút "Đồng bộ ngay", dòng trạng thái đồng bộ, biểu ngữ trùng liều (câu dài, xuống dòng), hộp hai đợt.
- Vùng chạm: mọi nút cao ≥ 56pt, nút chính 68pt, rộng hết thẻ. Không có nút chỉ có biểu tượng.
- VoiceOver:
  - Nút đăng nhập đọc "Đăng nhập bằng Apple" (logo ẩn khỏi nhãn); khi đang xử lý đọc "Đang đăng nhập" và có trait `.isButton` bị khoá.
  - Lỗi ở LoginView và hộp "Apple ID khác" phát bằng `AccessibilityNotification.Announcement` khi xuất hiện (alert hệ thống tự đọc).
  - Dòng tài khoản đọc "Tài khoản Apple, kết thúc bằng XXXX" (không đọc từng dấu chấm); dòng trạng thái là một phần tử (`accessibilityElement(children: .combine)`), đọc đúng câu hiển thị.
  - [GĐ2] Biểu ngữ uống trùng gộp thành một phần tử cảnh báo, đọc "Cảnh báo: ..." rồi nút "Đã hiểu" là phần tử riêng; đặt thứ tự đọc đầu danh sách.
  - Khi chưa đăng nhập, RootView bên dưới bị `accessibilityHidden`, VoiceOver chỉ thấy LoginView.
- Tương phản: `danger` (9E2119) trên `dangerBg` (F9E0DD), `lowInk` trên `lowBg`, `waitAmber`/`okGreen`/`ink2` trên trắng đều là cặp màu sẵn có đã dùng trong app; nút Apple chữ trắng trên nền ink. Mọi trạng thái có biểu tượng + chữ, không chỉ dựa vào màu.
- Màu cố định sáng (`preferredColorScheme(.light)` của RootView): áp tương tự cho `AppEntry` để LoginView không đổi theo chế độ tối.

---

# [GĐ3] Đăng nhập bằng Google và Email (mã OTP)

Phạm vi: AC [SIM] 72..85 (giao diện) và phần [CFG] có chữ (AC-77 tham số Debug, AC-86 cấu hình Google client ID). AC-83, 84 là hành vi (không có màn mới). Chữ trong ngoặc kép lấy NGUYÊN VĂN từ AC; chữ đánh dấu "(không có trong AC)" là chữ thêm của UI/UX để màn đủ dùng (đã được BA chốt ở Q-29 cùng các điểm đề xuất trước đây, nay là quyết định, không còn "đề xuất"). GĐ3 chỉ bắt đầu khi GĐ2 qua. Không đổi mục [GĐ1]/[GĐ2] ở trên ngoài các dòng "[GĐ3]" đã chèn.

Thứ tự làm gợi ý cho PM (mỗi bước chạy được riêng):
- 3a: mô hình tài khoản theo cặp (nhà cung cấp, định danh) trong `MedicineCore` + hộp "Tài khoản khác" + dòng tài khoản ở Cài đặt (AC-80, 82, 84, 87); màn ba nút với nút Google ở trạng thái "chưa sẵn sàng" (AC-72, nhánh cuối AC-78).
- 3b: Email OTP, hai màn con (AC-73..76, 81 nhánh Email, 83, 85).
- 3c: Google (AC-77 `-fakeGoogleSub` trước, rồi AC-78/79 khi có client ID, AC-86).

## [GĐ3] Luồng
1. Cài mới, mở app → Màn chọn cách đăng nhập với ba nút (AC-72).
2. Bấm "Đăng nhập bằng Apple" → như GĐ1 (AC-18, 24, 40).
3. Bấm "Đăng nhập bằng Google" → hộp thoại Google (Debug có `-fakeGoogleSub`: bỏ qua hộp thoại) → xong thì vào RootView tab "Hôm nay" (AC-77, 78). Huỷ → ở lại, không lỗi. Google báo lỗi hoặc backend trả 400/401 (`invalid_request`, `invalid_token`) → dòng lỗi Google (AC-78). Google xong nhưng backend không liên lạc được (kể cả 503 `google_unavailable`) → vào RootView không phiên (AC-79).
4. Bấm "Đăng nhập bằng Email" → Màn nhập email → "Gửi mã" → Màn nhập mã → "Xác nhận" → RootView (AC-73). "Quay lại" về ba nút; "Đổi email" về màn nhập email giữ chữ đã nhập (AC-73).
5. Màn nhập mã: 60 giây đầu "Gửi lại mã sau N giây" → hết giờ thành nút "Gửi lại mã" (AC-75). "Đổi email" rồi "Gửi mã" cùng email bị 429 → dòng 429 + dòng thời gian chờ + nút "Nhập mã đã nhận" về lại Màn nhập mã (AC-75).
6. Đăng nhập bằng cặp khác cặp đã gắn → hộp "Tài khoản khác" (hoặc "Apple ID khác" nếu Apple↔Apple) → "Đóng" / "Dùng tiếp trên máy này" (AC-80).
7. Cài đặt > "Đăng nhập lại" (token hết hạn, không máy chủ, hoặc "Dùng tiếp trên máy này") → chạy đúng cách đã gắn; Email mở `.sheet` có hai màn con; xong thì dòng "Đã đăng nhập", không qua Màn chọn (AC-81).
8. Đăng xuất (Google/Email) → hộp "Đăng xuất?" như GĐ1 → Màn ba nút (AC-83).
9. Đang dở ở màn ba nút, nhập email hoặc nhập mã, bấm báo thức → DoseAlarmView → đóng → quay lại ĐÚNG bước đang dở, không về màn ba nút nếu đang ở bước khác (AC-83; xem "Giữ bước đang dở").

## [GĐ3] Màn chọn cách đăng nhập (sửa `LoginView`) (AC-72, AC-77, AC-78, AC-85)
- Bố cục: giữ khung `LoginView` GĐ1 (ScrollView, cột canh giữa, lề 16, biểu tượng app, tiêu đề, mô tả, dòng lỗi). Dưới cùng là ba nút xếp dọc, cách nhau 14, mỗi nút rộng hết cột, tự xuống dòng khi chữ lớn, cuộn được. Thứ tự: Apple, Google, Email.
- Thành phần:
  - Apple: giữ nút GĐ1 (nền `Color.ink`, chữ trắng, `apple.logo`). Khuyến nghị Dev gộp `signInButton` thành một hàm dùng chung `providerButton(title:icon:background:foreground:border:busy:)` cho Apple và Google (cùng cao ≥ 68, `.title2.weight(.bold)`, nền Capsule, `.opacity(0.4)` khi khoá).
  - Google: mới, làm tay theo kiểu nút Apple để co theo Dynamic Type (không dùng nút của SDK Google, vì nút SDK không co chữ): nền trắng, viền 1,5 màu `Color.ink2`, chữ `Color.ink`, logo chữ "G" nhiều màu (ảnh trong Assets, tên `GoogleG`, theo bộ nhận diện Google; ẩn khỏi VoiceOver). Chưa có ảnh chính thức thì dùng biểu tượng thay thế `globe` (chữ nút không đổi, không chặn nghiệm thu, AC-72). Ảnh logo là việc của người dùng (Q-21), nên cung cấp trước khi phát hành vì Google có quy định thương hiệu cho nút đăng nhập; không có trong repo.
  - Email: tái dùng `BigButton(title: "Đăng nhập bằng Email", icon: "envelope.fill")` (nền `Color.accent`, đã có trong `Medicine/UI/Theme.swift`).
  - Mọi nút đều hiện, kể cả khi chưa có Google client ID (AC-72, AC-86).
- Chữ hiển thị:
  - Tiêu đề: "Nhắc uống thuốc" (giữ)
  - Mô tả (dòng dưới tiêu đề, đúng chữ AC-72): "Đăng nhập để thuốc và lịch sử uống của bạn được lưu và đồng bộ giữa các máy."
  - Nút: "Đăng nhập bằng Apple", "Đăng nhập bằng Google", "Đăng nhập bằng Email"
  - Đang xử lý: nút vừa bấm hiện `ProgressView` + "Đang đăng nhập..."; CẢ BA nút khoá (mờ 40%) để khỏi chạy hai luồng cùng lúc. Riêng "Đăng nhập bằng Email" không có trạng thái này (chỉ chuyển màn).
- Dòng lỗi (một dòng, đặt trên ba nút như GĐ1; `Label` + `exclamationmark.triangle.fill`, `.title3.weight(.bold)`, `Color.danger`; thay thế dòng cũ khi bấm nút khác; xoá khi chuyển bước):
  - Apple lỗi: "Chưa đăng nhập được. Hãy kiểm tra tài khoản Apple trên máy rồi thử lại." (AC-24)
  - Google lỗi (Google báo lỗi, hoặc backend trả 400/401 `invalid_request`/`invalid_token`): "Chưa đăng nhập được bằng Google. Hãy thử lại." (AC-78)
  - Chưa có Google client ID (và không có `-fakeGoogleSub` hợp lệ): "Đăng nhập bằng Google chưa sẵn sàng trên bản này." (AC-78); không văng, nút khác vẫn bấm được.
  - Huỷ hộp thoại Apple hoặc Google: không dòng lỗi, về trạng thái ban đầu, nút bấm lại được (AC-24, AC-78).
- Google xong nhưng backend không liên lạc được (mất mạng, hoặc 503 `google_unavailable`, `db_unavailable`, 5xx): KHÔNG hiện lỗi ở đây, vào RootView ở chế độ `khôngCóMáyChủ` như Apple (AC-79). Đã chốt (Q-29, AC-79): 503 `google_unavailable` (server thiếu client ID hoặc không tải được JWKS) coi như không liên lạc được, không có chữ lỗi riêng; chỉ 400/401 mới hiện dòng lỗi Google ở trên.
- Tham số Debug `-fakeGoogleSub <tên>` (AC-77): KHÔNG có giao diện riêng, không biểu ngữ "Debug" (Release không được chứa chuỗi `fakeGoogleSub`). Bấm "Đăng nhập bằng Google" thì bỏ qua hộp thoại Google và đi tiếp luồng nonce/ID token như thật; vẫn phải bấm nút (không tự đăng nhập lúc mở app, để AC-80 kiểm được). Thiếu giá trị, rỗng hoặc chỉ khoảng trắng thì bỏ qua và chạy Google thật hoặc hiện dòng "chưa sẵn sàng"; giá trị khác dùng nguyên văn làm `sub`. Bản Release bỏ qua tham số. Cùng quy tắc với `-fakeAppleSub`. Không có tham số giả cho Email (Q-27): Tester đọc mã qua Mailpit.

## [GĐ3] Màn nhập email (AC-73, AC-74, AC-76, AC-80, AC-85)
- Bố cục: cùng khung ScrollView, KHÔNG có biểu tượng lớn (nhường chỗ cho bàn phím). Từ trên xuống: tiêu đề → mô tả → ô email → dòng lỗi (nếu có) → "Gửi mã" → "Quay lại". Bàn phím mở sẵn (focus ô email); `.scrollDismissesKeyboard(.interactively)`.
- Thành phần:
  - Ô email: mới, `TextField`, chữ `.title2`, cao tối thiểu 68, nền `Color.field` bo 16, lề trong 16; `keyboardType(.emailAddress)`, `textContentType(.emailAddress)`, `textInputAutocapitalization(.never)`, `autocorrectionDisabled()`, `submitLabel(.send)` (phím Enter = "Gửi mã"). Có nhãn VoiceOver "Email", chữ mờ gợi ý "ten@example.com".
  - "Gửi mã": `BigButton`.
  - "Quay lại": `LinkButton` (đã có trong Theme.swift, chữ nhấn, cao 56).
- Chữ hiển thị:
  - Tiêu đề: "Đăng nhập bằng Email"
  - Mô tả: "Nhập email của bạn, chúng tôi sẽ gửi một mã 6 số để đăng nhập." (không có trong AC)
  - Nút: "Gửi mã", "Quay lại"
  - Đang gửi: nút khoá mờ 40%, "Đang gửi..." (không có trong AC)
- Điền sẵn: luồng từ màn ba nút KHÔNG điền sẵn email, kể cả sau "Đăng xuất"; chỉ luồng sheet Cài đặt điền sẵn email đã gắn, sửa được (AC-81).
- Kiểm email trước khi gửi (làm trong `MedicineCore`, có test), cùng quy tắc AC-57 và Q-29: chuẩn hoá (cắt khoảng trắng đầu/cuối, chữ thường Unicode, không NFC/NFKC) rồi hợp lệ khi có đúng một "@", có phần trước và sau "@", phần trước ≤ 64, phần sau có dấu chấm và không bắt đầu/kết thúc bằng dấu chấm hay chứa "..", không có khoảng trắng hoặc ký tự điều khiển ở giữa, tổng ≤ 254 ký tự (đếm ký tự Unicode của bản chuẩn hoá). Ví dụ sai: rỗng, "a@b", `a@.com`, `a@b.`, `a@b..c`. Không hợp lệ thì KHÔNG gọi server.
- Lỗi (một dòng, kiểu như dòng lỗi ở màn chọn, VoiceOver đọc ngay):
  - Email sai định dạng (cục bộ, hoặc server 400 `invalid_request`): "Email chưa đúng. Hãy kiểm tra lại." (AC-74)
  - Không gửi được (mất mạng, backend/MongoDB dừng, không cấu hình SMTP, MỌI 5xx kể cả `email_unavailable`/`db_unavailable`, quá thời gian chờ, mã trạng thái bất ngờ): "Chưa gửi được mã. Hãy kiểm tra kết nối rồi thử lại." (AC-76). Nút bấm lại được; không vào app.
  - 429 `rate_limited` (AC-75): hai dòng liền nhau, ở lại màn, không thư mới.
    - Dòng 1: "Bạn thử quá nhiều lần. Hãy đợi một lúc rồi thử lại."
    - Dòng 2, `Color.ink2` `.title3.weight(.semibold)`, từ `Retry-After` (giây, đã làm tròn lên ở server): ≤ 90 giây thì "Thử lại sau N giây."; lớn hơn thì "Thử lại sau khoảng N phút." (N = số phút làm tròn lên, ví dụ 91 giây → "Thử lại sau khoảng 2 phút."). Không đếm ngược (chỉ hiện giá trị lúc nhận 429).
    - `LinkButton` "Nhập mã đã nhận": chỉ hiện khi email vừa nhập (so sau chuẩn hoá) trùng email của mã đã gửi THÀNH CÔNG trong lần chạy app này (còn trong bộ nhớ); không trùng hoặc đã thoát app thì không có nút. Bấm → về Màn nhập mã, giữ nguyên đếm ngược (không đặt lại), mã cũ vẫn nhập được.
  - Email khác cặp đã gắn: hộp "Tài khoản khác" hiện NGAY khi bấm "Gửi mã", không gọi server, không gửi thư (AC-80). So sau chuẩn hoá (bỏ khoảng trắng, chữ thường), nên cùng email gõ khác chữ hoa vẫn qua. Đóng bàn phím trước khi hiện hộp.
- "Quay lại": về Màn chọn, xoá dòng lỗi, không báo lỗi đỏ (AC-74). Trong sheet Cài đặt (AC-81): đóng sheet.

## [GĐ3] Màn nhập mã (AC-73, AC-74, AC-75, AC-76, AC-85)
- Bố cục: cùng khung, không biểu tượng lớn. Từ trên xuống: tiêu đề → dòng "Mã 6 số đã được gửi tới <email>" → ô mã → dòng lỗi/thông báo (nếu có) → "Xác nhận" → hàng gửi lại (dòng đếm ngược HOẶC nút) → "Đổi email".
- Thành phần:
  - Ô mã: một `TextField` duy nhất (không làm sáu ô riêng, vì dán và tự điền chỉ chạy ổn với một ô), chữ `.title.weight(.bold).monospacedDigit()`, `kerning(6)`, canh giữa, cao tối thiểu 68, nền `Color.field` bo 16. Ngoại lệ duy nhất với quy tắc "không lineLimit(1)": ô này dùng `lineLimit(1)` + `minimumScaleFactor(0.6)` vì chỉ có 6 số. `keyboardType(.numberPad)`, `textContentType(.oneTimeCode)` (iOS gợi ý mã từ tin nhắn/thư trên thanh gợi ý bàn phím khi có; chỉ là tiện ích, không phụ thuộc). Nhãn VoiceOver "Mã 6 số".
  - Gõ, dán và tự điền cùng một đường: mỗi lần chữ đổi thì chỉ giữ chữ số (bỏ khoảng trắng, dấu gạch, chữ), cắt còn 6 số đầu. KHÔNG tự bấm "Xác nhận" khi đủ 6 số (tránh tiêu hao lượt thử khi gõ nhầm, AC-62); người dùng bấm nút.
  - "Xác nhận": `BigButton`, luôn bấm được. Chưa đủ 6 số thì không gọi server, hiện "Mã chưa đúng. Hãy kiểm tra lại." (dùng lại chữ AC, không thêm chữ mới).
  - Hàng gửi lại: cùng chiều cao 56 ở cả hai trạng thái để bố cục không nhảy. Dòng đếm ngược: `Label("Gửi lại mã sau N giây", systemImage: "clock")`, `.title3.weight(.semibold)`, `Color.ink2`, KHÔNG bấm được, không có trait nút. Hết giờ: dòng thay bằng `LinkButton("Gửi lại mã")`. N tính từ giờ hết giãn cách (lưu `Date`, không đếm bằng bộ đếm riêng) và cập nhật mỗi giây bằng `TimelineView(.periodic)`, nên đúng khi app ra nền rồi quay lại và khi quay lại từ báo thức. Ban đầu 60 (khớp `OTP_RESEND_SECONDS` mặc định; Dev đọc hằng số này một chỗ).
  - "Đổi email": `LinkButton`.
- Chữ hiển thị:
  - Tiêu đề: "Nhập mã" (không có trong AC)
  - Dòng: "Mã 6 số đã được gửi tới <email vừa nhập>" (email hiện đúng như người dùng gõ sau khi bỏ khoảng trắng đầu/cuối, giữ chữ hoa/thường; xuống dòng được, email dài không bị cắt)
  - Nút: "Xác nhận", "Gửi lại mã", "Đổi email"; dòng: "Gửi lại mã sau N giây"
  - Đang xử lý: "Đang xác nhận..." / "Đang gửi..." (không có trong AC), nút khoá mờ 40%.
- Lỗi (một dòng, trên "Xác nhận"; thay thế dòng cũ; VoiceOver đọc ngay):
  - Sai mã `otp_invalid` (và 400): "Mã chưa đúng. Hãy kiểm tra lại." (AC-74). Giữ số đã gõ để sửa nhầm một số; nhập lại được.
  - `otp_expired` (hết hạn, quá 5 lần, đã dùng, bị mã mới thay): "Mã đã hết hạn hoặc không còn dùng được. Hãy bấm Gửi lại mã." (AC-74). Xoá ô mã; không vào app. Nếu lúc đó dòng đếm ngược còn chạy (ví dụ nhập sai 5 lần trong 60 giây đầu) thì dòng này vẫn hiện, người dùng chờ hết giờ (xem Mâu thuẫn/thiếu).
  - Không xác nhận được (mất mạng, backend/Mongo dừng, 5xx, quá thời gian chờ): "Chưa xác nhận được. Hãy kiểm tra kết nối rồi thử lại." (AC-76). Giữ số đã gõ; ở lại màn; sau khi có mạng bấm "Xác nhận" lại cùng mã còn hạn thì vào RootView.
  - Gửi lại mã thất bại: dùng đúng chữ của màn nhập email ("Chưa gửi được mã. Hãy kiểm tra kết nối rồi thử lại." hoặc 429 gồm cả hai dòng "Bạn thử quá nhiều lần. Hãy đợi một lúc rồi thử lại." và "Thử lại sau N giây."/"Thử lại sau khoảng N phút."). Khi 429 thì nút "Gửi lại mã" vẫn hiện, không đếm lại, không có nút "Nhập mã đã nhận" (đang ở màn mã), mã cũ vẫn dùng được (AC-63, AC-75).
- Gửi lại thành công (AC-75): xoá ô mã và dòng lỗi, đếm ngược về 60 lại, hiện một dòng `Label("Đã gửi mã mới.", systemImage: "checkmark.circle")` màu `Color.okGreen` `.title3.weight(.bold)` (không có trong AC; mất khi gõ hoặc bấm tiếp), VoiceOver đọc "Đã gửi mã mới".
- "Đổi email": về Màn nhập email, chữ đã nhập giữ nguyên, xoá dòng lỗi, không báo lỗi đỏ (AC-73, AC-74). Mã đã gửi và email của nó vẫn giữ trong bộ nhớ để nút "Nhập mã đã nhận" (xem 429 ở trên) dùng được. Mã OTP chỉ nằm trong bộ nhớ lúc nhập, không lưu đĩa, không ghi log (AC-88).
- Thành công: vào RootView ở tab "Hôm nay", lớp phủ biến mất như AC-18 (AC-73).

## [GĐ3] Giữ bước đang dở (AC-83)
- Đã chốt (Q-29, AC-83): đóng DoseAlarmView thì về ĐÚNG bước đang dở, KHÔNG về màn đăng nhập đầu: đang ở màn ba nút thì thấy ba nút; đang ở màn nhập email thì thấy màn nhập email với email đã gõ; đang ở màn nhập mã thì thấy màn nhập mã với email, mã đang chờ và đếm ngược còn nguyên (không phải xin mã mới). Mã đang gõ trong ô mã giữ hay xoá đều được; thiết kế chọn giữ (cùng đối tượng trạng thái, không tốn công xoá).
- Trạng thái luồng email (bước: chọn / email / mã, email đã gõ, ô mã, thời điểm hết giãn cách, email của mã đã gửi thành công) nằm trong một đối tượng `@State` ở `AppEntry` truyền xuống `LoginView`, chỉ trong bộ nhớ (không `@State` riêng của LoginView), vì sheet hoặc lớp phủ chứa LoginView có thể bị dựng lại. Màn uống ở cửa sổ riêng nên không gỡ LoginView. Nhờ đó báo thức chen vào giữa lúc đang đợi mã không làm mất bước, người dùng không phải xin mã mới (mà còn bị giãn cách 60 giây). Đóng DoseAlarmView xong thì lớp phủ hiện lại đúng bước đó. Khi Đăng xuất hoặc đăng nhập xong thì xoá đối tượng này. Thoát hẳn app rồi mở lại thì về màn ba nút (không lưu đĩa); hệ quả đã biết: mã đã gửi trước đó vẫn dùng được trên server nhưng app không có chỗ nhập, phải xin mã mới (có thể phải chờ giãn cách).
- Trong sheet Cài đặt (AC-81, AC-83): báo thức KHÔNG đóng sheet; đóng màn uống thì về đúng bước đang dở, email và đếm ngược còn nguyên.

## [GĐ3] Hộp "Tài khoản khác" (AC-80, AC-84, AC-85)
- Dùng `.alert` như hộp "Apple ID khác" (không dùng `confirmationDialog`). Hiện trên LoginView, hoặc trên sheet nhập email/màn Cài đặt khi "Đăng nhập lại". Khuyến nghị: tổng quát hoá `OtherAppleIDAlert` trong `Medicine/UI/LoginView.swift` thành một modifier nhận trường hợp (Apple↔Apple khác, hoặc khác cặp kèm tên nhà cung cấp đã gắn).
- Chữ hiển thị:
  - Tiêu đề: "Tài khoản khác"
  - Nội dung: "Máy này đang dùng tài khoản khác (đã gắn với <Apple|Google|Email>). Hãy đăng nhập đúng tài khoản đó. Dữ liệu trên máy vẫn còn nguyên." Ví dụ máy gắn Email: "Máy này đang dùng tài khoản khác (đã gắn với Email). Hãy đăng nhập đúng tài khoản đó. Dữ liệu trên máy vẫn còn nguyên." Không hiện email hay mã định danh đã gắn.
  - Nút: "Đóng" (role `.cancel`, mặc định), "Dùng tiếp trên máy này" (không `.destructive`).
- Khi nào hiện: Apple khác Apple → hộp "Apple ID khác" (chữ AC-40). Mọi cặp khác còn lại (Apple/Google/Email chéo nhau, Google khác Google, Email khác Email) → hộp này. Email: ngay khi bấm "Gửi mã" (không thư). Apple/Google: sau khi nhà cung cấp trả danh tính, trước khi gọi backend. Không tạo tài khoản, không gửi dữ liệu, dữ liệu máy không đổi.
- "Đóng": đóng hộp, ở lại màn đang đứng, không đổi chế độ (Email: ở lại Màn nhập email với email đã gõ, sửa được). "Dùng tiếp trên máy này": đặt chế độ `dùngTrênMáyNày`, vào RootView (hoặc chỉ đóng hộp và sheet nếu đang ở Cài đặt), như AC-52.
- Nâng cấp (AC-84): máy đã gắn Apple từ GĐ1/GĐ2 vẫn là gắn Apple; sau Đăng xuất, bấm Email hoặc Google rồi hoàn tất thì hiện hộp này với "(đã gắn với Apple)".

## [GĐ3] Cài đặt: tài khoản theo nhà cung cấp (sửa `accountBlock` trong `Medicine/UI/Settings/SettingsView.swift`) (AC-81, AC-82, AC-85)
- Dòng tài khoản (một `Label`, `person.crop.circle.fill`, `.title3.weight(.semibold)`, xuống dòng được):
  - Apple: "Tài khoản Apple ····XXXX" (không đổi).
  - Google: "Tài khoản Google ····XXXX" (4 ký tự cuối Google `sub`; ngắn hơn 4 thì toàn bộ `sub`).
  - Email: "Tài khoản Email h····@gmail.com" = ký tự đầu của phần trước "@", "····", rồi "@" và tên miền (ví dụ `huy@gmail.com` hiện "h····@gmail.com"; phần trước "@" chỉ một ký tự thì hiện ký tự đó rồi "····"). Hiện từ email chuẩn hoá đã lưu trên máy (chữ thường). Không hiện email/tên mà Apple hoặc Google trả.
  - Quy tắc che bớt đặt trong `MedicineCore` (có test, AC-87), không làm trong View.
- Dòng trạng thái và nút "Đăng xuất": như AC-29 cho mọi loại (đúng một dòng theo bảng chế độ; "Đăng xuất" ẩn ở `dùngTrênMáyNày`).
- Nút "Đăng nhập lại" (một nút duy nhất như GĐ1/GĐ2), chạy theo loại đã gắn:
  - Apple: như GĐ1.
  - Google: hộp thoại Google (Debug: `-fakeGoogleSub`); đang chạy "Đang đăng nhập..." khoá nút; huỷ thì không lỗi; lỗi thì dưới nút hiện "Chưa đăng nhập được bằng Google. Hãy thử lại."; chưa có client ID thì "Đăng nhập bằng Google chưa sẵn sàng trên bản này." (kiểu `statusLine` màu `Color.danger`); backend không liên lạc được thì giữ `khôngCóMáyChủ`; xong thì "Đã đăng nhập" (AC-79, AC-81).
  - Email: mở `.sheet` chứa chính Màn nhập email và Màn nhập mã ở trên (tái dùng view, email đã gắn điền sẵn và sửa được; "Quay lại" hoặc vuốt xuống đóng sheet, không lỗi). Sửa sang email khác → hộp "Tài khoản khác", không gửi gì (AC-81). Xác nhận xong thì sheet đóng, dòng đổi thành "Đã đăng nhập", không qua màn đăng nhập.
- Đăng xuất (hộp xác nhận GĐ1, chữ giữ nguyên) với Google/Email: quay về Màn ba nút, token cục bộ xoá, dữ liệu còn (AC-83).

## [GĐ3] Hành vi offline-first (AC-83, không có màn mới)
- Không có lệnh gọi mạng lúc mở app. Mọi yêu cầu mạng của GĐ3 (gửi mã, xác nhận, đổi ID token Google lấy phiên) chạy sau khi người dùng bấm nút, có thời gian chờ tối đa khoảng 15 giây rồi coi như mất kết nối (tránh vòng xoay mãi); không chặn luồng chính, không chặn báo thức hay "Đã uống"/"Hoãn".
- Màn đăng nhập, màn nhập email, màn nhập mã đều là lớp phủ của `AppEntry` (không `fullScreenCover`), nên AC-26..28 giữ nguyên: báo thức vẫn reo, bấm báo thức hiện DoseAlarmView trước, đóng xong thấy lại màn đăng nhập (đúng bước đang dở).
- Email không có đường vào app khi chưa xác nhận mã (AC-76, Q-25); Google/Apple xong mà không có máy chủ thì vào app không phiên (AC-79, AC-25).

## [GĐ3] Thành phần chung
- Tái dùng: `BigButton`, `LinkButton`, `Card`, `Color.*` trong `Medicine/UI/Theme.swift`; `statusLine` trong SettingsView; `.alert` và `AccountStore.continueLocally()`.
- Mới: nút Google (nền trắng, viền), ô nhập email, ô nhập mã, đối tượng trạng thái luồng email ở `AppEntry`, hộp "Tài khoản khác" (tổng quát hoá modifier Apple ID khác), dòng thời gian chờ + `LinkButton` "Nhập mã đã nhận" ở màn nhập email. Không thêm màn riêng, không dùng `NavigationStack` mới cho luồng email (chỉ đổi bước trong LoginView), trừ `.sheet` ở Cài đặt.
- Việc của `MedicineCore` (quy tắc, không làm trong View): kiểm email, chuẩn hoá email, che bớt hiển thị, so khớp cặp gắn máy (AC-87).

## [GĐ3] Trạng thái
- Rỗng: không có trạng thái rỗng mới. Ô email/ô mã rỗng khi bấm nút thì hiện lỗi định dạng tương ứng.
- Đang tải: nút vừa bấm hiện vòng xoay + "Đang đăng nhập...", "Đang gửi...", "Đang xác nhận..."; các nút cùng màn khoá. Dòng đếm ngược "Gửi lại mã sau N giây" (AC-75).
- Lỗi: bảng chữ ở từng màn trên (429 có thêm dòng "Thử lại sau N giây."/"Thử lại sau khoảng N phút." và, khi cùng email với mã đã gửi, nút "Nhập mã đã nhận"). Huỷ Google, "Quay lại", "Đổi email" không bao giờ hiện lỗi đỏ (AC-74, AC-78).
- Thành công: đăng nhập xong thì lớp phủ biến mất, tab "Hôm nay" (AC-73, AC-77, AC-78); "Đăng nhập lại" xong thì "Đã đăng nhập" (AC-81); gửi lại mã xong thì "Đã gửi mã mới." và đếm ngược lại.

## [GĐ3] Trợ năng (AC-85)
- Dynamic Type lớn nhất: ba nút ở Màn chọn, ô email, ô mã, "Gửi mã", "Xác nhận", "Gửi lại mã", dòng "Gửi lại mã sau N giây", "Đổi email", "Quay lại", mọi dòng lỗi AC-74..78, hộp "Tài khoản khác", dòng tài khoản Google/Email ở Cài đặt: tất cả dùng chữ kiểu hệ thống, xuống dòng, không `lineLimit(1)` (chỉ ô nhập mã 6 số có `lineLimit(1)` + co chữ, xem trên); nút giữ `minHeight` 68 (nút chính) hoặc 56 (`LinkButton`), nở theo chữ; mỗi màn trong `ScrollView`, nội dung không bị bàn phím che (cuộn được). Hộp là `.alert` hệ thống (tự cuộn, xếp dọc hai nút).
- Vùng chạm: mọi nút ≥ 56pt, nút chính 68pt, rộng hết cột; không nút chỉ có biểu tượng (các nút đều có chữ).
- VoiceOver:
  - Nút Google đọc "Đăng nhập bằng Google" (logo ẩn); đang xử lý đọc "Đang đăng nhập" và bị khoá như nút Apple.
  - Mọi dòng lỗi và dòng "Đã gửi mã mới" phát bằng `AccessibilityNotification.Announcement` khi xuất hiện (AC-74); không phát khi người dùng chỉ bấm "Quay lại"/"Đổi email".
  - Dòng đếm ngược: một phần tử, đọc "Gửi lại mã sau N giây" (trait `.updatesFrequently`, không đọc từng giây; chỉ đọc lại khi người dùng dừng lên nó); khi hết giờ và nút "Gửi lại mã" xuất hiện, phát "Có thể gửi lại mã".
  - Dòng 429 và dòng "Thử lại sau ..." phát cùng một announcement khi xuất hiện; "Nhập mã đã nhận" là nút `LinkButton` riêng.
  - Ô email nhãn "Email"; ô mã nhãn "Mã 6 số", đọc từng số.
  - Dòng tài khoản Google: "Tài khoản Google, kết thúc bằng XXXX"; Email: "Tài khoản Email, bắt đầu bằng h, tên miền gmail.com" (không đọc "chấm chấm").
  - Khi chưa đăng nhập, RootView bên dưới vẫn `accessibilityHidden` như GĐ1.
- Tương phản: nút Google chữ `Color.ink` trên trắng (viền `Color.ink2` 1,5pt cho thấy được ranh giới nút trên nền kem); nút Email chữ trắng trên `Color.accent` (cặp đã dùng trong `BigButton`); lỗi `Color.danger` có biểu tượng; thành công `Color.okGreen` có biểu tượng; không chỉ dựa vào màu.
- Màu cố định sáng: các màn mới nằm trong `AppEntry` nên kế thừa `preferredColorScheme(.light)`.

## [GĐ3] Nơi lưu dữ liệu tài khoản (AC-88)
- Token phiên (mọi nhà cung cấp): Keychain qua `Medicine/Account/SessionKeychain.swift` (service `huytrinh.Medicine.session`, account `token`), như AC-41. Không đổi.
- Email đã gắn (bản chuẩn hoá: cắt khoảng trắng, chữ thường): lưu trong chính `AccountRecord` (`Packages/MedicineCore/Sources/MedicineCore/Account.swift`), tức bản ghi JSON mà `AccountStore` ghi vào `UserDefaults.standard` khóa `accountRecord`, CÙNG chỗ với Apple `sub` hiện có. Chọn chỗ này vì là chỗ nhỏ nhất, không thêm nơi lưu nào, giữ qua Đăng xuất như `sub`, và email không phải bí mật cần Keychain (khác token). Không thêm khoá `UserDefaults`, file hay mục Keychain nào khác.
- Cách lưu gọn (Dev có thể đặt tên khác nhưng giữ tính chất): định danh đã gắn dùng lại trường `sub` hiện có (Apple/Google: `sub`; Email: email chuẩn hoá), thêm một trường `provider` tuỳ chọn (apple/google/email); thiếu `provider` (bản ghi GĐ1/GĐ2) đọc ra là Apple nên nâng cấp tại chỗ không mất gì (AC-84, AC-87). Chỉ ghi khi đăng nhập thành công; email đang gõ nhưng chưa xác nhận KHÔNG lưu.
- Mã OTP: không lưu ở đâu trên máy, chỉ trong bộ nhớ lúc nhập (không UserDefaults, không file, không log). Email, mã và token không có trong log.
- Tester kiểm: Keychain có mục token; bản ghi `accountRecord` trong `UserDefaults` của app chứa email chuẩn hoá (và không chứa mã OTP hay token); không có chuỗi mã OTP ở bất kỳ file nào trong container.

## [GĐ3] Đã chốt (Q-29), không còn mở
1. Dòng 429: hai dòng, "Bạn thử quá nhiều lần. Hãy đợi một lúc rồi thử lại." rồi "Thử lại sau N giây." (≤ 90 giây) hoặc "Thử lại sau khoảng N phút." (AC-75).
2. Nút "Nhập mã đã nhận" (AC-75): chỉ khi email vừa nhập trùng email của mã đã gửi thành công trong lần chạy này; về Màn nhập mã không đặt lại đếm ngược.
3. AC-74 "Hãy bấm Gửi lại mã." khi đếm ngược còn chạy: giữ nguyên chữ, người dùng chờ hết giờ rồi bấm "Gửi lại mã", không có nút nào khác.
4. AC-76/AC-81: mọi 5xx, mất mạng, quá thời gian chờ ở luồng Email = "Chưa gửi được mã..."/"Chưa xác nhận được..."; Email không có `khôngCóMáyChủ` (chỉ `hếtHạn` và `dùngTrênMáyNày`), không có trường hợp "backend không liên lạc được" trong luồng sheet Cài đặt.
5. Google: 400/401 `invalid_request`/`invalid_token` → "Chưa đăng nhập được bằng Google. Hãy thử lại."; 503 `google_unavailable` = không liên lạc được → vào app không phiên (AC-79).
6. "<email vừa nhập>" (AC-73): đúng như gõ, đã cắt khoảng trắng, giữ hoa/thường.
7. Mô tả dưới tiêu đề (AC-72): "Đăng nhập để thuốc và lịch sử uống của bạn được lưu và đồng bộ giữa các máy."
8. Logo Google: ảnh chính thức do người dùng cung cấp (Q-21); chưa có thì dùng `globe`, không chặn nghiệm thu.
9. AC-83: đóng DoseAlarmView thì về đúng bước đang dở (ba nút, nhập email hoặc nhập mã).
10. AC-88: vị trí lưu email như mục "Nơi lưu dữ liệu tài khoản" ở trên.

---

# [GĐ4] Dùng không tài khoản, xoá tài khoản, widget, báo cáo, thuốc trùng tên

Quy ước cho GĐ4..6: chữ trong ngoặc kép có trong AC (hoặc PM chốt) là chữ chốt; chữ đánh dấu * là chữ thêm của UI/UX. "Nút phụ" = capsule nền `Color.field`, chữ `Color.ink` `.title2.weight(.semibold)`, cao ≥ 68, rộng hết cột (kiểu nút "Đăng xuất" trong SettingsView, gộp thành một view dùng chung). Mỗi nút đều có chữ, mọi màn trong `ScrollView`, chữ kiểu hệ thống xuống dòng được (ngoại lệ ghi rõ), dòng lỗi dùng kiểu `statusLine` và phát `AccessibilityNotification.Announcement`.

## [GĐ4] Luồng
1. Màn đăng nhập → "Để sau, dùng không cần tài khoản" → tab "Hôm nay" (AC-89, 90).
2. Cài đặt (chưa gắn) → "Đăng nhập" → sheet ba cách → đăng nhập xong, sheet đóng (AC-91, 92).
3. Cài đặt → "Xoá tài khoản" → hộp xác nhận → xoá → khối tài khoản về "Chưa đăng nhập" (AC-93..97).
4. Lịch sử → "Báo cáo cho bác sĩ" → chọn khoảng → bảng chia sẻ PDF (AC-105..107).

## [GĐ4] Màn đăng nhập: thêm "Để sau" (AC-89, AC-72)
- Bố cục: giữ nguyên; thêm nút phụ NGAY DƯỚI ba nút, cách 24. Là nút đầy đủ, không phải dòng chữ nhỏ, không nằm sau menu.
- Chữ: "Để sau, dùng không cần tài khoản" (xuống dòng được).
- Bấm: không gọi mạng, không hỏi lại, vào RootView tab "Hôm nay", lựa chọn lưu qua lần mở app. Máy đã gắn (sau Đăng xuất) thì thành chế độ `dùngTrênMáyNày` (Q-31). Khoá khi đang "Đang đăng nhập...".
- Có ở mọi lần hiện màn đăng nhập. Không có trong sheet đăng nhập mở từ Cài đặt và không có ở màn nhập email/mã (ở đó đã có "Quay lại").
- VoiceOver: đọc đúng chữ nút, thứ tự sau ba nút đăng nhập.

## [GĐ4] Khối tài khoản khi máy chưa gắn, và sheet đăng nhập (AC-91, AC-92)
- Khối trong `accountBlock`: chỉ có `statusLine` "Chưa đăng nhập" (`person.crop.circle.badge.questionmark`, `ink2`) + `BigButton` "Đăng nhập". Không có dòng tài khoản, "Đăng xuất", "Đăng nhập lại", "Đồng bộ ngay", dòng đồng bộ, "Xoá tài khoản".
- Sheet: tái dùng `LoginView` (cả `EmailSteps`), đổi nút "Để sau..." thành `LinkButton` "Quay lại". Đóng bằng "Quay lại" hoặc vuốt xuống: không đổi gì. Đăng nhập xong: sheet đóng, khối hiện "Đã đăng nhập" và dòng đồng bộ (dữ liệu máy được đẩy lên như AC-33). Báo thức mở DoseAlarmView thì sheet vẫn mở bên dưới (như sheet Email).
- Đang tải/lỗi: y như màn đăng nhập [GĐ3]. Riêng backend không liên lạc được (Apple/Google): sheet đóng, khối hiện "Chưa đăng nhập được máy chủ..." như AC-25.

## [GĐ4] Xoá tài khoản (AC-93..97)
- Vị trí: cuối khối tài khoản, dưới "Đăng xuất". Hiện khi "Đăng xuất" hiện. Nút chữ "Xoá tài khoản", `.title3.weight(.semibold)`, `Color.danger`, không nền (nhẹ hơn "Đăng xuất" để khỏi bấm nhầm), cao ≥ 56.
- Hộp `.alert`: tiêu đề "Xoá tài khoản?"*; nội dung "Tài khoản, dữ liệu đã đồng bộ trên máy chủ và mọi liên kết người thân sẽ bị xoá vĩnh viễn. Thuốc, lịch sử và báo thức trên máy này vẫn còn."; nút "Giữ lại" (`.cancel`), "Xoá tài khoản" (`.destructive`). Từ GĐ6 thêm cuối nội dung: "Gói Plus không tự huỷ, hãy huỷ ở Quản lý gói."
- Đang xoá: nút thành `ProgressView` + "Đang xoá..."*; khoá mọi nút trong khối tài khoản; không chạy đồng bộ song song.
- Thành công: ở lại Cài đặt, khối đổi sang dạng AC-91, không hộp thông báo; VoiceOver đọc "Chưa đăng nhập". Dữ liệu máy và báo thức không đổi.
- Lỗi (dòng dưới nút, `Color.danger`): mất mạng, backend dừng, 5xx, quá thời gian chờ: "Chưa xoá được tài khoản. Hãy kiểm tra kết nối rồi thử lại." Phiên hết hạn, 401 hoặc chưa có token: "Hãy đăng nhập lại rồi xoá tài khoản." (nút "Đăng nhập lại" đã ở ngay trên).

## [GĐ4] Widget (AC-98..104)
- Cỡ: `systemSmall`, `systemMedium`, `systemLarge`, `accessoryRectangular`, `accessoryInline`. KHÔNG làm `accessoryCircular`: không đủ chỗ cho tên cữ, số thuốc và trạng thái bằng chữ.
- Không tên, không ảnh thuốc; không nút, không `Link`; cả widget là một chỗ chạm (`widgetURL`, AC-102, 103). Tên trong thư viện widget: "Nhắc uống thuốc"*, mô tả "Xem cữ thuốc hôm nay."*
- Cữ hiển thị = `featured(now:)` (đúng cữ tab Hôm nay nêu bật). Trạng thái luôn là biểu tượng + chữ (màn khoá đơn sắc nên không dựa vào màu):

| `DoseStatus` | Chữ | Biểu tượng, màu |
|---|---|---|
| `notYet` | "Cữ tới HH:mm" (giờ cữ) | `circle`, `ink2` |
| `due`, `missed` | "Chưa uống" | `bell`, `accent` |
| `snoozed` | "Hoãn đến HH:mm" | `clock`, `waitAmber` |
| `taken` | "Đã uống lúc HH:mm" | `checkmark.circle`, `okGreen` |
| `skipped` | "Đã bỏ qua" | `xmark.circle`, `danger` |
| `partial` | "Mới uống một phần" | `circle.lefthalf.filled`, `waitAmber` |

- "Mới uống một phần" thắng "Hoãn đến" và "Đã bỏ qua" (`status(of:)` đã xét `partial` trước; giữ đúng thứ tự đó).
- Giờ dùng `clockHHmm` (hai chữ số). Không dùng `StatusLabel` (chữ khác AC-99).
- Nhỏ: một khối màu kín khung. Trên: hình buổi (`sunrise.fill`, `sun.max.fill`, `moon.fill`) bên trái, biểu tượng trạng thái bên phải; rồi "Sáng · 3 thuốc"*; dưới cùng là trạng thái (to nhất, tối đa 2 dòng). "N thuốc" = số thuốc của cữ đó.
- Màu khối (chữ): `due`, `missed` `accent` (trắng, khối đậm duy nhất để nhìn từ xa biết chưa uống); `notYet` `field` (`ink`); `snoozed`, `partial` `lowBg` (`lowInk`); `taken`, "Hôm nay đã uống xong" `okGreenBg` (`okGreen`); `skipped` `dangerBg` (`danger`); các câu khác `field` (`ink`). Chế độ nhuộm màu: chữ `.primary`, khối chỉ là lớp mờ.
- Vừa: nửa trái là khối như cỡ nhỏ, nửa phải trên nền `Color.bg` liệt kê các cữ còn lại (hình buổi + "Trưa · 2 thuốc", dưới là trạng thái). Không còn cữ nêu bật thì liệt kê đủ các cữ; chỉ có một cữ thì khối chiếm cả khung.
- Lớn: khối ở trên, danh sách các cữ còn lại ở dưới với chữ to hơn cỡ vừa (`title2`, đủ ba hàng thì `title3`), cảnh báo trùng `headline`.
- Chạm: app tự tính lại cữ lúc chạm (widget có thể đã cũ). Cữ `due`, `snoozed`, `partial` thì mở màn uống; còn lại chỉ mở app. Màn uống mở kiểu này có thêm nút chữ "Đóng, chưa ghi gì"* dưới cùng, vì có thể là chạm nhầm và lần nhắc cuối chỉ có "Bỏ qua cữ này". Màn uống đang mở sẵn thì giữ nguyên.
- Dòng cạnh ngày giờ `accessoryInline`: một hình và "Sáng: chưa uống"; có bản ghi trùng thì thay bằng câu cảnh báo.
- Màn khoá `accessoryRectangular`: 3 dòng chữ, không khối màu: "Sáng · 3 thuốc" / trạng thái / cảnh báo nếu có.
- Cảnh báo trùng: `exclamationmark.triangle.fill` + "Có thể uống trùng, mở app", `Color.danger` trên dải `dangerBg` ở đáy khối (thiếu chỗ nên bỏ hình buổi); hiện khi BẤT KỲ cữ hôm nay có bản ghi trùng (không phụ thuộc đã bấm "Đã hiểu").
- Không còn cữ nêu bật: "Hôm nay đã uống xong" hoặc "Hôm nay đã hết cữ" (chữ của TodayView); hôm nay không có cữ nào: "Hôm nay không có cữ"*. Cỡ vừa vẫn liệt kê các hàng.
- Rỗng: "Chưa có thuốc". Không đọc được dữ liệu (dùng `loadSnapshot()`, KHÔNG dùng `snapshot()` vì nó nuốt lỗi thành rỗng), hoặc timeline đã hết hạn: "Mở app để xem". Ảnh giữ chỗ (placeholder) dùng `.redacted`, không hiện "Chưa uống".
- Cập nhật (AC-100, 101): timeline có mốc tại mỗi giờ cữ, hạn cữ, giờ hết hoãn và nửa đêm; gọi `WidgetCenter.reloadAllTimelines()` sau mọi lần ghi (app, `DoseIntents`, đồng bộ, Cài đặt). Widget cần App Group để đọc dữ liệu (việc của Dev/Architect).
- VoiceOver: khối nêu bật là một phần tử "Cữ Sáng, 3 thuốc, Chưa uống", cảnh báo nếu có đọc đầu tiên (màn khoá gộp chung một phần tử); cỡ vừa mỗi hàng một phần tử.
- Dynamic Type: kiểu chữ hệ thống, `minimumScaleFactor(0.7)`, chặn cỡ vì khung cố định: khối tới `xxxLarge` (có cảnh báo thì `large`), dải cảnh báo `xLarge`, danh sách bên phải `large`; hình giữ nguyên cỡ. Thiếu chỗ thì ưu tiên cảnh báo, trạng thái, tên cữ, rồi số thuốc.

## [GĐ4] Báo cáo cho bác sĩ (AC-105..107)
- Vị trí: tab Lịch sử, "Theo ngày", `BigButton(title: "Báo cáo cho bác sĩ", icon: "doc.text")` ở ĐẦU nội dung cuộn (trước các ngày; hiện cả khi lịch sử trống).
- Bấm → sheet: tiêu đề "Báo cáo cho bác sĩ", dòng "Chọn số ngày, tính cả hôm nay."*, `BigButton` "7 ngày", `BigButton` "30 ngày" ([GĐ6] thêm "90 ngày"), `LinkButton` "Đóng"*. Chạm một khoảng là tạo ngay và mở bảng chia sẻ hệ thống (`UIActivityViewController`), không có màn xem trước. Hoàn toàn trên máy.
- Đang tạo: `ProgressView` + "Đang tạo báo cáo..."*, khoá các nút. Lỗi: "Chưa tạo được báo cáo. Hãy thử lại."* Huỷ bảng chia sẻ: ở lại sheet, không lỗi.
- VoiceOver: nút đọc đúng chữ; bảng chia sẻ do hệ thống đọc. PDF vẽ bằng chữ thật (không vẽ ảnh).

### Bố cục trang PDF (A4 dọc 595 x 842 pt, lề 40, đen trên trắng)
1. "Báo cáo uống thuốc"* (20pt đậm)
2. "Từ ngày d/m/yyyy đến ngày d/m/yyyy"* và "Tạo lúc HH:mm, d/m/yyyy"* (12pt)
3. "Đúng cữ: M/N (P%)" hoặc "Chưa có dữ liệu" (14pt đậm). Dùng lại `adherence(days:now:)`, đúng định nghĩa AC-107.
4. Mục "Thuốc đang uống"*: bảng Thuốc | Sáng | Trưa | Tối (số viên mỗi cữ, "-" nếu không uống cữ đó). Không có thuốc: "Chưa có thuốc".
5. Mục "Nhật ký uống thuốc"*: bảng Ngày | Sáng | Trưa | Tối, cũ nhất ở trên, gồm mọi ngày trong khoảng (dữ liệu `allMedsSnapshot()`). Ô: giờ "HH:mm" (đã uống đủ); "Uống một phần"; "Bỏ qua"; "Quên"; "Trùng 07:58, 08:03"; "-" (không có thuốc hoặc chưa tới giờ); đã tới giờ hôm nay mà chưa kết luận: "Chưa ghi"*.
6. Chân MỖI trang: "Chỉ ghi lại việc uống thuốc, không phải lời khuyên y tế." và "Trang x/y"*.
- Sang trang: không cắt giữa hàng, lặp lại hàng tiêu đề bảng; ô và tên thuốc dài thì xuống dòng, hàng cao theo; chữ bảng ≥ 11pt; font hệ thống (đủ dấu tiếng Việt).

## [GĐ4] Biểu ngữ hai thuốc cùng tên (AC-131)
- Màn: tab Hôm nay (ngay dưới các thẻ "Có thể đã uống trùng") và tab Tủ thuốc (đầu danh sách, cả khi đang mở trang nào của tab gốc).
- Điều kiện: từ 2 thuốc đang dùng khác id, cùng tên (cắt khoảng trắng, không phân biệt hoa/thường), cùng có cữ Y. Thuốc không đặt tên thì bỏ qua. Mỗi cặp (tên, cữ) một thẻ. Quy tắc đặt trong `MedicineCore`, có test.
- Thành phần: cùng kiểu `duplicateCard` của TodayView (tách thành view dùng chung cho hai tab): `Card(tint: .dangerBg)`, `Label` `exclamationmark.triangle.fill` `.title3.weight(.bold)` `Color.danger`, `BigButton`.
- Chữ: "Có 2 thuốc cùng tên "X" trong cữ Y. Hãy kiểm tra để tránh uống trùng." (X = tên thuốc, Y = Sáng/Trưa/Tối; từ 3 thuốc thì số 2 thay bằng số thực*). Nút "Đã hiểu".
- "Đã hiểu": ẩn thẻ của (tên, cữ) đó trên máy này, ở cả hai tab, lưu qua lần mở lại; hiện lại nếu có thêm thuốc cùng tên trong cữ đó. Không xoá, không gộp thuốc nào.
- Rỗng: không hiện gì. Không có đang tải/lỗi (dữ liệu trên máy).
- VoiceOver: "Cảnh báo: " + câu trên, nút "Đã hiểu" là phần tử riêng, đầu danh sách. Dynamic Type lớn nhất: câu xuống dòng, không cắt.

# [GĐ5] Người thân theo dõi

## [GĐ5] Luồng
1. Chủ: Cài đặt → "Người thân" → "Mời người thân" → đồng ý → mã (AC-108, 109).
2. Người xem: Cài đặt → "Người thân" → "Nhập mã mời" → mã + tên gọi → danh sách (AC-111).
3. Người xem: "Xem" một người → màn xem (AC-114..117). Hai bên: "Gỡ liên kết" (AC-118).

## [GĐ5] Mục "Người thân" (AC-108, 111, 118, 124, 125)
- Trong Cài đặt: một thẻ ngay dưới "Tài khoản và đồng bộ", một hàng "Người thân" (biểu tượng `person.2.fill`, `.title2`, mũi tên, cao ≥ 68) mở màn riêng; nút quay lại có chữ "Cài đặt". Không tab nào khác có gì liên quan người thân, nên mẹ không gặp nếu không tìm.
- Màn này LUÔN mở được, có hay không có Plus. Hai phần có tiêu đề rõ, phần của chủ ở trên, chỉ MỘT nút cam:
  1. "Người thân xem thuốc của bạn"*: `BigButton` "Mời người thân"; tiêu đề con "Ai đang xem"; mỗi người một `Card`: "Tài khoản Apple ····XXXX" (che như AC-82), "Liên kết ngày d/m/yyyy"* (`dmy`), nút chữ đỏ "Gỡ liên kết".
  2. "Bạn xem thuốc của người thân"*: mỗi người một `Card`: tên gọi (`.title2` đậm), nút phụ "Xem", nút chữ đỏ "Gỡ liên kết"; dưới cùng nút phụ "Nhập mã mời" ([GĐ6] thêm dòng "Dành cho người theo dõi. Cần gói Plus."* khi chưa có Plus).
- Rỗng: "Chưa có ai xem."* / "Bạn chưa xem thuốc của ai."*
- Đang tải: `ProgressView` + "Đang tải..."*. Lỗi: "Chưa tải được. Hãy kiểm tra kết nối rồi thử lại." + `LinkButton` "Thử lại"*; hai nút mời/nhập mã vẫn hiện.
- Chưa đăng nhập hoặc hết phiên: CHỈ hiện "Hãy đăng nhập để dùng mục Người thân." + `BigButton` "Đăng nhập" (hoặc "Đăng nhập lại"); không danh sách, không hai nút mời/nhập mã (AC-108, AC-119).
- VoiceOver: hai tiêu đề phần có trait `.isHeader`; nút đọc kèm đối tượng ("Xem thuốc của Mẹ", "Gỡ liên kết với Mẹ"); "····" đọc như AC-82.

## [GĐ5] Màn đồng ý (AC-108)
- Sheet. Tiêu đề "Mời người thân". Nội dung (ba đoạn, `.title3`): "Người được mời xem được tên thuốc, số viên còn, giờ uống, cữ bỏ qua, cữ chưa ghi uống của hôm nay và 7 ngày." / "Họ không sửa được gì."* / "Bạn gỡ liên kết được bất cứ lúc nào."*
- Nút: `BigButton` "Đồng ý, tạo mã", nút phụ "Không" (cùng cỡ). "Không" hoặc vuốt xuống: đóng, không tạo mã. Lần nào bấm "Mời người thân" cũng hiện màn này.
- Chưa đăng nhập hoặc phiên hết hạn: thay "Đồng ý, tạo mã" bằng dòng "Hãy đăng nhập để mời người thân."* + `BigButton` "Đăng nhập" (sheet [GĐ4], hoặc "Đăng nhập lại"); xong thì quay lại màn đồng ý.
- Đang tạo: "Đang tạo mã..."*, khoá nút. Lỗi: "Chưa tạo được mã. Hãy kiểm tra kết nối rồi thử lại."*

## [GĐ5] Màn mã mời (AC-109)
- Cùng sheet. Từ trên: "Mã mời"* → mã 8 số tách hai nhóm "1234 5678" (`.largeTitle.weight(.bold).monospacedDigit()`; `ViewThatFits`: không vừa một dòng thì hai nhóm xếp dọc) → "Hết hạn sau N phút"* (dưới 60 giây: "Hết hạn sau N giây"*, tính từ giờ hết hạn server trả, `TimelineView`) → "Gửi mã này cho người thân. Họ mở Cài đặt, Người thân, rồi bấm Nhập mã mời."* → `ShareLink` kiểu `BigButton` "Chia sẻ mã"* → nút phụ "Xong"*.
- Nội dung chia sẻ: "Mã mời xem thuốc: 12345678. Mã dùng được một lần, trong 15 phút."*
- Hết hạn: ẩn mã và nút chia sẻ, "Mã đã hết hạn."* + `BigButton` "Tạo mã mới"*. Mã không lưu lại; đóng rồi mời lại là mã mới, mã cũ mất hiệu lực.
- VoiceOver: đọc từng chữ số theo hai nhóm (`.speechSpellsOutCharacters`); dòng hạn `.updatesFrequently`, chỉ announce khi hết hạn.

## [GĐ5] Màn nhập mã mời (AC-110..112)
- Sheet. Tiêu đề "Nhập mã mời" → ô "Mã mời"* (`numberPad`, chỉ giữ chữ số, tối đa 8, dán "1234 5678" vẫn được; kiểu ô mã OTP [GĐ3]) → ô "Tên gọi"* (gợi ý "Ví dụ: Mẹ", 1 đến 30 ký tự sau khi cắt khoảng trắng) → dòng lỗi → `BigButton` "Liên kết"* → `LinkButton` "Quay lại".
- Chưa đăng nhập: chỉ hiện "Hãy đăng nhập để xem thuốc của người thân."* + "Đăng nhập" + "Quay lại".
- Đang xử lý: "Đang liên kết..."*, khoá nút. Thành công: đóng sheet, người đó có trong phần 2. Đã liên kết sẵn: cũng đóng sheet, không thêm hàng mới.
- Lỗi:
  - Mã hết hạn/đã dùng/bị thay/không tồn tại (một câu chung), hoặc chưa đủ 8 số: "Mã không đúng hoặc đã hết hạn. Hãy xin mã mới."*
  - Tên trống/quá dài: "Hãy nhập tên gọi từ 1 đến 30 ký tự."*
  - Mã của chính mình: "Đây là mã của chính bạn."*
  - Đủ 5 người xem: "Người này đã có đủ 5 người xem."*
  - 429: hai dòng như AC-75 ("Bạn thử quá nhiều lần. Hãy đợi một lúc rồi thử lại." + "Thử lại sau ...").
  - Mạng/5xx: "Chưa liên kết được. Hãy kiểm tra kết nối rồi thử lại."*

## [GĐ5] Màn xem một người thân (AC-114..117, AC-119)
- Màn đẩy trong `NavigationStack`, nút quay lại "Người thân", tiêu đề = tên gọi. KHÔNG có nút ghi/sửa/xoá liều hay thuốc.
- Chưa đăng nhập (hoặc phiên hết hạn): CHỈ hiện "Hãy đăng nhập để xem thuốc của người thân."* + `BigButton` "Đăng nhập", không dữ liệu nào.
- Quy tắc giờ (mọi chỗ trên màn): hôm nay "HH:mm"; khác ngày "HH:mm ngày d/M".
- Bố cục từ trên:
  1. "Chỉ xem"* (`lock.fill`, `ink2`), "Cập nhật lúc HH:mm" (`.title2.weight(.bold)`), nút phụ "Tải lại". Máy kia chưa đồng bộ xong lần nào: "Chưa có dữ liệu từ máy người thân."* và không có các phần dưới.
  2. Cữ trùng: `Card(tint: .dangerBg)` "{Thuốc} cữ {Sáng|Trưa|Tối}: Có thể đã uống trùng" (không có "Đã hiểu").
  3. "Hôm nay": mỗi cữ có thuốc một `Card`: "Sáng · 08:00", dòng trạng thái, tên các thuốc.
  4. "Thuốc sắp hết: N"*: "{Thuốc} chỉ còn đủ N ngày" / "{Thuốc} đã hết thuốc" (chữ TodayView, ngưỡng 3 ngày); N = 0: "Không có thuốc sắp hết."*
  5. "7 ngày gần nhất": 6 ngày trước hôm nay (hôm nay đã ở trên), mới nhất trước, mỗi ngày một `Card`, mỗi cữ một hàng tên cữ + trạng thái.
- Trạng thái mỗi cữ (biểu tượng + chữ):
  - "Đã uống lúc HH:mm"; "Đã uống X trên Y loại"; "Bỏ qua"; chưa tới giờ: "Cữ tới HH:mm".
  - Đã tới giờ, chưa có bản ghi (kể cả đang hoãn), lần đồng bộ cuối TRƯỚC giờ cữ: "Chưa có tin mới từ HH:mm"; SAU giờ cữ: "Chưa ghi uống (tính đến HH:mm)". HH:mm là giờ đồng bộ cuối.
  - Cả hai câu trên, và cữ uống một phần, thêm dòng "Hãy hỏi trước khi nhắc uống, tránh uống trùng." Màu `waitAmber`, không đỏ. KHÔNG BAO GIỜ có "Quên"/"Bỏ lỡ".
- Đang tải (mở màn, "Tải lại", app vào foreground): `ProgressView` + "Đang tải..."*, không hiện dữ liệu cũ, khoá "Tải lại". Lỗi: chỉ "Chưa tải được. Hãy kiểm tra kết nối rồi thử lại." + "Tải lại"; xoá mọi dữ liệu đang hiện. Server báo hết liên kết: xoá dữ liệu khỏi màn, chỉ ghi "Liên kết đã được gỡ."; quay lại thì hàng đã biến khỏi danh sách.
- Dữ liệu chỉ trong bộ nhớ: không SwiftData, không file, không cache URL (AC-119).
- Lưu ý Dev: tính bằng `Snapshot` với múi giờ của máy mẹ; giờ hiển thị cũng theo múi giờ đó. KHÔNG tái dùng `DoseTable`, `StatusLabel`, `hmm()`, `dmy()` cho màn này (chúng dùng `Calendar.current`, giờ cữ của máy này và chữ "Bỏ lỡ").
- VoiceOver: mỗi thẻ cữ là một phần tử (tên cữ, trạng thái, câu nhắc hỏi, thuốc); tiêu đề phần `.isHeader`; thẻ trùng đọc "Cảnh báo: ...". Dynamic Type: mọi hàng xếp dọc khi không vừa.

## [GĐ5] Gỡ liên kết (AC-118)
- `.alert` tiêu đề "Gỡ liên kết?"*. Chủ: "Người này sẽ không còn xem được thuốc của bạn."* Người xem: "Bạn sẽ không còn xem được thuốc của {tên}."* Nút "Giữ lại" (`.cancel`), "Gỡ liên kết" (`.destructive`).
- Đang gỡ: khoá nút. Xong: hàng biến mất. Lỗi: giữ nguyên, "Chưa gỡ được liên kết. Hãy kiểm tra kết nối rồi thử lại."*

# [GĐ6] gói Plus

## [GĐ6] Lối vào và chỗ khoá (AC-124..127)
- Cài đặt: thẻ cuối cùng, một hàng "Gói Plus" (`star.circle`, cao ≥ 68); đang có Plus thì thêm dòng "Đang dùng"*.
- Sheet báo cáo: "90 ngày" luôn thấy; chưa có Plus thì là nút phụ có `lock.fill`, chữ "90 ngày" và dòng "Cần gói Plus"* → mở màn Plus, mua xong đóng về sheet báo cáo. "7 ngày", "30 ngày" không đổi.
- Người thân: chỉ bấm "Xem" hoặc "Nhập mã mời" khi chưa có Plus (kể cả hết hạn) mới ra màn Plus, KHÔNG gọi tải dữ liệu người thân. Mở danh sách, "Gỡ liên kết" và toàn bộ phần của chủ không bị khoá.
- Màn Plus chỉ mở từ các lối trên. Không tự bật, không huy hiệu, không biểu ngữ quảng cáo. Plus hết hạn khi đang ở màn xem: xoá dữ liệu, quay về danh sách.

## [GĐ6] Màn gói Plus (AC-120..123)
- Sheet, `ScrollView`, từ trên:
  1. "Gói Plus" (`.largeTitle`), nút "Đóng" (chữ, cao ≥ 56) ngay đầu.
  2. Lợi ích, hai dòng có biểu tượng: "Theo dõi thuốc của người thân"*, "Báo cáo cho bác sĩ 90 ngày"*. Dưới: "Nhắc thuốc, ghi liều, cảnh báo uống trùng, widget và báo cáo 7, 30 ngày luôn miễn phí."*
  3. Hai nút phụ CÙNG kiểu, không gói nào chọn sẵn hay nổi hơn: "Mua gói tháng: {giá} mỗi tháng"*, "Mua gói năm: {giá} mỗi năm"*. Khi còn đủ điều kiện, trong nút gói năm thêm "Dùng thử 7 ngày" và "sau đó {giá} mỗi năm"*. {giá} = `Product.displayPrice`, không ghi cứng. Bấm nút chỉ mở hộp xác nhận mua của Apple.
  4. "Gói tự gia hạn đến khi bạn huỷ."*
  5. `LinkButton`: "Khôi phục giao dịch mua", "Quản lý gói" (trang quản lý của Apple), "Điều khoản", "Quyền riêng tư" (URL từ cấu hình).
- Không đếm ngược, không "giảm giá hôm nay", không hộp giữ chân khi đóng.
- Trạng thái:
  - Đang tải: `ProgressView` + "Đang tải gói..."*, chưa hiện giá. Đang mua/khôi phục: khoá các nút mua và khôi phục; "Đóng" vẫn bấm được.
  - Không tải được sản phẩm hoặc mua lỗi: "Chưa tải được gói. Hãy thử lại." + `LinkButton` "Thử lại"*; ẩn hai nút giá.
  - Huỷ: ở lại, không lỗi. Chờ duyệt: "Đang chờ phê duyệt" (`clock`, `waitAmber`), chưa mở.
  - Thành công hoặc đã có Plus: hai nút giá thay bằng "Bạn đang dùng gói Plus."* (`checkmark.circle`, `okGreen`); các link giữ nguyên.
  - Khôi phục không có gì: "Không tìm thấy giao dịch để khôi phục."
- VoiceOver: mỗi nút gói đọc trọn một câu (tên gói, giá, chu kỳ, dùng thử); dòng trạng thái được announce. Dynamic Type lớn nhất: giá không `lineLimit`, mọi thứ xếp một cột, cuộn được.
- Mất mạng sau khi mua (AC-128): không có giao diện riêng.

(PM đã chốt mọi chữ đánh dấu * ở GĐ4..6; coi như chữ chốt.)

## [GĐ4..6] Thay bởi mục mới (mâu thuẫn với phần trên)
- [GĐ1] Cổng và bảng chế độ: nay có thể vào app khi chưa đăng nhập (đã "Để sau", lưu trên máy); máy chưa gắn thì Cài đặt theo mục "[GĐ4] Khối tài khoản khi máy chưa gắn".
- [GĐ1] Hộp đăng xuất: câu cuối "Bạn cần đăng nhập lại để dùng app và đồng bộ." thay bằng "Bạn cần đăng nhập lại để đồng bộ."*
- [GĐ1] "Không có tính năng xoá dữ liệu hay đổi tài khoản trong app": nay có "Xoá tài khoản" (đổi tài khoản chỉ qua xoá; dữ liệu máy vẫn không bị xoá).
- [GĐ3] Màn chọn cách đăng nhập: thêm nút "Để sau, dùng không cần tài khoản".

# [GĐ7] Phong cách chung: "Rõ, phẳng, ấm"

Nguồn: tra bằng skill ui-ux-pro-max, nhóm "Medication & Pill Reminder", kiểu "Accessible & Ethical + Flat Design" (tương phản 7:1, phẳng, trạng thái không chỉ dựa vào màu). PM lấy phong cách và quy tắc, KHÔNG lấy: nền xanh lạnh (giữ nền kem, dịu mắt hơn và đã quen), màu nhấn đỏ (trùng nghĩa với cảnh báo), phông Figtree (giữ phông hệ thống để theo cỡ chữ của máy và đủ dấu tiếng Việt), hiệu ứng cuộn.

## [GĐ7] Màu (chỉ khai báo ở `Palette.swift`) (AC-133)
| Tên | Cũ | Mới | Dùng cho |
|---|---|---|---|
| accent | B4532A | 0B5462 | nút chính, chữ bấm được, tab đang chọn |
| accentPressed | 96431F | 083F4A | nút chính lúc nhấn |
| ink2 | 5E5148 | 4A3F37 | chữ phụ |
| okGreen | 2E7D4F | 1A5936 | đã uống |
| danger | 9E2119 | 8F1D16 | nguy hiểm, xoá |
| waitAmber, lowInk | 8A5300, 7A4A00 | 6B4000 | chờ, sắp hết |
| outline (mới) | không có | 85766A | viền nút phụ, ô chọn, thẻ chưa chọn |

bg, ink, field, divider và các nền nhạt giữ nguyên. Lý do đổi accent: cam đất trên nền kem chỉ 4,4:1 và gần màu với đỏ cảnh báo; xanh cổ vịt đạt 7,5:1 và không lẫn với đỏ, hổ phách. AccentColor trong Assets đặt bằng accent để hộp thoại hệ thống cùng màu. Bản in PDF giữ đen trên trắng.

## [GĐ7] Quy tắc nút (AC-134)
- Mỗi màn chỉ MỘT nút tô đặc (`BigButton`): việc chính của màn đó. Việc khác dùng `SecondaryButton` (nền field, viền outline 1,5pt) hoặc `LinkButton`. Màn uống thuốc: "Đã uống ..." là nút chính duy nhất.
- Ô chọn một trong nhiều (chip, điểm 1 đến 10) KHÔNG tô đặc: đang chọn là nền trắng, viền accent 3pt, chữ accent, dấu tích tròn ở góc trên phải; chưa chọn là nền field, viền outline 1,5pt. Dùng `chip(on:ink:in:)` trong Theme.swift. `LinkButton` là liên kết chữ, không phải nút phụ, nên không có viền.
- Mọi nút có phản hồi khi nhấn. Cỡ và chữ của nút giữ nguyên. Khoảng cách giữa hai nút tối thiểu 8pt.

## [GĐ7] Tab Hôm nay, thứ tự từ trên xuống (AC-134, AC-135)
1. Ngày. 2. Cảnh báo có thể uống trùng, thuốc trùng tên (nút "Đã hiểu" là nút phụ). 3. Thẻ cữ cần uống, có nút chính duy nhất "Uống ngay"/"Uống nốt". 4. "Chưa bật chuông báo thức" (nút phụ). 5. Thuốc sắp hết. 6. Bảng cữ hôm nay. 7. Mời chấm điểm (nút phụ).
Chưa có thuốc: "Tạo nhóm thuốc" là nút chính.

## [GĐ7] Màn uống thuốc, thẻ thuốc (AC-136)
- KHÔNG làm mờ thẻ chưa chọn: tên, số viên, cảnh báo luôn rõ 100%. Chỉ ảnh được mờ còn 0,5.
- Đã chọn: viền okGreen 3pt, dấu tích đặc, chữ "Sẽ ghi đã uống". Chưa chọn: viền outline 1,5pt, vòng tròn rỗng, chữ "Chưa chọn".
- "Mới uống lúc HH:mm" nằm trong ô nền dangerBg, chữ danger, ngay dưới tên thuốc, kèm biểu tượng tam giác.
- Ghi uống thành công: rung báo thành công một lần. Không rung ở chỗ khác.

## [GĐ7] Biểu tượng app (AC-137)
Nền accent phẳng, dấu tích ghép từ một viên nén màu kem và một viên con nhộng nửa kem nửa hổ phách (F4B24C). Không chữ, không bóng. Bản sáng, tối (nền 083F4A) và một màu; 1024x1024, không kênh trong suốt.

Không làm đợt này: giao diện tối (app đang ép giao diện sáng ở mọi màn).

# [GĐ8] Sức khoẻ và lịch uống không phải mỗi ngày

## [GĐ8] Điều hướng
Tab thứ tư "Sức khoẻ", giữa Tủ thuốc và Lịch sử, gồm bốn thẻ lớn: Thuốc khi cần, Sổ sức khoẻ, Tái khám, Thẻ khẩn cấp. Mỗi thẻ có sẵn thông tin mới nhất để không phải bấm vào mới biết.

## [GĐ8] Quy tắc
- Ngày không uống phải được NÓI RA ("Hôm nay KHÔNG uống"), không để trống. Uống methotrexat mỗi ngày thay vì mỗi tuần là lỗi đã gây chết người (ISMP).
- Quy tắc ngày nằm chung từ điển với số viên của cữ (`DayRule`), để lịch sử sửa và đồng bộ không thể có số viên mà thiếu ngày.
- Thêm thuốc thì hiện "Lần uống đầu: ..." ngay trên nút lưu.
- Ô nhập: chạm chỗ nào trong ô cũng nhập được; ô đang nhập viền accent 3pt; ví dụ ghi "Ví dụ: 130" để không nhầm là số đã nhập. "Lưu" luôn nằm trên bàn phím.
- Cảnh báo nguy cấp: dấu hiệu phải gọi 115 đứng trước lời khuyên đo lại. "Gọi 115" là nút phụ chữ danger.
- Biểu đồ huyết áp phân biệt hai đường bằng cả màu, kiểu nét và hình điểm.
- Cảnh báo không khớp thì không hiện gì. Không có câu nào nói thuốc "an toàn".
- "Hết thuốc" không phải là "hết bệnh": thẻ nằm trên đầu Hôm nay, nền vàng, "Đã mua thêm" đứng trước "Đã uống xong".
- Hạn dùng nhập bằng bánh xe, để sẵn ngày 31 vì hộp thường chỉ ghi tháng và năm. Bản ghi hạn dùng có id riêng suy ra từ id thuốc (`MedExpiry.recordID`): dùng thẳng id thuốc sẽ đè mất thuốc khi cần.
- Năm ghi qua `DayStamp.dmy`; ghép số năm thẳng vào `Text` sẽ thành "2.026".
- Danh sách mua: chạm cả thẻ để đổi "Có mua" và "Không mua", có cả chữ lẫn biểu tượng.
