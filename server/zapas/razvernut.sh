#!/bin/bash
# Запасной сервер учёта на Acer: поднять программу из последней копии (C:\tandem-rezerv\kopii\rezerv-*.tar).
#   wsl -d tandem-rezerv -u root -- bash /mnt/c/tandem-rezerv/razvernut.sh            свежая база из копии
#   wsl -d tandem-rezerv -u root -- bash /mnt/c/tandem-rezerv/razvernut.sh --prodolzhit   та же база, что была (после перезагрузки Acer)
# Наружу сам не открывает: это делает zapas.ps1.
set -euo pipefail
W=/mnt/c/tandem-rezerv
R=/opt/tandem-rezerv
T0=$(date +%s)
t() { echo "  $(( $(date +%s) - T0 )) с: $*"; }

# Docker в WSL без systemd: ядро 5.10 - iptables-legacy, демон запускаем сами
update-alternatives --set iptables /usr/sbin/iptables-legacy >/dev/null 2>&1 || true
update-alternatives --set ip6tables /usr/sbin/ip6tables-legacy >/dev/null 2>&1 || true
docker info >/dev/null 2>&1 || { rm -f /var/run/docker.pid; nohup dockerd > /var/log/dockerd.log 2>&1 & }
for _ in $(seq 1 40); do docker info >/dev/null 2>&1 && break; sleep 1; done
docker info >/dev/null 2>&1 || { echo "Docker не запустился - /var/log/dockerd.log"; exit 1; }
for o in postgres:17.11 tandem-zapas-node:1; do
  docker image inspect "$o" >/dev/null 2>&1 || { echo "нет образа $o - docker load < $W/obrazy/..."; exit 1; }
done
t "Docker работает"

mkdir -p "$R"; cd "$R"; umask 077
if [ "${1:-}" = "--prodolzhit" ] && [ -f docker-compose.yml ]; then
  docker compose --env-file .env up -d --wait db; docker compose --env-file .env up -d uchet-proxy
else
  tar=$(ls -1 "$W"/kopii/rezerv-*.tar 2>/dev/null | sort | tail -1)
  [ -n "$tar" ] || { echo "копий нет в $W/kopii"; exit 1; }
  echo "копия: $(basename "$tar")"
  [ -f docker-compose.yml ] && docker compose --env-file .env down -v --timeout 10 >/dev/null 2>&1 || true
  find "$R" -mindepth 1 -maxdepth 1 -exec rm -rf {} +
  tar -xf "$tar" -C "$R"
  sha256sum -c --quiet summy.txt || { echo "копия повреждена"; exit 1; }
  mkdir -p kod kod/site && tar -xf kod.tar -C kod
  cp -r kod/app.js kod/js kod/vendor kod/*.html kod/*.css kod/site/
  cp kod/server/zapas/docker-compose.yml docker-compose.yml
  chmod -R a+rX kod; chmod a+x "$R"   # код читает пользователь node; копия базы и .env остаются только у root
  # Последняя строка с тем же именем побеждает: плашка с временем копии
  { cat env; echo; echo "SITE_BADGE=ЗАПАСНОЙ СЕРВЕР. Данные на $(cat snyato)"; } > .env
  docker compose --env-file .env up -d --wait db
  t "база поднята, версия кода $(cat versiya)"
  # Копия полная - схема и данные вместе: снимок схемы в репозитории может отставать от базы на последнюю миграцию
  docker compose --env-file .env exec -T db pg_restore -U tandem -d tandem --no-owner --exit-on-error --single-transaction < tandem.dump
  # Снимок копии и метка пуска - для возврата (server/zapas/vernut.sh): по снимку видно, кто что менял после копии. Снимок -
  # из кода копии (он под её схему), нет его там - из C:\tandem-rezerv. Не снялся - запасной поднимается всё равно: в аварию он
  # важнее, возврат тогда пойдёт по времени (только метка).
  b=kod/server/zapas/baza.sql; [ -f "$b" ] || b="$W/baza.sql"
  if ! { [ -f "$b" ] && docker compose --env-file .env exec -T db psql -U tandem -d tandem -q -v ON_ERROR_STOP=1 -v copy="$(cat snyato)" < "$b"; }; then
    echo "  ВНИМАНИЕ: снимок копии для возврата не снялся - возврат пойдёт по времени"
    docker compose --env-file .env exec -T db psql -U tandem -d tandem -q -c "insert into tandem.settings (key, value)
      values ('zapas_start', now()::text), ('zapas_copy', '$(cat snyato)') on conflict (key) do update set value = excluded.value" || true
  fi
  t "данные восстановлены"
  docker compose --env-file .env up -d uchet-proxy
fi
for _ in $(seq 1 30); do [ "$(curl -s -o /dev/null -m 3 -w '%{http_code}' -H 'Accept: text/html' http://127.0.0.1:8796/kassa.html)" = 200 ] && break; sleep 1; done
t "касса отвечает: $(curl -s -o /dev/null -m 5 -w '%{http_code}' -H 'Accept: text/html' http://127.0.0.1:8796/kassa.html), сборка $(curl -s -H 'Accept: text/html' http://127.0.0.1:8796/kassa.html | grep -o 'сборка [0-9]*' | head -1 | tr -dc 0-9)"
# Страница открывается и без базы - проверяем и ответ сервера учёта
curl -s -m 10 -X POST -H 'content-type: application/json' -d '{"action":"points","payload":{}}' http://127.0.0.1:8796/ | grep -q '"id":'   || { echo "ошибка: сервер учёта не видит базу"; exit 1; }
t "сервер учёта видит базу"
docker compose --env-file .env exec -T db psql -U tandem -d tandem -At -c "select '  точек ' || (select count(*) from tandem.points where active) || ', позиций ' || (select count(*) from tandem.items where active) || ', отчётов ' || (select count(*) from tandem.daily_reports) || ', чеков ' || (select count(*) from tandem.checks) || ', последний отчёт ' || coalesce((select max(report_date)::text from tandem.daily_reports), 'нет')"
echo "готово за $(( $(date +%s) - T0 )) с"
