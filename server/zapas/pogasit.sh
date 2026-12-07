#!/bin/bash
# Запасной сервер на Acer: остановить программу и Docker. Если он работал в аварию (boevoy.txt), сначала снять его базу в
# C:\tandem-rezerv\iz-zapasnogo: в ней продажи, которых на рабочем сервере нет. Дамп не снялся - ничего не выключаем.
W=/mnt/c/tandem-rezerv
cd /opt/tandem-rezerv 2>/dev/null || exit 0
if [ -f "$W/boevoy.txt" ]; then
  mkdir -p "$W/iz-zapasnogo"; n=$(TZ=Asia/Almaty date +%Y%m%d-%H%M); f="$W/iz-zapasnogo/zapas-$n.dump"
  if docker compose --env-file .env exec -T db pg_dump -U tandem -d tandem -Fc > "$f.tmp" && [ "$(stat -c %s "$f.tmp")" -gt 100000 ]; then
    mv "$f.tmp" "$f"; mv "$W/boevoy.txt" "$W/iz-zapasnogo/zapas-$n.txt"; echo "база запасного снята: iz-zapasnogo/zapas-$n.dump"
    # Выгрузка для переноса на рабочий (server/zapas/vernut.sh), пока база поднята. Не снялась - выключаемся всё равно:
    # дамп есть, выгрузку из него снимет zapas.ps1 vygruzit.
    s=kod/server/zapas/vygruzka.sql; [ -f "$s" ] || s="$W/vygruzka.sql"
    j="$W/iz-zapasnogo/zapas-$n"
    if [ -f "$s" ] && docker compose --env-file .env exec -T db psql -U tandem -d tandem -At -q -v ON_ERROR_STOP=1 < "$s" > "$j.json.tmp" 2> "$j.err"; then
      mv "$j.json.tmp" "$j.json"; rm -f "$j.err"; echo "выгрузка для переноса: iz-zapasnogo/zapas-$n.json"
    else
      rm -f "$j.json.tmp"; echo "ВНИМАНИЕ: выгрузка для переноса не снялась (iz-zapasnogo/zapas-$n.err) - zapas.ps1 vygruzit"
    fi
  else
    rm -f "$f.tmp"; echo "ОШИБКА: база запасного не снята, выключение остановлено"; exit 1
  fi
fi
docker compose --env-file .env stop --timeout 15 >/dev/null 2>&1
pkill -x dockerd
sleep 2
exit 0
