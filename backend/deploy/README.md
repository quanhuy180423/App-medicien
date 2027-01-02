# Đưa backend lên máy chủ thật

Một máy chủ chạy ba thành phần: Caddy (HTTPS), backend, MongoDB. Chỉ cổng 80 và 443 mở ra Internet.

App nhắc thuốc vẫn chạy khi máy chủ này hỏng; chỉ đăng nhập, đồng bộ và người thân theo dõi là dừng.

## Cần có trước
- **Máy chủ Linux** có Docker (kèm Compose), từ 2 GB RAM vì backend được biên dịch ngay trên đó. Mở cổng 80, 443 và SSH.
- **Tên miền**, ví dụ `api.ten-cua-ban.vn`, có bản ghi **A** trỏ về IPv4 của máy chủ.
  - Chưa thêm bản ghi AAAA (IPv6): Docker có thể làm mọi khách IPv6 hiện chung một IP, và cả nhóm sẽ dùng chung giới hạn xin mã.
  - Chưa bật proxy của Cloudflare hay CDN khác phía trước, vì lý do tương tự.
- **Dịch vụ gửi email** có SMTP, và tên miền gửi đã đặt SPF, DKIM theo hướng dẫn của họ. Nên đặt trần số thư mỗi ngày ở dịch vụ đó.
- **Google client ID** loại iOS, nếu muốn đăng nhập Google.

## Lần đầu
```bash
git clone https://github.com/quanhuy180423/App-medicien.git medicine
```
```bash
cd medicine/backend/deploy && cp .env.example .env && chmod 600 .env
```
Điền `.env` (chú thích nằm trong tệp), rồi:
```bash
docker compose up -d --build
```
Kiểm tra, thay bằng tên miền của bạn. Phải thấy `{"status":"ok"}`:
```bash
curl https://api.ten-cua-ban.vn/health
```
**Cất `EMAIL_PEPPER` và `MONGO_PASSWORD` vào trình quản lý mật khẩu ngay lúc này.** Mất `EMAIL_PEPPER` thì mọi tài khoản đăng nhập bằng email không vào lại được, kể cả khi còn bản sao lưu.

## Sao lưu
Thử tay một lần:
```bash
./backup.sh
```
Rồi thêm vào `crontab -e` để chạy lúc 2 giờ sáng (sửa đường dẫn cho đúng):
```
0 2 * * * /home/ban/medicine/backend/deploy/backup.sh >> /home/ban/backup.log 2>&1
```
- Bản sao lưu nằm trong `backups/`, tự xoá sau 14 ngày (đổi bằng biến `KEEP_DAYS`).
- **Máy chủ hỏng ổ đĩa là mất cả bản sao lưu.** Cần chép `backups/` sang nơi khác hằng ngày. Bộ này chưa làm việc đó.
- Tệp chứa dữ liệu sức khoẻ và chưa mã hoá. Mã hoá trước khi gửi lên dịch vụ lưu trữ.
- Tài khoản đã xoá vẫn còn trong bản sao lưu tối đa 14 ngày. Trang quyền riêng tư cần nói điều này.

## Khôi phục
```bash
./restore.sh backups/medicine-20270101T020000Z.gz
```
Script hỏi lại trước khi làm, tự sao lưu dữ liệu hiện tại, tắt backend trong lúc thay, rồi bật lại. Luôn dùng script, đừng chạy `mongorestore` tay: script còn đẩy bộ đếm đồng bộ lên, thiếu bước đó thì liều ghi trên máy này có thể không hiện trên máy khác.

Sau khi khôi phục:
- Những gì đồng bộ sau thời điểm sao lưu không còn trên máy chủ, và điện thoại không tự gửi lại.
- Tài khoản bị xoá sau thời điểm đó sẽ sống lại; cần xoá lại theo yêu cầu của người dùng.

## Cập nhật
```bash
./backup.sh && git pull && docker compose up -d --build
```
Dịch vụ ngắt vài giây lúc đổi bản. Chỉ chạy một bản backend, không dùng `--scale`.

## Khi có sự cố
```bash
docker compose ps
```
```bash
docker compose logs --tail 100 backend caddy
```
Log chỉ có phương thức, đường dẫn và mã trạng thái, không có email, mã OTP hay dữ liệu thuốc.

Nên đăng ký một dịch vụ theo dõi miễn phí gọi `/health` vài phút một lần và báo qua email khi lỗi.

## Nối app vào máy chủ
1. Đổi `baseURL` của bản Release trong `Medicine/Account/AccountAPI.swift` (đang là `https://api.medicine.example`).
2. Nếu dùng Google: đặt build setting `GOOGLE_CLIENT_ID` của app trùng với `GOOGLE_CLIENT_ID` trong `.env`.
3. Thử trên iPhone thật: đăng nhập Apple, Google, email; đồng bộ hai máy; xoá tài khoản.

## Trước khi mở cho công chúng
- [ ] Trang Quyền riêng tư và Điều khoản thật, có nói về dữ liệu sức khoẻ và thời hạn sao lưu.
- [ ] Khoá `.p8` của Apple để thu hồi đăng nhập khi người dùng xoá tài khoản (Q-34, backend chưa làm).
- [ ] Bản sao lưu được chép ra ngoài máy chủ, và đã khôi phục thử một lần.
