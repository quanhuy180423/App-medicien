#!/bin/sh
# Sao lưu MongoDB vào backups/, giữ KEEP_DAYS ngày (mặc định 14). Tệp chứa dữ liệu sức khoẻ: chỉ chủ tệp đọc được.
set -eu
cd "$(dirname "$0")"
umask 077
mkdir -p backups
out="backups/medicine-$(date -u +%Y%m%dT%H%M%SZ).gz"
trap 'rm -f "$out.part"' EXIT
docker compose exec -T mongo sh -c 'mongodump --quiet --db medicine --archive --gzip \
  --username "$MONGO_INITDB_ROOT_USERNAME" --password "$MONGO_INITDB_ROOT_PASSWORD" --authenticationDatabase admin' > "$out.part"
gzip -t "$out.part"
mv "$out.part" "$out"
# Chỉ dọn bản cũ khi bản mới đã xong.
find backups -name 'medicine-*.gz' -mtime "+${KEEP_DAYS:-14}" -delete
echo "Đã sao lưu: $out ($(wc -c < "$out" | tr -d ' ') byte)"
