#!/bin/bash
# Репетиция возврата с запасного сервера (server/README.md, «Возврат на рабочий сервер»). Идёт на стенде в временных базах -
# копиях базы стенда, саму базу стенда не трогает:
#   vz_main  - «рабочая»: касса и две точки без кассы, чеки, заявки, черновики. Копия vz_main -> vz_spare - «запасной», на нём
#              снимок копии (server/zapas/baza.sql), как делает razvernut.sh.
#   После копии и до аварии рабочая живёт: новые чеки и приход, отменяет чек, меняет заявку и черновик, точка сдаёт отчёт.
#   Запасной: новые чеки (один пробит в налоговой), отмена и правки старых, внесение, закрытие смены с Z, отчёты точек, заявки
#   (новая, правка, убранная), проведение черновиков, свой приход, опись после продаж, отзыв, реализация.
#   После возврата рабочая успевает отменить чек, который запасной правил и пробил в налоговой.
#   Выгрузка (server/zapas/vygruzka.sql) с живого запасного и из его дампа одинакова; server/zapas/vernut.sh: проба ничего не
#   меняет, перенос переносит и уводит «изменённое на обеих» в «сверить вручную», второй перенос отказывает. Запасной без
#   снимка (старый razvernut.sh) - перенос по времени.
#   bash tools/zapas-vozvrat-smoke.sh [контейнер базы стенда]      (по умолчанию tandem-pf-db-1)
set -uo pipefail
C=${1:-tandem-pf-db-1}
cd "$(dirname "$0")/.."
W=$(mktemp -d)
pass=0; fail=0

q() { local db=$1; shift; docker exec -i "$C" psql -U tandem -d "$db" -v ON_ERROR_STOP=1 -At -q "$@"; }
is() {   # описание, база, условие SQL
  local r; r=$(echo "select ($3)::text" | q "$2" 2>&1)
  if [ "$r" = true ]; then pass=$((pass + 1)); else fail=$((fail + 1)); echo "  ПРОВАЛ: $1 -> $r"; fi
}
ok() {   # описание, команда-условие
  if eval "$2"; then pass=$((pass + 1)); else fail=$((fail + 1)); echo "  ПРОВАЛ: $1"; fi
}
drop() { for b in vz_main vz_spare vz_dump; do docker exec "$C" dropdb -U tandem --if-exists "$b" >/dev/null 2>&1; done; }
trap 'drop; rm -rf "$W"' EXIT
drop

echo "1. рабочая - копия базы стенда, данные точек до копии"
docker exec "$C" createdb -U tandem vz_main
docker exec "$C" sh -c 'pg_dump -U tandem -d tandem -Fc | pg_restore -U tandem -d vz_main --no-owner --exit-on-error' || { echo "копия стенда не встала"; exit 1; }
read -r A B K < <(echo "select string_agg(code, ' ' order by code) from (select code from tandem.items where active and for_sale
  and item_type = 'goods' and not training and tandem.active_chart(code, current_date) is null order by code limit 3) x" | q vz_main)
CA=$(echo "select id from tandem.counteragents order by name limit 1" | q vz_main)
[ -n "$K" ] && [ -n "$CA" ] || { echo "на стенде нет трёх товаров или контрагента"; exit 1; }
V=(-v A="$A" -v B="$B" -v K="$K" -v CA="$CA")
ST="0e000000-0000-4000-8000-000000000001"
chk() {   # uid-хвост, оплата, позиция, количество -> вызов check_save
  echo "select tandem.check_save('zz_vz', jsonb_build_object('uid', 'c1000000-0000-4000-8000-00000000000$1', 'date', tandem.local_now()::date,
        'pay_kind', '$2', 'seller', 'Тест', 'lines', jsonb_build_array(jsonb_build_object('item_code', :'$3', 'qty', $4))));"
}
ordr() {  # через сколько дней, строки jsonb -> вызов order_save
  echo "select tandem.order_save('zz_vz', jsonb_build_object('for_date', tandem.local_now()::date + $1, 'sent_by', 'Тест', 'lines', $2::jsonb));"
}
doc() {   # вид, комментарий, строки jsonb, [id] -> сохранить документ от admin и вернуть его id
  echo "select (tandem.office_stock('doc_save', jsonb_build_object('doc_type', '$1', 'doc_date', tandem.local_now()::date,
        'store_to', case when '$1' = 'invoice_in' then '$ST' end, 'store_from', case when '$1' = 'inventory' then '$ST' end,
        'counteragent_id', case when '$1' = 'invoice_in' then :'CA' end, 'comment', '$2', 'lines', $3::jsonb) || coalesce(nullif('${4:-}', ''), '{}')::jsonb, u)->>'id')
        from tandem.users u where u.login = 'admin';"
}
post() { echo "select tandem.doc_post(d.id, u) from tandem.documents d, tandem.users u where d.comment = '$1' and u.login = 'admin';"; }
rep() {   # точка, код, jsonb полей отчёта -> save_report
  echo "select public.tandem_api('save_report', jsonb_build_object('pin', '$2', 'point_id', '$1', 'date', tandem.local_now()::date,
        'cash_open', 0, 'cash_handed', 0, 'expenses', '[]'::jsonb, 'takeout', '[]'::jsonb, 'sales', '[]'::jsonb) || $3::jsonb);"
}

{ cat <<SQL
insert into tandem.stores (id, name, active) values ('$ST', 'ZZ_VZ склад', true);
insert into tandem.points (id, name, mode, pin, active, default_store_id, sort_order) values ('zz_vz', 'ZZ_VZ касса', 'checks', '918273', true, '$ST', 997),
  ('zz_vzp', 'ZZ_VZ точка правят обе', 'position', '918274', true, null, 998), ('zz_vzq', 'ZZ_VZ точка запасного', 'position', '918275', true, null, 999);
insert into tandem.item_prices (point_id, item_code, price, source) values ('zz_vz', :'A', 100, 'test'), ('zz_vz', :'B', 250, 'test'), ('zz_vz', :'K', 1000, 'test');
SQL
  chk 1 cash A 2; chk 2 kaspi_qr B 1; chk 3 card K 1; chk 9 card A 1
  ordr 2 "'[{\"item_code\": \"$A\", \"qty\": 3}]'"; ordr 4 "'[{\"item_code\": \"$A\", \"qty\": 1}]'"; ordr 5 "'[{\"item_code\": \"$B\", \"qty\": 1}]'"
  doc invoice_in 'ZZ_VZ черновик до аварии' "'[{\"item_code\": \"$A\", \"qty\": 10, \"price\": 50}]'"
  doc invoice_in 'ZZ_VZ черновик правят обе' "'[{\"item_code\": \"$B\", \"qty\": 2, \"price\": 100}]'"
  echo "select tandem.doc_post(($(doc invoice_in 'ZZ_VZ приход удалят на запасном' "'[{\"item_code\": \"$A\", \"qty\": 1, \"price\": 50}]'" | sed 's/;$//'))::uuid, u) from tandem.users u where u.login = 'admin';"
} | q vz_main "${V[@]}" > /dev/null
is "до копии: четыре чека, три заявки, два черновика" vz_main "(select count(*) from tandem.checks where point_id = 'zz_vz') = 4
  and (select count(*) from tandem.orders where point_id = 'zz_vz') = 3
  and (select count(*) from tandem.documents where comment like 'ZZ_VZ черновик%' and status = 'draft') = 2"

echo "2. копия -> запасной; рабочая живёт до аварии"
docker exec "$C" createdb -U tandem -T vz_main vz_spare
D4=$(echo "select id from tandem.documents where comment = 'ZZ_VZ черновик правят обе'" | q vz_main)
{ chk 4 cash A 1; chk 5 cash B 1
  echo "select tandem.check_void('zz_vz', '{\"uid\": \"c1000000-0000-4000-8000-000000000009\", \"reason\": \"Брак\"}');"
  echo "select tandem.doc_post(($(doc invoice_in 'ZZ_VZ приход рабочей после копии' "'[{\"item_code\": \"$B\", \"qty\": 5, \"price\": 120}]'" | sed 's/;$//'))::uuid, u) from tandem.users u where u.login = 'admin';"
  ordr 2 "'[{\"item_code\": \"$A\", \"qty\": 4}]'"
  doc invoice_in 'ZZ_VZ черновик правят обе' "'[{\"item_code\": \"$B\", \"qty\": 3, \"price\": 100}]'" "{\"id\": \"$D4\"}"
  rep zz_vzp 918274 "'{\"cash\": 150, \"expenses\": [{\"purpose\": \"Рабочая\", \"amount\": 500}]}'"
} | q vz_main "${V[@]}" > /dev/null
is "рабочая после копии: шесть чеков, чек 9 отменён, черновик правлен, отчёт точки сдан" vz_main "(select count(*) from tandem.checks where point_id = 'zz_vz') = 6
  and (select status = 'void' from tandem.checks where uid = 'c1000000-0000-4000-8000-000000000009')
  and (select sum(qty) = 3 from tandem.document_lines where document_id = '$D4')
  and exists (select 1 from tandem.daily_reports where point_id = 'zz_vzp' and saved_at is not null)"

echo "3. запасной поднят после аварии: снимок копии и метка пуска (razvernut.sh), затем работа точек и офиса"
q vz_spare -v copy='репетиция' < server/zapas/baza.sql || { echo "снимок копии не снялся"; exit 1; }
{ chk 6 cash A 3; chk 7 kaspi_qr K 2; chk 8 cash B 1
  cat <<'SQL'
select public.tandem_fiscal_store('zz_vz', 'c1000000-0000-4000-8000-000000000006', 'sale', true,
  '{"CheckNumber": "FN-777", "DateTime": "01.01.2027 15:00:00", "ShiftNumber": 12, "TicketUrl": "https://example.test/t/777", "Cashbox": {"RegistrationNumber": "RNM-1"}}'::jsonb, null);
select tandem.check_void('zz_vz', '{"uid": "c1000000-0000-4000-8000-000000000002", "reason": "Клиент передумал"}');
SQL
  chk 3 cash K 1; chk 9 kaspi_qr A 1
  cat <<'SQL'
select public.tandem_fiscal_store('zz_vz', 'c1000000-0000-4000-8000-000000000001', 'sale', true,
  '{"CheckNumber": "FN-111", "DateTime": "01.01.2027 14:00:00", "ShiftNumber": 12, "TicketUrl": "https://example.test/t/111", "Cashbox": {"RegistrationNumber": "RNM-1"}}'::jsonb, null);
select public.tandem_fiscal_store('zz_vz', 'c1000000-0000-4000-8000-000000000009', 'sale', true,
  '{"CheckNumber": "FN-999", "DateTime": "01.01.2027 14:30:00", "ShiftNumber": 12, "TicketUrl": "https://example.test/t/999", "Cashbox": {"RegistrationNumber": "RNM-1"}}'::jsonb, null);
select public.tandem_fiscal_store('zz_vz', null, 'money', true, '{"ext": "vz-money-1", "kind": "in", "sum": 5000, "reason": "Размен",
  "seller": "Запасной", "auto": false, "response": {"ShiftNumber": 12}}'::jsonb, null);
SQL
  rep zz_vz 918273 "'{\"shift_by\": \"Запасной\", \"cash_open\": 1000, \"cash_handed\": 2000, \"cash_counted\": 3500, \"comment\": \"Смена на запасном\", \"expenses\": [{\"purpose\": \"Хлеб\", \"amount\": 300}]}'"
  echo "select public.tandem_fiscal_store('zz_vz', null, 'z', true, jsonb_build_object('ShiftNumber', 12, 'report_date', tandem.local_now()::date), null);"
  rep zz_vzp 918274 "'{\"cash\": 200, \"expenses\": [{\"purpose\": \"Запасной\", \"amount\": 700}], \"sales\": [{\"item_code\": \"$A\", \"qty\": 2, \"price\": 100}]}'"
  rep zz_vzq 918275 "'{\"cash\": 300, \"sales\": [{\"item_code\": \"$B\", \"qty\": 2, \"price\": 150}]}'"
  ordr 2 "'[{\"item_code\": \"$A\", \"qty\": 5}, {\"item_code\": \"$K\", \"qty\": 1}]'"; ordr 3 "'[{\"item_code\": \"$B\", \"qty\": 2}]'"
  ordr 4 "'[{\"item_code\": \"$A\", \"qty\": 7}]'"; ordr 5 "'[]'"
  post 'ZZ_VZ черновик до аварии'; post 'ZZ_VZ черновик правят обе'
  echo "select tandem.doc_post(($(doc invoice_in 'ZZ_VZ приход на запасном' "'[{\"item_code\": \"$K\", \"qty\": 4, \"price\": 700}]'" | sed 's/;$//'))::uuid, u) from tandem.users u where u.login = 'admin';"
  echo "select tandem.doc_post(($(doc inventory 'ZZ_VZ опись на запасном' "'[{\"item_code\": \"$K\", \"fact_qty\": 1}]'" | sed 's/;$//'))::uuid, u) from tandem.users u where u.login = 'admin';"
  echo "select tandem.doc_unpost(d.id, u) from tandem.documents d, tandem.users u where d.comment = 'ZZ_VZ приход удалят на запасном' and u.login = 'admin';"
  echo "select tandem.office_stock('doc_delete', jsonb_build_object('id', d.id), u) from tandem.documents d, tandem.users u where d.comment = 'ZZ_VZ приход удалят на запасном' and u.login = 'admin';"
  echo "select tandem.doc_post(($(doc inventory 'ZZ_VZ опись B, после неё продажа' "'[{\"item_code\": \"$B\", \"fact_qty\": 1}]'" | sed 's/;$//'))::uuid, u) from tandem.users u where u.login = 'admin';"
  chk b cash B 1
  cat <<'SQL'
insert into tandem.items (code, name, active, for_sale, item_type, unit, unit_id, price) values ('ZZVZNEW', 'ZZ_VZ новинка запасного', true, true, 'goods', 'шт', 'шт', 500);
select tandem.check_save('zz_vz', jsonb_build_object('uid', 'c1000000-0000-4000-8000-00000000000c', 'date', tandem.local_now()::date, 'pay_kind', 'cash',
  'seller', 'Запасной', 'lines', jsonb_build_array(jsonb_build_object('item_code', 'ZZVZNEW', 'qty', 1, 'price', 500))));
select public.tandem_fiscal_store('zz_vz', 'c1000000-0000-4000-8000-00000000000c', 'sale', true,
  '{"CheckNumber": "FN-NEW", "DateTime": "01.01.2027 16:00:00", "ShiftNumber": 12, "TicketUrl": "https://example.test/t/new", "Cashbox": {"RegistrationNumber": "RNM-1"}}'::jsonb, null);
SQL
  cat <<'SQL'
select tandem.feedback_add('point', 'Запасной', 'point', '{"message": "ZZ_VZ отзыв с запасного", "page": "kassa"}');
insert into tandem.realization_ledger (entry_date, client_id, delivered, paid, returned, note, created_by, created_at, uid)
  select tandem.local_now()::date, id, 1000, 0, 0, 'ZZ_VZ реализация', 'Запасной', now(), 'c2000000-0000-4000-8000-000000000001'
    from tandem.realization_clients order by id limit 1;
SQL
} | q vz_spare "${V[@]}" > /dev/null
is "запасной: смена закрыта, пробиты чеки 6, 1, 9 и с новинкой, девять чеков, описи без расхождения, приход удалён" vz_spare "(select closed_at is not null from tandem.daily_reports where point_id = 'zz_vz' and report_date = tandem.local_now()::date)
  and (select count(*) from tandem.checks where point_id = 'zz_vz' and fiscal_status = 'ok') = 4
  and (select count(*) from tandem.checks where point_id = 'zz_vz') = 9
  and (select d.status = 'posted' and l.calc_qty = 1 from tandem.documents d join tandem.document_lines l on l.document_id = d.id where d.comment = 'ZZ_VZ опись B, после неё продажа')
  and not exists (select 1 from tandem.documents where comment = 'ZZ_VZ приход удалят на запасном')
  and (select d.status = 'posted' and l.calc_qty = 1 from tandem.documents d join tandem.document_lines l on l.document_id = d.id where d.comment = 'ZZ_VZ опись на запасном')
  and not exists (select 1 from tandem.orders where point_id = 'zz_vz' and for_date = tandem.local_now()::date + 5)"
SPARE_NUM=$(echo "select number from tandem.documents where comment = 'ZZ_VZ приход на запасном'" | q vz_spare)
MAIN_NUM=$(echo "select number from tandem.documents where comment = 'ZZ_VZ приход рабочей после копии'" | q vz_main)
ok "номера приходов совпали - репетиция проверяет перенумерацию ($SPARE_NUM / $MAIN_NUM)" '[ -n "$SPARE_NUM" ] && [ "$SPARE_NUM" = "$MAIN_NUM" ]'

echo "4. после возврата рабочая отменила чек 1, который запасной правил и пробил; у точки включена налоговая"
{ echo "select tandem.check_void('zz_vz', '{\"uid\": \"c1000000-0000-4000-8000-000000000001\", \"reason\": \"Ошибка на рабочем\"}');"
  echo "update tandem.points set fiscal_enabled = true, fiscal_cashbox = 'ZZ-TEST' where id = 'zz_vz';"; } | q vz_main > /dev/null

echo "5. выгрузка: с живого запасного и из его дампа - одна и та же"
q vz_spare < server/zapas/vygruzka.sql > "$W/zapas-test.json" || { echo "выгрузка не снялась"; cat "$W/zapas-test.json"; exit 1; }
docker exec "$C" createdb -U tandem vz_dump
docker exec "$C" sh -c 'pg_dump -U tandem -d vz_spare -Fc | pg_restore -U tandem -d vz_dump --no-owner --exit-on-error --single-transaction'
q vz_dump < server/zapas/vygruzka.sql > "$W/iz-dampa.json"
same=$({ printf 'select ($a$'; cat "$W/zapas-test.json"; printf '$a$::jsonb - '"'made'"') = ($b$'; cat "$W/iz-dampa.json"; printf '$b$::jsonb - '"'made'"');\n'; } | q vz_main)
ok "выгрузка из дампа равна выгрузке с живой базы" '[ "$same" = t ]'
ok "выгрузка со снимком копии" 'grep -q "\"has_base\": true" "$W/zapas-test.json"'

FP="select md5(concat_ws('|',
  (select string_agg(concat_ws(',', uid, no, status, pay_kind, total, fiscal_status, fiscal_number, fiscal_return_status, updated_at), ';' order by uid) from tandem.checks where point_id = 'zz_vz'),
  (select string_agg(concat_ws(',', point_id, report_date, cash, kaspi_qr, card, cash_counted, closed_at, saved_at, fiscal_z_shift), ';' order by point_id) from tandem.daily_reports where point_id like 'zz_vz%'),
  (select string_agg(concat_ws(',', id, number, status, updated_at), ';' order by id) from tandem.documents where store_to = '$ST' or store_from = '$ST'),
  (select string_agg(concat_ws(',', ext, ok, shift), ';') from tandem.fiscal_money where point_id = 'zz_vz'),
  (select string_agg(concat_ws(',', for_date, updated_at), ';' order by for_date) from tandem.orders where point_id = 'zz_vz'),
  (select count(*) from tandem.feedback), (select count(*) from tandem.realization_ledger),
  (select string_agg(concat_ws(',', item_code, qty), ';' order by item_code) from tandem.stock_balances where store_id = '$ST')))"
before=$(echo "$FP" | q vz_main)
E=(env TANDEM_DB_CONTAINER="$C" TANDEM_DB=vz_main VOZVRAT_DIR="$W" VOZVRAT_BEZ_KOPII=1)

echo "6. проба: отчёт есть, рабочая не изменилась"
out=$("${E[@]}" bash server/zapas/vernut.sh "$W/zapas-test.json" 2>&1); rc=$?
echo "$out" | sed 's/^/    /'
ok "проба завершилась без ошибки (код $rc)" '[ $rc -eq 0 ]'
ok "в отчёте пробы есть строка «Проба…»" 'echo "$out" | grep -q "^Проба"'
ok "проба не изменила рабочую базу" '[ "$(echo "$FP" | q vz_main)" = "$before" ]'

echo "7. перенос"
out=$("${E[@]}" bash server/zapas/vernut.sh "$W/zapas-test.json" --perenesti 2>&1); rc=$?
echo "$out" | sed 's/^/    /'
ok "перенос завершился без ошибки (код $rc)" '[ $rc -eq 0 ]'
D="tandem.local_now()::date"
is "чеков у кассы 10: шесть рабочей и четыре запасного" vz_main "(select count(*) from tandem.checks where point_id = 'zz_vz' and check_date = $D) = 10"
is "новые чеки запасного с занятыми номерами 5-8 получили 7, 8, 9, 10" vz_main "(select string_agg(no::text, ',' order by no) from tandem.checks
  where uid in ('c1000000-0000-4000-8000-000000000006', 'c1000000-0000-4000-8000-000000000007', 'c1000000-0000-4000-8000-000000000008',
                'c1000000-0000-4000-8000-00000000000b')) = '7,8,9,10'"
is "чек 6 пробит в налоговой, как на запасном" vz_main "(select fiscal_status = 'ok' and fiscal_number = 'FN-777' and fiscal_shift = 12 and fiscal_rnm = 'RNM-1'
  from tandem.checks where uid = 'c1000000-0000-4000-8000-000000000006')"
is "чек 2 отменён на запасном - отменён и на рабочем" vz_main "(select status = 'void' and void_reason = 'Клиент передумал' from tandem.checks where uid = 'c1000000-0000-4000-8000-000000000002')"
is "чек 3 исправлен на запасном (Народный -> наличные)" vz_main "(select pay_kind = 'cash' and edited and first_pay_kind = 'card' from tandem.checks where uid = 'c1000000-0000-4000-8000-000000000003')"
is "чек 9: рабочая отменила после копии, запасной правил и пробил своё - остался рабочий, в налоговой «другая сумма», возврат через офис" vz_main "(select status = 'void'
  and void_reason = 'Брак' and pay_kind = 'card' and fiscal_status = 'mismatch' and fiscal_number = 'FN-999' and fiscal_return_status = 'manual'
  from tandem.checks where uid = 'c1000000-0000-4000-8000-000000000009')"
is "чек 1: остался рабочий (отменён), но продажа из налоговой запасного перенесена и ждёт возврата" vz_main "(select status = 'void' and void_reason = 'Ошибка на рабочем'
  and fiscal_status = 'ok' and fiscal_number = 'FN-111' and fiscal_return_status = 'pending' from tandem.checks where uid = 'c1000000-0000-4000-8000-000000000001')"
man=$(echo "$out" | sed -n '/СВЕРИТЬ ВРУЧНУЮ/,/^[^ ]/p')
has() { echo "$man" | grep -q "$1"; }
ok "в «сверить вручную»: чеки №1 и №4, отчёт точки, заявка, черновик, возврат чека 1, непробитые №3, №8-10, опись B, удалённый приход" 'has "чек №1 изменён" &&
   has "чек №4 изменён.*не совпадает с рабочим" && has "ZZ_VZ точка правят обе.*отчёт сдан" && has "заявка на .* изменена и на рабочем" &&
   has "изменён и на рабочем, и на запасном - оставлен рабочий (на рабочем черновик" && has "чек №1 отменён, а возврат" &&
   has "чек №3 не пробит" && has "чек №8 не пробит" && has "чек №9 не пробит" && has "чек №10 не пробит" &&
   has "Опись .* оставлена черновиком: после пересчёта" && has "на запасном отменили и удалили"'
ok "чек с позицией, которой на рабочем нет, не перенесён, а отчёт говорит: в налоговой уже пробит - заново не пробивать"   'has "позиций ZZVZNEW на рабочем нет - не перенесён; в налоговой он уже пробит - в кассе заново не пробивать"'
ok "новая позиция запасного - в «повторите руками»" 'echo "$out" | grep -q "Номенклатура: 1 (ZZ_VZ новинка запасного)"'
is "чек с новой позицией на рабочий не попал" vz_main "not exists (select 1 from tandem.checks where uid = 'c1000000-0000-4000-8000-00000000000c')"
ok "пробитый чек №7 не числится непробитым" '! echo "$man" | grep -q "чек №7 не пробит"'
is "деньги кассы пересобраны из чеков: наличные 2150, Kaspi 2000, карта 0" vz_main "(select cash = 2150 and kaspi_qr = 2000 and card = 0 and transfer = 0
  from tandem.daily_reports where point_id = 'zz_vz' and report_date = $D)"
is "смена закрыта, пересчёт кассы и расходы - с запасного, Z смены 12" vz_main "(select closed_at is not null and cash_open = 1000 and cash_handed = 2000 and cash_counted = 3500
  and comment = 'Смена на запасном' and shift_by = 'Запасной' and fiscal_z_shift = 12
  and (select string_agg(purpose || ':' || trim_scale(amount)::text, ',') from tandem.cash_expenses e where e.report_id = r.id) = 'Хлеб:300'
  from tandem.daily_reports r where point_id = 'zz_vz' and report_date = $D)"
is "строки продаж кассы - по всем активным чекам" vz_main "(select string_agg(item_code || ':' || trim_scale(qty)::text, ',' order by item_code) from tandem.sale_lines s
  join tandem.daily_reports r on r.id = s.report_id where r.point_id = 'zz_vz' and r.report_date = $D) = '$A:4,$B:3,$K:3'"
is "отчёт, сданный на обеих после копии, - рабочий (500 ₸ расходов)" vz_main "(select r.cash = 150 and (select sum(amount) from tandem.cash_expenses e where e.report_id = r.id) = 500
  from tandem.daily_reports r where point_id = 'zz_vzp' and report_date = $D)"
is "отчёт точки, сданный только на запасном, - с продажами из формы" vz_main "(select r.cash = 300 and (select string_agg(item_code || ':' || trim_scale(qty)::text, ',')
  from tandem.sale_lines s where s.report_id = r.id) = '$B:2' from tandem.daily_reports r where point_id = 'zz_vzq' and report_date = $D)"
is "черновик прихода проведён, как на запасном" vz_main "(select status = 'posted' from tandem.documents where comment = 'ZZ_VZ черновик до аварии')"
is "черновик, правленный на обеих, - рабочий: черновик, 3 шт" vz_main "(select d.status = 'draft' and (select sum(qty) from tandem.document_lines where document_id = d.id) = 3
  from tandem.documents d where d.id = '$D4')"
is "приход запасного - с номером рабочего, проведён, номер запасного в комментарии" vz_main "(select status = 'posted' and number <> '$SPARE_NUM'
  and position('$SPARE_NUM' in comment) > 0 from tandem.documents where comment like 'ZZ_VZ приход на запасном%')"
is "опись запасного проведена после продаж: расчёт 1, факт 1" vz_main "(select d.status = 'posted' and l.calc_qty = 1 and l.fact_qty = 1
  from tandem.documents d join tandem.document_lines l on l.document_id = d.id where d.comment like 'ZZ_VZ опись на запасном%')"
is "продажа склада по отчёту кассы проведена" vz_main "(select status = 'posted' and sync_note is null from tandem.documents d join tandem.daily_reports r
  on d.source_kind = 'daily_report' and d.source_id = r.id::text where r.point_id = 'zz_vz' and r.report_date = $D)"
is "опись, после которой продавали, - черновик на рабочем" vz_main "(select status = 'draft' from tandem.documents where comment like 'ZZ_VZ опись B, после неё продажа%')"
is "приход, отменённый и удалённый на запасном, на рабочем остался проведённым" vz_main "(select status = 'posted' from tandem.documents where comment = 'ZZ_VZ приход удалят на запасном')"
is "остатки склада: приходы минус продажа, опись не списала второй раз и не съела продажу после себя" vz_main "(select string_agg(item_code || ':' || trim_scale(qty)::text, ',' order by item_code)
  from tandem.stock_balances where store_id = '$ST' and qty <> 0) = '$A:7,$B:2,$K:1'"
is "внесение 5000 перенесено" vz_main "(select ok and sum = 5000 and shift = 12 from tandem.fiscal_money where ext = 'vz-money-1')"
ord() { echo "(select string_agg(l.item_code || ':' || trim_scale(l.qty)::text, ',' order by l.item_code) from tandem.order_lines l join tandem.orders o on o.id = l.order_id
  where o.point_id = 'zz_vz' and o.for_date = $D + $1)"; }
is "заявка, правленная на обеих после копии, - рабочая" vz_main "$(ord 2) = '$A:4'"
is "новая заявка запасного" vz_main "$(ord 3) = '$B:2'"
is "заявка, правленная только на запасном, - его" vz_main "$(ord 4) = '$A:7'"
is "заявка, убранная на запасном, убрана и на рабочем" vz_main "not exists (select 1 from tandem.orders where point_id = 'zz_vz' and for_date = $D + 5)"
is "отзыв с запасного - один" vz_main "(select count(*) from tandem.feedback where message = 'ZZ_VZ отзыв с запасного') = 1"
is "реализация с запасного (если есть клиент реализации)" vz_main "not exists (select 1 from tandem.realization_clients)
  or exists (select 1 from tandem.realization_ledger where uid = 'c2000000-0000-4000-8000-000000000001' and delivered = 1000)"
after=$(echo "$FP" | q vz_main)

echo "8. второй перенос отказывает, проба после переноса - можно, база не меняется"
out=$("${E[@]}" bash server/zapas/vernut.sh "$W/zapas-test.json" --perenesti 2>&1); rc=$?
ok "второй перенос отказал" '[ $rc -ne 0 ] && echo "$out" | grep -q "уже переносили"'
out=$("${E[@]}" bash server/zapas/vernut.sh "$W/zapas-test.json" 2>&1); rc=$?
ok "проба после переноса прошла и говорит, что переносили" '[ $rc -eq 0 ] && echo "$out" | grep -q "уже переносили"'
ok "ни второй перенос, ни проба базу не изменили" '[ "$(echo "$FP" | q vz_main)" = "$after" ]'

echo "9. запасной без снимка копии (старый razvernut.sh): без времени - отказ, с неверным - отказ, с верным - по времени"
t0=$(echo "select to_char(value::timestamptz at time zone 'Asia/Almaty', 'YYYY-MM-DD HH24:MI') from tandem.settings where key = 'zapas_start'" | q vz_spare)
echo "set client_min_messages = warning; drop schema zapas cascade; delete from tandem.settings where key in ('zapas_start', 'zapas_copy');" | q vz_spare
q vz_spare < server/zapas/vygruzka.sql > "$W/o.txt" 2>&1; rc=$?
ok "без снимка и времени выгрузка отказала с подсказкой про zapas-*.txt" '[ $rc -ne 0 ] && grep -q "zapas-\*.txt" "$W/o.txt"'
q vz_spare -v t0='07.12.2026 10:00' < server/zapas/vygruzka.sql > "$W/o.txt" 2>&1; rc=$?
ok "время не в виде ГГГГ-ММ-ДД ЧЧ:ММ - отказ" '[ $rc -ne 0 ] && grep -q "ГГГГ-ММ-ДД ЧЧ:ММ" "$W/o.txt"'
q vz_spare -v t0="$t0" < server/zapas/vygruzka.sql > "$W/bez-snimka.json" 2>"$W/o.txt"; rc=$?
ok "с временем пуска выгрузка снялась без снимка" '[ $rc -eq 0 ] && grep -q "\"has_base\": false" "$W/bez-snimka.json"'
docker exec "$C" psql -U tandem -d vz_main -q -c "delete from tandem.zapas_imports" > /dev/null
out=$("${E[@]}" bash server/zapas/vernut.sh "$W/bez-snimka.json" 2>&1); rc=$?
ok "проба без снимка прошла и предупреждает" '[ $rc -eq 0 ] && echo "$out" | grep -q "Снимка копии нет"'

echo
echo "возврат с запасного: $pass прошло, $fail провалов"
[ $fail -eq 0 ]
