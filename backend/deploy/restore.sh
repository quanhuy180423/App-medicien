#!/bin/sh
# Thay TOÀN BỘ dữ liệu hiện tại bằng một bản sao lưu: ./restore.sh backups/medicine-....gz
set -eu
file=$(cd "$(dirname "${1:?Cách dùng: ./restore.sh <tệp sao lưu>}")" && pwd)/$(basename "$1")
cd "$(dirname "$0")"
gzip -t "$file"
printf 'Dữ liệu hiện tại sẽ bị thay bằng %s.\nGõ "khoi phuc" để tiếp tục: ' "$file"
read -r answer
[ "$answer" = "khoi phuc" ] || { echo "Đã huỷ, chưa đổi gì."; exit 1; }

docker compose stop backend
trap 'echo "LỖI: khôi phục chưa xong, backend đang tắt. Sửa xong thì chạy lại lệnh này." >&2' EXIT
KEEP_DAYS=36500 ./backup.sh # giữ lại dữ liệu ngay trước khi thay, và không dọn mất bản đang dùng

docker compose exec -T mongo sh -c 'mongosh --quiet -u "$MONGO_INITDB_ROOT_USERNAME" -p "$MONGO_INITDB_ROOT_PASSWORD" --authenticationDatabase admin medicine --eval "db.dropDatabase()"'
docker compose exec -T mongo sh -c 'mongorestore --quiet --stopOnError --archive --gzip \
  --username "$MONGO_INITDB_ROOT_USERNAME" --password "$MONGO_INITDB_ROOT_PASSWORD" --authenticationDatabase admin' < "$file"

# Máy của người dùng nhớ đã đồng bộ tới số thứ tự nào. Bản sao lưu lùi bộ đếm về quá khứ, nên nếu không đẩy nó vượt qua
# các số đã phát thì liều ghi sau đó sẽ không hiện trên máy khác, và người dùng có thể uống trùng. Dùng giờ hiện tại (ms) vì
# nó luôn lớn hơn mọi số đã phát, kể cả khi khôi phục nhiều lần từ cùng một bản.
docker compose exec -T mongo sh -c 'mongosh --quiet -u "$MONGO_INITDB_ROOT_USERNAME" -p "$MONGO_INITDB_ROOT_PASSWORD" --authenticationDatabase admin medicine --eval "
  let n = 0;
  db.accounts.find({}, {_id: 1}).forEach(a => {
    db.counters.updateOne({_id: a._id.toHexString()}, {\$max: {seq: Long(String(Date.now()))}}, {upsert: true});
    n++;
  });
  print(\"Tài khoản đã khôi phục: \" + n);"'
trap - EXIT
docker compose start backend
echo "Xong."
