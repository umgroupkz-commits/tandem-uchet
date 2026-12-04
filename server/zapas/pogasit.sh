#!/bin/bash
# Запасной сервер на Acer: остановить программу и Docker. Если он работал в аварию (boevoy.txt), сначала снять его базу в
# C:\tandem-rezerv\iz-zapasnogo: в ней продажи, которых на рабочем сервере нет. Дамп не снялся - ничего не выключаем.
W=/mnt/c/tandem-rezerv
cd /opt/tandem-rezerv 2>/dev/null || exit 0
if [ -f "$W/boevoy.txt" ]; then
  mkdir -p "$W/iz-zapasnogo"; n=$(TZ=Asia/Almaty date +%Y%m%d-%H%M); f="$W/iz-zapasnogo/zapas-$n.dump"
  if docker compose --env-file .env exec -T db pg_dump -U tandem -d tandem -Fc > "$f.tmp" && [ "$(stat -c %s "$f.tmp")" -gt 100000 ]; then
    mv "$f.tmp" "$f"; mv "$W/boevoy.txt" "$W/iz-zapasnogo/zapas-$n.txt"; echo "база запасного снята: iz-zapasnogo/zapas-$n.dump"
  else
    rm -f "$f.tmp"; echo "ОШИБКА: база запасного не снята, выключение остановлено"; exit 1
  fi
fi
docker compose --env-file .env stop --timeout 15 >/dev/null 2>&1
pkill -x dockerd
sleep 2
exit 0
