# Test report: Tài khoản và đồng bộ (GĐ1: tài khoản + backend nền)
Vòng: 1 (chạy lại có chọn lọc sau sửa AppEntry.swift) · Lệnh test: `/usr/bin/swift test` (Packages/MedicineCore) → qua, 71 test · build Debug (iPhone 17 Simulator) → qua · `cargo test` bỏ qua (backend không đổi; vòng 0: 13 qua)

Môi trường: backend `APP_ENV=dev` + JWKS tĩnh `dev-jwks` (cổng 8081), MongoDB Docker, app Debug `-fakeAppleSub`, iPhone 17. AC GĐ2 ngoài phạm vi. Cột AC: kết quả vòng 1 nếu đã kiểm lại, còn lại giữ kết quả vòng 0.

| Mã AC | Đạt/Không đạt | Bước tái hiện (nếu lỗi) / ghi chú |
|-------|---------------|-----------------------------------|
| AC-1 | Đạt | `cargo test` 13 qua; Mongo dừng: hỏng sau ~3 giây, thoát khác 0 |
| AC-2 | Đạt | /health 503 `db_unavailable` khi Mongo dừng, backend sống, bật lại 200. TC-189/190 với token hợp lệ chưa thử riêng |
| AC-3 | Đạt | `login_ok_same_sub_same_account_and_me` |
| AC-4 | Đạt | cargo test + curl: rỗng/hỏng/thiếu/`abc`/`a.b`/`""` 400; `a.b.c` 401 |
| AC-5 | Đạt | cargo test + curl |
| AC-6 | Đạt | `session_expires_after_ttl`; trên app hết hạn 15 s hiện "Cần đăng nhập lại để đồng bộ" |
| AC-7 | Đạt | `logout_revokes_only_that_session`; app: `sessions` 1 → 0 |
| AC-10 | Đạt | `logs_do_not_contain_tokens_or_identifiers`; chỉ lắng nghe 127.0.0.1:8080 |
| AC-46 | Đạt | `identity_token_is_single_use` |
| AC-47 | Đạt | JWKS giả (đệm, kid lạ, xoay khoá, mất mạng, 503). Khoá Apple thật chưa kiểm |
| AC-54 | Đạt | `APP_ENV=prod`/không đặt + ghi đè JWKS: từ chối khởi động, không mở cổng |
| AC-17 | Đạt (vòng 1 kiểm lại) | Mở app chưa đăng nhập: chỉ thấy màn đăng nhập. Cây trợ năng vẫn liệt kê phần tử phía sau (chưa kiểm VoiceOver) |
| AC-18 | Đạt (vòng 1) / nhánh Apple thật: Chưa kiểm | TC-60/TC-180 chạy lại: `-fakeAppleSub userA`, đăng nhập, mở Cài đặt, Đăng xuất + xác nhận, bấm "Đăng nhập bằng Apple" trong cùng lần chạy → tab "Hôm nay" (nút "Cài đặt" ở góc, không còn màn Cài đặt); Mongo `accounts` = 1. Lỗi vòng 0 đã hết |
| AC-19 | Đạt (vòng 1 kiểm lại) | Đăng xuất/đăng nhập lại, tắt/mở app: vào thẳng RootView khi còn phiên |
| AC-20 | Đạt | Dừng backend rồi mở app: vào thẳng RootView. Chế độ máy bay chưa chạy (không có công cụ) |
| AC-21 | Đạt (vòng 1 kiểm lại) | Hộp "Đăng xuất?" có "Giữ lại"/"Đăng xuất" (chữ đúng) |
| AC-22 | Đạt (vòng 1 kiểm lại) | Đăng xuất: về màn đăng nhập, tắt/mở app vẫn ở màn đăng nhập. Chưa đọc token Keychain để gọi lại API cũ; offline/máy bay không chạy lại |
| AC-23 | Đạt | Tab Hôm nay giống hệt trước/sau đăng xuất + đăng nhập lại (seed); chưa so Tủ thuốc/Lịch sử |
| AC-24 | Đạt một phần | Simulator chưa Apple ID: dòng lỗi tiếng Việt đúng, nút bấm lại được. Nhánh huỷ hộp Apple thật: Chưa kiểm |
| AC-25 | Đạt | |
| AC-26 | Chưa kiểm | AlarmKit chưa cấp quyền trên Simulator ("Chưa bật chuông báo thức"). Chỉ kiểm được `-seedDemo` chạy khi chưa đăng nhập; mã Alarms/ và DoseIntents không dùng AccountStore/Keychain/AccountAPI |
| AC-27 | Chưa kiểm | Như AC-26 (nút báo thức "Đã uống"/"Hoãn" không bấm được) |
| AC-28 | Chưa kiểm | Như AC-26 (AlarmKit chưa cấp quyền trên Simulator, không có báo thức reo). Thay đổi AppEntry (`.id(gated)`) chỉ dựng lại RootView khi đổi cổng; việc báo thức phủ lên lớp đăng nhập chưa kiểm được |
| AC-29 | Đạt (vòng 1 kiểm lại) | Hai trạng thái chạy lại: signedIn ("Tài khoản Apple ····serA", "Đã đăng nhập", nút "Đăng xuất") và chế độ dùng tiếp ("Chưa đăng nhập", nút "Đăng nhập lại", không có "Đăng xuất"). noServer/expired giữ kết quả vòng 0. Nhánh "Ẩn email" Apple thật: Chưa kiểm |
| AC-30 | Đạt | Hết phiên: mọi thứ vẫn dùng, mở lại vào thẳng RootView, "Đăng nhập lại" → "Đã đăng nhập". Lưu ý nhỏ: Cài đặt đang mở lúc hết hạn không tự đổi dòng, chỉ đổi khi dựng lại màn |
| AC-35 | Đạt (lưu ý) | Dynamic Type lớn nhất: Cài đặt, hộp xác nhận, màn đăng nhập (cuộn) bấm được. Chữ nút "Đăng nhập bằng Apple" sát mép phải capsule. Dòng lỗi AC-24 và hộp "Apple ID khác" ở cỡ lớn chưa kiểm |
| AC-40 | Đạt (vòng 1 kiểm lại) | Đăng nhập userB khi máy gắn userA: hộp "Apple ID khác" đúng chữ, có "Dùng tiếp trên máy này" và "Đóng"; Mongo không có tài khoản userB (accounts = 1) |
| AC-52 | Đạt (vòng 1 kiểm lại) | "Dùng tiếp trên máy này" → RootView tab Hôm nay, Cài đặt "Chưa đăng nhập" + "Đăng nhập lại", không có "Đăng xuất"; tắt/mở app vẫn vào thẳng RootView; "Đăng nhập lại" userB (cùng lần chạy) → hộp AC-40 hiện lại, vẫn ở chế độ này; "Đăng nhập lại" userA (sau tắt/mở) → "Đã đăng nhập" + nút "Đăng xuất". Báo thức/ghi liều rồi đối chiếu server chưa kiểm; TC-204 chưa chạy |
| AC-53 | Đạt | Debug fake: không hộp Apple; `"   "` bị bỏ qua; Release: bỏ qua tham số, binary không có `fakeAppleSub`/khoá thử. TC-183, 205, 206, 208 chưa chạy trên app (logic tham số có unit test qua) |
| AC-41 | Đạt | Token trong Keychain, UserDefaults chỉ có sub/hạn/cờ; Release https, không ATS |

## Biến thể AC-18/AC-52: "Đăng nhập lại" từ Cài đặt sau "Dùng tiếp trên máy này"
Quan sát: sau khi bấm "Đăng nhập lại" bằng userA (cùng Apple ID gắn máy) từ Cài đặt, app VẪN ở màn Cài đặt, hiện "Đã đăng nhập" + nút "Đăng xuất" (không nhảy về Hôm nay). Kết luận: Đạt. Lý do: (1) AC-18 chỉ nói về lúc "màn đăng nhập biến mất"; ở chế độ này người dùng đã ở trong RootView, không có màn đăng nhập nào để biến mất, nên AC-18 không áp dụng; (2) AC-52 yêu cầu đúng "Cài đặt hiện Đã đăng nhập và nút Đăng xuất" và không yêu cầu quay về tab Hôm nay; (3) AC-29 khớp (đúng một dòng trạng thái, đúng nút). Đề nghị nhỏ cho BA: nếu muốn luôn về Hôm nay thì nêu rõ trong AC-52.

## Chưa kiểm được
AC-18 và AC-24 (nhánh huỷ) với Apple ID thật; AC-26, 27, 28 (báo thức AlarmKit không reo/không được cấp quyền trên Simulator); chế độ máy bay (AC-20, 22 TC-63/153). Các AC còn lại của GĐ1 không chạy lại ở vòng 1 (code không đổi ngoài AppEntry.swift); giữ kết quả vòng 0.

## Lịch sử
- Vòng 0: FAIL (AC-18: đăng nhập lại cùng lần chạy rơi vào Cài đặt; nếu BA chấp nhận thì mọi AC kiểm được đều Đạt)
- Vòng 1: PASS (AC-18 đã sửa; AC-17, 19, 21, 22, 29, 40, 52 hồi quy Đạt; AC-26/27/28 vẫn Chưa kiểm)
- GĐ2 vòng 0: FAIL (AC-38; AC-31/AC-32 chỉ là câu hỏi cho BA)
- GĐ2 vòng 1: FAIL (AC-32 và AC-44 theo chữ mới Q-30: lỗi 5xx kèm thay đổi chờ vẫn hiện "Chưa đồng bộ được"; AC-38 đã Đạt)
- GĐ2 vòng 2: PASS (xem mục Vòng 2)

# Test report GĐ2: đồng bộ (backend + app)

## Vòng 2 (sau vòng sửa 2: `SyncStatusLine.of` bỏ cờ `unreachable`)
Lệnh test: `/usr/bin/swift test` (Packages/MedicineCore) → qua, 95 test (có `syncStatusPicksExactlyOneLine` đã đổi theo Q-30) · build Debug và Release (iphonesimulator, `CODE_SIGNING_ALLOWED=NO`) → qua · binary Release không có `fakeAppleSub`, `stressSync`, `debugAutoSync`, `DebugStress` (`strings`) · `cargo test` không chạy lại (backend không đổi).

Môi trường: backend `APP_ENV=dev` + JWKS tĩnh `dev-jwks`, DB riêng `medicine_r2` (đã xoá), Simulator tạm TmpR2 (iPhone 17, iOS 27.2) với bản Debug ký mặc định, `-fakeAppleSub userA -debugAutoSync` (cứ 3 giây đồng bộ, in `phase`/`pending`). Đã xoá Simulator tạm; iPhone 17 hiện có và p-backup không đụng tới.
GIỚI HẠN QUAN TRỌNG: người dùng không cấp quyền điều khiển Simulator tạm cho công cụ iOS Simulator (và XcodeBuildMCP không bật công cụ chạm), nên vòng này KHÔNG bấm giao diện và KHÔNG nhìn chữ trên màn Cài đặt. Cách kiểm: đầu vào thật của dòng trạng thái (`phase`, `pendingCount` của `SyncEngine`, in qua `-debugAutoSync`) trên backend thật bị dừng/503, rồi áp vào hàm `SyncStatusLine.of` (đã có test đơn vị) và `switch` trong `SettingsView.syncLine` (đọc code: ánh xạ 1-1 sang bốn chữ). Chưa nhìn bằng mắt.

| Mã AC | Đạt/Không đạt | Bước tái hiện (nếu lỗi) / ghi chú |
|-------|---------------|-----------------------------------|
| AC-32 | Đạt (mức logic; chưa nhìn chữ trên màn hình) | TC-361/92: Mongo dừng, backend sống (503 `db_unavailable`, log app `sync failed: status(503)`), còn thay đổi chờ (`-seedDemo` ghi 90 bản chờ; không tạo được đúng 1 thay đổi vì không bấm giao diện): `phase=failed pending=90` → hàm cho `.pending(90)` = "Chờ đồng bộ (90 thay đổi)", không còn "Chưa đồng bộ được". Không văng, 0 bản ghi mất. Bật Mongo (backend không restart): `phase=idle pending=0`, server 7/5/5/1/27 = máy (medication/prescription/course/skip/intake). Test đơn vị `failed: true, pending: 1` và `3` → `.pending` qua |
| AC-44 | Đạt (mức logic; chưa nhìn chữ trên màn hình) | Ba dòng: (1) 0 chờ + backend chết hẳn (kill): `phase=failed pending=0` ("sync failed: unreachable") → `.failed` = "Chưa đồng bộ được. Dữ liệu vẫn an toàn trên máy" (TC-86); (2) còn chờ, cả backend chết lẫn 503: `phase=failed pending=90` → `.pending(90)` (TC-85/89/359/360/361); (3) backend + Mongo lên lại: `phase=idle pending=0`, `lastSyncedAt` đặt → `.upToDate` = "Đã đồng bộ lúc HH:mm" (giờ hiển thị chưa nhìn). Dòng "Đang đồng bộ..." chỉ kiểm ở test đơn vị. Nút "Đồng bộ ngay": chưa bấm |
| AC-31 | Đạt (mức logic) | TC-85/89/92/359/360/362: quy tắc `pending>0` thắng mọi lỗi đã kiểm như trên (cả unreachable và 503); sau đồng bộ lại `pending=0`. Không thử cữ 1 thuốc và cữ 2 thuốc (N=1 và N=3) vì không bấm "Đã uống"; vòng 1 đã Đạt phần số N này và hàm đếm `pendingCount` không đổi |
| Hồi quy `-stressSync` | Đạt | `-seedDemo -stressSync` 120 vòng: "STRESS done", không văng |
| AC-17, AC-18 (smoke) | Chưa kiểm vòng này | Cần nhìn màn đăng nhập/đăng xuất, không có quyền điều khiển Simulator. Code `AppEntry`/`LoginView` không đổi trong vòng sửa 2; giữ Đạt của vòng 1 |

Không chạy lại (giữ kết quả vòng 1): AC-38, 33, 36, 43, 34, 50, 55, 45.

### KẾT LUẬN CHUNG GĐ2 (sau vòng 2)
- Đạt: tất cả AC GĐ2 kiểm được. AC-31, 32, 44 (lỗi duy nhất còn lại ở vòng 1) đã sửa đúng quy tắc Q-30 ở mức hàm + đầu vào động cơ đồng bộ thật; AC-38, 33, 36, 43, 34, 50, 55 Đạt ở vòng 1 và không bị ảnh hưởng (vòng sửa 2 chỉ đổi `Conflicts.swift`, `SyncEngine.swift`, `SettingsView.swift`).
- Chưa kiểm / chưa nhìn bằng mắt: (1) chữ ba dòng trạng thái và nút "Đồng bộ ngay" trên màn Cài đặt vòng 2 (không có quyền điều khiển Simulator tạm; nên một người xem nhanh bằng tay: TC-361, TC-86); (2) AC-45 Dynamic Type cho dòng/nút đồng bộ (không chạy lại); (3) báo thức AlarmKit thật sự reo (Simulator không cấp quyền); (4) "Hoàn tác" bằng giao diện ngay trên máy vừa nâng cấp từ bản cũ (vòng 1); (5) Apple ID thật và khoá Apple thật; `cargo test` không chạy lại sau vòng 0.

## Kết quả vòng 1 (giữ lịch sử)
Vòng: 1 (sau 1 vòng sửa: Q-30 làm rõ AC-31/32/44; Dev sửa AC-38 bằng `IntakeRecord.fromSync`) · Lệnh test: `/usr/bin/swift test` (Packages/MedicineCore) → qua, 95 test · `cargo test` → bỏ qua (backend/src, Cargo.toml không đổi từ vòng 0, vòng 0: 23 qua) · build Debug và Release (iphonesimulator, `CODE_SIGNING_ALLOWED=NO`) → qua, binary Release không có `fakeAppleSub`, `stressSync`, `debugAutoSync`, `127.0.0.1:8080`

Môi trường: backend `APP_ENV=dev` + JWKS tĩnh `backend/dev-jwks`, Mongo Docker (DB riêng `medicine_r1`, đã xoá), bản Debug ký mặc định (cần cho Keychain). Ba Simulator tạm iPhone 17 / iOS 27.2 (P có điều khiển giao diện, B và U chỉ chạy `-debugAutoSync` kiểm bằng sqlite/API); đã xoá hết. KHÔNG đụng iPhone 17 hiện có, p-backup còn nguyên. Simulator tạm iOS 26.5 làm bản Debug văng (AlarmKit `requestAuthorization` ném lỗi, `assertionFailure` ở `DoseService.report`), nên dùng iOS 27.2 như các máy sẵn có. AlarmKit vẫn không được cấp quyền, nên báo thức chỉ kiểm được kế hoạch. "Máy kia" giả lập bằng API đẩy/kéo (userA), máy B là Simulator thật cùng tài khoản.

| Mã AC | Đạt/Không đạt | Bước tái hiện (nếu lỗi) / ghi chú |
|-------|---------------|-----------------------------------|
| AC-38 | Đạt | TC-105/171/363/364/365/366: P có Metformin + Canxi, mỗi thuốc 1 bản của máy này + 1 bản kéo từ máy kia. "Hoàn tác" lần 1: chỉ 2 bản máy này bị xoá, 2 bản máy kia còn, cữ vẫn "Đã uống", biểu ngữ trùng liều biến mất, server chỉ 2 bia mộ, B còn 2 bản. Lần 2: xoá nốt, server 4 bia mộ đúng 4 id, B hết bản, cữ chưa uống. Cữ nhiều thuốc hỗn hợp (Metformin có cả hai nguồn, Canxi chỉ máy kia): xoá bản máy này của Metformin + bản duy nhất của Canxi, còn bản 13:40, cữ "Uống 1 trên 2". Cữ chỉ bản máy kia: xoá hết. Người dùng cũ: bản HEAD và bản GĐ2 trước sửa nâng cấp tại chỗ, dòng cũ `fromSync` NULL (coi là của máy này), không mất bản nào. "Hoàn tác" bằng giao diện trên máy vừa nâng cấp: chưa chạy (không có quyền điều khiển Simulator U); đã chạy trên bản ghi NULL do bản mới tạo |
| AC-31 | Đạt | TC-89/90/85/362: dừng backend, "Uống nốt" cữ một thuốc, tắt/mở app: "Chờ đồng bộ (1 thay đổi)"; bấm "Đồng bộ ngay" lúc backend dừng vẫn "Chờ đồng bộ"; cữ hai thuốc có bản hoãn đã đồng bộ: "Chờ đồng bộ (3 thay đổi)"; bật backend, "Đồng bộ ngay": "Đã đồng bộ lúc 15:07", server đủ bản ghi (+2 lượt uống, +1 bia mộ hoãn). Cữ hai thuốc không có hoãn thì N = số thuốc (không phải 3) |
| AC-32 | Không đạt | TC-361: 1. Backend chạy, dừng MongoDB (503 `db_unavailable`). 2. Máy có 1 thay đổi chờ ("Chờ đồng bộ (1 thay đổi)"), Cài đặt > "Đồng bộ ngay". → thấy "Chưa đồng bộ được. Dữ liệu vẫn an toàn trên máy", mong đợi "Chờ đồng bộ (1 thay đổi)" (Q-30). Không văng, các tab dùng được, không mất bản ghi, bật Mongo thì đồng bộ lại thành công. Nguyên nhân: `SyncStatusLine.of` chỉ cho "Chờ đồng bộ" thắng khi `unreachable && pending > 0`; lỗi 5xx thì `failed` thắng. Test đơn vị `syncStatusPicksExactlyOneLine` còn khẳng định kết quả cũ (`line(failed: true, pending: 3) == .failed`) nên vẫn "qua" |
| AC-44 | Không đạt (một phần) | Ba dòng và nút "Đồng bộ ngay" đúng ở TC-84/85/86/359/360/363: 0 chờ + backend dừng: "Chưa đồng bộ được"; còn chờ + backend dừng: "Chờ đồng bộ (N thay đổi)"; chờ rồi đồng bộ được: "Đã đồng bộ lúc HH:mm". Sai ở quy tắc ưu tiên khi còn thay đổi chờ mà máy chủ trả lỗi (5xx, Mongo dừng): xem AC-32 (TC-361) |
| AC-36 | Đạt | Biểu ngữ trùng liều đúng chữ "Metformin 500mg cữ Trưa: đã ghi uống lúc 13:05 và 14:59. Có thể đã uống trùng." (mỗi thuốc một biểu ngữ); sau "Hoàn tác" một lần (còn một bản mỗi thuốc) biểu ngữ biến mất; sau lần hai không có; hành vi không đổi so với vòng 0. Chưa thử lại "Đã hiểu" |
| AC-33 | Đạt | TC-94/95/96: HEAD 2d50cfa (build từ git worktree, tái dùng build vòng 0) + `-seedDemo` (5/5/7/27/0/1), cài đè bản mới: migrate nhẹ, dữ liệu nguyên; đăng nhập: server đúng bằng máy, đồng bộ thêm không nhân đôi. TC-96: SIGSTOP backend ngay sau đăng nhập, tắt app giữa lúc đẩy (server mới có prescription=5), SIGCONT + mở lại: server đủ 5/5/7/27/0/1, không nhân đôi. Cũng cài đè từ bản GĐ2 trước sửa: dữ liệu nguyên |
| AC-43 | Đạt | TC-161/162: ngoại tuyến "Hoàn tác" 2 bản ghi, "Đăng xuất" lúc backend dừng, đăng nhập lại: server nhận 2 bia mộ, số bản ghi các loại khác không đổi (không nhân đôi); TC-88/165 đã Đạt ở vòng 0 |
| AC-34 | Đạt | Hồi quy nhanh: B cùng tài khoản có đủ 4/4/6/26/1/1 như P; giờ Trưa đổi 15:00 ở P (qua API), B nhận, kế hoạch báo thức dời. Chỉ kiểm kế hoạch |
| AC-50 | Đạt | Hồi quy nhanh: cữ đã "Đã uống", đẩy bản hoãn qua API: vẫn "Đã uống", API có cả hai |
| AC-55 | Đạt | Hồi quy nhanh: đẩy bia mộ nhóm (nhóm, đợt, thuốc, lượt uống) qua API: P đồng bộ, nhóm biến mất, không văng. `-seedDemo -stressSync` (120 vòng xoá nhóm/thuốc): "STRESS done", không văng |
| AC-17, 18, 19, 22 | Đạt | Hồi quy nhanh: đăng xuất (ngoại tuyến) về màn đăng nhập có chữ "Nhắc uống thuốc" và nút "Đăng nhập bằng Apple"; mở lại vẫn ở đó; đăng nhập thử vào tab Hôm nay; tắt/mở vào thẳng RootView |
| AC-45 | Không chạy lại | Không bị ảnh hưởng (vòng 0 Đạt); không thêm kiểm Dynamic Type |

## Chưa kiểm được
- AlarmKit thật sự reo: Simulator không cấp quyền (chỉ kế hoạch báo thức).
- "Hoàn tác" bằng giao diện ngay trên máy vừa nâng cấp từ bản cũ (Simulator U: không có quyền điều khiển giao diện); đã thay bằng kiểm dữ liệu NULL + hoàn tác trên bản ghi NULL do bản mới tạo.
- AC-33 chạy với bản HEAD, không phải Apple ID thật. `cargo test` không chạy lại vòng này.

## Ghi chú khác
- Việc cần sửa (Dev): `SyncStatusLine.of` bỏ điều kiện `unreachable`, để `pending > 0` luôn thắng khi không đang đồng bộ; đổi test đơn vị cho khớp Q-30 (`failed: true, pending: 3` phải ra `.pending(3)`). Sau đó chạy lại TC-361 (cần dừng Mongo, không cần cho backend dừng).
- Docs: AC-38 chưa nêu hai điều PM mô tả (bản máy kia còn lại thì "Hoàn tác" lần nữa mới xoá nốt; bản máy kia là bản duy nhất thì xoá luôn); đã ghi vào "Câu hỏi cho BA" trong test-cases.md.
- Test cases đã vá: TC-85, 86, 89, 92, 163; thêm TC-359..366 (đánh số tiếp sau GĐ3, GĐ3 không đụng).

## Lịch sử
- Vòng 0: FAIL (AC-38 hoàn tác cấp cữ; AC-31/AC-32/AC-44 câu hỏi cho BA về thứ tự dòng trạng thái)
- Vòng 1: FAIL (AC-32/AC-44: TC-361; AC-38, AC-31, AC-33, AC-43 và hồi quy Đạt)
- Vòng 2: PASS (AC-32/AC-44/AC-31 sửa xong ở mức logic + động cơ thật; giao diện chưa nhìn vì không có quyền điều khiển Simulator tạm)

PASS

# Test report GĐ3: đăng nhập Email OTP và Google (AC-56..88)
Vòng: 0 · Mã nguồn: bản sao `gd3-src` (không phải cây chính) · Lệnh test: `cargo test` → qua, 54 test (53 API + 1 đơn vị, chạy 2 lần) · `/usr/bin/swift test` → qua, 120 test · build Debug + Release (iphonesimulator) → qua · `strings` Release không có `fakeAppleSub`, `fakeGoogleSub`, `stressSync`, `debugAutoSync`, `DebugStress`, khoá thử.

Môi trường: backend `APP_ENV=dev`, `GOOGLE_CLIENT_ID=medicine-dev.apps.googleusercontent.com`, JWKS tĩnh 8081, Mailpit + Mongo Docker có sẵn (DB riêng `medicine_t3`, đã xoá); Simulator tạm iPhone 17 / iOS 27.2 (đã xoá), có điều khiển giao diện. Đã bật quyền "Báo thức" cho app trong Settings của Simulator tạm để kiểm AC-83. Nút "Để sau" (AC-89) thuộc GĐ4, không tính.

| Mã AC | Đạt/Không đạt | Bước tái hiện (nếu lỗi) / ghi chú |
|-------|---------------|-----------------------------------|
| AC-56..69 | Đạt | API thật với Mailpit + cargo test |
| AC-70 | Đạt | cargo test 2 lần; không ngắt Internet thật |
| AC-71 | Đạt | Cổng chỉ 127.0.0.1; không chạy lại `docker compose up` (container đã chạy sẵn) |
| AC-72, 73 | Đạt | |
| AC-74 | Không đạt | TC-343: 1. Đăng nhập bằng Email, gửi mã. 2. Ở ô mã gõ `123456789`, hoặc dán `Ma: 98-76 54 321`. → ô hiện nguyên 9 số / cả chữ, gạch, khoảng trắng; mong đợi ô chỉ giữ tối đa 6 chữ số. Giá trị gửi server đã lọc, chỉ hiển thị sai. Nguyên nhân: `UI/EmailLoginView.swift`, TextField mã dùng `Binding(get:set:)` lọc; khi giá trị lọc không đổi SwiftUI không vẽ lại ô. Phần còn lại của AC-74 (chữ lỗi) Đạt; VoiceOver chưa kiểm |
| AC-75 | Đạt | "khoảng N phút" chỉ unit test |
| AC-76 | Đạt | Backend chết; 5xx/timeout trên app chưa thử |
| AC-77 | Đạt | |
| AC-78 | Đạt một phần | Nhánh chưa có client ID: Đạt. Google thật (thành công, huỷ, lỗi) và 400/401 trên app: Chưa kiểm (cần client ID, proxy) |
| AC-79, 80, 81, 82 | Đạt | |
| AC-83 | Đạt một phần | Báo thức reo ở màn nhập mã -> màn uống -> đóng -> đúng bước, mã/email còn: Đạt; thoát hẳn -> màn ba nút: Đạt. Chưa kiểm: báo thức ở màn ba nút/nhập email/sheet; nút "Đã uống"/"Hoãn" trên chính báo thức |
| AC-84 | Đạt | Nâng cấp tại chỗ từ GD2: vẫn đăng nhập, dữ liệu 5/5/7/27/1 = server, không hộp, đồng bộ chạy, cùng account id |
| AC-85 | Đạt | Dynamic Type lớn nhất. Thẩm mỹ: chữ nút Apple/Google lấn mép capsule |
| AC-86, 87, 88 | Đạt | |
| Hồi quy AC-17, 18, 19, 22, 31, 38, 40 | Đạt | AC-31: "Chờ đồng bộ (2 thay đổi)"; AC-38: "Bấm nhầm" chỉ xoá 2 bản của máy, 2 bản máy kia còn |

## Ghi chú (không phải lỗi GĐ3)
- App đang ở trước khi chuông reo (kể cả đã đăng nhập, theo code): chạm Dynamic Island không mở màn uống; `RootView` chỉ tìm cữ đang reo khi app chuyển sang active. Đề nghị PM cân nhắc.

## Lịch sử GĐ3
- Vòng 0: FAIL (AC-74: ô mã không lọc hiển thị)

FAIL

# Test report GĐ3 vòng 1 (phạm vi hẹp)
Vòng: 1 · Mã nguồn: bản sao `gd3-src` (có bản sửa) · `/usr/bin/swift test` → qua, 121 test · build Debug + Release (iphonesimulator) → qua · `strings` Release: 0 kết quả cho `fakeAppleSub`, `fakeGoogleSub`, `stressSync`, `debugAutoSync`, `DebugStress`, `PRIVATE KEY` · `cargo build` backend của bản sao → hỏng (crate `mongodb`, không lưu được log, chưa rõ nguyên nhân).

BỊ CHẶN: khoảng 16:32 ngày 24/12 thư mục scratchpad bị xoá giữa chừng (mất `gd3-src` và toàn bộ bản build; Tester không xoá). Không build lại từ cây chính theo chỉ thị, nên KHÔNG kiểm được gì trên app. Simulator `gd3fix-tmp` chưa cài app, không có dữ liệu cần gỡ.

| Mã AC | Kết quả vòng 1 | Ghi chú |
|-------|----------------|---------|
| AC-74 | Chưa kiểm trên app | Đọc code `gd3-src`: ô mã đã đổi sang `@State codeText` kéo về bản lọc. Chưa chạy 9 số / dán / xoá lùi / xác nhận |
| AC-83 | Chưa kiểm thêm | Giữ "Đạt một phần" của vòng 0 |
| AC-26, AC-27, AC-37 | Chưa kiểm | |
| AC-87 | Đạt | 121 test |

Báo thức khi app đang mở và khi đang mở sheet khác: chưa chạy. Nhận xét khi đọc code `gd3-src` (CHƯA tái hiện, không phải kết quả test):
- `RootView` chỉ đóng `ratingCourse` khi báo thức mở; các sheet khác (thêm thuốc, sửa, nhập thêm, giờ cữ) không được đóng, nên màn uống có thể bị che tới khi đóng sheet (đúng điểm Dev nghi). `openedAlarms` vẫn ghi lần reo đó dù màn chưa hiện.
- Nhánh `scenePhase` không ghi `openedAlarms`: mở app từ nền rồi đóng màn uống khi chuông còn reo, nếu `alarmUpdates` phát tiếp thì màn có thể tự bật lại.
- Cần kiểm trên app: báo thức đang mở thêm thuốc -> có hiện không, chữ đang gõ còn không.

# KẾT LUẬN CHUNG GĐ3
Chưa nghiệm thu được: vòng 0 FAIL vì AC-74; bản sửa đã qua test đơn vị và build nhưng chưa kiểm trên app. Các AC khác giữ kết quả vòng 0 (kể cả phần "Chưa kiểm" và "Đạt một phần"). Cần PM tạo lại bản sao và chạy lại vòng 1.

## Lịch sử GĐ3 (tiếp)
- Vòng 1: FAIL (bị chặn: mất bản sao mã nguồn; AC-74 chưa kiểm trên app)

FAIL

# Test report GĐ4..GĐ7 vòng 0 (app)
Vòng: 0 · Bản sao `scratchpad/test-ui/src` · build Debug iphonesimulator → qua · Máy `gd3fix-tmp` iOS 26.5 · backend riêng 127.0.0.1:8080 (DB `medicine_test_ui`). Kết quả ghi dần theo nhóm (bảng tổng hợp ở cuối mục).

## Nhóm 1 (một phần) và 2 (đang làm)
- AC-136: Đạt (TC-485..488): thẻ "Mới uống lúc 19:13" đứng đầu, tự bỏ chọn, chỉ ảnh mờ, chữ "Chưa chọn", VoiceOver value "Bỏ chọn"; bấm chọn không đổi thứ tự; không còn thuốc chọn thì nút bị khoá; thuốc bỏ chọn không bị ghi.
- Báo thức khi app đang mở (Hôm nay, sheet "Nhóm mới", sheet đăng nhập Email): màn uống đều hiện. Bấm "Nhắc lại" đóng rồi không tự bật lại trước giờ reo sau.
- Lỗi (nhẹ-vừa): sheet đang mở bị đóng khi báo thức reo, chữ đang gõ mất (sheet "Nhóm mới").
- LỖI NẶNG (mất lời nhắc): bấm "Nhắc lại sau 5 phút" lần thứ hai (khi màn đang ghi "Nhắc lần 2 trên 3") thì không reo lại nữa, dù nút đã hứa. Tái hiện trên máy: cữ Trưa 19:32, hoãn lúc 19:35, reo 19:40, hoãn lúc 19:42 → 19:47 không reo, Hôm nay ghi "Đến giờ uống". Tái hiện bằng test đơn vị tạm (bản sao): nhắc 10 phút, tối đa 3, hoãn đến 12:13 rồi hoãn đến 12:32 → `ringTimes` không chứa 12:32. Nguyên nhân: `Snapshot.ringChain` tính đủ `maxRings` từ các lần reo gốc (kể cả lần đã bị hoãn thay thế) nên không thêm lần hoãn. Mã này có từ HEAD, không phải mới của GĐ4..GĐ7.
- AC-83: KHÔNG ĐẠT ở luồng đăng nhập mở từ Cài đặt: báo thức reo khi đang ở "Đăng nhập bằng Email" (bước nhập email, rồi bước nhập mã) → đóng màn uống thì sheet đã đóng, về Cài đặt; mở lại thì email trống, không có đếm ngược (`SettingsView.swift:91` chủ động đóng sheet). Màn đăng nhập toàn màn hình: chưa kiểm lại ở vòng này.

## Nhóm 1-3 (kết quả bấm trên app, 19:4x-20:05)
- AC-131 Đạt: thêm "Canxi D3" thứ hai vào cữ Trưa -> cảnh báo trùng tên ở Hôm nay và Tủ thuốc; "Đã hiểu" tắt ở cả hai và còn tắt sau khi mở lại app. Ca "thêm thuốc thứ ba thì hiện lại": chưa kiểm.
- AC-132 Đạt: Omeprazol Tối->Trưa hỏi đủ 3 nút; "Quay lại" không lưu; "Từ ngày mai" có dòng báo lịch chờ, Trưa hôm nay không có Omeprazol, Tối hôm nay vẫn có (thấy trên báo thức 20:04); Thuốc xoang Sáng->Trưa "Từ hôm nay" có ngay trong báo thức Trưa, Sáng vẫn "Đã uống 8:05".
- AC-74 Đạt (email rỗng/sai, mã dán quá 6 số, thiếu số, sai 5 lần, Gửi lại mã). Chưa kiểm: VoiceOver đọc lỗi, hết hạn theo thời gian.
- AC-91, AC-92 Đạt (đăng nhập Email từ Cài đặt, máy chủ nhận đủ 47 bản ghi, đồng bộ lại không nhân đôi).
- Lỗi (trung bình): báo thức reo lúc đang ở luồng "Thuốc mới" (đã gõ tên, số viên) -> xong cữ quay về Chi tiết nhóm, mất hết phần đã nhập. Tương tự sheet "Nhóm mới".
- Lỗi (trung bình, cùng gốc lỗi hoãn lần hai): đã hoãn một cữ rồi đổi giờ cữ -> mốc hoãn cũ vẫn giữ; trên máy, lần reo đầu ở giờ mới hiện "Nhắc lần 3 trên 3". Test core tạm: hoãn đến 12:15 rồi dời Trưa sang 15:00 thì chỉ reo 12:15/12:25/12:35, không reo 15:00.
- Ghi nhận (thấp): banner báo thức hệ thống còn chữ cũ "Cữ trưa · 22:32 — uống 2 loại" sau khi đổi giờ và thêm thuốc (báo thức trùng ID + giờ không được đặt lại).
- AC-105, AC-106, AC-107 Đạt: PDF 7 ngày (1 trang, 4/21) và 30 ngày (2 trang, 9/53, không cắt), đủ khoảng ngày, giờ tạo, thuốc, bảng, dòng miễn trừ, chia sẻ mở được. Chưa kiểm: chế độ máy bay.
- AC-93, AC-97 (backend dừng) Đạt. AC-108, AC-118 phía chủ, AC-125 Đạt: đồng ý/"Không" (0 mã), mã 8 số, danh sách "Ai đang xem", "Giữ lại", mất mạng báo chưa gỡ được, gỡ xong người xem nhận 404; không lúc nào hiện màn Plus.
- AC-137 Đạt (biểu tượng riêng). Widget: AC-98 (cỡ nhỏ xem trong thư viện, cỡ vừa thêm lên màn hình chính), AC-100 (hoàn tác trong app -> "Chưa uống" trong vòng 10 giây), AC-102, AC-103 Đạt. Chưa kiểm: widget màn hình khoá, AC-99 các trạng thái khác, AC-101, AC-104.
- AC-90 Đạt (không tài khoản ghi/hoãn; hoàn tác "Bấm nhầm, chưa uống").
- AC-138 Đạt (cỡ AX-XXXL: Hôm nay, màn uống, màn đã uống không cắt, không chồng; nút chính bấm được, nội dung dài cuộn được). Ghi nhận thấp: màn uống khi cuộn, nội dung chạy dưới thanh trạng thái (đè giờ/Dynamic Island).
- AC-21, AC-22, AC-31 (3 thay đổi chờ, còn sau khi mở lại), AC-19, AC-20, AC-89, AC-96 Đạt. AC-124 Đạt (không Plus: danh sách mở, "Xem"/"Nhập mã mời" hiện màn Plus, "Gỡ liên kết" dùng được).
- GĐ6 phần mua: XCUITest + StoreKitTest chạy được nhưng SKTestSession lỗi `SKInternalErrorDomain Code=3` (kể cả sau khi khởi động lại máy ảo), sản phẩm không tải -> mọi ca cần mua ghi "Chưa kiểm". Ca tải gói lỗi hiện đúng "Chưa tải được gói. Hãy thử lại.", không giá, không văng.

## Bảng kết quả theo AC

| Mã AC | Đạt/Không đạt/Chưa kiểm | Bước tái hiện hoặc lý do |
|---|---|---|
| AC-17 | Chưa kiểm | Không cài mới; màn đăng nhập sau đăng xuất có đủ nút |
| AC-18 | Chưa kiểm | Cần Apple ID thật |
| AC-19 | Đạt | |
| AC-20 | Đạt | backend dừng |
| AC-21 | Đạt | |
| AC-22 | Đạt | chưa thử đăng xuất ngoại tuyến |
| AC-31 | Đạt | |
| AC-38 | Chưa kiểm | hoàn tác đã đẩy bia mộ lên server; không kiểm máy thứ hai |
| AC-40 | Chưa kiểm | không dựng máy gắn Apple ID |
| AC-74 | Đạt | chưa nghe VoiceOver, chưa thử hết hạn theo giờ |
| AC-83 | Không đạt | Cài đặt > Đăng nhập > Email, để sheet ở bước email hoặc mã, chờ báo thức reo -> sheet bị đóng, mở lại email trống, không còn đếm ngược. Mong đợi: còn bước đang làm. Ảnh test-ui/shots/ac83-settings-email-sheet-after-alarm.png |
| AC-89 | Đạt | chưa thử máy bay |
| AC-90 | Đạt | |
| AC-91 | Đạt | |
| AC-92 | Đạt | |
| AC-93 | Đạt | |
| AC-94, AC-95 | Chưa kiểm | [API], tester khác |
| AC-96 | Đạt | đăng nhập tài khoản khác không hỏi, đẩy đủ; chưa kiểm báo thức còn đặt |
| AC-97 | Đạt | ca backend dừng; chưa thử 401 |
| AC-98 | Chưa kiểm | cỡ nhỏ (thư viện) và vừa đạt; chưa thử màn hình khoá |
| AC-99 | Chưa kiểm | mới thấy "Đã uống lúc", "Chưa uống" |
| AC-100 | Chưa kiểm | hoàn tác trong app đạt; nút báo thức (Q-41) và đồng bộ kéo chưa thử |
| AC-101 | Chưa kiểm | |
| AC-102 | Đạt | |
| AC-103 | Đạt | màn hình chính; chưa thử màn hình khoá |
| AC-104 | Chưa kiểm | |
| AC-105 | Đạt | chưa thử máy bay/không đăng nhập |
| AC-106 | Đạt | dữ liệu không có ca "Trùng" |
| AC-107 | Đạt | chưa thử N = 0 |
| AC-108 | Đạt | |
| AC-109, AC-110, AC-112, AC-113 | Chưa kiểm | [API], tester khác |
| AC-111 | Chưa kiểm | phía chủ đạt (liên kết tạo bằng curl); nhập mã trong app cần Plus |
| AC-114, AC-115, AC-116, AC-117 | Chưa kiểm | màn xem cần Plus |
| AC-118 | Chưa kiểm | gỡ hai phía và mất mạng phía chủ đạt; dòng "Liên kết đã được gỡ." cần Plus |
| AC-119 | Chưa kiểm | lời mời đăng nhập khi chưa đăng nhập đạt; phần sau khi xem cần Plus |
| AC-120 | Chưa kiểm | [CFG], tester khác |
| AC-121, AC-122, AC-123, AC-126, AC-128 | Chưa kiểm | StoreKitTest lỗi (đã thấy: khung màn Plus, lỗi tải gói, khoá 90 ngày) |
| AC-124 | Đạt | chưa thử sau khi Plus hết hạn |
| AC-125 | Đạt | |
| AC-127 | Đạt | chưa thử lúc Plus hết hạn |
| AC-129 | Chưa kiểm | không bật được máy bay |
| AC-130, AC-133 | Chưa kiểm | [CFG]/[UNIT], tester khác |
| AC-131 | Đạt | chưa thử thêm thuốc thứ ba |
| AC-132 | Đạt | |
| AC-134 | Đạt | các màn đã đi qua |
| AC-135 | Chưa kiểm | thẻ đến giờ đứng trên "sắp hết"/"chấm điểm"; chưa dựng được thẻ chưa bật chuông |
| AC-136 | Đạt | |
| AC-137 | Đạt | |
| AC-138 | Đạt | |

Tổng: 28 Đạt, 1 Không đạt, 32 Chưa kiểm.

## Lỗi
1. Cao (có sẵn từ code cũ, `ringChain` trong Alarms.swift): hoãn lần thứ hai (màn ghi "Nhắc lần 2 trên 3") thì không reo nữa. Tái hiện: chờ cữ reo, hoãn; reo lại, hoãn tiếp -> đến giờ không reo, Hôm nay vẫn "Đến giờ uống".
2. Trung bình: AC-83 (trên).
3. Trung bình: báo thức reo làm đóng luồng "Thuốc mới" và sheet "Nhóm mới", mất phần đã gõ. Tái hiện: nhóm > + Thêm thuốc > nhập tay tên, số viên > chờ reo > Đã uống > Xong.
4. Trung bình: đổi giờ cữ sau khi đã hoãn vẫn giữ mốc hoãn cũ (reo "lần 3 trên 3" ở giờ mới; test core: hoãn đến 12:15, dời sang 15:00 thì không reo 15:00).
5. Thấp: banner báo thức còn giờ/số thuốc cũ sau khi đổi giờ.
6. Thấp: cỡ AX-XXXL, màn uống cuộn thì nội dung đè thanh trạng thái.

Chưa làm: báo thức reo khi đang mở sheet sửa thuốc, giờ cữ, Plus, Người thân (ảnh shots/alarm-blocked-by-plus-sheet.png đặt tên sai, lúc đó không có báo thức, không dùng làm bằng chứng); hồi quy AC-17/18/40; chưa điền cột "Chi tiết kỹ thuật" trong test-cases.md.

FAIL

# Test report GĐ4..GĐ7 vòng 0 (API, cấu hình, bản Release)

Môi trường: bản chép `test-api/src`, backend 127.0.0.1:8090 (db `medicine_test_api`), JWKS 8091. Không dùng simulator. Đã tắt tiến trình tự mở.
Lệnh: `/usr/bin/swift test` qua 178 test/11 suite; `cargo test` qua 53 + 1; build Debug và Release (iOS Simulator) SUCCEEDED; kịch bản HTTP thật `test-api/live.py` không ca nào hỏng.

| Mã AC | Đạt/Không đạt/Chưa kiểm | Bước tái hiện / ghi chú |
|---|---|---|
| AC-1 | Chưa kiểm | cargo test qua khi Mongo đang chạy; không tự `docker compose up`, không ngắt Internet |
| AC-2..AC-9 | Đạt | cargo test (proxy dừng/bật Mongo cho AC-2) |
| AC-10 | Chưa kiểm | Phần log không lộ token/mã/email/tên thuốc: đạt. Mặc định nghe 127.0.0.1 chỉ đọc mã (config.rs:115) |
| AC-11..AC-16, AC-42 | Đạt | cargo test |
| AC-46..AC-49, AC-51 | Đạt | cargo test |
| AC-54 | Đạt | cargo test; chạy tay: APP_ENV trống + APPLE_JWKS_URL thì từ chối khởi động |
| AC-56..AC-69 | Đạt | cargo test |
| AC-94 | Đạt | HTTP thật + đếm DB: tài khoản, 2 phiên, 10 bản ghi, con trỏ, sync_state, mã mời, liên kết 2 chiều về 0; OTP bị huỷ, giãn cách OTP và bộ đếm mã mời còn |
| AC-95 | Đạt | cargo test delete_account_is_retryable_after_mid_way_failure |
| AC-109 | Đạt | 8 số, 15 phút; bị thay, hết hạn (chỉnh expires_at trong DB), đã dùng, không tồn tại cùng một lỗi |
| AC-110 | Đạt | lần 6 là 429 + Retry-After, qua phiên mới và sau xoá tài khoản; danh tính khác không bị chặn |
| AC-112 | Đạt | người thứ 6 nhận 409 viewer_limit; nhập lại không tạo liên kết thứ hai |
| AC-113 | Đạt | không ảnh/token/ghi chú/nhóm; POST/PUT/PATCH/DELETE vào đường xem 405; push trùng id và bia mộ từ người xem không đổi kho chủ; ngoài/đã gỡ/id lạ 404 |
| AC-114 [SIM] | Chưa kiểm | Server trả đúng pastDoses, plannedDoses, pillsTakenBefore; logic khớp (xem AC-132). Giao diện chưa bấm |
| AC-115 [SIM] | Chưa kiểm | Phần server đạt: synced_at theo máy ghi liều gần nhất, máy phụ và lô còn chờ (TC-422) không làm nhích; checkpoint sai kiểu 400 |
| AC-120 [CFG] | Đạt | .storekit: 2 sản phẩm, 1 nhóm, 49000/399000, thử P1W ở gói năm; mã Swift không ghi giá |
| AC-122 [SIM] | Chưa kiểm | Rà tĩnh: DoseService, Alarms, widget, đồng bộ không tham chiếu StoreKit/PlusStore |
| AC-129 [SIM] | Chưa kiểm | Rà tĩnh đạt như trên; PlusStore chỉ dùng ở màn Người thân, Cài đặt, Báo cáo 90 ngày, khởi động (không chặn) |
| AC-130 [CFG] | Đạt | 0 gói ngoài; chỉ gọi backend của app và Google OAuth (đăng nhập, không kèm dữ liệu sức khoẻ) |
| AC-132 [SIM] | Chưa kiểm | Test đơn vị qua; test tạm so máy mẹ/người xem 28.000 ngày ngẫu nhiên lệch 0. Giao diện chưa bấm |
| AC-133 | Đạt (có lưu ý) | accent trên nền `field` = 6,998:1 (< 7), dùng ở chip chưa chọn Theme.swift:102, PillCountView.swift:250, RatingSheet.swift:61; PaletteTests cố ý bỏ cặp này. Còn lại: ink 13,9..16,8; ink2 8,5..10,2; okGreen 7,13..8,31; danger 7,11..8,92; amber/lowInk 7,58..8,90; trắng/accent 8,42; outline 3,49..4,38. Không có mã màu ngoài Palette.swift |

Bản Release: không có seedDemo, fakeAppleSub, fakeGoogleSub, stressSync, debugAutoSync, DebugFake*, khoá riêng, 127.0.0.1, .storekit (bản Debug có, làm đối chứng). Có MedicineWidget.appex, App Group, AppIcon (sáng/tối/tinted), chuỗi quyền AlarmKit/camera. GoogleClientID, TermsURL, PrivacyURL trống (Q-34).

### Lỗ hổng và rủi ro
1. Trung bình (trước phát hành): bản Release trỏ `https://api.medicine.example` (AccountAPI.swift:10), đăng nhập/đồng bộ sẽ không chạy; chưa nằm trong Q-34.
2. Thấp: AC-133 cặp accent/field 6,998.
3. Thấp (độ phủ): RelativesTests chỉ có 1 ca đổi cữ phía người xem (liệt kê cữ); chưa so trạng thái hai phía cho "Từ ngày mai", bỏ cữ, liều đã uống. Test tạm của tôi phủ các ca này với 1 thuốc; chưa phủ nhiều thuốc, "một phần", đợt đã kết thúc.
4. Chưa kiểm chứng: thuốc không tên được đánh số theo thứ tự quan hệ SwiftData (máy mẹ) và thứ tự server (người xem), có thể lệch "Thuốc 1/2".

PASS

# Test report GĐ4..GĐ7 vòng 1 (kiểm lại lỗi)
Vòng: 1 · Bản sao `scratchpad/test-ui2/src` · `/usr/bin/swift test` → qua, 181 test/11 suite · build Debug iphonesimulator → qua · Máy `gd3fix-tmp` iOS 26.5, báo thức thật (giờ reo đối chiếu log `mobiletimerd`) · backend riêng 127.0.0.1:8080 (DB `medicine_test_ui2`, đã tắt).

| Mã AC hoặc lỗi | Đạt/Không đạt/Chưa kiểm | Bước tái hiện / ghi chú |
|---|---|---|
| Lỗi 1: hoãn lần 2 phải reo lần 3 | Đạt | Cữ 20:48, hoãn, reo 20:53, hoãn, reo 20:58 "Nhắc lần 3 trên 3", chỉ còn "Đã uống" và "Bỏ qua cữ này" |
| Lỗi 1: bỏ mặc cả chuỗi (app đã tắt) | Đạt | Reo 21:03, 21:08, 21:13; 21:18 không reo |
| Lỗi 4: hoãn rồi đổi giờ cữ muộn hơn | Đạt | Cữ 21:35, hoãn (đến 21:40), đổi 21:42: 21:40 không reo, 21:42 reo lần 1 |
| Lỗi 4: hoãn rồi đổi giờ cữ sớm hơn | Đạt | Cữ 21:42, hoãn, đổi 21:40 (đã qua): reo 21:47 "Nhắc lần 2 trên 3", không văng |
| Lỗi 2, AC-83: email và mã từ Cài đặt | Đạt | Reo khi đang ở bước email (21:35) và bước mã (21:47, đã gõ "123"): màn uống ở trên, Xong thì email, mã, bước còn nguyên; hết đếm ngược hiện "Gửi lại mã" |
| Lỗi 3: Thuốc mới bước 2, Nhóm mới, sheet sửa thuốc, giờ cữ | Đạt | Màn uống ở trên, bấm được; xong thì dữ liệu chưa lưu còn nguyên |
| AC-132 (an toàn liều, sheet mở sẵn) | Đạt | Sửa Canxi thêm Tối, chưa lưu, reo, "Đã uống", quay lại Lưu: hiện "Hôm nay đã uống thuốc này" |
| Hộp "Hết bệnh" mở sẵn lúc ghi uống | Đạt | Xác nhận sau khi ghi: không văng, Lịch sử còn "Đã uống 21:32" |
| AC-26, AC-27, AC-28 | Đạt | Chưa đăng nhập, app tắt, reo, bấm banner: màn uống trước, Xong mới thấy đăng nhập |
| Thuốc không tên giữ số | Đạt | 3 lần tắt mở, Hôm nay/Tủ thuốc/màn uống khớp. Số theo vị trí trong nhóm (ca thử là "Thuốc 2/3") |
| Lỗi 5: chữ banner | Đạt | "Cữ trưa: đến giờ uống thuốc" |
| Lỗi 6: AX-XXXL cuộn màn uống | Đạt | Không đè thanh trạng thái |
| Hồi quy: Uống ngay, bấm đúp, hoàn tác, một phần + Uống nốt, Chấm điểm | Đạt | Bấm đúp "Uống ngay"/"Uống nốt" không ghi uống |
| Hồi quy: cảnh báo "Mới uống lúc" | Chưa kiểm | Giờ cữ đặt sát nhau nên theo luật không cảnh báo |
| AC-99 | Đạt | Widget: Cữ tới, Đã uống, Hoãn đến, Đã bỏ qua, Mới uống một phần, Chưa uống. Chưa kiểm dòng "Có thể uống trùng, mở app" |
| AC-101 | Chưa kiểm (một phần đạt) | Tới giờ cữ, app tắt: widget đổi "Cữ tới" sang "Chưa uống". Chưa kiểm qua nửa đêm |
| AC-104 | Chưa kiểm (một phần đạt) | Ngưng hết nhóm: "Chưa có thuốc". Chưa tạo được ca widget không đọc được dữ liệu |
| AC-135 | Chưa kiểm | Cần đổi quyền báo thức của máy ảo |
| Nút "Đã uống"/"Hoãn" trên banner hệ thống | Chưa kiểm | Q-41, cần máy thật |

Cả 6 lỗi vòng 0 đã hết. Chưa chạy lại: báo thức khi mở sheet Plus/Người thân.

PASS

# Test report GĐ4..GĐ7 vòng 1 (phần còn lại)
Máy `gd3fix-tmp`, cùng bản Debug của vòng 1, báo thức thật, đồng hồ máy Mac giữ nguyên. Backend 127.0.0.1:8080 (DB `medicine_test_ui2`, đã tắt).

| Mã AC hoặc ca | Đạt/Không đạt/Chưa kiểm | Bước tái hiện / ghi chú |
|---|---|---|
| "Mới uống lúc": màn uống khi reo | Đạt | Trưa 14:00, Tối 21:57; ghi Trưa lúc 21:51. Tối reo: Metformin "Mới uống lúc 21:51", "Chưa chọn"; Omeprazol, Xoang vẫn chọn |
| "Mới uống lúc": nút chính không ghi thuốc bị cảnh báo | Đạt | Bấm "Đã uống 2 loại đã chọn": chỉ ghi Omeprazol, Xoang (đối chiếu cơ sở dữ liệu, không có bản ghi Metformin cữ Tối) |
| "Mới uống lúc": "Uống ngay" và "Uống nốt" ở Hôm nay | Đạt | Cả hai cùng cảnh báo; "Uống nốt" còn 1 thuốc: nút "Đã uống 0 loại đã chọn" bị khoá |
| AC-99: không báo trùng nhầm ở ca trên | Đạt | Widget "Mới uống một phần", không có dòng uống trùng (chỉ cảnh báo giãn cách, chưa có bản ghi trùng) |
| AC-99: "Có thể uống trùng, mở app" | Đạt | Ca trên không tự sinh trùng, nên tạo dữ liệu thử: chép thêm 1 bản ghi Omeprazol cữ Tối vào kho của máy ảo (sqlite, app đã tắt), mở app. Hôm nay hiện biểu ngữ trùng, widget hiện đúng dòng này. Chưa kiểm trùng sinh từ đồng bộ hai máy |
| Báo thức khi mở sheet "Mời người thân" (đang hiện mã) | Đạt | Reo 22:01, màn uống ở trên; hoãn xong sheet và mã 41492226 còn nguyên |
| Báo thức khi mở sheet Plus | Đạt | Reo 22:06, màn uống ở trên; uống, Xong thì sheet Plus còn nguyên |
| Báo thức khi đang gõ mã mời | Chưa kiểm | Sheet này cần Medicine Plus; máy ảo mở ngoài Xcode không tải được gói |
| AC-101 qua nửa đêm | Đạt phần logic, máy ảo Chưa kiểm | `swift test --filter WidgetTests` 12 test qua (`midnightDropsYesterdaysTaken`, `timelineHasEveryChange`); widget dùng đúng `timeline` đó. Chưa quan sát trên máy ảo lúc nửa đêm |
| AC-104 "Mở app để xem" trên widget | Chưa kiểm | Chưa tạo được ca widget không đọc được dữ liệu trên máy ảo; lần này không làm theo yêu cầu PM |
| AC-135 | Chưa kiểm | Cần đổi quyền báo thức của máy ảo |
| Nút trên banner hệ thống | Chưa kiểm | Q-41, cần máy thật |

PASS

# Test report GĐ5, GĐ6 vòng 1 (Plus và người thân)
Máy ảo tạm `test-plus-tmp` iPhone 17 iOS 27.2 (đã xoá), XCUITest + StoreKitTest trên bản chép, backend 127.0.0.1:8090 (DB `medicine_test_plus`, đã tắt). Dữ liệu máy mẹ tạo bằng API, không chạy app máy mẹ. `/usr/bin/swift test` qua 181 test/11 suite; build-for-testing SUCCEEDED. Kịch bản và ảnh: `/private/tmp/claude-501/s/729667749534/scratchpad/test-plus/`.

| Mã AC | Đạt/Không đạt/Chưa kiểm | Bước tái hiện / ghi chú |
|---|---|---|
| AC-111 | Đạt | Nhập mã thật, tên "Me", hiện trong "Người thân"; mã của chính mình, tên toàn khoảng trắng, tên trên 30 ký tự bị từ chối. Phía chủ đạt ở vòng 0 |
| AC-114 | Đạt | Cữ hôm nay, 6 ngày trước, sắp hết (2 và 3 ngày có, 4 ngày không), "Có thể đã uống trùng", không nút ghi/sửa/xoá; hai thuốc không tên đúng "Thuốc 1/2" theo (startDate, id) dù đẩy ngược thứ tự; đặt biến TZ khác cho app người xem vẫn ra giờ máy mẹ (không xác nhận độc lập là biến đã có tác dụng). Chỉ một "Đã uống lúc", đúng cữ có bản ghi. Chưa đối chiếu với app máy mẹ thật |
| AC-115 | Đạt | "Cập nhật lúc 21:17"; đồng bộ cũ "10:00 ngày 23/12"; chưa đồng bộ lần nào: "Chưa có dữ liệu từ máy người thân." Nhiều máy chỉ kiểm ở API |
| AC-116 | Đạt | "Đã uống 1 trên 3 loại", "Chưa ghi uống (tính đến ...)", "Chưa có tin mới từ 10:00 ngày 23/12" (sửa synced_at trong DB thử), "Cữ tới 23:50", câu "Hãy hỏi trước..."; không có "Quên" |
| AC-117 | Đạt | Backend dừng: "Tải lại", foreground, mở lại đều không hiện dữ liệu cũ, không kết luận cữ. Chưa soát log để chứng minh không tự hỏi liên tục |
| AC-118 | Đạt | Mẹ gỡ: "Tải lại" ra "Liên kết đã được gỡ.", xoá dữ liệu, danh sách trống; người xem: "Giữ lại", mất mạng báo chưa gỡ được, có mạng gỡ được |
| AC-119 | Đạt | Hôm nay/Tủ/Lịch sử và kho server của người xem không có gì của mẹ; container app không còn tên thuốc của mẹ trên đĩa (chỉ còn trong log tự động hoá XCTest của hệ thống); chưa đăng nhập chỉ có lời mời. Chưa so báo thức, widget |
| AC-121 | Đạt | Giá, chu kỳ, dùng thử chỉ gói năm và mất sau khi đã mua, đủ nút. URL trống (Q-34) nên chỉ thấy "Trang này chưa sẵn sàng." |
| AC-122 | Đạt | Mua tháng/năm, mở lại vẫn còn; huỷ, lỗi mua, lỗi tải gói (lỗi giả lập của StoreKitTest); chờ duyệt rồi duyệt. Một lượt đầu duyệt xong không thấy mở trong 15 giây, 2 lượt riêng sau đó đều mở ngay, không tái hiện được |
| AC-123 | Đạt | Không giao dịch và sau hoàn tiền: "Không tìm thấy giao dịch..."; đổi tài khoản app vẫn giữ Plus. Chưa dựng được ca máy chưa nhận quyền rồi khôi phục mới mở |
| AC-124 (hết hạn) | Đạt | Hết hạn thật khi đang xem: xoá dữ liệu, về danh sách; "Xem"/"Nhập mã" ra màn Plus; gỡ được; có giao dịch mới thì xem ngay không cần mã |
| AC-125 (hết hạn) | Đạt | Không Plus vẫn tạo mã mời, không thấy màn Plus |
| AC-126 | Đạt | 90 ngày khoá/mở đúng kể cả sau hoàn tiền, hết hạn; 7/30 ngày tạo PDF. Chỉ kiểm tệp được tạo, không soát nội dung |
| AC-127 (hết hạn) | Đạt | Mở app, ghi liều, hết hạn khi đang mở, vào danh sách: không tự bật. Chưa thử lúc chuông reo hay chạm widget |
| AC-128 | Đạt | Mô phỏng (lỗi StoreKit + backend dừng, không cắt được mạng thật): còn Plus, tạo PDF 90 ngày; hết hạn khoá; giao dịch mới thì tự mở, không bấm khôi phục |
| AC-129 | Chưa kiểm (một phần đạt) | Đạt: không Plus, chưa đăng nhập, backend tắt: ghi liều, PDF 7/30; không Plus: cảnh báo uống trùng, đồng bộ của mình. Chưa kiểm: báo thức (máy ảo từ chối quyền AlarmKit của bản không có Team ID, log "Denial for huytrinh.Medicine", thử 2 lần, như Q-41), widget, máy bay |
| Cỡ chữ lớn nhất (màn Plus, Người thân, màn xem) | Đạt | Không cắt chữ; mọi nút màn Plus, "Tải lại", "Gỡ liên kết" bấm được, mua được |

PASS

# KẾT LUẬN NGHIỆM THU GĐ4..GĐ7

Căn cứ: kết quả mới nhất theo từng AC trong mọi mục GĐ4..GĐ7 và GĐ5, GĐ6 (vòng 0 app, vòng 0 API, vòng 1 kiểm lại lỗi, vòng 1 phần còn lại, vòng 1 GĐ5/GĐ6). Quy tắc PO: chỉ "Đạt" khi Tester ghi Đạt; nếu chính báo cáo nêu một phần của AC chưa kiểm thì ghi "Đạt một phần" (AC chỉ kiểm một phần là chưa đạt). AC-122 ghi theo chỉ thị PM.

| Mã AC | Kết luận | Lý do (nếu chưa đạt) |
|-------|----------|----------------------|
| AC-89 | Đạt một phần | Máy bay chưa thử (AC yêu cầu "kể cả lúc máy bay") |
| AC-90 | Đạt một phần | Bấm "Đã uống"/"Hoãn" trên báo thức chưa kiểm được (Q-41, cần iPhone thật); ghi/hoãn/hoàn tác trong app đã Đạt |
| AC-91 | Đạt | |
| AC-92 | Đạt | |
| AC-93 | Đạt | |
| AC-94 | Đạt | |
| AC-95 | Đạt | |
| AC-96 | Đạt một phần | Chưa kiểm báo thức còn đặt sau khi xoá |
| AC-97 | Đạt một phần | Chưa thử mất mạng và trường hợp 401 (dòng "Hãy đăng nhập lại rồi xoá tài khoản.") |
| AC-98 | Chưa kiểm | Chưa thử widget màn hình khoá |
| AC-99 | Đạt | |
| AC-100 | Chưa kiểm | Nút báo thức (Q-41) và đồng bộ kéo chưa thử |
| AC-101 | Chưa kiểm | Chưa quan sát qua nửa đêm (chỉ logic qua unit test) |
| AC-102 | Đạt | |
| AC-103 | Đạt một phần | Chưa thử màn hình khoá |
| AC-104 | Chưa kiểm | Chưa có ca widget không đọc được dữ liệu ("Mở app để xem") |
| AC-105 | Đạt một phần | Chưa thử máy bay và không đăng nhập |
| AC-106 | Đạt một phần | Dữ liệu thử không có ca "Trùng" |
| AC-107 | Đạt một phần | Chưa thử N = 0 ("Chưa có dữ liệu") |
| AC-108 | Đạt | |
| AC-109 | Đạt | |
| AC-110 | Đạt | |
| AC-111 | Đạt | |
| AC-112 | Đạt | |
| AC-113 | Đạt | |
| AC-114 | Đạt một phần | Chưa đối chiếu với tab Hôm nay/Lịch sử của máy mẹ thật |
| AC-115 | Đạt một phần | Nhiều máy của mẹ chỉ kiểm ở API, chưa trên giao diện |
| AC-116 | Đạt | |
| AC-117 | Đạt một phần | Chưa soát log để chứng minh không tự hỏi server liên tục |
| AC-118 | Đạt | |
| AC-119 | Đạt một phần | Chưa so báo thức, widget, báo cáo của máy người xem |
| AC-120 | Đạt | |
| AC-121 | Đạt một phần | URL Điều khoản/Quyền riêng tư đang trống (Q-34), chưa kiểm mở URL |
| AC-122 | Đạt, chờ kết quả điều tra | Theo chỉ thị PM: 1 lần duyệt Ask to Buy mà Plus không mở trong 15 giây đang được điều tra; 2 lần sau mở ngay |
| AC-123 | Đạt một phần | Chưa dựng ca máy chưa nhận quyền rồi khôi phục |
| AC-124 | Đạt | |
| AC-125 | Đạt | |
| AC-126 | Đạt | |
| AC-127 | Đạt một phần | Chưa thử lúc chuông reo hoặc khi chạm widget |
| AC-128 | Đạt một phần | Chỉ mô phỏng (lỗi StoreKit + backend dừng), chưa cắt mạng thật |
| AC-129 | Chưa kiểm | Chưa kiểm báo thức, widget, máy bay (máy ảo từ chối quyền AlarmKit) |
| AC-130 | Đạt | |
| AC-131 | Đạt một phần | Chưa kiểm ca thêm thuốc thứ ba (cảnh báo hiện lại, "Có 3 thuốc") |
| AC-132 | Đạt một phần | Đạt: hỏi "Từ ngày mai"/"Từ hôm nay"/"Quay lại" và an toàn liều. Chưa kiểm trên giao diện: Lịch sử, tỉ lệ, PDF, màn người thân không hiện "Quên" cho cữ mới (chỉ có test đơn vị/API) |
| AC-133 | Không đạt | Accent trên nền field = 6,998:1 < 7:1 (Theme.swift:102, PillCountView.swift:250, RatingSheet.swift:61). Báo cáo ghi "Đạt (có lưu ý)" nhưng cặp này bị loại khỏi PaletteTests |
| AC-134 | Đạt một phần | Chỉ kiểm các màn đã đi qua, không phải "bất kỳ màn nào" |
| AC-135 | Chưa kiểm | Chưa dựng được thẻ khi chưa bật chuông (cần đổi quyền báo thức) |
| AC-136 | Đạt | |
| AC-137 | Đạt | |
| AC-138 | Đạt | |

Ngoài 50 AC trên (đối chiếu thêm, không tính vào tổng): AC-26 Đạt (vòng 1); AC-27 Chưa kiểm (báo cáo ghi Đạt nhưng nút trên báo thức chưa kiểm được, Q-41); AC-28 Đạt (vòng 1); AC-83 Đạt một phần (vòng 1 đạt luồng email và mã mở từ Cài đặt; chưa kiểm nút trên báo thức, báo thức ở màn ba nút, luồng Google).

Tổng AC 89..138 (50): Đạt 24 (gồm AC-122 chờ điều tra) · Đạt một phần 19 · Không đạt 1 (AC-133) · Chưa kiểm 6 (AC-98, 100, 101, 104, 129, 135).

Kết luận: TỪ CHỐI (24/50 AC đạt)

Điều kiện để xét lại (chấp nhận có điều kiện khi đủ các mục sau):
1. Sửa AC-133: accent trên nền field đạt từ 7:1, và PaletteTests không loại cặp này.
2. Kiểm trên iPhone thật (Q-41) các nút "Đã uống"/"Hoãn" trên báo thức: AC-27, AC-90, AC-100.
3. Chạy các mục đạt một phần và chưa kiểm còn lại (AC-96, 97, 98, 101, 103, 104, 105, 106, 107, 114, 115, 117, 119, 121, 123, 127, 128, 129, 131, 132, 134, 135).
4. AC-122: có kết quả điều tra của PM.
5. AC-121: điền URL Điều khoản và Quyền riêng tư (Q-34) rồi kiểm mở URL.

# Điều tra AC-122: duyệt Ask to Buy mà Plus không mở ngay (PM, 29/12/2026)
Bản chép có log, StoreKitTest trên iOS 27.2 (máy thức), mỗi giây đọc `currentEntitlements` một lần.

| Biến thể | Trước khi duyệt | Sau khi duyệt, app đang mở |
|---|---|---|
| D: không mở lại app trong lúc chờ | Khoá (đúng) | Mở sau 1 giây |
| A, B: mở lại app trong lúc chờ | Mở sớm: StoreKitTest đã giao giao dịch đã xác minh qua `Transaction.updates` | Vẫn mở |
| C, E: có "Khôi phục" (`AppStore.sync`), rồi mở lại app trong lúc chờ | `currentEntitlements` có quyền khoảng 5 giây trước lệnh duyệt, `updates` không báo | Không mở trong 12 giây; về màn hình chính rồi quay lại thì mở |

Kết luận: không phải lỗi app. Tài liệu Apple: mua đang chờ không kèm giao dịch, duyệt xong mới giao qua `Transaction.updates` khi app đang chạy; app nghe đúng kênh này và đọc lại quyền mỗi lần về foreground. StoreKitTest làm lộ giao dịch đang chờ khi mở lại app nên lúc duyệt không báo nữa. Chưa kiểm trên App Store thật: phải thử Ask to Buy bằng tài khoản Sandbox trước khi phát hành (gồm cả ca mở lại app trong lúc chờ).


# Test report GĐ4..GĐ7 vòng 2 (mục còn thiếu, app)

Ngày 29/12/2026. Máy ảo gd3fix-tmp (iOS 26.5), bản Debug build từ bản chép mã nguồn: BUILD SUCCEEDED. `/usr/bin/swift test`: 181 test / 11 suite qua. Backend cục bộ, DB medicine_test_ui3. "Không có backend" = backend tắt, mạng Mac vẫn bật, không phải máy bay thật.

| Mã AC | Đạt/Không đạt/Chưa kiểm | Bước tái hiện / ghi chú |
|-------|-------------------------|-------------------------|
| AC-89 | Đạt (không có backend) | "Để sau" -> Hôm nay; thoát hẳn mở lại vẫn RootView. Máy bay thật: Chưa kiểm. |
| AC-96 | Đạt | Xoá tài khoản thành công (14:10): "Chưa đăng nhập", vẫn ở RootView, thuốc và lịch sử còn nguyên; tắt hẳn app, 14:16 báo thức thật reo "Cữ tối: đến giờ uống thuốc". Đăng nhập tài khoản khác (Apple): không có hộp AC-40/AC-80, server nhận 52 bản ghi khớp dữ liệu máy (9 thuốc, 5 nhóm, 5 đợt, 31 liều, 1 bỏ qua, 1 giờ cữ). |
| AC-97 | Đạt | Mở hộp xoá, tắt backend, xác nhận -> "Chưa xoá được tài khoản. Hãy kiểm tra kết nối rồi thử lại.", vẫn "Đã đăng nhập". Xoá phiên trong DB -> DELETE /v1/me 401 -> "Hãy đăng nhập lại rồi xoá tài khoản.", nút "Đăng nhập lại". Server 5xx: không dựng được trên app. |
| AC-98 | Chưa kiểm (một phần) | Cỡ nhỏ và vừa: đúng cữ nổi bật và trạng thái. Widget màn hình khoá: không vào được chế độ tuỳ biến màn khoá trên máy ảo này (ấn giữ nhiều lần không có tác dụng, dịch vụ hình nền không có). |
| AC-99 | Đạt (bổ sung) | Thấy "Cữ tới", "Chưa uống", "Mới uống một phần", "Đã uống lúc", dòng "Có thể uống trùng, mở app" trên cỡ nhỏ và vừa. |
| AC-100 | Đạt (trừ nút trên báo thức) | Ghi, hoàn tác trong app và đồng bộ kéo về (đẩy từ "máy khác" qua API): widget đổi trong vài giây. Nút "Đã uống"/"Hoãn" trên banner: Chưa kiểm (Q-41, cần iPhone thật). |
| AC-101 | Chưa kiểm | Không chạy qua nửa đêm. Core test midnightDropsYesterdaysTaken, timelineHasEveryChange qua. |
| AC-103 | Chưa kiểm (một phần) | Màn hình chính nhỏ, vừa: chỉ số thuốc, không tên/ảnh. Màn hình khoá: chưa kiểm (như AC-98). |
| AC-104 | Đạt | Làm hỏng widget.json trong App Group (đã khôi phục, cmp khớp) -> "Mở app để xem". "Chưa có thuốc" đã đạt vòng trước. |
| AC-105 | Đạt (không có backend) | Chưa đăng nhập: PDF 7 ngày tạo được, bảng chia sẻ mở. Máy bay thật: Chưa kiểm. |
| AC-106 | Đạt ("Trùng") | PDF 30 ngày 2 trang: "Uống một phần / Trùng 13:47, 13:56", lặp tiêu đề bảng, không bị cắt, đủ dấu. |
| AC-107 | Đạt (N = 0) | Máy không có thuốc: PDF 7 ngày ghi "Chưa có dữ liệu", không có tỉ lệ. |
| AC-129 | Đạt (không có backend) | Chưa đăng nhập, không Plus: ghi liều, PDF 7 ngày, báo thức thật reo khi app đã tắt, widget tự đổi. Máy bay thật: Chưa kiểm. |
| AC-131 | Đạt | " Canxi D3" -> "Có 2 thuốc cùng tên..."; "Đã hiểu" ẩn; thêm "CANXI D3" -> "Có 3 thuốc cùng tên..." ở Tủ thuốc và Hôm nay. |
| AC-132 | Đạt (Lịch sử, tỉ lệ, PDF) | Thêm cữ Trưa, bỏ cữ, đổi Trưa sang Sáng: ngày cũ giữ nguyên, tỉ lệ 3/20 không đổi, PDF ngày cũ y hệt. Màn người thân: Chưa kiểm trên UI (cần Plus). |
| AC-134 | Không đạt (theo đúng chữ AC) | Có từ 2 nút tô đặc màu nhấn trở lên (chip đang chọn cũng tô đặc như nút chính): (1) Chi tiết thuốc: "Đã mua thêm" + "Cảnh báo". (2) Lịch sử > Nhóm đã dùng: "Nhóm đã dùng" + "Tất cả". (3) Dùng lại: "Theo số ngày" + "2 liều/ngày" + "Bắt đầu dùng lại". (4) Chấm điểm: điểm đang chọn + "Lưu". (5) Cài đặt chưa đăng nhập, khi cuộn: chip "10 phút", "3 lần" (cùng màn có "Đăng nhập"). design.md chỉ tính BigButton, chip chọn là trạng thái: PM/PO quyết. Ngoài ra LinkButton (Bỏ qua, Xong, Để sau, Đóng, Xoá tài khoản) không có viền, design.md cho phép. Các màn khác đã xem: tối đa 1. Chưa xem trên UI (cần Plus, chỉ đọc code): nhập mã mời, mời/đồng ý, màn người thân. |

## Lịch sử
- Vòng 2 (app, mục còn thiếu): FAIL (AC-134)

FAIL

# Test report GĐ5, GĐ6 vòng 2 (máy mẹ thật, Plus)
Máy ảo `pm-ask-tmp` (iPhone 17, iOS 27.2), XCUITest + StoreKitTest trên bản chép của cây chính (chỉ đổi cổng 8080 sang 8090, thêm target UIT, truyền TERMS_URL/PRIVACY_URL tạm), backend 127.0.0.1:8090 (DB `medicine_test_plus2`, đã tắt). build-for-testing SUCCEEDED. Không chạy lại unit test và các phần đã đạt. Kịch bản, chữ ghi lại (`out/`) và ảnh (`shots/`): `/private/tmp/claude-501/s/729667749534/scratchpad/test-plus2/`.

| Mã AC | Đạt/Không đạt/Chưa kiểm | Bước tái hiện / ghi chú |
|---|---|---|
| AC-114 | Đạt | App máy mẹ thật (-seedDemo, đồng bộ, tạo mã trong app), gỡ app + xoá keychain, cài lại làm người xem. Khớp: hôm nay (Sáng đã uống 08:05, Trưa chưa uống / "Chưa ghi uống", Tối 18:30), 6 ngày trước (12:20 hôm qua, Bỏ qua ngày 27, còn lại "Bỏ lỡ" / "Chưa ghi uống"), sắp hết chỉ Canxi D3 còn 2 ngày. Sau đó cài lại máy mẹ, kéo dữ liệu, ghi cữ Trưa 14:02 trong app; người xem thấy 14:02. Vì một máy không chạy cùng lúc hai app, phần "Tải lại" khi đang mở màn được thử bằng liều Tối mẹ ghi qua API: trước khi bấm không đổi, bấm thì ra "Đã uống lúc 14:07" |
| AC-115 | Đạt | Trên giao diện: đặt giờ đồng bộ máy mẹ về 10:00 hôm qua trong DB thử; máy phụ đồng bộ qua checkpoint (chưa ghi liều, rồi có liều cũ 20/12), "Tải lại" vẫn "Cập nhật lúc 10:00 ngày 28/12". Máy mẹ ghi liều và đồng bộ thì giờ đổi |
| AC-117 (không tự hỏi liên tục) | Đạt | Để yên màn người thân 65 giây: log backend không thêm request nào (33 -> 33); đối chứng bấm "Tải lại" thêm đúng 1 GET /v1/links/{id}/data |
| AC-119 (báo cáo, widget) | Đạt | Người xem có thuốc riêng "RiengXKQ", xem dữ liệu mẹ xong: Hôm nay, Lịch sử, PDF 30 ngày, widget.json (ghi sau lúc xem) chỉ có thuốc riêng; không tên thuốc/nhóm nào của mẹ. Báo thức vẫn chưa so (máy ảo từ chối AlarmKit) |
| AC-121 (mở URL) | Đạt (chỉ cơ chế) | TERMS_URL/PRIVACY_URL tạm: "Điều khoản", "Quyền riêng tư" mở Safari đúng https://example.com/terms và /privacy. URL thật vẫn trống, chờ người dùng (Q-34) |
| AC-123 (mở lại sau khi bấm Khôi phục) | Chưa kiểm | Chưa kiểm được bằng StoreKitTest: SKTestSession.buyProduct khi màn Plus đang mở thì app tự mở Plus trước khi kịp bấm "Khôi phục" |
| AC-127 (chạm widget, màn uống) | Đạt | Thêm widget vào màn hình chính rồi chạm: app mở, không bật Plus, cả khi chưa mua và khi Plus đã hết hạn. Màn uống mở từ nút "Uống ngay" trên thẻ cữ ở Hôm nay (không đi qua báo thức): không bật Plus, ghi liều xong cũng không |
| AC-127 (lúc chuông reo) | Chưa kiểm | Máy ảo từ chối quyền AlarmKit, cần iPhone thật |
| AC-135 | Đạt | Thứ tự từ trên xuống: cảnh báo uống trùng, cảnh báo trùng tên, thẻ cữ Trưa "Uống ngay", "Chưa bật chuông báo thức", Canxi D3 sắp hết, mời chấm điểm (dữ liệu trùng đẩy qua API). Ảnh `shots/135-1..4.png` |

Ghi chú môi trường: ở lượt xcodebuild đầu tiên ngay sau khi gỡ app, StoreKitTest không trả sản phẩm (app hiện đúng "Chưa tải được gói. Hãy thử lại."); chạy lượt nữa trên app đã cài thì có. Quy cho môi trường thử, chưa điều tra sâu.

PASS


# Test report AC-134 vòng 3

Ngày 29/12/2026. gd3fix-tmp (iOS 26.5), build lại Debug từ cây chính: BUILD SUCCEEDED; `/usr/bin/swift test` 181/181 qua. Dữ liệu `-seedDemo`, chưa đăng nhập.

| Mục | Đạt/Không đạt/Chưa kiểm | Bước tái hiện / ghi chú |
|-----|-------------------------|-------------------------|
| AC-134, cỡ large, 5 màn | Đạt | Chi tiết thuốc, Nhóm đã dùng, Dùng lại, Chấm điểm, Cài đặt (chưa đăng nhập): tối đa 1 nút tô đặc; ô chọn viền dày + dấu tích; chọn ô khác thì dấu tích và Selected chuyển đúng, label không đổi. |
| 5 màn ở accessibility-extra-extra-extra-large | Đạt | Không "...", không gãy từng chữ, cuộn tới được mọi nút. Ghi chú nhỏ: Cài đặt "Medicine Plus" ngắt thành "Medi-/cine". |
| Giữ giá trị sau khi mở lại app | Đạt | "15 phút", "4 lần", "Không cảnh báo", điểm 6/10. Bộ lọc Nhóm đã dùng trở về "Tất cả" (là @State, không lưu). |
| Cỡ lớn nhất: Tủ thuốc > thuốc > Sửa | Không đạt | Hàng cữ gãy từng chữ: "Sá/ng", "8:/00", "Tố/i", "18/:3/0" (shots ax5-suathuoc.png). |
| Cỡ lớn nhất: Tủ thuốc > "+ Tạo nhóm mới" | Không đạt | Nội dung tràn ngang, bị cắt cả hai bên: "hóm thuốc này / n gì?", ô tên, ngày, nút "Tạo nhóm" (shots ax5-newgroup.png). |
| Cỡ lớn nhất: Hôm nay, bảng cữ | Không đạt | "Đã uống 8:05" gãy thành "uốn / g". |
| Cỡ lớn nhất: Lịch sử > Thuốc cảm > Thuốc lần trước | Không đạt | "Paracetamol" gãy thành "Paracet / amol". |
| Cỡ lớn nhất: lỗi nhỏ khác | Ghi nhận | Chữ trong ảnh thuốc thu nhỏ bị "Canxi...", "Thuốc..." (tên đầy đủ có bên cạnh); màn đăng nhập chữ nút Apple/Google tràn viền; Lịch sử ghim 2 nút chuyển chiếm 1/3 màn khi cuộn. |
| Màn cần Plus (mời, mã mời, người thân xem) | Chưa kiểm | Cần Plus. Màn nhập email/mã ở cỡ này cũng chưa xem. |

Kết luận: AC-134 PASS. Còn 4 lỗi hiển thị ở cỡ chữ lớn nhất ngoài 5 màn của AC-134 (chưa xác định có từ trước hay không). Cỡ chữ máy ảo đã trả về large.

PASS

# KẾT LUẬN NGHIỆM THU GĐ4..GĐ7 (lần 2)

Căn cứ: gộp mọi vòng trong mục GĐ4..GĐ7 (vòng 0 app và API, vòng 1, GĐ5/GĐ6 vòng 1 và 2, vòng 2 mục còn thiếu, Điều tra AC-122, AC-134 vòng 3). Phân loại: Đạt; Đạt trên máy ảo (còn phần thiết bị hoặc dịch vụ thật, nêu rõ); Chưa kiểm (phần máy ảo làm được nhưng chưa ai làm); Không đạt. AC-133 không tính Đạt: báo cáo chưa có kết quả đo sau sửa (accent 0B5462, 7,097:1) và chưa ghi tên test PaletteTests; số 181/181 không chứng minh riêng cặp này. Không đọc code theo vai trò PO.

| Mã AC | Kết luận | Lý do / phần còn lại |
|-------|----------|----------------------|
| AC-89 | Đạt trên máy ảo | Còn: máy bay thật (máy ảo không bật được chế độ máy bay) |
| AC-90 | Đạt trên máy ảo | Còn: bấm "Đã uống"/"Hoãn" trên báo thức (Q-41, iPhone thật) |
| AC-91 | Chưa kiểm | Chỉ ghi luồng Email đi qua sheet. Chưa ghi khối "Chưa đăng nhập" với nút "Đăng nhập", ba cách đăng nhập, "Quay lại", đóng sheet không đổi gì |
| AC-92 | Đạt | |
| AC-93 | Chưa kiểm | Chưa ghi nội dung hộp xác nhận (kể cả câu GĐ6 về Medicine Plus), chưa kiểm nút "Giữ lại" không đổi gì |
| AC-94 | Chưa kiểm | Đã kiểm DB về 0 sau xoá. Chưa kiểm tài khoản khác không đổi; chưa kiểm đăng nhập lại cùng danh tính ra account id mới, kho trống |
| AC-95 | Đạt | |
| AC-96 | Đạt | |
| AC-97 | Chưa kiểm | Đã kiểm backend dừng và 401. Chưa kiểm 5xx (báo cáo ghi không dựng được) và mất mạng |
| AC-98 | Đạt trên máy ảo | Còn: widget màn hình khoá (máy ảo không vào được chế độ tuỳ biến màn khoá) |
| AC-99 | Chưa kiểm | Đã thấy đủ các chữ. Chưa thử "Mới uống một phần" khi cữ đang hoãn hoặc có thuốc đã bỏ qua (AC yêu cầu "kể cả") |
| AC-100 | Đạt trên máy ảo | Còn: nút "Đã uống"/"Hoãn" trên banner (Q-41) |
| AC-101 | Chưa kiểm | Chưa quan sát qua nửa đêm (chỉ có unit test) |
| AC-102 | Đạt trên máy ảo | Còn: chạm widget màn hình khoá (thiết bị thật) |
| AC-103 | Đạt trên máy ảo | Còn: widget màn hình khoá (thiết bị thật) |
| AC-104 | Đạt | |
| AC-105 | Đạt trên máy ảo | Còn: tạo PDF và chạy lúc máy bay (máy bay thật) |
| AC-106 | Đạt | |
| AC-107 | Đạt | |
| AC-108 | Chưa kiểm | Chưa ghi nội dung màn đồng ý; chưa kiểm chưa đăng nhập thì yêu cầu đăng nhập |
| AC-109 | Đạt | |
| AC-110 | Đạt | |
| AC-111 | Chưa kiểm | Chưa ghi nhãn "Tài khoản Email" và ngày liên kết trên "Ai đang xem" |
| AC-112 | Đạt | |
| AC-113 | Chưa kiểm | Đã kiểm ghi/đọc ngoài phạm vi và phản hồi không có ảnh/token/ghi chú/nhóm. Chưa kiểm phản hồi không chứa dữ liệu cũ hơn 7 ngày |
| AC-114 | Chưa kiểm | Đã khớp với máy mẹ thật (vòng 2). Chưa kiểm múi giờ máy mẹ khác máy người xem (vòng 1 ghi chưa xác nhận biến TZ có tác dụng) |
| AC-115 | Đạt | |
| AC-116 | Không đạt | Vòng 2 (AC-114) ghi màn người xem hiện "Bỏ lỡ" cho cữ đã qua chưa ghi. Chữ này không nằm trong các nhãn AC-116 cho phép và gần nghĩa "Quên" mà AC cấm (Q-36). Cần Tester xác nhận chữ và ngữ cảnh |
| AC-117 | Chưa kiểm | Đã kiểm không tự hỏi server (vòng 2) và không kết luận cữ. Báo cáo không ghi chữ "Chưa tải được. Hãy kiểm tra kết nối rồi thử lại." |
| AC-118 | Đạt | |
| AC-119 | Đạt trên máy ảo | Còn: báo thức của máy người xem (AlarmKit bị từ chối trên máy ảo, cần thiết bị thật) |
| AC-120 | Đạt | |
| AC-121 | Chưa kiểm | Chưa ghi câu tự gia hạn; chưa kiểm không đếm ngược, gói không chọn sẵn, không hộp giữ chân khi đóng |
| AC-122 | Đạt trên máy ảo | Còn: Ask to Buy trên Sandbox của Apple (điều tra 29/12 kết luận không phải lỗi app, theo hành vi StoreKitTest) |
| AC-123 | Chưa kiểm | Ca khôi phục mở lại Plus chưa kiểm được (chưa dựng ca máy chưa nhận quyền rồi khôi phục) |
| AC-124 | Đạt | |
| AC-125 | Đạt | |
| AC-126 | Chưa kiểm | Báo cáo 90 ngày chỉ kiểm tệp được tạo, chưa soát nội dung theo AC-105..107 |
| AC-127 | Chưa kiểm | Đã kiểm mở app, chạm widget, màn uống. Chưa kiểm báo thức reo. Báo cáo ghi "cần iPhone thật" nhưng gd3fix-tmp đã từng reo báo thức thật (vòng 1) nên làm được trên máy ảo |
| AC-128 | Chưa kiểm | Chỉ mô phỏng bằng lỗi StoreKit và backend dừng; chưa cắt mạng thật |
| AC-129 | Đạt trên máy ảo | Còn: chế độ máy bay thật |
| AC-130 | Đạt | |
| AC-131 | Đạt | |
| AC-132 | Chưa kiểm | Đã kiểm Lịch sử, tỉ lệ, PDF. Chưa kiểm màn người thân trên giao diện (cần Plus, làm được trên máy ảo) |
| AC-133 | Chưa kiểm | Báo cáo chưa có kết quả đo sau sửa (accent 0B5462, 7,097:1; các cặp trắng/accent, accent trên bg và thẻ chưa đo lại). Chưa ghi tên test PaletteTests. Cần đo lại và ghi kết quả |
| AC-134 | Không đạt | (1) Nút phụ LinkButton (Bỏ qua, Xong, Để sau, Đóng, Xoá tài khoản) không có viền, trái chữ "nút phụ có viền thấy rõ". Báo cáo dựa vào design.md để bỏ qua; PM cần chốt nếu LinkButton không thuộc "nút phụ". (2) Chưa kiểm màn Plus và màn nhập email/mã ở cỡ lớn |
| AC-135 | Đạt | |
| AC-136 | Đạt | |
| AC-137 | Đạt | |
| AC-138 | Không đạt | Vòng 3 (29/12, cỡ lớn nhất): Hôm nay, bảng cữ gãy "Đã uống 8:05" thành "uốn / g" (ảnh ax5). Vòng 0 ghi Đạt ở AX-XXXL, mâu thuẫn; lấy kết quả mới nhất |

Tổng: Đạt 19 · Đạt trên máy ảo 10 · Chưa kiểm 18 · Không đạt 3 (AC-116, AC-134, AC-138).

Kết luận: TỪ CHỐI (19/50 AC đạt; 10 AC đạt trên máy ảo, còn phần thiết bị; 18 AC chưa kiểm; 3 AC không đạt)

Điều kiện để xét lại (chấp nhận có điều kiện khi đủ các mục sau):
1. Sửa AC-116 (chữ "Bỏ lỡ" trên màn người xem), AC-138 (Hôm nay ở cỡ lớn nhất), AC-134 (PM chốt viền LinkButton, rồi sửa nếu cần).
2. Chạy các mục Chưa kiểm trên máy ảo và ghi chữ, ảnh: AC-91, 93, 94, 97, 99, 101, 108, 111, 113, 114, 117, 121, 123, 126, 127, 128, 132, 133 (đo lại tương phản sau sửa accent).
3. Thiết bị thật (Q-41): nút báo thức (AC-27, 90, 100), báo thức máy người xem và Plus (AC-119, 127), widget màn khoá (AC-98, 102, 103), máy bay (AC-89, 105, 129); Sandbox Ask to Buy (AC-122); URL Điều khoản và Quyền riêng tư thật (AC-121, Q-34).
4. Đưa AC-133 vào báo cáo có kết quả đo và tên test. AC-122 đã có kết luận điều tra; chỉ còn phần Sandbox.

Ghi chú: requirements.md không được sửa trong lần này (theo chỉ thị), nên không có AC nào được đánh [x].

# Đo lại AC-133 sau khi sửa accent (PM, 29/12/2026)
accent 0B5563 đổi thành 0B5462. Đo từ giá trị thật trong `Medicine/UI/Palette.swift`. `PaletteTests.textAndOutlineContrast` nay gồm cả accent trên field: hỏng với màu cũ (`r >= 7`), qua với màu mới; `PaletteTests.noHardCodedColorOutsidePalette` qua; cả bộ 181/181.

| Màu chữ | Nền và tỉ lệ (cần 7:1) |
|---|---|
| ink | bg 14.93, white 16.76, field 13.93 |
| ink2 | bg 9.09, white 10.21, field 8.48 |
| accent | bg 7.61, white 8.54, field 7.10 |
| okGreen | bg 7.40, white 8.31, okGreenBg 7.13 |
| danger | bg 7.94, white 8.92, dangerBg 7.11 |
| waitAmber | bg 7.93, white 8.90, lowBg 7.58 |
| lowInk | bg 7.93, white 8.90, lowBg 7.58 |
| chữ trắng trên accent, accentPressed | 8.54, 11.54 |
| outline (cần 3:1) | bg 3.90, white 4.38, field 3.64, okGreenBg 3.75, dangerBg 3.49, lowBg 3.73 |

Ghi chú về AC-116: chữ "Bỏ lỡ" trong dòng AC-114 vòng 2 là nhãn ở máy MẸ (Lịch sử), dấu "/" ngăn với nhãn tương ứng ở máy người xem là "Chưa ghi uống". `RelativeStatus` không có nhãn "Bỏ lỡ"/"Quên", `RelativesTests` chặn hai chữ này.

# Test report cỡ chữ lớn nhất vòng 4
Máy gd3fix-tmp, bản Debug build lại từ cây chính (29/12) · Lệnh test: `cd Packages/MedicineCore && /usr/bin/swift test` → qua, 181 test.

| Mục | Đạt/Không đạt | Ghi chú / bước tái hiện |
|-----|---------------|-------------------------|
| AXXXL: Sửa thuốc (bật cữ Trưa, +, +, -, Lưu) | Đạt | Cữ ở trên, "- N viên +" ở dưới; lưu "trưa 2 viên" |
| AXXXL: Thuốc mới bước 2 (bật cữ Tối, +, Lưu thuốc) | Đạt | Lưu "Tối 2 viên" |
| AXXXL: Nhóm mới, tạo nhóm; Đổi ngày bắt đầu (lịch, chọn 30, Lưu) | Đạt | Không tràn ngang; ngày lưu 30/12/2026 |
| AXXXL: bảng cữ Hôm nay, Lịch sử | Đạt | Tên trên, trạng thái dưới; không gãy chữ |
| AXXXL: thẻ thuốc trong nhóm, Thuốc lần trước | Đạt (trừ chữ trong ô ảnh, dòng dưới) | Ảnh trên, chữ dưới; tên không gãy |
| AXXXL: chữ trong ô ảnh giữ chỗ (thuốc không có ảnh) | Không đạt (nhỏ) | Tủ thuốc > Xoang: ô ảnh ghi "Thuốc..."; Lịch sử > Nhóm đã dùng > Đau lưng: "Myon..."; Thuốc mới bước 2: "Thuốc..." tràn ra ngoài ô. Tên đầy đủ có ngay bên dưới |
| AXXXL: màn đăng nhập, nút Google | Không đạt (nhỏ) | Mở app chưa đăng nhập: chữ "e" cuối của "Google" đè lên và vượt viền bo của nút (không mất chữ, nút vẫn bấm được). Ảnh cắt: scratchpad/test-ui3/shots/r4-google.png |
| AXXXL: nút Apple, Email, Để sau, nhập email, nhập mã | Đạt | Mã lấy từ Mailpit, đăng nhập thành công |
| large: đăng nhập, email, mã, Sửa thuốc, Thuốc mới, Nhóm mới, Đổi ngày, bảng cữ, thẻ thuốc, Thuốc lần trước | Đạt | Cữ và +/- một hàng; trạng thái canh phải |
| large: chạm cả hàng mở "Bấm nhầm" (Hôm nay, Lịch sử) | Đạt | Chạm vùng trống giữa hàng Sáng |
| Nhắc lần 2, báo thức thật (Trưa 14:45, nhắc lại 5 phút) | Đạt | 14:45 reo, 14:50 reo lại; chạm báo thức: "Chưa uống thuốc cữ trưa", "Nhắc lần 2 trên 3", "Đã trễ 5 phút"; đúng ở large và AXXXL |
| Câu không còn gọi "mẹ" | Đạt | "chấm điểm nhé", "Chưa uống thuốc cữ trưa"; grep UI không còn câu hiển thị xưng "mẹ" (còn placeholder "Ví dụ: Mẹ" ở mời người thân và ghi chú mã) |

Đã trả cỡ chữ về large và tắt backend (8080) do tôi mở.

FAIL

# Sửa hai lỗi nhỏ của vòng 4 (PM, 29/12/2026, sau báo cáo của Tester)
- Nút đăng nhập ở cỡ lớn nhất: `Capsule` đổi thành góc bo 34 như các nút khác. PM xem trên gd3fix-tmp: Google và Email nằm gọn trong nút. Cùng kiểu sửa cho "Chia sẻ mã" và nút chọn ở bước chụp thuốc (chưa xem ở cỡ lớn nhất).
- Ô ảnh giữ chỗ cạnh tên thuốc: chỉ còn biểu tượng, bỏ chữ bị cụt (tên đầy đủ có ngay bên cạnh).
- Sau sửa: 181/181 test lõi qua, Debug và Release build được. Tester chưa kiểm lại hai chỗ này.

# Test report GĐ4..GĐ7 vòng 3 (bằng chứng còn thiếu)
Máy tạm `test-plus3-tmp` (iPhone 17, iOS 27.2, đã xoá), bản chép mới từ cây chính (đổi cổng sang 8090, thêm target UIT), XCUITest + StoreKitTest, backend DB `medicine_test_plus3` (đã tắt). `cargo test` 53 + 1 qua; `swift test` 181/181. Chữ đầy đủ của từng màn (`out/*.txt`), ảnh (`shots/`, `out/134.png`), kịch bản: `/private/tmp/claude-501/s/729667749534/scratchpad/test-plus3/`.

| Mã AC | Đạt/Không đạt/Chưa kiểm | Bước tái hiện / ghi chú (chữ trong "" là nguyên văn trên màn) |
|---|---|---|
| AC-91 | Đạt | Cài đặt: "Chưa đăng nhập", nút "Đăng nhập"; không có "Đăng xuất", "Đăng nhập lại", "Đồng bộ ngay", dòng đồng bộ. Sheet: "Đăng nhập bằng Apple", "Đăng nhập bằng Google", "Đăng nhập bằng Email", "Quay lại". "Quay lại" và vuốt đóng: chữ màn Cài đặt y nguyên, tab Hôm nay y nguyên |
| AC-93 | Đạt | Hộp "Xoá tài khoản?": "Tài khoản, dữ liệu đã đồng bộ trên máy chủ và mọi liên kết người thân sẽ bị xoá vĩnh viễn. Thuốc, lịch sử và báo thức trên máy này vẫn còn. Gói Medicine Plus không tự huỷ, hãy huỷ ở Quản lý gói." Nút "Giữ lại", "Xoá tài khoản". "Giữ lại": Cài đặt không đổi (bỏ dòng giờ đồng bộ), log backend không có DELETE |
| AC-94 | Đạt | Test `delete_account_removes_everything_and_only_that_account` (không token 401; mọi bảng của tài khoản còn 0; OTP chờ bị vô hiệu; token cũ 401; tài khoản khác nguyên; đăng nhập lại ra id mới, kho trống) và `rate_limits_survive_account_deletion` (bộ đếm giới hạn): ok |
| AC-97 (5xx, cổng đóng) | Đạt | Server giả trên 8090 trả 500 (nhận đúng DELETE /v1/me) và cổng đóng hẳn (connection refused): cả hai hiện "Chưa xoá được tài khoản. Hãy kiểm tra kết nối rồi thử lại.", vẫn "Đã đăng nhập", còn "Đăng xuất"; thuốc còn nguyên. 401 đã đạt vòng trước; không thử chế độ máy bay |
| AC-99 | Đạt | `WidgetTests.partialBeatsSnoozeAndSkip`: "Mới uống một phần" khi thường, đang hoãn, cữ bỏ qua: ok |
| AC-101 | Đạt (bằng test) | `midnightDropsYesterdaysTaken`, `followsTheDayWithoutOpeningTheApp`, `timelineHasEveryChange` (có mốc giờ cữ, hết hoãn, nửa đêm): ok. Chưa ngồi xem widget thật đổi qua nửa đêm |
| AC-108 | Đạt | Màn đồng ý: "Người được mời xem được tên thuốc, số viên còn, giờ uống, cữ bỏ qua, cữ chưa ghi uống của hôm nay và 7 ngày." / "Họ không sửa được gì." / "Bạn gỡ liên kết được bất cứ lúc nào." / "Đồng ý, tạo mã" / "Không". "Không": không có POST /v1/invites; "Đồng ý" mới có mã. Chưa đăng nhập: "Hãy đăng nhập để dùng mục Người thân." + "Đăng nhập", không có nút mời hay mã |
| AC-111 ("Ai đang xem") | Đạt | "Tài khoản Email" + "Liên kết ngày 29/12/2026" (người xem đăng nhập email qua API + Mailpit) và "Tài khoản Apple ····lus3" + "Liên kết ngày 29/12/2026" (người xem dùng app) |
| AC-113 | Đạt | `viewer_reads_only_needed_data_and_cannot_touch_it`: ok; khẳng định lần uống 9 và 40 ngày, cữ bỏ qua 20 ngày, thuốc của đợt đóng 30 ngày không có trong phản hồi (chỉ còn tổng viên đã uống). Test không có bản ghi hoãn cũ để khẳng định riêng việc lọc hoãn |
| AC-114 (múi giờ) | Đạt | `RelativesTests.relativeUsesOwnerTimeZoneAroundMidnight`: ok, cả khi chạy với TZ=America/New_York |
| AC-116 | Đạt | Dump toàn bộ màn người thân (hôm nay + 6 ngày trước, gồm phần phải cuộn): không có "Bỏ lỡ" hay "Quên"; cữ chưa ghi ghi "Chưa ghi uống (tính đến HH:mm)". Đính chính dòng AC-114 vòng 2: "Bỏ lỡ" là chữ ở Lịch sử MÁY MẸ, "Chưa ghi uống" là chữ ở MÀN NGƯỜI THÂN |
| AC-117 | Đạt | Backend dừng, bấm "Tải lại": "Chưa tải được. Hãy kiểm tra kết nối rồi thử lại.", chỉ còn nút "Tải lại", không có cữ nào |
| AC-121 | Đạt | "Gói tự gia hạn đến khi bạn huỷ."; màn không đổi sau 8 giây (không đếm ngược); "Mua gói tháng: 49.000 ₫ mỗi tháng" và "Mua gói năm: 399.000 ₫ mỗi năm, Dùng thử 7 ngày, sau đó..." cùng kiểu nút phụ, không gói nào chọn sẵn, không có giao dịch nào; "Đóng" về thẳng Cài đặt, không hộp hỏi. Mở URL: đạt cơ chế ở vòng 2, URL thật chờ Q-34 |
| AC-126 | Đạt | PDF 90 ngày (PDFKit, 4 trang): "Từ ngày 1/10/2026 đến ngày 29/12/2026"; "Tạo lúc 15:00, 29/12/2026"; thuốc đang uống và số viên mỗi cữ đúng dữ liệu; 90 dòng ngày x cữ có giờ uống, "Uống một phần", "Bỏ qua", "Quên", "Trùng 08:05, 14:58", "-", khớp Lịch sử trong app 14 ngày; "Đúng cữ: 9/53 (17%)" khớp đếm lại từ bảng; mỗi trang có "Chỉ ghi lại việc uống thuốc, không phải lời khuyên y tế.", đủ dấu, không cắt. Để PM biết: cữ hôm nay đã tới giờ chưa đóng ghi "Chưa ghi", chữ này không nằm trong danh sách ở AC-106 |
| AC-132 (màn người thân) | Đạt | Máy mẹ (app) thêm Trưa, Tối cho thuốc chỉ có Sáng từ 10 ngày trước, chọn "Từ hôm nay", đồng bộ. Màn người thân: 6 ngày trước chỉ có "Sáng" (ngày 27 không ghi: "Chưa ghi uống"), không có Trưa/Tối; hôm nay thêm "Tối · 18:30, Cữ tới 18:30", Trưa đã qua giờ thì không hiện |
| AC-134 (Plus, Người thân, mời/đồng ý, mã, nhập mã, màn xem) | Đạt | Mỗi màn tối đa một nút tô đặc màu nhấn (Plus, màn xem: không có); nút phụ có viền. Kiểm ở cỡ chữ thường, ảnh `out/134.png` |

PASS

# Bổ sung AC-127 lúc chuông reo (PM, 29/12/2026)
- Bằng chứng chạy thật: ở "cỡ chữ lớn nhất vòng 4", báo thức thật reo 14:45 và 14:50 trên gd3fix-tmp (chưa mua Plus), chạm báo thức thì mở màn uống, không ghi nhận màn Plus nào.
- Đọc code: `PlusSheet` chỉ mở ở `SettingsView.swift:123`, `RelativesView.swift:88`, `ReportSheet.swift:40`, cả ba nằm trong hành động của nút người dùng bấm; không có chỗ nào mở theo trạng thái Plus hay báo thức.
- Chưa chạy: chuông reo đúng lúc Plus vừa hết hạn (máy có StoreKitTest từ chối quyền báo thức), cần iPhone thật.

# KẾT LUẬN NGHIỆM THU GĐ4..GĐ7 (lần 3)

Căn cứ: kết quả lần 2 và bằng chứng mới (vòng 3 test-plus3, vòng 4 cỡ chữ lớn nhất, sửa hai lỗi nhỏ, đo lại AC-133, bổ sung AC-127), Q-42 (nút phụ là SecondaryButton có viền; LinkButton là nút chữ, không cần viền) và Q-43 (cữ hôm nay đã tới giờ chưa đóng ghi "Chưa ghi" trong PDF). Mục do PM tự ghi: AC-133 (PM chạy test và đo), AC-127 (PM đọc code và quan sát báo thức), AC-138 (PM sửa, Tester kiểm lại vòng 4). Các AC không ghi lại ở đây giữ kết quả lần 2.

| Mã AC | Kết luận | Ghi chú (thay đổi so với lần 2 hoặc phần còn lại) |
|-------|----------|----------------------------------------------------|
| AC-89 | Đạt trên máy ảo | Còn: máy bay thật |
| AC-90 | Đạt trên máy ảo | Còn: nút "Đã uống"/"Hoãn" trên báo thức (Q-41) |
| AC-91 | Đạt | Vòng 3: khối Cài đặt, sheet ba cách, "Quay lại", vuốt đóng |
| AC-92 | Đạt | |
| AC-93 | Đạt | Vòng 3: đủ chữ hộp (kể cả câu GĐ6), "Giữ lại" không đổi |
| AC-94 | Đạt | Vòng 3: test đơn vị phủ xoá, token, tài khoản khác, đăng nhập lại kho trống, bộ đếm |
| AC-95 | Đạt | |
| AC-96 | Đạt | |
| AC-97 | Đạt | Vòng 3: 5xx và cổng đóng đều đúng chữ, vẫn đăng nhập; 401 đạt vòng trước |
| AC-98 | Đạt trên máy ảo | Còn: widget màn hình khoá |
| AC-99 | Đạt | Vòng 3: test partialBeatsSnoozeAndSkip (đang hoãn, cữ bỏ qua) |
| AC-100 | Đạt trên máy ảo | Còn: nút "Đã uống"/"Hoãn" trên banner (Q-41) |
| AC-101 | Chưa kiểm | Mới có unit test; chưa quan sát widget đổi qua nửa đêm. Máy ảo làm được (đặt giờ hệ thống gần 00:00, chờ, xem widget), chưa ai làm |
| AC-102 | Đạt trên máy ảo | Còn: chạm widget màn hình khoá |
| AC-103 | Đạt trên máy ảo | Còn: widget màn hình khoá |
| AC-104 | Đạt | |
| AC-105 | Đạt trên máy ảo | Còn: tạo PDF lúc máy bay thật |
| AC-106 | Đạt | Theo Q-43: vòng 3 PDF 90 ngày ghi "Chưa ghi" cho cữ hôm nay đã tới giờ, không "Quên", "-" cho cữ chưa tới giờ. Cùng bộ sinh PDF với 7/30 ngày |
| AC-107 | Đạt | |
| AC-108 | Đạt | Vòng 3: nội dung màn đồng ý, "Không" không tạo mã, chưa đăng nhập yêu cầu đăng nhập |
| AC-109 | Đạt | |
| AC-110 | Đạt | |
| AC-111 | Đạt | Vòng 3: "Tài khoản Email", "Liên kết ngày 29/12/2026", Apple che bớt |
| AC-112 | Đạt | |
| AC-113 | Đạt | Vòng 3 test: dữ liệu quá 7 ngày và 40 ngày không có trong phản hồi. Chưa có ca hoãn cũ riêng (không chặn) |
| AC-114 | Đạt | Vòng 3 test: múi giờ máy mẹ (kể cả TZ America/New_York) |
| AC-115 | Đạt | |
| AC-116 | Đạt | Vòng 3: dump màn người thân không có "Bỏ lỡ" hay "Quên". "Bỏ lỡ" ở lần 2 là chữ Lịch sử máy mẹ, không thuộc AC-116 |
| AC-117 | Đạt | Vòng 3: đúng chữ "Chưa tải được. Hãy kiểm tra kết nối rồi thử lại." |
| AC-118 | Đạt | |
| AC-119 | Đạt trên máy ảo | Còn: báo thức của máy người xem (AlarmKit trên máy ảo bị từ chối) |
| AC-120 | Đạt | |
| AC-121 | Đạt trên máy ảo | Vòng 3: đủ chữ, "tự gia hạn đến khi huỷ", không đếm ngược, không chọn sẵn, không hộp giữ chân. Còn: URL Điều khoản/Quyền riêng tư thật (Q-34, cấu hình) |
| AC-122 | Đạt trên máy ảo | Còn: Ask to Buy trên Sandbox của Apple (điều tra 29/12: không phải lỗi app) |
| AC-123 | Chưa kiểm | Lý do "StoreKitTest tự mở Plus trước khi bấm Khôi phục" chưa đủ để coi là không làm được: có thể xoá giao dịch trong test session rồi bấm Khôi phục, chưa thử |
| AC-124 | Đạt | |
| AC-125 | Đạt | |
| AC-126 | Đạt | Vòng 3: PDF 90 ngày 4 trang, tiêu đề, bảng, dòng miễn trừ, "Đúng cữ: 9/53 (17%)" khớp đếm lại |
| AC-127 | Đạt trên máy ảo | PM: báo thức thật reo 14:45 và 14:50, chạm mở màn uống, không có Plus; code: PlusSheet chỉ mở theo nút người dùng. Còn: báo thức reo đúng lúc Plus vừa hết hạn (StoreKitTest và báo thức không chạy chung một bản; cần iPhone thật) |
| AC-128 | Chưa kiểm | "Không cắt được mạng thật" chưa có lý do kỹ thuật: máy ảo dùng mạng của Mac, có thể tắt mạng Mac khi đang có quyền. Mô phỏng lỗi StoreKit không thay được |
| AC-129 | Đạt trên máy ảo | Còn: chế độ máy bay thật |
| AC-130 | Đạt | |
| AC-131 | Đạt | |
| AC-132 | Đạt | Vòng 3: màn người thân không hiện Trưa/Tối trước ngày sửa; cữ mới hôm nay theo lịch mới |
| AC-133 | Đạt | PM chạy 181/181 và đo lại (accent 7,10 trên field, mọi cặp chữ 7 trở lên, outline 3 trở lên). Nguồn là PM, không phải Tester; các màu không đổi khớp số đo độc lập trước sửa |
| AC-134 | Đạt | Q-42: nút phụ là SecondaryButton có viền, LinkButton không cần viền. Vòng 3 kiểm Plus, mời, mã, người thân và 5 màn. Còn chưa ghi: Cài đặt khi đã đăng nhập (rủi ro thấp, không có nút tô đặc theo thiết kế) |
| AC-135 | Đạt | |
| AC-136 | Đạt | |
| AC-137 | Đạt | |
| AC-138 | Đạt | Vòng 4 (AXXXL): Hôm nay bảng cữ không gãy, màn uống đúng. Lỗi nút Google và ô ảnh không thuộc phạm vi AC-138; PM đã sửa, Tester chưa kiểm lại |

Tổng: Đạt 35 · Đạt trên máy ảo 12 · Chưa kiểm 3 (AC-101, AC-123, AC-128) · Không đạt 0.

Kết luận: TỪ CHỐI (35/50 AC đạt; 12 AC đạt trên máy ảo, còn phần thiết bị; 3 AC chưa kiểm)

Điều kiện để chuyển sang Chấp nhận có điều kiện:
1. Trên máy ảo: quan sát widget đổi qua nửa đêm (AC-101); thử Khôi phục khi quyền chưa có (AC-123); cắt mạng Mac khi đang có Plus rồi kiểm (AC-128). Nếu một ca thật sự không làm được trên máy ảo, ghi lý do kỹ thuật cụ thể, PM quyết.
2. Sau đó chấp nhận có điều kiện, các phần thiết bị còn lại trước phát hành: nút báo thức (AC-90, 100, và 27 ngoài 50), báo thức máy người xem và lúc Plus hết hạn (AC-119, 127), widget màn khoá (AC-98, 102, 103), máy bay (AC-89, 105, 129), Sandbox Ask to Buy (AC-122), URL thật Q-34 (AC-121).
3. requirements.md không được sửa trong lần này: không có [x].

# Sau nghiệm thu lần 3 (PM, 29/12/2026)
- AC-123, AC-128: xem Q-44, chuyển phần còn thiếu sang iPhone thật với Sandbox.
- AC-101: widget cỡ nhỏ và vừa đã nằm trên màn hình chính gd3fix-tmp, Sáng và Trưa 29/12 đều "Đã uống", app đã tắt. Hẹn chụp lúc 00:02 ngày 30/12. Chưa có kết quả.
- Sửa thêm khi chụp ảnh: thẻ thuốc sắp hết ghi "Còn 1 viên, đủ khoảng 2 ngày" sau khi đã uống cữ hôm nay (số ngày tính cả hôm nay). Đổi thành "Còn 1 viên, đủ đến ngày 30 tháng 12", đã xem trên máy ảo. Hôm nay và màn người thân vẫn ghi "chỉ còn đủ N ngày" theo cách đếm cũ.
- 181/181 test lõi qua, Debug và Release build được.

# Sau review PR 1 (PM, 29/12/2026)
Lỗi tìm thấy khi review, đã sửa, có test tái hiện trước khi sửa trừ chỗ ghi khác:
- Uống Trưa rồi mở lại Sáng bị quên: trước không cảnh báo "Mới uống lúc" vì chỉ xét cữ trước; nay xét mọi cữ khác, nút trên màn khoá cũng theo.
- Khoảng cách tối thiểu 1 giờ không bao giờ cảnh báo. Nay dung sai 60 phút chỉ trừ vào khoảng giữa hai giờ cữ, không trừ vào số giờ người dùng chọn.
- Viên cuối: bỏ lỡ một cữ thì cữ sau không có báo thức. Nay mọi cữ mà viên đó có thể dồn sang đều được đặt.
- Không mở app quá 3 ngày thì hết báo thức. Nay có thông báo "Mở app để được nhắc tiếp" mỗi ngày trong 7 ngày kế tiếp, sau đó vẫn im.
- Đổi giờ cữ làm mất liều đã uống của đợt cũ khỏi Lịch sử.
- Bấm nhầm rồi hoàn tác làm mất lần hoãn; lưu hỏng không báo gì. Đã sửa, chưa có test tự động, chưa bấm thử trên giao diện.
- Đồng bộ và máy chủ: xem commit f75eb0a.

Kiểm:
- 188 test lõi, 56 test backend qua; Debug và Release build được; bản Release không chứa chuỗi của phần dữ liệu mẫu và đăng nhập thử.
- Cài đè bản 2d50cfa bằng bản mới trên máy ảo tạm iOS 26.5: còn đủ 7 thuốc, 27 lần uống. Bản c27ec79 cũng còn đủ (iOS tự chép kho sang App Group), nên lỗi mất dữ liệu mà review nêu không tái hiện; vẫn cố định vị trí kho để không phụ thuộc việc tự chép. Chưa kiểm báo thức sau khi cài đè.
- Đồng bộ thật với backend ở máy: máy 1 đẩy lên, gỡ app, cài lại, kéo về đủ 5 nhóm, 7 thuốc, 27 lần uống.

# AC-101: widget qua nửa đêm (PM, 30/12/2026)
- Máy ảo gd3fix-tmp (iOS 26.5), app tắt từ 15:03 ngày 29/12. Ảnh chụp lúc 00:14 ngày 30/12 (hẹn 00:02 nhưng lệnh chạy trễ).
- Trước: Sáng "Đã uống lúc 08:05", Trưa "Đã uống lúc 15:01", Tối "Cữ tới 18:30". Sau: cả ba cữ là "Cữ tới" (08:00, 14:45, 18:30); widget nhỏ chuyển sang Sáng 08:00. Không còn "Đã uống" của hôm trước.
- Kết quả: đạt trên máy ảo, với bản cài trước các sửa lỗi sau review PR 1 (phần widget không đổi). Chưa biết widget đổi đúng lúc 00:00 hay trễ vài phút. Chờ PO chấm lại.

# Nâng cấp đếm viên: nhân số vỉ, chạm để sửa (PM, 31/12/2026)
- 197 test lõi qua (thêm 9 test cho `PillStrip` và cách gộp kết quả); Debug và Release build được.
- Máy ảo gd3fix-tmp (iOS 26.5), màn "Mua thêm thuốc": ảnh 13 viên nang đánh dấu đủ 13, ảnh 8 viên trắng đủ 8. Chạm ô trống thành 14, chạm khung còn 13. 2 vỉ thành 26. Gói 7 viên, 2 gói thành 14. "Chụp lại", nhập tay và cỡ chữ lớn nhất hiển thị đúng.
- Lỗi thấy khi thử, đã sửa: "Chụp lại" còn giữ công tắc gói 7 viên nên ảnh sau bị tính 7 viên. Khung tròn đè lên viên bên cạnh, đổi thành khung ôm viên.
- Nút lưu (31/12/2026, cùng máy ảo, đọc lại từ dữ liệu và sau khi mở lại app): "Cộng vào" 13 × 2 đưa Canxi D3 từ 3 lên 29 viên, còn 27, đủ đến 26/1, hết cảnh báo sắp hết. "Lưu thuốc" 8 × 3 lưu 24 viên, cữ tối 1 viên, kèm ảnh. Các thuốc khác không đổi.
- Giới hạn thấy khi thử: ảnh không phải thuốc (thác nước) vẫn bị đếm ra 14 "viên", không hiện "Không đếm được". Máy ảo không chạy Vision nên chưa biết iPhone thật có vậy không.
- Chưa kiểm: camera và Vision tách vật trên iPhone thật; dòng "Không đếm được" trên giao diện; chụp nhiều vỉ khác nhau (camera máy ảo không chụp được). Báo thức sau khi lưu chưa đối chiếu. Độ chính xác với ảnh thật ngoài 2 ảnh mẫu.

# Đọc quy cách trên vỏ hộp thuốc (PM, 31/12/2026)
- 207 test lõi qua (thêm 10 test cho `PackLabel`, `TextLine` và `PillStrip`); Debug và Release build được.
- Vision trên máy Mac, ảnh hộp tự vẽ: đọc đúng khi nghiêng 5-7 độ, xoay 90/180/270 độ, và khi hộp chiếm khoảng 30% khung hình. Chữ cao dưới khoảng 12 điểm ảnh thì không đọc được.
- Máy ảo gd3fix-tmp (iOS 26.5), màn "Mua thêm thuốc": "Hộp 3 vỉ x 10 viên" ra 30, 2 hộp ra 60; "Chai 100 viên" ra 100 và hỏi theo chai; dưới 2 giây mỗi ảnh. "Không phải, đếm viên trong ảnh" hiện "Không đếm được", nút "Cộng vào" khoá. Hai ảnh vỉ cũ vẫn 13 và 8 viên. Không lưu gì vào dữ liệu demo.
- Lỗi thấy khi thử, đã sửa: chữ in trên hộp bị đếm thành viên ("VITAMIN C 1000" ra 12). Câu hướng dẫn bảo bấm trừ khi có nhiều hộp sẽ trừ ở mọi hộp, đổi thành chụp riêng hộp uống dở.
- Chưa kiểm: hộp thuốc thật (chữ dập nổi, giấy bóng loá, phông lạ) và camera iPhone thật; thời gian đọc lần đầu trên iPhone (lần đầu trên Mac mất khoảng 26 giây để nạp mô hình); cỡ chữ lớn nhất ở màn vỏ hộp; bấm lưu với số đọc từ hộp.

# Widget kiểu khối lớn (PM, 31/12/2026)
- 207 test lõi qua (chỉ đổi phần hiển thị, không đổi dữ liệu và chữ trạng thái); Debug và Release build được.
- App thử ngoài dự án dùng đúng `MedicineWidget.swift`, vẽ 11 tới 12 trạng thái ở cỡ nhỏ và vừa: khung nhỏ nhất (148 pt) với chữ thường và `xxxLarge`, khung 170 pt, chế độ nhuộm màu. Không trạng thái nào bị cắt chữ, kể cả khi có cảnh báo trùng.
- Lỗi thấy khi vẽ thử, đã sửa: chữ lớn làm trạng thái bị cắt thành "Chưa u…"; đủ ba cữ thì cảnh báo trùng bị đẩy khỏi khung.
- Máy ảo gd3fix-tmp (iOS 26.5): hai widget trên màn hình chính hiện đúng; ghi cữ sáng thì khối đổi từ xanh đậm "Chưa uống" sang "Trưa, Cữ tới 14:45" và hàng Sáng ghi "Đã uống lúc 12:54".
- Chưa kiểm: iPhone thật; màn hình khoá (đổi cách viết code, giữ bố cục); chế độ nhuộm màu và StandBy do hệ thống vẽ; VoiceOver.

# Widget: cỡ lớn, chạm mở màn uống, dòng màn hình khoá (PM, 31/12/2026)
- 209 test lõi qua (thêm 2 test: chữ của dòng màn hình khoá, chỉ cữ tới giờ mới mở màn uống); Debug và Release build được.
- App thử ngoài dự án: cỡ lớn vẽ 12 trạng thái ở khung iPhone nhỏ nhất (chữ thường và `xxxLarge`) và khung iPhone 17, không bị cắt chữ; cỡ nhỏ và vừa không đổi.
- Máy ảo gd3fix-tmp (iOS 26.5): chạm widget khi cữ sáng chưa uống mở thẳng màn uống, cả khi app tắt hẳn (cỡ nhỏ) và chạy nền (cỡ vừa). "Đóng, chưa ghi gì" không ghi, hoãn hay bỏ qua. Mở bằng "Uống ngay" thì không có nút này. Ghi xong rồi chạm lại chỉ mở app. Ở cỡ chữ lớn nhất ba nút vẫn đủ chỗ, phần trên cuộn được.
- Lỗi thấy khi thử, đã sửa: ở lần nhắc cuối, màn uống chỉ có "Đã uống" và "Bỏ qua cữ này", nên chạm nhầm widget là không có đường lui.
- Cỡ lớn hiện đúng trong thư viện tiện ích của iOS. Đổi widget cỡ vừa đang có sang cỡ lớn trên màn hình chính thì hai lần đều không đổi, chưa rõ do máy ảo, do trang hết chỗ hay do widget.
- Chưa kiểm: iPhone thật; cỡ lớn đặt trên màn hình chính; dòng cạnh ngày giờ trên màn hình khoá; VoiceOver.
- Ghép với `main` (DoseOnce, tiếng Anh, nhiều người, 02/01/2027): 326 test lõi qua, Debug và Release build được. Máy ảo: cỡ nhỏ và vừa hiện đúng, vừa khung ở cả hai thứ tiếng; chạm widget khi cữ sáng chưa uống mở màn uống tiếng Anh, "Close without recording" không ghi gì. Chưa xem cỡ lớn bằng tiếng Anh.

# GĐ8: Sổ sức khoẻ và lịch uống không phải mỗi ngày (31/12/2026)
- 241 test lõi, 56 test API và 2 test đơn vị backend qua; Debug và Release build được; bản Release không chứa chuỗi của dữ liệu mẫu và đăng nhập thử. Máy ảo gd3fix-tmp (iOS 26.5).
- Cài đè lên kho dữ liệu cũ: còn đủ 8 thuốc, 30 lần uống, 6 đợt, 15 bản ghi sức khoẻ.
- Chống uống trùng: sau khi ghi Hapacol lúc 21:44, Panadol ở cữ tối tự bỏ chọn dù đã tắt giãn cách; xác nhận cữ thì chỉ lưu Omeprazol và Metformin.
- Sổ sức khoẻ: huyết áp 185/125, đường huyết 3,5 và 18 mmol/L hiện hướng dẫn kèm "Gọi 115". Gõ 25 thì app hỏi đơn vị và không lưu khi chưa chọn.
- Thẻ khẩn cấp: mã QR giải ra đúng nội dung. Tái khám: thông báo đã nằm trong hàng đợi của máy. Cảnh báo dị ứng Penicillin hiện khi thêm thuốc. Báo cáo PDF có phần sổ sức khoẻ.
- Đồng bộ với backend ở máy: 68 bản ghi lên đủ. Giả lập máy thứ hai đồng bộ lần đầu bằng cách xoá dấu đồng bộ và đổi thẻ trên máy chủ: thẻ gộp đủ hai mục dị ứng và hai người liên hệ, số bản ghi không tăng.
- Lỗi do soát độc lập tìm ra, đã sửa: khoảng cách trên 24 giờ bị bỏ qua ở thuốc khi cần; cữ hằng ngày không xét mức tối đa của thuốc khi cần; máy dùng lịch Phật giáo sai ngày; mmol/L bị hiểu là mg/dL; xoá rồi thêm lại thuốc hằng tuần làm mất cảnh báo; đồng bộ lần đầu đè thẻ khẩn cấp; loại bản ghi lạ làm hỏng cả lần kéo về.
- Lỗi thấy khi thử, đã sửa: biểu đồ chỉ có vài lần đo trong một ngày hiện nhãn ngày lặp lại; đường huyết rất cao chưa có hướng dẫn; chạm mép ô nhập thì chữ vào ô khác.
- Chưa kiểm: hai máy thật cùng lúc; Siri; nghe giọng đọc; báo thức reo thật và giới hạn số báo thức của AlarmKit; màn khi người dùng tắt thông báo; cảnh báo dị ứng khi dùng lại nhóm thuốc. Câu chữ y tế chưa có bác sĩ hoặc dược sĩ đọc lại.

# GĐ8, đợt 2 đến 4: trùng hoạt chất, dị ứng, hạn dùng, hết thuốc, tờ lịch in (01/01/2027)
- 270 test lõi, 56 test API và 2 test đơn vị backend qua; Debug và Release build được; bản Release không chứa chuỗi của dữ liệu mẫu và đăng nhập thử. Máy ảo gd3fix-tmp (iOS 26.5).
- Cảnh báo: Mobic với Voltaren, Curam với dị ứng Penicillin hiện ở Hôm nay. Thuốc khi cần quá hạn không ghi "Uống được".
- Hạn dùng: ghi, sửa, bỏ hạn được; màn chi tiết thuốc hiện "Còn 20 ngày là hết hạn"; thông báo hạn dùng có trong hàng chờ của iOS.
- Hết thuốc: thông báo "Đã hết thuốc, app dừng nhắc" có trong hàng chờ, mua thêm thì gỡ. "Bỏ qua" rồi vẫn mua thêm được từ Lịch sử, Nhóm đã dùng; đợt mở lại và ngày trống được ghi vào lịch sử liều.
- Giả lập hai máy bằng cách sửa kho dữ liệu demo: đợt đã tự đóng, số viên tăng thì tự mở lại; không tăng thì vẫn đóng; đã "Bỏ qua" thì không tự mở.
- "Dùng lại" Amlodipin 5 ngày: cần 5 viên, giữ "Sáng 1 viên".
- Tờ lịch in: PDF một trang A4, ghi "CHỈ Thứ Bảy hằng tuần" cho thuốc hằng tuần; đóng bảng chia sẻ thì tệp tạm bị xoá.
- Lỗi thấy khi thử, đã sửa: ghi hạn dùng đè mất thuốc khi cần; năm hiện "2.026"; mua thêm lúc nửa đêm bị hiểu là "lịch mới chờ từ ngày mai".
- Lỗi do soát độc lập tìm ra, đã sửa: hai máy lệch nhau làm đợt đóng dù còn thuốc; hết viên không báo ra ngoài app; dị ứng viết kèm dấu câu hoặc tên ngắn không khớp; cùng hãng hoặc cùng gốc muối bị báo dị ứng nhầm; hai hàm lượng xen kẽ bị cảnh báo mỗi cữ; "Dùng lại" ép tối thiểu 2 liều mỗi ngày; ngày hết thuốc bị tính là quên; hai số đo cùng nguy hiểm chỉ hiện một lời khuyên.
- Chưa sửa: nếu iPhone nhận ít hơn 45 báo thức thì lời nhắc "Mở app" vẫn tính như đặt đủ (đã ghi `ponytail:`).
- Chưa kiểm: hai máy thật cùng đồng bộ; số đo nguy hiểm lấy từ Apple Health sau lần sửa này; câu trả lời của Siri; cỡ chữ lớn nhất ở các thẻ mới; in ra giấy thật. Câu chữ y tế chưa có bác sĩ hoặc dược sĩ đọc lại.

# GĐ8, đợt 5: tạm ngưng thuốc tới ngày hẹn (01/01/2027)
- 275 test lõi qua (thêm 5 test cho tạm ngưng); Debug và Release build được.
- Máy ảo gd3fix-tmp: tạm ngưng Canxi D3 3 ngày thì Hôm nay ghi "đang tạm ngưng, uống lại từ Thứ Hai, 4 tháng 1", nhóm không tự đóng. "Uống lại từ bây giờ" trả lịch về như cũ. Thẻ tạm ngưng ở cỡ chữ lớn nhất không bị cắt.
- Lỗi thấy khi thử, đã sửa: tờ chọn ngày ghi "từ sáng" cho cả thuốc uống trưa.
- Chưa kiểm: qua ngày hẹn thật xem chuông reo lại (mới kiểm bằng test); máy người thân và bản đồng bộ khi thuốc đang tạm ngưng.

# GĐ8, đợt 6: soi lỗi tạm ngưng, sao lưu ra file (01/01/2027)
- 285 test lõi qua (thêm 10 test); Debug và Release build được; bản Release không có mã thử.
- Soi lỗi độc lập phần tạm ngưng và tờ lịch in ra 13 điểm. Đã sửa 10, gồm hai lỗi nặng: uống lại trong ngày có thể nhắc thêm liều; huỷ ngưng không sang máy thứ hai nên máy đó im tới 30 ngày. Còn 3 điểm là giới hạn đã ghi: đổi múi giờ (Q-51), thuốc hằng tuần ngưng gần 30 ngày chỉ có thông báo "Mở app", máy ngoại tuyến sửa sau thì bản sau thắng.
- Máy ảo gd3fix-tmp: lưu file (7 nhóm, 9 thuốc, 39 lần uống, 17 bản ghi sức khoẻ), khôi phục vào máy trống, so từng trường thì khớp. Máy đang có thuốc thì bị từ chối.
- Với máy chủ chạy tại máy: trên tài khoản giảm Metformin còn 1 cữ, hoàn tác một liều, bỏ Vitamin C, đổi giờ sáng 7:00; khôi phục file cũ rồi đăng nhập thì cả bốn đều đúng như AC-169.
- Lỗi thấy khi thử, đã sửa: hai câu nhắc sau khi khôi phục bị thanh tab che.
- Chưa kiểm: gửi file qua Zalo hay AirDrop giữa hai iPhone thật; file có nhiều ảnh lớn; hai máy thật cùng đồng bộ việc huỷ tạm ngưng.

# GĐ8, đợt 7: soi lỗi sao lưu, thuốc của ai (01/01/2027)
- 295 test lõi qua (thêm 10 test); Debug và Release build được; bản Release không có mã thử.
- Soi lỗi độc lập phần sao lưu và đồng bộ đầu ra 9 điểm, đã sửa cả 9. Ba lỗi nặng: sửa thuốc trong lúc đồng bộ đầu làm file cũ đè tài khoản; đẩy xong mà kéo lỗi thì mất các sửa sau đó; khôi phục, dùng vài tuần rồi mới đăng nhập thì mất hết sửa đổi và thuốc đã xoá sống lại. Cách mới: gộp ba bên theo từng trường (`Sync.rebase`).
- Với máy chủ chạy tại máy: tài khoản có Metformin trưa 2 viên; khôi phục file ghi 1 viên, sửa số viên còn lại thành 77, xoá Canxi D3, rồi đăng nhập. Kết quả 2 viên, còn 77, Canxi D3 không về lại; lần đồng bộ sau vẫn vậy. Tắt máy chủ ở lần đầu rồi mở lại: cùng kết quả. Tài khoản trống: đẩy lên đủ, không mất gì.
- Máy ảo gd3fix-tmp, cữ trưa có thuốc của tôi và Ba Lan: màn uống hỏi "Ai uống thuốc?"; ghi cho tôi thì chỉ Metformin được lưu, chuông reo lại sau 5 phút cho Ba Lan; "Bấm nhầm" xoá liều và trả giờ nhắc cũ. Tờ lịch in và báo cáo 7 ngày của Ba Lan chỉ có Canxi D3, tiêu đề có tên.
- Chạy thẳng hành động "Đã uống" của chuông khi cả hai chưa uống: không ghi liều nào, hẹn nhắc lại.
- KHÔNG đạt trên máy ảo: bấm "Mở app" trên chuông không có tác dụng, chuông vẫn reo. Log: `LNPerformActionErrorCodeActionNotFound`, kèm "Unable to get teamId". Nút "Hoãn" có từ trước hỏng y hệt, Debug và Release như nhau, nên nhiều khả năng do bản máy ảo không có Team ID. TC-541 phải thử trên iPhone thật trước khi phát hành. Trượt để dừng rồi mở app thì vẫn uống được như thường.
- Màn "Ai uống thuốc?" ở cỡ chữ lớn nhất: không bị cắt, cả hai nút bấm được.
- Lỗi thấy khi thử, đã sửa: ô hỏi "In lịch của ai?" hiện trên đầu màn, xa nút bấm; câu hai dòng ở màn uống bị lệch trái khi chữ lớn nhất.
- Chưa kiểm: nút trên chuông ở iPhone thật; file bị sửa tay trên app (mới kiểm bằng test lõi); hai máy thật cùng đồng bộ tên người.

# GĐ8, đợt 8: sổ sức khoẻ của từng người, tên thuốc bị méo (01/01/2027)
- 303 test lõi qua (thêm 8 test); Debug và Release build được; bản Release không có mã thử.
- Soi lỗi độc lập phần đợt 7 ra 9 điểm. Đã sửa 7: huỷ ghi nhận ở cữ chung xoá luôn liều của người kia; mất mạng ngay sau khi gộp làm thuốc đã xoá sống lại; máy cập nhật app sau không biết tên người rồi xoá tên đó ở máy khác; gộp làm mở lại thuốc bác sĩ đã ngưng; hạn dùng vừa ghi bị bản cũ đè; nút "Đã uống" cũ ở lần reo cuối không hẹn nhắc lại; màn uống tự nhảy sang thuốc của người kia. Không sửa 2 điểm rất hẹp: Q-54, và "Bấm nhầm" khi chưa từng hoãn làm giờ nhắc lệch vài phút.
- TC-549 với máy chủ chạy tại máy, chặn lượt đẩy ngay sau khi gộp: Metformin trưa 2 viên theo tài khoản, số viên 77 theo máy, Canxi D3 xoá lúc ngoại tuyến không về lại và trên server là bản đã xoá.
- Máy ảo gd3fix-tmp: tôi uống Hapacol 11:38 đợi tới 17:38, Ba Lan uống Tylenol 14:28 đợi tới 20:28, không lẫn nhau. Huỷ riêng của Ba Lan ở cữ trưa: Metformin của tôi còn nguyên.
- Gõ thật bằng bàn phím tiếng Việt iOS 26.5: "paracetamol" thành "pẩcetamol", "aspirin" thành "ápirin", "efferalgan" thành "eferalgan", "losartan" thành "loảtan". Dị ứng ghi "Pẩcetamol" vẫn cảnh báo với Tylenol.
- TC-550 mới kiểm bằng test lõi. Chưa kiểm: các mục iPhone thật của đợt 7; máy cập nhật từ bản cũ rồi đọc lại tên người (mới đọc code).
- Báo cáo 7 ngày của Ba Lan trên máy ảo: có 118/76 và Tylenol của Ba Lan, không có số đo nào của chủ máy.

# GĐ8, đợt 9: trễ liều, tên người ở màn người thân (01/01/2027)
- 315 test lõi qua (thêm 12 test); test máy chủ qua (56 test API, 2 test đơn vị); Debug và Release build được; bản Release không có mã thử.
- Soi lỗi độc lập phần đợt 8 ra 10 điểm, đối chiếu mã thì đúng cả 10, đã sửa cả 10 (AC-169, AC-176..179, AC-184..186).
- Máy ảo gd3fix-tmp, cữ trưa trễ 2 giờ 30: Metformin ngày 3 cữ có lời khuyên bỏ liều và không chọn sẵn; Canxi ngày 1 cữ chọn sẵn. Lúc đầu thẻ hai cột quá hẹp cho câu dài, đã đổi sang một cột. Cỡ chữ lớn nhất: phần đã xem không bị cắt.
- TC-558: đổi "Ba Lan" thành "Bà Lan", chọn chuyển cả sổ: thuốc khi cần, lần uống và thẻ dị ứng đều theo tên mới, cảnh báo ghi tên mới. Khi thử thấy bàn phím che nút Lưu, đã ghim nút lên trên bàn phím (cả màn tạo nhóm).
- Màn người thân: xem bằng dữ liệu mẫu trong một bản dựng riêng, mỗi cữ ghi đúng tên từng người. Máy chủ gửi tên người uống mà không lộ tên nhóm: kiểm bằng test API.
- Chưa kiểm trên máy: TC-556 (nút màn hình khoá, cần iPhone thật), TC-559, TC-560, TC-562 (mới đọc code), đường đi trọn từ máy mẹ qua máy chủ tới màn người thân với tên người, bàn phím mở ở bảng đã ghim nút.
- Cần bác sĩ hoặc dược sĩ duyệt quy tắc trễ liều (Q-55).

## Kiểm nốt đợt 9 (tối 01/01/2027)
- 320 test lõi, 56 test API và 2 test đơn vị của máy chủ qua; Debug và Release build được, Release không có mã thử.
- Đạt trên máy ảo: TC-557, TC-558, TC-559, TC-560, TC-562, TC-563, TC-567, TC-568; nút lưu nằm trên bàn phím ở bảng đổi người và màn tạo nhóm; bấm dòng Trưa mở được màn uống; nút "Xem lời dặn".
- Ca TC-560: trạng thái "người kia đã bỏ qua" được ghi thẳng vào kho thử, không bấm từ giao diện.
- Người thân: app máy mẹ đẩy lên máy chủ chạy trên máy này, tài khoản thứ hai nhận lời mời bằng API, màn người thân ghi "Mẹ: Đã uống lúc 22:14" và "Ba Lan: Chưa ghi uống". Phản hồi không có tên nhóm hay sổ sức khoẻ. Dùng bản chép mở sẵn Plus; hai vai chạy lần lượt trên một máy ảo, đổi vai bằng cách sửa kho máy chủ thử.
- Cỡ chữ lớn nhất: đã xem phần đầu Hôm nay, thẻ hết thuốc, dòng Sáng của bảng cữ, tab Sức khoẻ và thuốc khi cần. Lỗi tìm được: biểu tượng trong nút làm tên thuốc ngắt giữa từ, đã sửa.
- Lỗi tự tìm khi thử, đã sửa: màn uống mở sẵn không tính lại lời khuyên (nặng); hộp "Bấm nhầm" không nói xoá thuốc nào; thẻ hết thuốc đẩy nút "Uống ngay" xuống dưới màn; mất mốc lịch sử thì đồng bộ lỗi mãi.
- Soi lỗi độc lập: 7 điểm, đọc mã thấy đúng cả 7, đã sửa cả 7 (AC-182, AC-186, AC-188..190, thẻ cảnh báo trùng tên).
- Chưa kiểm: TC-564 và TC-556 (nút màn hình khoá, cần iPhone thật); TC-561, TC-565, TC-566 mới kiểm bằng test lõi.
- AC-101 (widget qua nửa đêm) đạt trên máy ảo, app không mở lại từ 22:25. Trước: Sáng "Đã uống lúc 08:05", Trưa "Mới uống một phần", Tối "Chưa uống". Ảnh lúc 00:00 và 00:43 ngày 02/01: cả ba cữ là "Cữ tới". Cữ sáng từ 3 lên 4 thuốc vì thứ Bảy là ngày uống Methotrexat.

# GĐ8: tên DoseOnce, tiếng Anh và tiếng Việt (02/01/2027)
- 324 test lõi, 56 test API và 3 test đơn vị của máy chủ qua; Debug và Release build được, Release không có mã thử. Lượt chạy test API đầu hỏng 52 ca vì MongoDB chưa kịp lên, đợi kho sẵn sàng rồi chạy lại thì qua hết.
- Đạt trên máy ảo gd3fix-tmp: TC-569, TC-570, TC-572, TC-575, TC-576. TC-571 đạt bằng test lõi. TC-573: vùng Mỹ hiện 911 và 8:00 AM, vùng Việt Nam giữ 8:00; các vùng khác bằng test lõi.
- Đã xem bằng tiếng Anh: Hôm nay, màn uống, Tủ thuốc, nhóm thuốc, chi tiết và sửa thuốc, thêm thuốc (nhập tay), Sức khoẻ, thuốc khi cần, thẻ khẩn cấp, Lịch sử, báo cáo PDF, Cài đặt, kiểm tra chuông, Người thân, gói Plus, hai cỡ widget, chuông thử.
- Lỗi thấy khi xem, đã sửa: nút "Bỏ qua" thành "Skipped"; chuông đã hẹn giữ chữ cũ sau khi đổi ngôn ngữ; tên file gửi đi còn tiếng Việt; giữ nút cộng chỉ thêm một viên nên lọ 90 viên phải bấm 90 lần.
- TC-574 mới kiểm bằng test đơn vị, chưa gửi email thật.
- Chưa kiểm: màn đăng nhập tiếng Anh, chụp và đọc hộp thuốc tiếng Anh, nút trên màn hình khoá, giọng đọc tiếng Anh, tab và các màn khác ngoài Hôm nay ở cỡ chữ lớn nhất.
- Cần người kiểm: câu y tế tiếng Anh (bác sĩ hoặc dược sĩ), nhãn hiệu "DoseOnce".
- Giới hạn: cân nặng chỉ có kg; nhãn lọ kiểu "100 tablets" chưa đọc được; dữ liệu mẫu là tiếng Việt.
- Đổi English rồi đổi lại Tiếng Việt: chuông cữ tối reo đúng 18:30, chữ "Cữ tối: đến giờ uống thuốc", màn uống tiếng Việt.
