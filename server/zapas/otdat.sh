#!/bin/bash
# Запасной сервер (server/README.md, раздел «Запасной сервер на Acer»): отдаёт в вывод один tar - код, .env и свежую
# выгрузку базы. Живёт на рабочем сервере и запускается только ключом запасного сервера:
#   ~/.ssh/authorized_keys: restrict,command="/home/uzel/tandem/server/zapas/otdat.sh" ssh-ed25519 ... tandem-rezerv
# Другого этот ключ не умеет. В tar коды точек, клиенты и ключи Webkassa - получатель хранит его в закрытой папке.
set -euo pipefail
umask 077
R="${TANDEM_KOREN:-/home/uzel/tandem}"
cd "$R"
w=$(mktemp -d); trap 'rm -rf "$w"' EXIT
# Без живых токенов входа и счётчиков неверных кодов - как в ежедневной копии (docker-compose.yml, backup).
docker exec tandem-db pg_dump -U tandem -d tandem -Fc --exclude-table-data=tandem.sessions --exclude-table-data=tandem.pin_failures > "$w/tandem.dump"
git archive --format=tar HEAD -- server db/schema js vendor supabase/functions/uchet app.js ':(glob)*.html' ':(glob)*.css' > "$w/kod.tar"
cp server/.env "$w/env"
git rev-parse --short HEAD > "$w/versiya"
TZ=Asia/Almaty date '+%d.%m.%Y %H:%M' > "$w/snyato"
(cd "$w" && sha256sum tandem.dump kod.tar env versiya snyato > summy.txt)
tar -C "$w" -cf - tandem.dump kod.tar env versiya snyato summy.txt
