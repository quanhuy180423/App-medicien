# Backend Medicine (Rust + MongoDB), GĐ1 + GĐ2 (đồng bộ) + GĐ3 (Email OTP, Google, tài khoản nhiều nhà cung cấp)

Axum + driver MongoDB chính thức + `jsonwebtoken` (xác minh identity token Apple). Chỉ lắng nghe `127.0.0.1` mặc định.

## Chạy
```
cd backend
docker compose up -d     # MongoDB 8 ở 127.0.0.1:27018 (không phải 27017, để khỏi đụng mongod cài sẵn) + Mailpit (SMTP 127.0.0.1:1025, web/API 127.0.0.1:8025)
APP_ENV=dev cargo run    # lắng nghe 127.0.0.1:8080
cargo test               # tự chứa: khoá ký thử + JWKS giả ở localhost + bộ gửi thư giả trong tiến trình; không cần Internet/Apple/SMTP/Mailpit
```
Không chạy `docker compose up -d` thì `cargo test` fail sau ~3 giây với thông báo nêu rõ việc cần làm. Mỗi test dùng một database riêng và tự xoá.

## Đăng nhập thử cho app Debug (`-fakeAppleSub`, AC-53/54)
App Debug tự ký identity token bằng khoá thử `tests/keys/k1.pem` (kid `k1`, mã nằm trong `Medicine/Account/DebugFakeApple.swift`, bọc `#if DEBUG`, không có trong Release). Backend phải tin khoá đó qua JWKS tĩnh `dev-jwks/jwks.json`:
```
cd backend
(cd dev-jwks && python3 -m http.server 8081 --bind 127.0.0.1) &
APP_ENV=dev APPLE_JWKS_URL=http://127.0.0.1:8081/jwks.json cargo run
```
Chạy app Debug với tham số `-fakeAppleSub userA` (Simulator gọi được `http://127.0.0.1:8080`), rồi bấm "Đăng nhập bằng Apple": bỏ qua hộp thoại Apple, `sub` = `userA`. Thiếu giá trị, rỗng hoặc chỉ khoảng trắng thì bỏ qua tham số. Nếu đổi bundle id thì đặt `APPLE_BUNDLE_ID` cho khớp (token thử dùng bundle id của app).

## Đưa lên máy chủ thật
Xem [deploy/README.md](deploy/README.md) (Docker Compose: Caddy HTTPS, backend, MongoDB, sao lưu).

## Biến môi trường
| Biến | Mặc định | Ghi chú |
|------|----------|---------|
| `LISTEN_ADDR` | `127.0.0.1:8080` | |
| `MONGODB_URI` | `mongodb://127.0.0.1:27018` | cũng được `cargo test` dùng |
| `MONGODB_DB` | `medicine` | |
| `APP_ENV` | (không đặt) | chỉ `dev` mới cho đặt `APPLE_JWKS_URL` |
| `APPLE_JWKS_URL` | `https://appleid.apple.com/auth/keys` | đặt khi `APP_ENV` khác `dev` thì backend từ chối khởi động |
| `APPLE_BUNDLE_ID` | `huytrinh.Medicine` | giá trị `aud` bắt buộc |
| `SESSION_TTL_SECONDS` | `2592000` (30 ngày) | số nguyên dương; không có làm mới token |
| `OTP_TTL_SECONDS` | `600` | hạn của mã OTP (>= 1); thư ghi "N phút" = TTL/60 làm tròn lên, tối thiểu 1 |
| `OTP_MAX_ATTEMPTS` | `5` | số lần nhập sai tối đa cho mỗi mã (>= 1) |
| `OTP_RESEND_SECONDS` | `60` | giãn cách giữa hai lần gửi thành công cho cùng email (>= 0) |
| `OTP_MAX_PER_HOUR` | `5` | số lần gửi thành công tối đa mỗi email trong cửa sổ trượt 3600 giây (>= 1) |
| `CLIENT_IP_HEADER` | (không đặt) | tên header chứa IP khách do proxy của mình đặt, vd. `X-Forwarded-For` (lấy phần tử cuối). Không đặt thì không giới hạn theo IP. CHỈ đặt khi backend nằm sau proxy, nếu không ai cũng giả được IP |
| `OTP_MAX_PER_IP_HOUR` | `30` | số lần xin mã tối đa mỗi IP (IPv6: mỗi dải /64) trong 3600 giây, tính cả lần gửi thư hỏng; vượt thì 429 kèm `Retry-After`. Đếm trong bộ nhớ, khởi động lại là đếm lại (>= 1) |
| `EMAIL_PEPPER` | dev: giá trị cố định không bí mật; ngoài dev có `SMTP_HOST` thì BẮT BUỘC | khoá trộn vào băm email và OTP. ĐỔI GIÁ TRỊ = mọi tài khoản Email cũ không đăng nhập được nữa (định danh là băm có khoá) |
| `SMTP_HOST` | (không đặt) | không đặt thì gửi mã trả 503 `email_unavailable` |
| `SMTP_PORT` | `587` | |
| `SMTP_TLS` | `starttls` | `starttls`, `tls` hoặc `none`; `none` (không mã hoá) chỉ khi `APP_ENV=dev` |
| `SMTP_USERNAME`, `SMTP_PASSWORD` | (không đặt) | đặt cả hai thì đăng nhập SMTP |
| `SMTP_FROM` | `DoseOnce <no-reply@medicine.local>` | người gửi |
| `GOOGLE_CLIENT_ID` | (không đặt) | `aud` bắt buộc của Google ID token. Không đặt thì `POST /v1/auth/google` trả 503 `google_unavailable` (thân sai vẫn 400); backend vẫn chạy |
| `GOOGLE_JWKS_URL` | `https://www.googleapis.com/oauth2/v3/certs` | đặt khi `APP_ENV` khác `dev` thì backend từ chối khởi động |

## Email OTP bằng Mailpit (dev, AC-71)
Mailpit nằm trong `docker compose up -d` (SMTP `127.0.0.1:1025`, giao diện web `http://127.0.0.1:8025`, API `http://127.0.0.1:8025/api/v1/`; không đụng 27018/8080/8081). Chạy backend trỏ tới Mailpit:
```
cd backend
APP_ENV=dev SMTP_HOST=127.0.0.1 SMTP_PORT=1025 SMTP_TLS=none cargo run
curl -s -X POST 127.0.0.1:8080/v1/auth/email/request -d '{"email":"toi@example.com"}'
# đọc mã: mở http://127.0.0.1:8025, hoặc
curl -s 127.0.0.1:8025/api/v1/messages | python3 -c "import sys,json;print(json.load(sys.stdin)['messages'][0]['ID'])"   # ID thư mới nhất
curl -s 127.0.0.1:8025/api/v1/message/<ID> | python3 -c "import sys,json;print(json.load(sys.stdin)['Text'])"
curl -s -X POST 127.0.0.1:8080/v1/auth/email/verify -d '{"email":"toi@example.com","code":"123456"}'
curl -s -X DELETE 127.0.0.1:8025/api/v1/messages   # xoá hộp thư
```
Mã OTP chỉ có trong thư; phản hồi và log không bao giờ có mã.

## Hợp đồng API (GĐ1)
JSON, UTF-8. Thời điểm là RFC 3339 UTC (`2026-12-18T08:00:00Z`). Token phiên gửi bằng header `Authorization: Bearer <session_token>`.

Lỗi luôn có dạng `{"error":{"code":"...","message":"..."}}` (không stack trace). App chỉ dựa vào `code`, không dựa vào `message`.

| Phương thức, đường dẫn | Yêu cầu | Thành công |
|---|---|---|
| `GET /health` | không | 200 `{"status":"ok"}` |
| `POST /v1/auth/apple` | `{"identity_token":"<JWT Apple>","nonce":"<chuỗi>"}` | 200 `{"session_token":"...","account_id":"...","expires_at":"..."}` |
| `GET /v1/me` | Bearer | 200 `{"account_id":"...","expires_at":"..."}` |
| `POST /v1/auth/logout` | Bearer, không thân | 200 `{"status":"ok"}` (thu hồi đúng phiên này) |

Mã lỗi:
| HTTP | `code` | Khi nào |
|---|---|---|
| 400 | `invalid_request` | thân rỗng/JSON hỏng/thiếu hoặc sai kiểu `identity_token` hay `nonce`, `nonce` rỗng, token không gồm đúng 3 phần ngăn bằng dấu chấm |
| 401 | `invalid_token` | đủ 3 phần nhưng không qua xác minh: rác, sai chữ ký/`iss`/`aud`, hết hạn, thiếu/rỗng `sub`, thiếu hoặc lệch `nonce`, identity token đã dùng rồi |
| 401 | `unauthorized` | `me`/`logout`: thiếu, sai, lạ, đã đăng xuất |
| 401 | `session_expired` | token phiên hết hạn (phải đăng nhập lại bằng Apple) |
| 404 | `not_found` | đường dẫn lạ |
| 413 | `payload_too_large` | thân quá lớn |
| 503 | `apple_keys_unavailable` | không tải được JWKS và không đủ khoá trong đệm để kết luận (app: thử lại sau) |
| 503 | `db_unavailable` | MongoDB dừng (kể cả khi token phiên đúng; app KHÔNG được coi là hết phiên) |

## Đăng nhập Google thử cho app Debug (`-fakeGoogleSub`, AC-66..68, 77)
Dùng lại khoá thử `k1` và JWKS tĩnh `dev-jwks/jwks.json` (kid `k1`) như Apple; app Debug ký ID token với `iss` = `https://accounts.google.com`, `aud` = Google client ID trong cấu hình build, `nonce` = nonce vừa gửi, `exp` > giờ hiện tại, `sub` = giá trị `-fakeGoogleSub`. Backend phải đặt cùng client ID:
```
cd backend
(cd dev-jwks && python3 -m http.server 8081 --bind 127.0.0.1) &
# App chưa cấu hình client ID (mặc định hiện nay) thì -fakeGoogleSub dùng medicine-dev.apps.googleusercontent.com
APP_ENV=dev GOOGLE_CLIENT_ID=medicine-dev.apps.googleusercontent.com GOOGLE_JWKS_URL=http://127.0.0.1:8081/jwks.json cargo run
```
(Chạy chung với Apple thử: thêm `APPLE_JWKS_URL=http://127.0.0.1:8081/jwks.json`.) Chưa đặt `GOOGLE_CLIENT_ID` thì đăng nhập Google luôn 503 `google_unavailable`.

## Hợp đồng Email OTP (GĐ3, cho app T-14..T-16)
Tài khoản là cặp (nhà cung cấp, định danh): `(apple, sub)`, `(email, băm có khoá của email chuẩn hoá)`, sau này `(google, sub)`. KHÔNG gộp giữa các nhà cung cấp, kể cả cùng email. Phiên (`me`, `logout`, hạn, 401) dùng đúng cơ chế như Apple. Backend không lưu email dạng rõ.

| Phương thức, đường dẫn | Yêu cầu | Thành công |
|---|---|---|
| `POST /v1/auth/email/request` | `{"email":"<chuỗi>"}` | 200 `{"status":"ok"}` (y hệt cho email đã hoặc chưa có tài khoản; không chứa mã) |
| `POST /v1/auth/email/verify` | `{"email":"<chuỗi>","code":"123456"}` (`code` là chuỗi đúng 6 chữ số ASCII) | 200 `{"session_token":"...","account_id":"...","expires_at":"..."}` (cùng dạng đăng nhập Apple; lần đầu tự tạo tài khoản) |

- Email chuẩn hoá = cắt khoảng trắng đầu/cuối rồi chữ thường Unicode (không NFC/NFKC). Hợp lệ khi: đúng một `@`, phần trước 1..64 ký tự, phần sau có dấu chấm, không bắt đầu/kết thúc bằng dấu chấm, không có `..`, không có khoảng trắng/ký tự điều khiển, tổng <= 254 ký tự. Sai thì 400 `invalid_request` (không gửi thư, không lưu gì). App nên kiểm cùng quy tắc.
- Thư tiếng Việt, chứa đúng một chuỗi 6 chữ số và hạn "N phút".
- Mã dùng một lần; mã mới thay mã cũ (mã cũ thành `otp_expired`); tối đa `OTP_MAX_ATTEMPTS` lần nhập sai mỗi mã (khoá theo mã, không khoá email: xin mã mới là thử lại được; 400 không tính lượt).
- Thứ tự kiểm khi xác nhận: (1) định dạng sai (thân hỏng, thiếu trường, email sai, `code` không phải chuỗi 6 chữ số, kể cả số JSON hay có khoảng trắng) thì 400; (2) mã không còn dùng được (chưa từng yêu cầu, hết hạn, đã dùng, bị mã mới thay, quá số lần thử) thì 401 `otp_expired` dù gõ đúng hay sai; (3) còn dùng được mà khác mã thì 401 `otp_invalid`.
- Giới hạn gửi theo email (chỉ lần gửi THÀNH CÔNG được đếm): giãn cách `OTP_RESEND_SECONDS` và `OTP_MAX_PER_HOUR` trong cửa sổ trượt 3600 giây. Vi phạm thì 429 `rate_limited` kèm header `Retry-After: <giây, làm tròn lên, >= 1>` (vi phạm cả hai thì lấy giá trị lớn hơn); không gửi thư, mã trước vẫn dùng được. Có `CLIENT_IP_HEADER` thì thêm giới hạn `OTP_MAX_PER_IP_HOUR` theo IP, cùng mã lỗi.
- Gửi thư lỗi hay chưa cấu hình SMTP thì 503 `email_unavailable`: mã cũ giữ nguyên, không tính vào giãn cách hay giờ; gửi lại ngay khi SMTP chạy được, không cần khởi động lại. Mongo dừng thì `db_unavailable` (kiểm trước SMTP); thân sai định dạng vẫn 400.

Mã lỗi mới:
| HTTP | `code` | Khi nào |
|---|---|---|
| 401 | `otp_invalid` | mã còn dùng được nhưng nhập sai |
| 401 | `otp_expired` | mã không còn dùng được (hết hạn, đã dùng, bị thay, quá số lần, chưa từng yêu cầu) |
| 429 | `rate_limited` | gửi quá nhanh/quá nhiều; có `Retry-After` |
| 503 | `email_unavailable` | không gửi được thư hoặc chưa đặt `SMTP_HOST` |

## Hợp đồng đăng nhập Google (GĐ3, cho app T-16)
| Phương thức, đường dẫn | Yêu cầu | Thành công |
|---|---|---|
| `POST /v1/auth/google` | `{"identity_token":"<Google ID token>","nonce":"<chuỗi>"}` (cùng tên trường như Apple) | 200 `{"session_token":"...","account_id":"...","expires_at":"..."}` (y hệt Apple; `me`, `logout`, hạn phiên như Apple) |

- Tài khoản `(google, sub)`: cùng `sub` thì cùng account id; không gộp với Apple/Email kể cả cùng `sub` hay cùng email. Backend không lưu email/tên của Google (`email`, `email_verified`, `azp` không kiểm, không lưu).
- Kiểm: chữ ký RS256 theo JWKS; `iss` là `https://accounts.google.com` hoặc `accounts.google.com`; `aud` là CHUỖI bằng `GOOGLE_CLIENT_ID` (mảng thì 401); `exp` không dung sai (hết hạn khi `exp` <= giờ server); `sub` không rỗng; claim `nonce` bằng đúng nonce gửi kèm (app thật gán nonce cho Google SDK thì token mang lại đúng chuỗi đó); mỗi token dùng một lần.
- Thứ tự lỗi: (1) 400 `invalid_request`: thân rỗng/hỏng, thiếu hay sai kiểu token/nonce, nonce rỗng, token không đúng 3 phần; (2) 503 `google_unavailable` nếu chưa đặt `GOOGLE_CLIENT_ID`; (3) 401 `invalid_token` nếu không qua xác minh (kể cả token Apple gửi tới đây và ngược lại); 503 `google_unavailable` nếu không tải được JWKS mà chưa đủ khoá đệm để kết luận; (4) 503 `db_unavailable` nếu Mongo dừng (token chưa bị tiêu).
- JWKS Google lưu đệm trong bộ nhớ (riêng với Apple); `kid` lạ thì tải lại đúng một lần rồi mới 401, nên xoay khoá không cần khởi động lại; mất mạng mà `kid` đã có đệm vẫn đăng nhập được.
- App: `google_unavailable` coi như "backend không liên lạc được" (AC-79), không có chữ lỗi riêng.
- Log chỉ ghi `METHOD /đường-dẫn -> mã`, không có token/`sub`/email.

### Nâng cấp từ GĐ1/2
Lần đầu cần DB sau khi nâng cấp, backend tự đổi tài khoản Apple cũ `{apple_sub}` thành `(apple, sub)` giữ nguyên `_id` (account id và dữ liệu đồng bộ không đổi) và thay chỉ mục duy nhất `apple_sub` bằng `(provider, ident)`. Chạy lại vô hại; đã có test.

### Nonce và identity token (app)
1. Mỗi lần đăng nhập app sinh nonce ngẫu nhiên mới (chuỗi), ví dụ `N` = hex của 32 byte ngẫu nhiên.
2. App gán đúng chuỗi `N` làm `request.nonce` của Apple (bản thật nên gán SHA-256 hex của nonce thô; khi đó `N` là chuỗi SHA-256 hex đó). Token Apple trả về có claim `nonce` = `N`.
3. App gửi `{"identity_token": <JWT>, "nonce": N}`. Backend so claim `nonce` với `N` đúng từng ký tự; thiếu hoặc lệch thì 401 `invalid_token`.
4. Mỗi identity token chỉ đăng nhập được một lần (gửi lại, kể cả cùng nonce, thì 401 `invalid_token`). Lỗi mạng giữa chừng: app phải xin token mới (nonce mới), không gửi lại token cũ.
5. `account_id` ổn định theo Apple `sub` (cùng `sub` thì cùng id). Backend không lưu email/tên/mật khẩu và không trả `sub` về; app tự giữ `sub` để hiện "····XXXX" và so Apple ID (AC-40).
- Khoá Apple: lấy từ JWKS, lưu đệm; `kid` lạ thì tải lại đúng một lần. `iss` = `https://appleid.apple.com`, `aud` = `APPLE_BUNDLE_ID`, chữ ký RS256, không có độ lệch giờ cho `exp`.

### Ghi chú vận hành
- Token phiên là chuỗi ngẫu nhiên không rõ nghĩa; server chỉ lưu bản băm SHA-256. Log chỉ ghi `METHOD /đường-dẫn -> mã`, không ghi token/dữ liệu.
- Mongo dừng: backend không thoát, `/health` trả 503, tự phục hồi khi Mongo bật lại (không restart).
- Đồng bộ dữ liệu (GĐ2): xem mục HỢP ĐỒNG ĐỒNG BỘ bên dưới.
- Xoá tài khoản và người thân (GĐ4/GĐ5): xem mục HỢP ĐỒNG XOÁ TÀI KHOẢN VÀ NGƯỜI THÂN ở cuối.

## HỢP ĐỒNG ĐỒNG BỘ (GĐ2, cho app T-8)
Mọi endpoint cần `Authorization: Bearer <session_token>`. Lỗi 401 (`unauthorized`/`session_expired`) và 503 `db_unavailable` như GĐ1 (503 không phải hết phiên: app giữ hàng đợi và thử lại). Thứ tự kiểm: token (401, 503 nếu DB dừng) rồi thân (413/400).

| Phương thức, đường dẫn | Mô tả | Thành công |
|---|---|---|
| `POST /v1/sync/push` | đẩy một lô thay đổi | 200 `{"accepted": N}` |
| `GET /v1/sync/pull?cursor=<c>&limit=<n>` | kéo phần thay đổi sau con trỏ | 200 `{"changes":[...],"cursor":"...","has_more":bool}` |
| `GET /v1/records/{kind}/{id}` | lấy một bản ghi của chính tài khoản | 200 một "thay đổi" (dạng bên dưới) |

### Một "thay đổi" (dùng cho cả đẩy lẫn kéo)
```
{"kind":"medication","id":"<UUID>","data":{...}}                 // bản ghi sống (deleted vắng hoặc false)
{"kind":"medication","id":"<UUID>","deleted":true}               // bia mộ (không cần data)
```
Kéo luôn trả đủ `kind`, `id`, `deleted` (true/false) và `data` (chỉ khi `deleted=false`). `data` được lưu và trả lại nguyên giá trị từng trường; server chỉ kiểm các trường nêu dưới, còn lại (tên trường tuỳ app, ví dụ `prescriptionID`, `courseID`, `takenAt`, ngày giờ) là của app, nên T-8 tự chọn và giữ ổn định.

| `kind` | Loại | `id` | Trường server kiểm (sai thì 400 `validation_failed`) |
|---|---|---|---|
| `prescription` | Prescription | chuỗi 1..128 ký tự (UUID) | `data` là đối tượng |
| `course` | Course | idem | idem |
| `medication` | Medication | idem | `totalPills` nguyên >= 0 (nếu có); `slotDoses` là đối tượng toàn số nguyên >= 0 (nếu có); `photo` là chuỗi base64 hoặc null (nếu có; ảnh nằm ngay trong `data.photo`, server không giải mã) |
| `intake_record` | IntakeRecord | idem | `medID` chuỗi không rỗng; `dayID` dạng `YYYY-MM-DD`; `slotRaw` thuộc `sang`/`trua`/`toi`; `pills` nguyên >= 0 |
| `dose_snooze` | DoseSnooze | idem | `dayID`, `slotRaw` như trên |
| `skip_record` | SkipRecord | idem | `dayID`, `slotRaw` như trên |
| `slot_times` | cài đặt giờ cữ | cố định `"slot_times"` | `data` là đối tượng |
| `care_record` | CareRecord (tab Sức khoẻ: thuốc khi cần, số đo, tái khám, thẻ khẩn cấp) | UUID của bản ghi | `typeRaw`, `payload` là chuỗi không rỗng; server không đọc bên trong và không trả cho người thân |

- Id duy nhất theo (tài khoản, `kind`, `id`): hai tài khoản đẩy cùng id thì mỗi bên một bản riêng (200, không biết nhau). `GET /v1/records/...` với id của người khác, id lạ hay `kind` lạ đều 404 `not_found` cùng một thân. Id bia mộ trả 200 với `deleted:true`.
- Push là idempotent: đẩy lại cùng lô (hay bia mộ lặp lại) luôn 200, không nhân đôi, và nếu nội dung không đổi thì không sinh thay đổi mới ở lần kéo.
- Cả lô được kiểm trước khi ghi: một bản ghi sai thì 400 `validation_failed` và không lưu bản nào. Thân không phải `{"changes":[...]}` thì 400 `invalid_request`. Lô rỗng thì 200 `accepted:0`.
- Giới hạn: thân push tối đa 10 MB (10 x 1024 x 1024 byte) thì quá là 413 `payload_too_large` (không lưu gì). Ảnh Medication nên đẩy trong request riêng (base64 phình thêm 4/3).
- Nếu push bị cắt giữa chừng (mạng/503), có thể đã lưu một phần lô; cứ đẩy lại cả lô, idempotent nên an toàn.

### Con trỏ và kéo
- Kéo lần đầu: bỏ `cursor`. Con trỏ là chuỗi server cấp; app chỉ lưu và gửi lại nguyên văn (không suy diễn). Con trỏ không phải số thì 400 `invalid_request`.
- Mỗi trang tối đa `limit` bản ghi (mặc định 200, tối đa 500, tối thiểu 1) và cũng dừng khi trang đạt khoảng 4 MB (ảnh); `has_more=true` thì kéo tiếp ngay bằng `cursor` vừa nhận cho tới khi `has_more=false`. Lưu `cursor` của trang cuối sau khi đã áp dụng xong trang đó. Không có gì mới thì `changes=[]` và `cursor` giữ nguyên giá trị gửi lên.
- Thứ tự trả là thứ tự server nhận. Bản ghi sửa/bia mộ mới được đánh số lại nên xuất hiện lại sau con trỏ cũ: kéo chỉ trả phần thay đổi. Máy đẩy cũng sẽ kéo lại chính thay đổi của mình (áp dụng lại phải vô hại).

### Quy tắc xung đột (do server áp dụng)
1. `intake_record` chỉ thêm: id đã có (sống hay bia mộ) thì bản đẩy sau bị bỏ qua (200), không bao giờ sửa. Hai id khác nhau cùng `medID`+`dayID`+`slotRaw` đều được giữ và đều được kéo (app tự cảnh báo trùng liều).
2. Bia mộ theo id, vĩnh viễn: bản ghi có bia mộ không hồi sinh dù đẩy sau (bản sửa, lô cũ, hay bia mộ đến trước bản ghi). Chỉ xoá đúng id đó; server KHÔNG xoá con khi cha bị xoá: app phải tự đẩy bia mộ cho từng con.
3. Các loại còn lại (`prescription`, `course`, `medication`, `dose_snooze`, `skip_record`, `slot_times`, `care_record`): bản server nhận sau cùng thắng (không dùng đồng hồ máy). `dose_snooze`/`skip_record` có id riêng (app nên đặt id ổn định theo cữ nếu muốn "cùng cữ" thành một bản ghi).
4. Cữ đã có `intake_record` thì `dose_snooze`/`skip_record` của cữ đó vẫn được lưu và kéo như mọi bản ghi; việc bỏ qua chúng khi tính trạng thái là của app (MedicineCore), server không lọc.
5. Hai `course` mở trong cùng một `prescription` được giữ cả hai; server không tự đóng đợt nào.

### Vận hành
- Mongo: collection `records` (khoá duy nhất `account_id+kind+id`, chỉ mục `account_id+seq`) và `counters` (con trỏ theo tài khoản); `data` là tài liệu BSON.
- Đẩy của một tài khoản được xếp hàng tuần tự bằng khoá trong tiến trình để con trỏ không bỏ sót; chỉ đúng khi chạy một bản backend (chưa hỗ trợ nhiều bản).
- Log vẫn chỉ ghi `METHOD /đường-dẫn -> mã`; đường dẫn lấy theo id có `kind` và `id` (không có tên thuốc, ảnh, token).

## HỢP ĐỒNG XOÁ TÀI KHOẢN VÀ NGƯỜI THÂN (GĐ4/GĐ5, cho app T-17+)
Mọi endpoint cần `Authorization: Bearer <session_token>`; thiếu/sai 401 `unauthorized`, hết hạn 401 `session_expired`, Mongo dừng 503 `db_unavailable`. Quyền được kiểm ở server trên mỗi request.

| Phương thức, đường dẫn | Thân gửi | Thành công (200) |
|---|---|---|
| `DELETE /v1/me` | không | `{"status":"ok"}` |
| `POST /v1/invites` | không | `{"code":"04718265","expires_at":"2026-12-24T08:15:00Z"}` |
| `POST /v1/invites/redeem` | `{"code":"04718265","name":"Mẹ"}` | `{"id":"<link id>","name":"Mẹ","linked_at":"..."}` |
| `GET /v1/links` | không | xem dưới |
| `DELETE /v1/links/{id}` | không | `{"status":"ok"}` |
| `GET /v1/links/{id}/data` | không | xem dưới |
| `POST /v1/sync/checkpoint` | `{"device_id":"<chuỗi ngẫu nhiên>","time_zone":"Asia/Ho_Chi_Minh","pending_changes":0,"last_dose_at":"2026-12-24T01:00:00Z"}` | `{"synced_at":"..."}` hoặc `{"synced_at":null}` |

| HTTP | `code` | Khi nào |
|---|---|---|
| 400 | `invalid_request` | thiếu/sai kiểu trường; `device_id` không dài 1..64 byte; `last_dose_at` không phải RFC 3339 hay null; `name` sau khi cắt khoảng trắng không dài 1..30 (đếm Unicode scalar, app nên chuẩn hoá NFC); `time_zone` rỗng, quá 64 byte hoặc có ký tự ngoài `A-Z a-z 0-9 _ + - /` |
| 400 | `invite_invalid` | mã hết hạn, đã dùng, bị thay, không tồn tại (cùng một thân, không phân biệt) |
| 409 | `own_invite` | nhập mã của chính mình |
| 409 | `viewer_limit` | chủ mã đã có 5 người xem (mã chưa bị tiêu) |
| 429 | `rate_limited` | đã nhập sai 5 lần trong 15 phút, kể cả lần này đúng; có `Retry-After` |
| 404 | `not_found` | link id lạ, đã gỡ, hoặc không phải của người gọi |

### Xoá tài khoản
- Xoá tài khoản, mọi phiên, bản ghi đồng bộ (cả ảnh, bia mộ), con trỏ, `synced_at`/múi giờ, mã mời, liên kết hai chiều; mã OTP còn hiệu lực bị huỷ.
- Cố ý GIỮ (tự hết hạn theo TTL) bộ đếm giới hạn: số lần nhập sai mã mời (theo danh tính đăng nhập đã băm) và giãn cách/số lần gửi OTP (theo băm email).
- Nhận 503 hay mất phản hồi: gọi lại với cùng token (phiên đang dùng bị xoá sau cùng). Nhận 401 khi gọi lại: đăng nhập lại rồi xoá lại (AC-97). Lỗi giữa chừng có thể đã xoá một phần dữ liệu trên server; dữ liệu trên máy không đổi. Tài khoản bị xoá trước bản ghi: từ đó push trả 401, app đăng nhập lại ra tài khoản mới và đẩy lại toàn bộ. Bản ghi mồ côi được dọn khi server khởi động.
- Đẩy/checkpoint đến trong lúc xoá thì chờ rồi nhận 401. Đăng nhập lại cùng danh tính được account id mới, kho trống.

### Người thân
- Mã 8 chữ số (chuỗi, giữ số 0 đầu), hạn 15 phút, dùng một lần; tạo mã mới làm mã cũ hỏng. Server chỉ lưu băm.
- `name` là tên người xem đặt cho CHỦ dữ liệu, chỉ người xem thấy. Đã liên kết mà nhập mã mới: trả đúng `id` cũ, cập nhật `name`, mã bị tiêu.
- Gỡ được từ cả hai phía, có hiệu lực ngay ở lần gọi sau. App coi 404 khi gỡ là đã gỡ. Đăng xuất không gỡ.

`GET /v1/links`:
```
{"viewers":[{"id":"...","provider":"apple","account_label":"····1234","linked_at":"..."}],
 "watching":[{"id":"...","name":"Mẹ","linked_at":"..."}]}
```
`viewers` = ai đang xem tôi. `provider` là `apple`/`google`/`email`. `account_label` = "····" + 4 ký tự cuối `sub`; với `email` là `null` vì server chỉ lưu băm email (app hiện "Tài khoản Email" + ngày liên kết).

### `GET /v1/links/{id}/data` (chỉ GET)
```
{"time_zone":"Asia/Ho_Chi_Minh","synced_at":"2026-12-24T01:10:00Z","server_time":"2026-12-24T02:00:00Z",
 "window_start":"2026-12-17",
 "slot_times":{"sang":{"hour":7,"minute":0},"trua":{"hour":12,"minute":0},"toi":{"hour":19,"minute":0}},
 "meds":[{"id":"<UUID>","courseID":"<UUID>","name":"Huyết áp","slotDoses":{"sang":1},"pastDoses":[{"until":787000000.0,"slotDoses":{"toi":1}}],"totalPills":60,
          "startDate":786000000.0,"endDate":788000000.0,"pillsTakenBefore":12,"plannedDoses":14,"person":"Bà Lan"}],
 "intakes":[{"medID":"<UUID>","dayID":"2026-12-24","slotRaw":"sang","takenAt":788000000.0,"pills":1}],
 "snoozes":[{"dayID":"2026-12-24","slotRaw":"trua","until":788000600.0}],
 "skips":[{"dayID":"2026-12-23","slotRaw":"toi"}]}
```
- Tên trường trong các mảng và các ngày giờ dạng số giữ nguyên như `data` app đã đẩy (giây kể từ 2001); các trường thời điểm ở vỏ là RFC 3339 UTC. `name`, `endDate` có thể vắng hoặc `name` là `null`.
- `pastDoses` (AC-132): lịch cữ cũ, mỗi mục áp cho các cữ trước `until`; vắng nếu thuốc chưa từng đổi cữ hoặc dữ liệu từ app cũ. Dựng `MedPlan.past` như `Medication.plan`.
- `slot_times` `null` = giờ cữ mặc định. `time_zone`, `synced_at` `null` = máy chủ dữ liệu chưa checkpoint: không kết luận gì về cữ chưa ghi.
- `meds`: thuốc của đợt đang mở (không có `endDate`) và của đợt kết thúc trong khoảng 8 ngày gần đây. Không ảnh, không tên nhóm, ghi chú hay đánh giá. Tab "hôm nay" chỉ lấy thuốc không có `endDate`; phần 7 ngày lấy tất cả.
- `person` (AC-180): người uống khi nhiều người dùng chung máy, lấy từ nhóm thuốc; vắng = chủ máy. Đây là trường duy nhất của nhóm thuốc mà người xem nhận được.
- `plannedDoses`: lấy từ đợt của thuốc, chỉ có ở đợt "Dùng lại" (vắng nếu không có). Thuốc có trường này không báo sắp hết, như máy chủ dữ liệu (AC-114).
- `intakes`/`snoozes`/`skips` chỉ từ `dayID >= window_start` (dư một ngày để đủ mọi múi giờ; app tự cắt còn 7 ngày theo `time_zone`).
- Dựng `MedPlan`: `totalPills` = `totalPills - pillsTakenBefore`, rồi nạp `intakes`; số viên còn khi đó khớp máy chủ dữ liệu. `spacing` = `.off` (màn xem không cảnh báo giãn cách). `startKey`/`endKey`/`startDay` tính như `Medication.plan` bằng lịch theo `time_zone`.
- `server_time` để app hiện/so giờ; app không lưu dữ liệu này xuống máy (AC-119).

### `POST /v1/sync/checkpoint` (máy chủ dữ liệu gọi)
- Gọi sau mỗi lần đồng bộ thành công, kể cả khi không có gì để đẩy. `pending_changes` = số thay đổi còn chờ đẩy; chỉ khi bằng 0 server mới đặt `synced_at` = giờ server. Khác 0 thì chỉ cập nhật múi giờ, `synced_at` giữ nguyên.
- Phải gọi SAU khi mọi lô push đã trả 200. App cũ không gọi thì người xem thấy `synced_at: null`.
- `device_id`: app tự sinh ngẫu nhiên một lần cho mỗi máy và giữ lại. `last_dose_at`: lần gần nhất CHÍNH máy này ghi liều (không tính bản ghi kéo về từ máy khác); `null` nếu chưa từng. Phản hồi `synced_at` là của máy gọi.
- Server lưu theo từng máy (tối đa 10). Người xem nhận `synced_at`/`time_zone` của máy có `last_dose_at` lớn nhất; mọi máy đều null thì của checkpoint mới nhất. `synced_at` của máy đó chưa có thì trả `null`.
- `last_dose_at` chỉ tiến (gửi null hay giá trị cũ hơn không làm lùi) và bị kẹp về giờ server.
- Giới hạn: server chỉ biết những gì đã checkpoint; máy chính chưa kịp báo lần ghi liều nào mà máy khác ghi gần hơn thì máy khác được chọn.
