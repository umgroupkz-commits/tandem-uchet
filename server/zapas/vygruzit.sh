#!/bin/bash
# Запасной сервер на Acer: снять выгрузку для переноса на рабочий (zapas-….json) заново - из дампа iz-zapasnogo, во временной
# базе. Обычно её снимает сам zapas.ps1 stop (pogasit.sh); этот сценарий - если не снялась или нужна с другим временем пуска.
#   wsl -d tandem-rezerv -u root -- bash /mnt/c/tandem-rezerv/vygruzit.sh [zapas-ГГГГММДД-ЧЧММ] [--s "ГГГГ-ММ-ДД ЧЧ:ММ"]
# Без имени - последний дамп. --s - время пуска запасного (zapas-….txt), нужно, только если в его базе нет снимка и метки.
set -euo pipefail
W=/mnt/c/tandem-rezerv
name=""; s=""
while [ $# -gt 0 ]; do
  case "$1" in
    --s) [ $# -ge 2 ] || { echo "после --s нужно время ГГГГ-ММ-ДД ЧЧ:ММ"; exit 2; }; s=$2; shift ;;
    *) name=$(basename "$1" .dump) ;;
  esac
  shift
done
[ -n "$name" ] || name=$(ls -1 "$W"/iz-zapasnogo/zapas-*.dump 2>/dev/null | sort | tail -1 | xargs -r basename | sed 's/\.dump$//')
dump="$W/iz-zapasnogo/$name.dump"
[ -f "$dump" ] || { echo "нет дампа запасного: $dump"; exit 1; }
sqlf=/opt/tandem-rezerv/kod/server/zapas/vygruzka.sql; [ -f "$sqlf" ] || sqlf="$W/vygruzka.sql"
[ -f "$sqlf" ] || { echo "нет vygruzka.sql ни в коде копии, ни в $W"; exit 1; }

update-alternatives --set iptables /usr/sbin/iptables-legacy >/dev/null 2>&1 || true
update-alternatives --set ip6tables /usr/sbin/ip6tables-legacy >/dev/null 2>&1 || true
docker info >/dev/null 2>&1 || { rm -f /var/run/docker.pid; nohup dockerd > /var/log/dockerd.log 2>&1 & }
for _ in $(seq 1 40); do docker info >/dev/null 2>&1 && break; sleep 1; done
docker info >/dev/null 2>&1 || { echo "Docker не запустился - /var/log/dockerd.log"; exit 1; }

# Временная база - отдельный контейнер, база запасного (если она ещё есть) не трогается
k=tandem-vygruzka
docker rm -f "$k" >/dev/null 2>&1 || true
trap 'docker rm -f "$k" >/dev/null 2>&1 || true' EXIT
docker run -d --name "$k" -e POSTGRES_USER=tandem -e POSTGRES_PASSWORD=vygruzka -e POSTGRES_DB=tandem postgres:17.11 >/dev/null
# готовность по TCP: во время первичной настройки образа сервер слушает только сокет и потом перезапускается
for _ in $(seq 1 60); do docker exec "$k" pg_isready -h 127.0.0.1 -U tandem -d tandem >/dev/null 2>&1 && break; sleep 1; done
docker exec -i "$k" pg_restore -U tandem -d tandem --no-owner --exit-on-error --single-transaction < "$dump"
docker exec -i "$k" psql -U tandem -d tandem -At -q -v ON_ERROR_STOP=1 -v t0="$s" < "$sqlf" > "$W/iz-zapasnogo/$name.json.tmp"
mv "$W/iz-zapasnogo/$name.json.tmp" "$W/iz-zapasnogo/$name.json"
rm -f "$W/iz-zapasnogo/$name.err"
echo "выгрузка для переноса: iz-zapasnogo/$name.json ($(stat -c %s "$W/iz-zapasnogo/$name.json") байт)"
