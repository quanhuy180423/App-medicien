# Tasks: Tài khoản (Sign in with Apple) + đồng bộ, backend Rust/MongoDB

Đầu vào cho Dev: docs/requirements.md (AC), docs/design.md (UI, nhãn GĐ1/GĐ2), docs/test-cases.md (không được sửa).
Làm GĐ1 xong, Tester đợt 2 báo PASS rồi mới làm GĐ2. Trong mỗi giai đoạn làm theo thứ tự T.

## Quy ước chung
- Backend nằm trong `backend/` (Cargo, docker-compose cho MongoDB); Dev viết `backend/README.md` ghi lệnh chạy, lệnh test, biến môi trường để Tester dùng. KHÔNG sửa CLAUDE.md.
- Bản Debug của app gọi `http://127.0.0.1` được; Release chỉ `https://` (AC-41). `-fakeAppleSub` chỉ có ở Debug (AC-53); backend chỉ nhận khoá thử khi `APP_ENV=dev` (AC-54).
- Báo thức, nút "Đã uống"/"Hoãn", ghi liều KHÔNG được phụ thuộc đăng nhập hay mạng.
- Working tree có thay đổi chưa commit của người dùng (PillCounter, PillBlobs, Package.swift, project.pbxproj...): không hoàn nguyên hay định dạng lại; chỉ sửa tối thiểu project.pbxproj để thêm file/entitlement mới.
- Không commit, không push.

## GĐ1: Tài khoản + backend nền
| Mã | Mô tả | AC | Model | Trạng thái |
|----|-------|----|-------|------------|
| T-1 | Khung backend: `backend/` Cargo + docker-compose MongoDB, `GET /health` (200/503 `db_unavailable`, tự phục hồi khi Mongo bật lại), cấu hình bằng biến môi trường, chỉ lắng nghe 127.0.0.1 mặc định, log không lộ token/dữ liệu | AC-1, 2, 10 | sonnet | Xong |
| T-2 | Backend đăng nhập: xác minh identity token Apple (JWKS có cache, iss/aud/exp/nonce), tài khoản theo `sub`, cấp/thu hồi phiên, `me`, đăng xuất, `SESSION_TTL_SECONDS`, bộ mã lỗi theo AC-4, khoá thử khi `APP_ENV=dev`; kèm `cargo test` dùng khoá ký thử | AC-3, 4, 5, 6, 7, 46, 47, 54 (+10) | sonnet | Xong |
| T-3 | App nền tài khoản: capability Sign in with Apple, Keychain cho token phiên, "chế độ tài khoản trên máy" (lưu qua lần mở app, đọc đồng bộ lúc khởi tạo), client gọi login/me/logout, cấu hình URL Debug/Release, `-fakeAppleSub` | AC-19, 20, 25, 41, 53 | sonnet | Xong |
| T-4 | App giao diện đăng nhập: `AppEntry` + `LoginView` (lớp phủ trong ZStack để báo thức vẫn mở DoseAlarmView trước), nonce, nút Apple, huỷ/lỗi, hộp "Apple ID khác" + "Dùng tiếp trên máy này" | AC-17, 18, 24, 28, 40, 52 | sonnet | Xong |
| T-5 | App Cài đặt: khối "Tài khoản và đồng bộ" (tài khoản, trạng thái phiên GĐ1, "Đăng nhập lại", "Đăng xuất" + hộp xác nhận), hết phiên không chặn dùng, báo thức/ghi liều độc lập đăng nhập, Dynamic Type lớn nhất | AC-21, 22, 23, 26, 27, 29, 30, 35 | sonnet | Xong |

## GĐ2: Đồng bộ
| Mã | Mô tả | AC | Model | Trạng thái |
|----|-------|----|-------|------------|
| T-6 | Backend dữ liệu: lưu 6 loại bản ghi + giờ cữ, endpoint đẩy/kéo tăng dần theo con trỏ, lấy theo id, idempotent, cách ly theo tài khoản (id duy nhất theo tài khoản), kiểm tra bản ghi sai (400, 413 > 10 MB), 503 khi Mongo dừng | AC-2 (phần GĐ2), 8, 9, 11, 12, 15, 16, 42 | sonnet | Xong |
| T-7 | Backend quy tắc xung đột: IntakeRecord chỉ thêm (giữ cả hai bản trùng cữ), bia mộ theo id không hồi sinh, xoá cha kéo theo con, cữ có IntakeRecord thì Hoãn/Bỏ qua bị bỏ qua, hai Course mở trong một nhóm giữ cả hai | AC-13, 14, 48, 49, 51 | sonnet | Xong |
| T-8 | App động cơ đồng bộ: id toàn cục + cờ xoá cho các `@Model` (di chuyển dữ liệu của người dùng cũ không mất, không nhân đôi), hàng đợi thay đổi bền vững, đẩy/kéo, kích hoạt (vừa đăng nhập, vào foreground, sau mỗi lần ghi, "Đồng bộ ngay"), lỗi 5xx/mất mạng không làm mất dữ liệu | AC-31, 32, 33, 43 | opus | Xong |
| T-9 | App hệ quả sau gộp: máy thứ hai kéo dữ liệu và đặt báo thức, cữ máy kia đã uống thì báo thức máy này không reo, hoàn tác lan sang máy kia, xoá nhóm lan sang máy kia, thuốc đã xoá không hiện liều mới, Hoãn gặp Đã uống | AC-34, 37, 38, 50, 55 | sonnet | Xong |
| T-10 | App giao diện GĐ2: dòng trạng thái đồng bộ + nút "Đồng bộ ngay" dùng chung nút "Đăng nhập lại", biểu ngữ "Có thể đã uống trùng" (chỉ hôm nay, nút "Đã hiểu"), cảnh báo "Nhóm có 2 đợt đang dùng cùng lúc", Dynamic Type | AC-36, 39, 44, 45 | sonnet | Xong |

## Ghi chú model
- T-8 dùng **opus**: đây là phần kiến trúc khó nhất (theo dõi thay đổi SwiftData, hàng đợi ngoại tuyến bền vững, di chuyển dữ liệu người dùng cũ mà không nhân đôi hay mất, tương tác với báo thức), sai ở đây gây mất hoặc trùng dữ liệu thuốc. Các task còn lại dùng sonnet; chỉ nâng lên opus nếu một task sửa hỏng sau vòng 1 và có lý do rõ.

## GĐ3: Email OTP + Google (bắt đầu SAU KHI GĐ2 qua Tester đợt 2)
Đầu vào thêm: docs/requirements.md AC-56..88 (và Q-20..Q-29), docs/design.md các mục [GĐ3], docs/test-cases.md TC-210..358 (không được sửa). Thứ tự: backend (T-11..T-13) rồi app (T-14..T-16). Điều kiện: PM build và giữ bản app GĐ2 để Tester kiểm nâng cấp (AC-84, AC-69d) trước khi Dev đụng code GĐ3.
| Mã | Mô tả | AC | Model | Trạng thái |
|----|-------|----|-------|------------|
| T-11 | Backend nền nhiều nhà cung cấp: tài khoản theo cặp (nhà cung cấp, định danh) không gộp theo email, di chuyển tài khoản Apple đang có mà không mất dữ liệu đồng bộ, cách ly giữa các nhà cung cấp, thêm Mailpit vào docker-compose, `cargo test` GĐ3 chạy không cần Internet | AC-69, 70, 71 | sonnet | Xong |
| T-12 | Backend Email OTP: gửi mã (6 số, hạn, một lần, mã mới thay mã cũ), xác nhận, giới hạn 5 lần sai và tần suất gửi (`Retry-After`), băm email/OTP, bộ gửi thư thay được (SMTP/giả), `rate_limited`/`otp_*`/`email_unavailable`, log không lộ OTP/email | AC-56..65 | sonnet | Xong |
| T-13 | Backend Google: xác minh ID token (JWKS có cache, iss/aud/exp/nonce), `google_unavailable`, ghi đè JWKS chỉ khi `APP_ENV=dev`, log không lộ token | AC-66, 67, 68 | sonnet | Xong |
| T-14 | App nền nhiều nhà cung cấp: `AccountRecord` thêm provider (thiếu = Apple, nâng cấp GĐ1/2 không mất), quy tắc gắn máy theo cặp trong MedicineCore + test, hộp "Tài khoản khác" (Apple↔Apple giữ chữ AC-40), hiển thị tài khoản từng loại trong Cài đặt, "Đăng nhập lại" theo nhà cung cấp, token phiên ở Keychain | AC-80, 81, 82, 84, 87, 88 | sonnet | Xong |
| T-15 | App Email: màn chọn 3 nút, nhập email (kiểm cục bộ), nhập mã 6 số, gửi lại + đếm ngược 60 giây, 429, lỗi 5xx/timeout, sheet "Đăng nhập lại" bằng Email, đóng báo thức về đúng bước đang dở, Dynamic Type | AC-72, 73, 74, 75, 76, 83, 85 | sonnet | Xong |
| T-16 | App Google: nút Google, `-fakeGoogleSub` chỉ Debug (Release không chứa chuỗi này), Google client ID qua cấu hình build, vào app không phiên khi mất server, chưa có client ID thì hiện "chưa sẵn sàng" | AC-77, 78, 79, 86 | sonnet | Xong |

## GĐ4, GĐ5, GĐ6: dễ dùng, người thân, Medicine Plus (app bắt đầu SAU KHI T-16 xong và GĐ3 qua Tester đợt 2)
Đầu vào: docs/requirements.md AC-89..131 (Q-31..Q-38), docs/design.md mục [GĐ4]/[GĐ5]/[GĐ6], docs/test-cases.md từ TC-367 (không được sửa). T-17 chỉ đụng `backend/` nên chạy song song với T-15/T-16.
| Mã | Mô tả | AC | Model | Trạng thái |
|----|-------|----|-------|------------|
| T-17 | Backend: `DELETE /v1/me` xoá hết và lặp lại được; mã mời, liên kết, danh sách người xem/người được xem, gỡ liên kết, endpoint chỉ xem (7 ngày + dữ liệu tính số viên còn, không ảnh), múi giờ và "đồng bộ xong lúc" của máy chủ dữ liệu; giới hạn thử mã | AC-94, 95, 109, 110, 112, 113 (+115 phần server) | sonnet | Xong |
| T-18 | App: "Để sau, dùng không cần tài khoản", Cài đặt "Chưa đăng nhập"/"Đăng nhập", xoá tài khoản + gỡ gắn máy, cảnh báo hai thuốc cùng tên trong một cữ | AC-89..93, 96, 97, 131 | sonnet | Xong |
| T-19 | App: Widget (target extension mới, App Group, ảnh chụp trạng thái do app ghi ra; KHÔNG chuyển chỗ kho SwiftData) | AC-98..104 | opus | Xong |
| T-20 | App: báo cáo PDF 7/30 ngày, chia sẻ | AC-105..107 | sonnet | Xong |
| T-21 | App: người thân (mời, đồng ý, nhập mã, danh sách, màn chỉ xem, gỡ) | AC-108, 111, 114..119 | sonnet | Xong |
| T-22 | App: Medicine Plus (StoreKit 2, `.storekit`, màn Plus, khoá theo dõi người thân và báo cáo 90 ngày) | AC-120..130 | sonnet | Xong |
| T-23 | App: lịch sử thay đổi cữ của thuốc, để ngày cũ không bị tính lại theo lịch mới | AC-132 | sonnet | Xong |
| T-24 | App: điều tra và sửa nút "Đã uống"/"Hoãn" trên báo thức không ghi liều (iOS 26.5) | AC-26, 27, 90 | opus | Xong |
| T-25 | App: phong cách chung GĐ7 (màu, thứ bậc nút, thứ tự tab Hôm nay, thẻ màn uống thuốc, biểu tượng app) | AC-133..138 | sonnet | Xong |
| T-26 | App vòng sửa 1: nhắc lại sau khi hoãn/đổi giờ cữ, số thứ tự thuốc không tên, chữ banner báo thức | test-report GĐ4..GĐ7 vòng 0, lỗi 1, 4, 5 | sonnet | Xong |
| T-27 | App vòng sửa 1: màn uống thuốc ở cửa sổ riêng để báo thức không làm mất phần đang gõ; nền che thanh trạng thái | test-report GĐ4..GĐ7 vòng 0, lỗi 2, 3, 6 | sonnet | Xong |

- T-19 dùng **opus**: thêm target extension bằng tay vào project.pbxproj, chia sẻ dữ liệu giữa hai tiến trình và dựng timeline đúng; hỏng thì hoặc cả project không build, hoặc widget ghi sai "Đã uống", nguy hiểm trực tiếp.
- T-24: nguyên nhân là iOS 26.5 trên simulator từ chối app không có Team ID (project tối thiểu cũng lỗi y hệt; 26.4 và 27.2 thì nhận). Không sửa code nút. BẮT BUỘC bấm thử "Đã uống" và "Hoãn" trên iPhone thật trước khi phát hành. Trên simulator 26.5, bấm hụt không ghi liều và lần nhắc sau vẫn reo.
