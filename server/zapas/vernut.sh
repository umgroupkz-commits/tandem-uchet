#!/bin/bash
# Возврат с запасного сервера (server/README.md, «Возврат на рабочий сервер»): перенести в рабочую базу всё, что точки и офис
# внесли на запасном, пока рабочий лежал. Запускать на рабочем сервере сразу после возврата точек. Выгрузку снимает на Acer
# zapas.ps1 stop (C:\tandem-rezerv\iz-zapasnogo\zapas-ГГГГММДД-ЧЧММ.json), привезти её в ~/tandem-vozvrat:
#   bash vernut.sh ~/tandem-vozvrat/zapas-….json                проба: что перенесётся и что сверить руками, база не меняется
#   bash vernut.sh ~/tandem-vozvrat/zapas-….json --perenesti    перенос: сначала копия рабочей базы в /backups, потом перенос
# Перенос одной аварии - один раз: второй отказывает (проба - сколько угодно). Полный дамп запасного сюда не везём: у базы
# рабочего сервера мало памяти, выгрузку снимают на Acer.
# Репетиция на стенде (tools/zapas-vozvrat-smoke.sh): TANDEM_DB_CONTAINER, TANDEM_DB, VOZVRAT_DIR, VOZVRAT_BEZ_KOPII=1.
set -euo pipefail
umask 077
C=${TANDEM_DB_CONTAINER:-tandem-db}
DB=${TANDEM_DB:-tandem}
W=${VOZVRAT_DIR:-$HOME/tandem-vozvrat}
json=""; apply=false
for a in "$@"; do
  case "$a" in
    --perenesti) apply=true ;;
    -*) echo "неизвестный ключ: $a"; exit 2 ;;
    *) json=$a ;;
  esac
done
[ -f "$json" ] || { echo "нет файла выгрузки: «$json» (zapas-….json из C:\\tandem-rezerv\\iz-zapasnogo)"; exit 2; }
[ "$(head -c 1 "$json")" = "{" ] || { echo "«$json» - не выгрузка запасного (ждали JSON)"; exit 2; }
if grep -qF '$zapas$' "$json"; then echo "в выгрузке встретилось «\$zapas\$» - этим сценарием её не передать"; exit 1; fi
mkdir -p "$W"
name=$(basename "$json" .json)
sql() { docker exec -i "$C" psql -U tandem -v ON_ERROR_STOP=1 -At -q "$@"; }

# 1. Перед переносом - копия рабочей базы. Без неё не переносим (пропуск - только репетиция на стенде).
if $apply; then
  if [ "${VOZVRAT_BEZ_KOPII:-}" = 1 ]; then
    echo "копия рабочей базы: репетиция - без копии"
  else
    docker ps --format '{{.Names}}' | grep -x tandem-backup > /dev/null || { echo "нет контейнера tandem-backup - без копии рабочей базы не переношу"; exit 1; }
    k="pered-vozvrat_$(TZ=Asia/Almaty date +%Y%m%d_%H%M).dump"
    docker exec tandem-backup sh -c "umask 077; pg_dump -h db -U tandem -d tandem -Fc -f /backups/$k && test -s /backups/$k"
    echo "копия рабочей базы: /backups/$k"
  fi
fi

# 2. Проба или перенос: отчёт людям - на экран, полный - в файл рядом с выгрузкой
res="$W/$name-$($apply && echo perenos || echo proba)-$(date +%Y%m%d-%H%M%S).txt"
{ printf 'create temp table zr as select tandem.zapas_import($zapas$'; cat "$json"; printf '$zapas$::jsonb, %s) r;\n' "$apply"
  echo "select jsonb_array_elements_text(r->'text') from zr;"
  echo "select '@@' || coalesce(r->>'ok', 'false') from zr;"
  echo "select jsonb_pretty(r) from zr;"; } | sql -d "$DB" > "$res"
sed '/^@@/,$d' "$res"
echo "полный отчёт: $res"
grep -qx '@@true' "$res"
