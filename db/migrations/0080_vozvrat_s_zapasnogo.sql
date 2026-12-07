-- 0080: возврат с запасного сервера (07.12.2026). Рабочий сервер лежал, точки и офис работали на запасном (Acer), рабочая
-- база цела - всё, что внесли на запасном, переносится сюда одной выгрузкой (server/zapas/vygruzka.sql) через
-- server/zapas/vernut.sh: сначала проба (всё делается и откатывается, виден отчёт), потом перенос.
-- Правило: запись запасного ложится на рабочую, если рабочая её после копии (из которой поднят запасной) не меняла. Менялась и
-- там - «сверить вручную», остаётся рабочая; налоговые факты запасного (чек или возврат пробит) переносятся и тогда. «Рабочая
-- меняла» узнаётся по снимку копии (server/zapas/baza.sql): версия записи на рабочем не равна версии в снимке. Без снимка - по
-- времени: запись на рабочем новее копии (copy_at, с запасом). Ключи постоянные: чек - uid, внесение - ext, отчёт и заявка -
-- точка и день, документ - id, реализация - uid, отзыв - время и текст.
-- Номера рабочего не ломаются: чек с занятым номером дня получает следующий, документ запасного - номер рабочего (номер
-- запасного - в комментарии). Порядок: документы (кроме описей) -> деньги и продажи дней из чеков (check_rollup, sale_sync) ->
-- описи: опись считает остаток на конец дня, и продажи дня должны быть в нём, иначе проданное спишется дважды.
-- Документы по заказам клиентов не переносятся (их связь с заказами живёт в client_orders) - в «сверить вручную».
-- Перенос одной выгрузки - один раз (tandem.zapas_imports): повтор вернул бы то, что на рабочем удалили после переноса.

create table if not exists tandem.zapas_imports (
  t0         timestamptz primary key,   -- пуск запасного: одна авария - один перенос
  made       timestamptz,               -- когда снята выгрузка
  applied_at timestamptz not null default now(),
  n          jsonb                      -- счётчики переноса
);

create or replace function tandem.zapas_inc(n jsonb, k text) returns jsonb language sql immutable
  as $$ select n || jsonb_build_object(k, coalesce((n->>k)::int, 0) + 1) $$;

-- Чек одной строкой для «сверить вручную»: состояние, сумма, оплата, налоговая
create or replace function tandem.zapas_chk(c tandem.checks) returns text language sql stable
  set search_path to 'tandem', 'public' as $$
  select concat_ws(', ', case when c.status = 'void' then 'отменён' else 'действует' end, trim_scale(c.total) || ' ₸',
           case c.pay_kind when 'cash' then 'наличные' when 'kaspi_qr' then 'Kaspi' when 'card' then 'Народный' when 'transfer' then 'перевод' else c.pay_kind end,
           case when c.fiscal_status = 'ok' then 'в налоговой ' || coalesce(c.fiscal_number, '')
                when c.fiscal_status is not null then 'в налоговой: ' || c.fiscal_status end,
           case when c.fiscal_return_status = 'ok' then 'возврат пробит' when c.fiscal_return_status is not null then 'возврат: ' || c.fiscal_return_status end)
$$;

drop function if exists tandem.zapas_apply(jsonb);
create or replace function tandem.zapas_apply(p jsonb)
returns jsonb language plpgsql set search_path to 'tandem', 'public' as $$
declare
  t0     timestamptz := (p->>'t0')::timestamptz;
  v_base boolean := coalesce((p->>'has_base')::boolean, false);   -- есть снимок копии
  v_copy timestamptz := (p->>'copy_at')::timestamptz;            -- без снимка: новее этого на рабочем - «рабочий менял»
  x      jsonb;
  vb     jsonb;             -- версия записи в снимке копии (null - записи в копии не было)
  v_inb  boolean;           -- запись была в копии
  v_mch  boolean;           -- рабочий менял запись после копии
  c      tandem.checks;   m   tandem.checks;
  r      tandem.daily_reports;  mr  tandem.daily_reports;
  f      tandem.fiscal_money;   mf  tandem.fiscal_money;
  o      tandem.orders;   mo  tandem.orders;
  d      tandem.documents;      md  tandem.documents;
  fb     tandem.feedback;
  rl     tandem.realization_ledger; mrl tandem.realization_ledger;
  v_sys  tandem.users;    -- проводящий по умолчанию: права администратора, автор не указан (как в sale_sync)
  v_user tandem.users;
  v_id   bigint;
  v_no   int;
  v_num  text;
  v_bad  text;
  v_res  jsonb;
  v_pt   text;
  v_mode text;
  v_day  text;
  v_do   text;            -- документ: new, upd, post (уже переносили, не провёлся - провести)
  v_fis  text;
  v_same boolean;         -- пробитое в налоговой на запасном совпадает с чеком рабочего
  v_inv  jsonb := '[]';   -- проведённые на запасном: провести здесь (описи - после продаж дней)
  v_invm jsonb := '{}';   -- описи запасного: что на рабочем двигалось на их складе в тот день после пуска запасного
  v_fail uuid[] := '{}';  -- склады, где что-то не провелось: описи на них не проводятся
  v_days jsonb := '[]';   -- дни точек, деньги и продажи которых пересобрать
  v_hand text[] := '{}';  -- сверить вручную
  v_note text[] := '{}';  -- перенумерация, номера документов, удалённое
  n      jsonb := '{}';   -- счётчики
begin
  v_sys.role := 'admin';

  -- Описи запасного проводятся здесь после всего дня (остаток на конец дня). Что на рабочем двигалось на их складе в тот же
  -- день после пуска запасного (после возврата), опись бы съела - считаем до переноса, пока в базе только своё.
  for x in select e from jsonb_array_elements(coalesce(p->'documents', '[]'::jsonb)) e
            where e->>'doc_type' = 'inventory' and e->>'status' = 'posted' loop
    select string_agg(distinct coalesce(i.sale_name, i.name), ', ') into v_bad from tandem.items i
     where i.code in (select y->>'item_code' from jsonb_array_elements(x->'lines') y)
       and (exists (select 1 from tandem.stock_moves m2 join tandem.documents d2 on d2.id = m2.document_id
                     where m2.store_id = (x->>'store_from')::uuid and m2.item_code = i.code and m2.move_date = (x->>'doc_date')::date
                       and m2.posted_at > t0 and d2.doc_type <> 'sale')
            or exists (select 1 from tandem.checks c2 join tandem.points p2 on p2.id = c2.point_id
                        where p2.default_store_id = (x->>'store_from')::uuid and c2.check_date = (x->>'doc_date')::date and c2.updated_at > t0
                          and (not i.for_sale or exists (select 1 from tandem.check_lines cl where cl.check_id = c2.id and cl.item_code = i.code)))
            or exists (select 1 from tandem.daily_reports r2 join tandem.points p2 on p2.id = r2.point_id
                        where p2.mode <> 'checks' and p2.default_store_id = (x->>'store_from')::uuid and r2.report_date = (x->>'doc_date')::date
                          and r2.saved_at > t0));
    if v_bad is not null then v_invm := v_invm || jsonb_build_object(x->>'id', v_bad); end if;
  end loop;

  -- ---------- чеки ----------
  for x in select e from jsonb_array_elements(coalesce(p->'checks', '[]'::jsonb)) e loop
    c := jsonb_populate_record(null::tandem.checks, x);
    vb := case when jsonb_typeof(x->'base') = 'object' then x->'base' end;
    v_inb := vb is not null;
    v_day := to_char(c.check_date, 'DD.MM.YYYY');
    select name into v_pt from tandem.points where id = c.point_id and not training;
    -- не перенесённый, но пробитый в налоговой чек кассе заново не пробивать: у нового чека будет новый uid - пробьётся второй раз
    v_fis := case when c.fiscal_status = 'ok' then '; в налоговой он уже пробит - в кассе заново не пробивать' else '' end;
    if v_pt is null then
      v_hand := v_hand || format('Чек №%s от %s (%s): точки «%s» на рабочем нет - не перенесён%s', c.no, v_day, tandem.zapas_chk(c), c.point_id, v_fis);
      continue; end if;
    select string_agg(distinct l->>'item_code', ', ') into v_bad from jsonb_array_elements(x->'lines') l
     where not exists (select 1 from tandem.items i where i.code = l->>'item_code');
    if v_bad is not null then
      v_hand := v_hand || format('%s, %s, чек №%s запасного (%s): позиций %s на рабочем нет - не перенесён%s. Заведите позиции и повторите пробу до переноса',
                                 v_pt, v_day, c.no, tandem.zapas_chk(c), v_bad, v_fis);
      continue; end if;
    perform 1 from tandem.points where id = c.point_id for update;   -- номера чеков дня - по очереди, как в check_save
    select * into m from tandem.checks where uid = c.uid for update;
    v_mch := case when v_base then (m.id is not null) <> v_inb
                                   or (m.id is not null and greatest(m.updated_at, m.fiscal_at, m.fiscal_return_at, m.fiscal_return_try_at)
                                                            is distinct from (vb->>'v')::timestamptz)
                  else coalesce(greatest(m.updated_at, m.fiscal_at, m.fiscal_return_at, m.fiscal_return_try_at) > v_copy, false) end;
    if m.id is not null and m.point_id <> c.point_id then
      v_hand := v_hand || format('%s, %s, чек №%s запасного: чек с тем же номером устройства есть у другой точки - не перенесён', v_pt, v_day, c.no);
      continue;
    elsif m.id is not null
          and (m.updated_at, m.status, m.pay_kind, m.total, m.fiscal_status, m.fiscal_at, m.fiscal_return_status, m.fiscal_return_at, m.fiscal_return_try_at)
              is not distinct from
              (c.updated_at, c.status, c.pay_kind, c.total, c.fiscal_status, c.fiscal_at, c.fiscal_return_status, c.fiscal_return_at, c.fiscal_return_try_at) then
      n := tandem.zapas_inc(n, 'checks_same'); continue;
    elsif v_mch then
      -- менял и рабочий: остаётся рабочий. Но налоговые факты запасного - факты: чек или возврат там уже пробит.
      v_fis := null;
      if m.id is not null and c.fiscal_status = 'ok' and m.fiscal_status is distinct from 'ok' then
        -- В налоговой - вариант запасного. Совпадает с чеком рабочего (сумма, оплата, строки) или на запасном пробит и возврат
        -- (в налоговой ноль, а чек отменён) - «пробит»; иначе «в налоговой другая сумма» (mismatch, 0065): правка закрыта,
        -- возврат отменённого - через офис.
        v_same := coalesce(m.status = 'void' and c.fiscal_return_status = 'ok', false)
                  or coalesce(m.total = c.total and m.pay_kind = c.pay_kind
                      and (select string_agg(l.item_code || ':' || trim_scale(l.qty) || ':' || trim_scale(l.price), ',' order by l.item_code, l.qty, l.price)
                             from tandem.check_lines l where l.check_id = m.id)
                          is not distinct from
                          (select string_agg((l->>'item_code') || ':' || trim_scale((l->>'qty')::numeric) || ':' || trim_scale((l->>'price')::numeric), ','
                                             order by l->>'item_code', (l->>'qty')::numeric, (l->>'price')::numeric)
                             from jsonb_array_elements(x->'lines') l), false);
        update tandem.checks set fiscal_status = case when v_same then 'ok' else 'mismatch' end, fiscal_number = c.fiscal_number, fiscal_dt = c.fiscal_dt,
               fiscal_rnm = c.fiscal_rnm, fiscal_shift = c.fiscal_shift, fiscal_url = c.fiscal_url, fiscal_offline = c.fiscal_offline,
               fiscal_error = case when not v_same then left('В налоговой пробит вариант с запасного сервера: ' || tandem.zapas_chk(c), 500) end,
               fiscal_at = c.fiscal_at,
               -- отменённый на рабочем, а в налоговой продажа есть - нужен чек возврата (как в tandem_fiscal_store)
               fiscal_return_status = case when status <> 'void' then fiscal_return_status
                                           when not v_same then 'manual'
                                           when fiscal_return_status is null or fiscal_return_status = 'check' then 'pending'
                                           else fiscal_return_status end
         where id = m.id;
        v_fis := case when v_same then 'продажа в налоговой с запасного перенесена'
                      else 'в налоговой пробит вариант запасного, он не совпадает с рабочим: чек помечен «в налоговой другая сумма», '
                           || 'исправление и возврат - через офис' end;
      end if;
      if m.id is not null and m.status = 'void' and c.fiscal_return_status = 'ok' and m.fiscal_return_status is distinct from 'ok' then
        update tandem.checks set fiscal_return_status = 'ok', fiscal_return_number = c.fiscal_return_number, fiscal_return_url = c.fiscal_return_url,
               fiscal_return_error = null, fiscal_return_at = c.fiscal_return_at, fiscal_return_try_at = null
         where id = m.id;
        v_fis := concat_ws(', ', v_fis, 'возврат в налоговой с запасного перенесён');
      end if;
      if m.id is null then
        v_hand := v_hand || format('%s, %s, чек №%s запасного: был в копии, а на рабочем его нет - не перенесён (на запасном: %s)',
                                   v_pt, v_day, c.no, tandem.zapas_chk(c));
      else
        select * into m from tandem.checks where id = m.id;
        v_hand := v_hand || format('%s, %s, чек №%s изменён и на рабочем, и на запасном - оставлен рабочий: %s; на запасном: %s%s',
                                   v_pt, v_day, m.no, tandem.zapas_chk(m), tandem.zapas_chk(c), coalesce(' (' || v_fis || ')', ''));
        if v_fis is not null and m.status = 'void' and m.fiscal_status = 'ok' and m.fiscal_return_status is distinct from 'ok' then
          v_hand := v_hand || format('%s, %s, чек №%s отменён, а возврат в налоговой не пробит - касса, вкладка «Смена», «Пробить возврат»',
                                     v_pt, v_day, m.no);
        end if;
      end if;
      continue;
    elsif m.id is null then
      v_no := c.no;
      if exists (select 1 from tandem.checks where point_id = c.point_id and check_date = c.check_date and no = c.no) then
        v_no := (select max(no) from tandem.checks where point_id = c.point_id and check_date = c.check_date) + 1;
        v_note := v_note || format('%s, %s: чек №%s запасного стал №%s - номер был занят', v_pt, v_day, c.no, v_no);
      end if;
      insert into tandem.checks (uid, point_id, check_date, no, seller, pay_kind, total, status, void_reason, edited, created_at, updated_at,
             first_total, first_pay_kind, fiscal_status, fiscal_number, fiscal_dt, fiscal_rnm, fiscal_shift, fiscal_url, fiscal_offline,
             fiscal_error, fiscal_tries, fiscal_at, fiscal_return_status, fiscal_return_number, fiscal_return_url, fiscal_return_error,
             fiscal_return_at, fiscal_return_try_at)
      values (c.uid, c.point_id, c.check_date, v_no, c.seller, c.pay_kind, coalesce(c.total, 0), c.status, c.void_reason, coalesce(c.edited, false),
             c.created_at, c.updated_at, c.first_total, c.first_pay_kind, c.fiscal_status, c.fiscal_number, c.fiscal_dt, c.fiscal_rnm,
             c.fiscal_shift, c.fiscal_url, c.fiscal_offline, c.fiscal_error, coalesce(c.fiscal_tries, 0), c.fiscal_at, c.fiscal_return_status,
             c.fiscal_return_number, c.fiscal_return_url, c.fiscal_return_error, c.fiscal_return_at, c.fiscal_return_try_at)
      returning id into v_id;
      n := tandem.zapas_inc(n, 'checks_new');
    else
      update tandem.checks set seller = c.seller, pay_kind = c.pay_kind, total = coalesce(c.total, 0), status = c.status, void_reason = c.void_reason,
             edited = coalesce(c.edited, false), updated_at = c.updated_at, first_total = c.first_total, first_pay_kind = c.first_pay_kind,
             fiscal_status = c.fiscal_status, fiscal_number = c.fiscal_number, fiscal_dt = c.fiscal_dt, fiscal_rnm = c.fiscal_rnm,
             fiscal_shift = c.fiscal_shift, fiscal_url = c.fiscal_url, fiscal_offline = c.fiscal_offline, fiscal_error = c.fiscal_error,
             fiscal_tries = greatest(m.fiscal_tries, coalesce(c.fiscal_tries, 0)), fiscal_at = c.fiscal_at,
             fiscal_return_status = c.fiscal_return_status, fiscal_return_number = c.fiscal_return_number, fiscal_return_url = c.fiscal_return_url,
             fiscal_return_error = c.fiscal_return_error, fiscal_return_at = c.fiscal_return_at, fiscal_return_try_at = c.fiscal_return_try_at
       where id = m.id;
      delete from tandem.check_lines where check_id = m.id;
      v_id := m.id;
      n := tandem.zapas_inc(n, 'checks_upd');
    end if;
    insert into tandem.check_lines (check_id, item_code, item_name, qty, price, price_list)
      select v_id, l->>'item_code', l->>'item_name', (l->>'qty')::numeric, (l->>'price')::numeric, (l->>'price_list')::numeric
        from jsonb_array_elements(x->'lines') with ordinality t(l, ord) order by ord;
    v_days := v_days || jsonb_build_object('point', c.point_id, 'date', c.check_date);
    -- Налоговая: очередь пробития живёт в планшете на адресе запасного, сюда она не приходит - касса рабочего покажет такие
    -- чеки кнопками (вкладка «Смена»), здесь - список, чтобы не искать. Отбор - как у tandem.fiscal_unfiscal.
    if exists (select 1 from tandem.points pp where pp.id = c.point_id and pp.fiscal_enabled and pp.mode = 'checks'
                  and coalesce(btrim(pp.fiscal_cashbox), '') <> ''
                  and (c.fiscal_status is not null or c.created_at >= coalesce(pp.fiscal_since, '-infinity'::timestamptz))) then
      if c.status = 'active' and c.total > 0 and c.fiscal_status is distinct from 'ok' then
        v_hand := v_hand || format('%s, %s, чек №%s не пробит в налоговой (%s) - касса, вкладка «Смена», кнопка у чека', v_pt, v_day,
                                   (select no from tandem.checks where id = v_id), coalesce(c.fiscal_status, 'не пробивался'));
      elsif c.status = 'void' and c.fiscal_status = 'ok' and c.fiscal_return_status is distinct from 'ok' then
        v_hand := v_hand || format('%s, %s, чек №%s отменён, а возврат в налоговой не пробит - касса, вкладка «Смена», «Пробить возврат»',
                                   v_pt, v_day, (select no from tandem.checks where id = v_id));
      end if;
    end if;
  end loop;

  -- ---------- внесения и изъятия: факты налоговой, без конфликтов ----------
  for x in select e from jsonb_array_elements(coalesce(p->'money', '[]'::jsonb)) e loop
    f := jsonb_populate_record(null::tandem.fiscal_money, x);
    select name into v_pt from tandem.points where id = f.point_id and not training;
    if v_pt is null then
      v_hand := v_hand || format('Внесение или изъятие %s ₸ от %s: точки «%s» на рабочем нет - не перенесено', f.sum,
                                 to_char(f.created_at at time zone 'Asia/Almaty', 'DD.MM.YYYY HH24:MI'), f.point_id); continue; end if;
    select * into mf from tandem.fiscal_money where ext = f.ext for update;
    if mf.id is null then
      insert into tandem.fiscal_money (point_id, ext, kind, sum, reason, seller, auto, ok, error, shift, data, created_at, done_at)
        values (f.point_id, f.ext, f.kind, f.sum, f.reason, f.seller, coalesce(f.auto, false), coalesce(f.ok, false), f.error, f.shift, f.data,
                f.created_at, f.done_at);
      n := tandem.zapas_inc(n, 'money_new');
    elsif coalesce(f.ok, false) and not mf.ok then
      update tandem.fiscal_money set ok = true, error = null, shift = coalesce(f.shift, shift), data = coalesce(f.data, data), done_at = f.done_at
       where id = mf.id;
      n := tandem.zapas_inc(n, 'money_upd');
    else
      n := tandem.zapas_inc(n, 'money_same');
    end if;
  end loop;

  -- ---------- отчёты точек: сдача и закрытие смены на запасном, Z-отчёты ----------
  for x in select e from jsonb_array_elements(coalesce(p->'reports', '[]'::jsonb)) e loop
    r := jsonb_populate_record(null::tandem.daily_reports, x);
    vb := case when jsonb_typeof(x->'base') = 'object' then x->'base' end;
    v_day := to_char(r.report_date, 'DD.MM.YYYY');
    select name, mode into v_pt, v_mode from tandem.points where id = r.point_id and not training;
    if v_pt is null then
      v_hand := v_hand || format('Отчёт за %s: точки «%s» на рабочем нет - не перенесён', v_day, r.point_id); continue; end if;
    select * into mr from tandem.daily_reports where point_id = r.point_id and report_date = r.report_date for update;
    -- Строку, которую на запасном трогали только чеки (отчёт не сдавали, смену не закрывали), пересоберут чеки ниже.
    if (case when v_base then (r.saved_at, r.closed_at) is distinct from ((vb->>'saved_at')::timestamptz, (vb->>'closed_at')::timestamptz)
             else coalesce(greatest(r.saved_at, r.closed_at) >= t0, false) end) then
      v_mch := case when v_base then (mr.saved_at, mr.closed_at) is distinct from ((vb->>'saved_at')::timestamptz, (vb->>'closed_at')::timestamptz)
                    else coalesce(greatest(mr.saved_at, mr.closed_at) > v_copy, false) end;
      if mr.id is not null and (mr.saved_at, mr.closed_at) is not distinct from (r.saved_at, r.closed_at) then
        n := tandem.zapas_inc(n, 'reports_same');
      elsif v_mch then
        v_hand := v_hand || format('%s, %s: отчёт сдан и на рабочем, и на запасном - оставлен рабочий. Сверьте с отчётом запасного: '
                                   || 'наличные %s ₸, Kaspi %s ₸, Народный %s ₸, пересчёт кассы %s, расходы %s ₸', v_pt, v_day,
                                   trim_scale(coalesce(r.cash, 0)), trim_scale(coalesce(r.kaspi_qr, 0)), trim_scale(coalesce(r.card, 0)),
                                   coalesce(trim_scale(r.cash_counted) || ' ₸', '-'),
                                   coalesce((select trim_scale(sum((y->>'amount')::numeric))::text from jsonb_array_elements(x->'expenses') y), '0'));
      else
        -- продажи у кассы не переносятся (их пересоберут чеки) - их позиции не проверяем
        select string_agg(distinct y->>'item_code', ', ') into v_bad
          from (select jsonb_array_elements(coalesce(x->'takeout', '[]'::jsonb))
                union all select jsonb_array_elements(case when v_mode is distinct from 'checks' then coalesce(x->'sales', '[]'::jsonb) else '[]'::jsonb end)) z(y)
         where y->>'item_code' is not null and not exists (select 1 from tandem.items i where i.code = y->>'item_code');
        if v_bad is not null then
          v_hand := v_hand || format('%s, %s: в отчёте запасного позиции %s, которых на рабочем нет - отчёт не перенесён', v_pt, v_day, v_bad);
        else
          insert into tandem.daily_reports as dr (point_id, report_date, shift_by, cash, kaspi_qr, transfer, card, qr_statement, tr_statement,
                 cash_open, cash_handed, cash_counted, comment, closed_at, first_saved_at, saved_at, created_at)
          values (r.point_id, r.report_date, r.shift_by, coalesce(r.cash, 0), coalesce(r.kaspi_qr, 0), coalesce(r.transfer, 0), coalesce(r.card, 0),
                 r.qr_statement, r.tr_statement, coalesce(r.cash_open, 0), coalesce(r.cash_handed, 0), r.cash_counted, r.comment,
                 r.closed_at, r.first_saved_at, r.saved_at, coalesce(r.created_at, now()))
          on conflict (point_id, report_date) do update set shift_by = excluded.shift_by, cash = excluded.cash, kaspi_qr = excluded.kaspi_qr,
                 transfer = excluded.transfer, card = excluded.card, qr_statement = excluded.qr_statement, tr_statement = excluded.tr_statement,
                 cash_open = excluded.cash_open, cash_handed = excluded.cash_handed, cash_counted = excluded.cash_counted, comment = excluded.comment,
                 closed_at = excluded.closed_at, first_saved_at = coalesce(dr.first_saved_at, excluded.first_saved_at),
                 saved_at = excluded.saved_at, updated_at = now()
          returning id into v_id;
          delete from tandem.cash_expenses where report_id = v_id;
          insert into tandem.cash_expenses (report_id, purpose, amount, receipt_no)
            select v_id, coalesce(y->>'purpose', ''), (y->>'amount')::numeric, y->>'receipt_no'
              from jsonb_array_elements(coalesce(x->'expenses', '[]'::jsonb)) with ordinality t(y, ord) order by ord;
          delete from tandem.takeout_lines where report_id = v_id;
          insert into tandem.takeout_lines (report_id, item_code, item_name, unit, issued, returned, price)
            select v_id, y->>'item_code', y->>'item_name', coalesce(y->>'unit', 'шт'), coalesce((y->>'issued')::numeric, 0),
                   coalesce((y->>'returned')::numeric, 0), (y->>'price')::numeric
              from jsonb_array_elements(coalesce(x->'takeout', '[]'::jsonb)) with ordinality t(y, ord) order by ord;
          if v_mode is distinct from 'checks' then   -- у кассы продажи отчёта - из чеков, их пересоберёт check_rollup ниже
            delete from tandem.sale_lines where report_id = v_id;
            insert into tandem.sale_lines (report_id, item_code, item_name, qty, price, price_list)
              select v_id, y->>'item_code', y->>'item_name', (y->>'qty')::numeric, (y->>'price')::numeric, (y->>'price_list')::numeric
                from jsonb_array_elements(coalesce(x->'sales', '[]'::jsonb)) with ordinality t(y, ord) order by ord;
          end if;
          n := tandem.zapas_inc(n, case when mr.id is null then 'reports_new' else 'reports_upd' end);
          v_days := v_days || jsonb_build_object('point', r.point_id, 'date', r.report_date);
        end if;
      end if;
    end if;
    -- Z-отчёт - факт налоговой: переносится, если на рабочем Z этого дня нет или он раньше
    if r.fiscal_z_at is not null and (case when v_base then r.fiscal_z_at is distinct from (vb->>'fiscal_z_at')::timestamptz else r.fiscal_z_at >= t0 end) then
      insert into tandem.daily_reports (point_id, report_date) values (r.point_id, r.report_date) on conflict (point_id, report_date) do nothing;
      update tandem.daily_reports set fiscal_z_at = r.fiscal_z_at, fiscal_z_shift = r.fiscal_z_shift, fiscal_z_error = null
       where point_id = r.point_id and report_date = r.report_date and (fiscal_z_at is null or fiscal_z_at < r.fiscal_z_at);
      if found then
        n := tandem.zapas_inc(n, 'z');
        v_days := v_days || jsonb_build_object('point', r.point_id, 'date', r.report_date);
      end if;
    end if;
  end loop;

  -- ---------- заявки точек (до документов: документы плана запасного закрывают день для заявок) ----------
  for x in select e from jsonb_array_elements(coalesce(p->'orders', '[]'::jsonb)) e loop
    o := jsonb_populate_record(null::tandem.orders, x);
    vb := case when jsonb_typeof(x->'base') = 'object' then x->'base' end;
    v_inb := vb is not null;
    v_day := to_char(o.for_date, 'DD.MM.YYYY');
    select name into v_pt from tandem.points where id = o.point_id and not training;
    if v_pt is null then
      v_hand := v_hand || format('Заявка на %s: точки «%s» на рабочем нет - не перенесена', v_day, o.point_id); continue; end if;
    perform pg_advisory_xact_lock(hashtext('tandem.orders:' || o.for_date::text));   -- как order_save и orders_make_docs
    select * into mo from tandem.orders where point_id = o.point_id and for_date = o.for_date for update;
    v_mch := case when v_base then (mo.id is not null) <> v_inb or (mo.id is not null and mo.updated_at is distinct from (vb->>'v')::timestamptz)
                  else coalesce(mo.updated_at > v_copy, false) end;
    if mo.id is not null and mo.updated_at = o.updated_at then n := tandem.zapas_inc(n, 'orders_same'); continue; end if;
    if v_mch then
      v_hand := v_hand || case when mo.id is null
        then format('%s, заявка на %s: на рабочем её удалили, на запасном меняли - не перенесена', v_pt, v_day)
        else format('%s, заявка на %s изменена и на рабочем, и на запасном - оставлена рабочая', v_pt, v_day) end;
      continue;
    end if;
    if tandem.order_locked(o.for_date) then
      if mo.id is not null and coalesce((select jsonb_agg(jsonb_build_object('item_code', l.item_code, 'qty', l.qty) order by l.item_code)
                                           from tandem.order_lines l where l.order_id = mo.id), '[]'::jsonb) = x->'lines' then
        n := tandem.zapas_inc(n, 'orders_same'); continue; end if;
      v_hand := v_hand || format('%s, заявка на %s: план этого дня на рабочем уже передан в производство - заявка запасного не перенесена, позвоните на кухню',
                                 v_pt, v_day);
      continue;
    end if;
    select string_agg(distinct y->>'item_code', ', ') into v_bad from jsonb_array_elements(x->'lines') y
     where not exists (select 1 from tandem.items i where i.code = y->>'item_code');
    if v_bad is not null then
      v_hand := v_hand || format('%s, заявка на %s: позиций %s на рабочем нет - не перенесена', v_pt, v_day, v_bad); continue; end if;
    insert into tandem.orders (point_id, for_date, sent_by, comment, created_at, updated_at)
      values (o.point_id, o.for_date, o.sent_by, o.comment, coalesce(o.created_at, now()), o.updated_at)
      on conflict (point_id, for_date) do update set sent_by = excluded.sent_by, comment = excluded.comment, updated_at = excluded.updated_at
      returning id into v_id;
    delete from tandem.order_lines where order_id = v_id;
    insert into tandem.order_lines (order_id, item_code, qty)
      select v_id, y->>'item_code', (y->>'qty')::numeric from jsonb_array_elements(x->'lines') y;
    n := tandem.zapas_inc(n, case when mo.id is null then 'orders_new' else 'orders_upd' end);
  end loop;

  -- заявки, которые точка убрала на запасном (только со снимком: без него удаление не видно)
  for x in select e from jsonb_array_elements(coalesce(p->'orders_deleted', '[]'::jsonb)) e loop
    v_day := to_char((x->>'for_date')::date, 'DD.MM.YYYY');
    select name into v_pt from tandem.points where id = x->>'point_id';
    perform pg_advisory_xact_lock(hashtext('tandem.orders:' || (x->>'for_date')));
    select * into mo from tandem.orders where point_id = x->>'point_id' and for_date = (x->>'for_date')::date for update;
    if mo.id is null then
      continue;
    elsif mo.updated_at is distinct from (x->>'v')::timestamptz then
      v_hand := v_hand || format('%s, заявка на %s: на запасном её убрали, а на рабочем меняли - оставлена', v_pt, v_day);
    elsif tandem.order_locked((x->>'for_date')::date) then
      v_hand := v_hand || format('%s, заявка на %s: на запасном её убрали, а план дня на рабочем уже в производстве - оставлена, позвоните на кухню', v_pt, v_day);
    else
      delete from tandem.orders where id = mo.id;
      v_note := v_note || format('%s, заявка на %s убрана, как на запасном', v_pt, v_day);
      n := tandem.zapas_inc(n, 'orders_del');
    end if;
  end loop;

  -- ---------- складские документы (в порядке проведения на запасном; описи - после продаж) ----------
  for x in select e from jsonb_array_elements(coalesce(p->'documents', '[]'::jsonb)) e loop
    d := jsonb_populate_record(null::tandem.documents, x);
    vb := case when jsonb_typeof(x->'base') = 'object' then x->'base' end;
    v_inb := vb is not null;
    v_day := to_char(d.doc_date, 'DD.MM.YYYY');
    v_num := null;
    -- заказы клиентов: связь документа с заказами (production_doc, act_at) живёт в client_orders и сюда не переносится -
    -- перенесённый документ кухня испекла бы второй раз
    if d.source_kind = 'orders' and d.source_id like '%/clients-%' then
      v_hand := v_hand || format('Документ %s от %s по заказам клиентов (%s) запасного не перенесён: на рабочем нажмите «Акт по заказам клиентов» заново',
                                 d.number, v_day, case when d.status = 'posted' then 'проведён' else 'черновик' end);
      continue;
    end if;
    select concat_ws('; ',
             case when exists (select 1 from unnest(array[d.store_from, d.store_to]) s(id)
                                where s.id is not null and not exists (select 1 from tandem.stores t where t.id = s.id)) then 'склада' end,
             case when d.counteragent_id is not null and not exists (select 1 from tandem.counteragents a where a.id = d.counteragent_id) then 'контрагента' end,
             (select 'позиций ' || string_agg(distinct y->>'item_code', ', ') from jsonb_array_elements(x->'lines') y
               where not exists (select 1 from tandem.items i where i.code = y->>'item_code'))) into v_bad;
    if v_bad <> '' then
      v_hand := v_hand || format('Документ %s от %s запасного: на рабочем нет %s - не перенесён, внесите вручную', d.number, v_day, v_bad); continue; end if;
    select * into md from tandem.documents where id = d.id for update;
    v_mch := case when v_base then (md.id is not null) <> v_inb
                                   or (md.id is not null and (md.updated_at, md.status) is distinct from ((vb->>'v')::timestamptz, vb->>'status'))
                  else coalesce(md.updated_at > v_copy, false) end;
    if md.id is null then
      if v_inb or (not v_base and d.created_at < t0) then
        v_hand := v_hand || format('Документ %s от %s был в копии, а на рабочем его удалили - не перенесён (на запасном %s)', d.number, v_day,
                                   case when d.status = 'posted' then 'проведён' else 'черновик' end);
        continue; end if;
      if d.source_kind is not null and exists (select 1 from tandem.documents where source_kind = d.source_kind and source_id = d.source_id) then
        v_hand := v_hand || format('Документ %s от %s запасного: на рабочем уже есть документ того же назначения (%s) - не перенесён, сверьте',
                                   d.number, v_day, d.source_id); continue; end if;
      if d.client_key is not null and exists (select 1 from tandem.documents where client_key = d.client_key) then
        v_hand := v_hand || format('Документ %s от %s запасного: на рабочем уже есть документ с тем же ключом - не перенесён, сверьте', d.number, v_day);
        continue; end if;
      v_do := 'new';
    elsif md.updated_at = d.updated_at then   -- переносили раньше или одинаковы
      if md.status = d.status then n := tandem.zapas_inc(n, 'docs_same'); continue; end if;
      if not (md.status = 'draft' and d.status = 'posted') then
        v_hand := v_hand || format('Документ %s от %s: на рабочем и на запасном разное проведение - сверьте вручную', md.number, v_day); continue; end if;
      v_do := 'post';   -- не провёлся в прошлый раз - ещё попытка
    elsif v_mch then
      v_hand := v_hand || format('Документ %s от %s изменён и на рабочем, и на запасном - оставлен рабочий (на рабочем %s, на запасном %s)',
                                 md.number, v_day, case when md.status = 'posted' then 'проведён' else 'черновик' end,
                                 case when d.status = 'posted' then 'проведён' else 'черновик' end);
      continue;
    elsif md.status <> 'draft' then
      v_hand := v_hand || format('Документ %s от %s проведён, а на запасном %s - сверьте вручную', md.number, v_day,
                                 case when d.status = 'posted' then 'его изменили и провели заново' else 'проведение отменили' end);
      continue;
    else
      v_do := 'upd';   -- черновик рабочего, не тронутый после копии: версия запасного
    end if;

    if v_do = 'new' then
      v_num := tandem.next_doc_number(d.doc_type, d.doc_date);
      insert into tandem.documents (id, doc_type, number, doc_date, status, store_from, store_to, counteragent_id, reason, comment, total_sum,
             created_by, created_at, updated_by, updated_at, source_kind, source_id, ext_number, ext_date, client_key)
      values (d.id, d.doc_type, v_num, d.doc_date, 'draft', d.store_from, d.store_to, d.counteragent_id, d.reason,
             concat_ws(' ', nullif(btrim(d.comment), ''), '[на запасном № ' || d.number || ']'), d.total_sum,
             (select id from tandem.users where id = d.created_by), d.created_at, (select id from tandem.users where id = d.updated_by), d.updated_at,
             d.source_kind, d.source_id, d.ext_number, d.ext_date, d.client_key);
      if v_num <> d.number then v_note := v_note || format('Документ %s от %s запасного стал %s', d.number, v_day, v_num); end if;
      n := tandem.zapas_inc(n, 'docs_new');
    elsif v_do = 'upd' then
      update tandem.documents set doc_date = d.doc_date, store_from = d.store_from, store_to = d.store_to, counteragent_id = d.counteragent_id,
             reason = d.reason, comment = d.comment, total_sum = d.total_sum, ext_number = d.ext_number, ext_date = d.ext_date,
             updated_by = (select id from tandem.users where id = d.updated_by), updated_at = d.updated_at
       where id = md.id;
      delete from tandem.document_lines where document_id = md.id;
      n := tandem.zapas_inc(n, 'docs_upd');
    end if;
    if v_do in ('new', 'upd') then
      insert into tandem.document_lines (id, document_id, line_kind, item_code, qty, unit_id, price, sum, fact_qty, calc_qty, note, sort_order)
        select coalesce((y->>'id')::uuid, gen_random_uuid()), d.id, coalesce(y->>'line_kind', 'item'), y->>'item_code', coalesce((y->>'qty')::numeric, 0),
               y->>'unit_id', (y->>'price')::numeric, (y->>'sum')::numeric, (y->>'fact_qty')::numeric, (y->>'calc_qty')::numeric, y->>'note',
               coalesce((y->>'sort_order')::int, 0)
          from jsonb_array_elements(x->'lines') y;
    end if;
    if d.status = 'posted' then
      v_inv := v_inv || jsonb_build_object('id', d.id, 'type', d.doc_type, 'posted_by', d.posted_by, 'updated_at', d.updated_at,
                                           'number', coalesce(v_num, md.number), 'day', v_day, 'late', d.doc_type = 'inventory',
                                           'stores', jsonb_build_array(d.store_from, d.store_to),
                                           'hold', nullif(concat_ws('; ', 'на запасном: ' || nullif(x->>'after', ''),
                                                                    'на рабочем после возврата: ' || (v_invm->>d.id::text)), ''));
    end if;
  end loop;

  -- проведение: сначала всё, кроме описей; описи - после продаж дней (ниже)
  for x in select e from jsonb_array_elements(v_inv) e where not (e->>'late')::boolean loop
    v_res := tandem.zapas_post(x, v_sys);
    if coalesce((v_res->>'ok')::boolean, false) then n := tandem.zapas_inc(n, 'docs_posted');
    else
      v_hand := v_hand || (v_res->>'message');
      v_fail := v_fail || array(select s::uuid from jsonb_array_elements_text(x->'stores') s);
    end if;
  end loop;

  -- ---------- деньги и продажи дней: из чеков (касса), складская продажа - по отчёту ----------
  for x in select distinct e from jsonb_array_elements(v_days) e loop
    select name, mode into v_pt, v_mode from tandem.points where id = x->>'point';
    v_day := to_char((x->>'date')::date, 'DD.MM.YYYY');
    if v_mode = 'checks' then
      v_id := tandem.check_rollup(x->>'point', (x->>'date')::date);
    else
      select id into v_id from tandem.daily_reports where point_id = x->>'point' and report_date = (x->>'date')::date;
    end if;
    continue when v_id is null;
    v_res := null;
    begin
      v_res := tandem.sale_sync(v_id);
    exception when others then
      v_res := jsonb_build_object('ok', false, 'status', 'error', 'message', sqlerrm);
    end;
    n := tandem.zapas_inc(n, 'days');
    if not coalesce((v_res->>'ok')::boolean, false) or v_res->>'status' in ('error', 'locked') then
      v_hand := v_hand || format('%s, %s: складская продажа не проведена (%s) - бэк-офис, «Провести продажи за период»', v_pt, v_day,
                                 coalesce(v_res->>'message', v_res->>'status', '?'));
      v_fail := v_fail || array(select default_store_id from tandem.points where id = x->>'point' and default_store_id is not null);
    end if;
  end loop;

  -- Описи: остаток на конец дня - уже с продажами дня. Опись здесь встаёт после всего дня, поэтому её нельзя проводить, если после
  -- пересчёта на её складе что-то двигалось (она бы это съела: приход пропал бы, продажа не списалась) или если что-то до неё не
  -- провелось - остаётся черновиком, решает человек.
  for x in select e from jsonb_array_elements(v_inv) e where (e->>'late')::boolean loop
    if x->>'hold' is not null then
      v_hand := v_hand || format('Опись %s от %s проведена на запасном, а здесь оставлена черновиком: после пересчёта в тот день двигались (%s). '
                                 || 'Проведённая сейчас, она бы это движение съела. Поправьте факт - прибавьте пришедшее и вычтите ушедшее после '
                                 || 'пересчёта - и проведите вручную', x->>'number', x->>'day', x->>'hold');
    elsif exists (select 1 from jsonb_array_elements_text(x->'stores') s where s::uuid = any(v_fail)) then
      v_hand := v_hand || format('Опись %s от %s проведена на запасном, а здесь оставлена черновиком: на её складе не провелось то, что было '
                                 || 'до неё (см. выше) - проведите её после этого', x->>'number', x->>'day');
    else
      v_res := tandem.zapas_post(x, v_sys);
      if coalesce((v_res->>'ok')::boolean, false) then n := tandem.zapas_inc(n, 'docs_posted');
      else v_hand := v_hand || (v_res->>'message'); end if;
    end if;
  end loop;

  -- документы, удалённые на запасном: удалять ли (и отменять ли проведение) - решает человек
  for x in select e from jsonb_array_elements(coalesce(p->'documents_deleted', '[]'::jsonb)) e loop
    select * into md from tandem.documents where id = (x->>'id')::uuid;
    continue when md.id is null;
    v_day := to_char(md.doc_date, 'DD.MM.YYYY');
    if (md.updated_at, md.status) is distinct from ((x->>'v')::timestamptz, x->>'status') then
      v_hand := v_hand || format('Документ %s от %s на запасном удалили, а на рабочем его меняли - оставлен, сверьте', md.number, v_day);
    elsif md.status = 'posted' then
      v_hand := v_hand || format('Документ %s от %s на запасном отменили и удалили - если так и надо, отмените проведение и удалите его и на рабочем',
                                 md.number, v_day);
    else
      v_hand := v_hand || format('Черновик %s от %s удалён на запасном - удалите и на рабочем, если он не нужен', md.number, v_day);
    end if;
  end loop;

  -- ---------- отзывы ----------
  for x in select e from jsonb_array_elements(coalesce(p->'feedback', '[]'::jsonb)) e loop
    fb := jsonb_populate_record(null::tandem.feedback, x);
    select id into v_id from tandem.feedback where created_at = fb.created_at and message = fb.message limit 1;
    if v_id is null then
      insert into tandem.feedback (created_at, source, author, role, page, message, context, status, done_at, done_by, answer)
        values (fb.created_at, fb.source, fb.author, fb.role, fb.page, fb.message, fb.context, coalesce(fb.status, 'new'), fb.done_at, fb.done_by, fb.answer);
      n := tandem.zapas_inc(n, 'feedback_new');
    elsif fb.done_at is not null then
      update tandem.feedback set status = fb.status, done_at = fb.done_at, done_by = fb.done_by, answer = fb.answer
       where id = v_id and done_at is null;
      if found then n := tandem.zapas_inc(n, 'feedback_upd'); end if;
    end if;
  end loop;

  -- ---------- реализация ----------
  for x in select e from jsonb_array_elements(coalesce(p->'realization', '[]'::jsonb)) e loop
    rl := jsonb_populate_record(null::tandem.realization_ledger, x);
    if rl.uid is null then
      v_hand := v_hand || format('Реализация от %s (%s ₸, старая запись без номера) на запасном отменена - отмените вручную',
                                 to_char(rl.entry_date, 'DD.MM.YYYY'), trim_scale(rl.delivered)); continue; end if;
    if not exists (select 1 from tandem.realization_clients where id = rl.client_id) then
      v_hand := v_hand || format('Реализация от %s (%s ₸): клиента «%s» на рабочем нет - не перенесена', to_char(rl.entry_date, 'DD.MM.YYYY'),
                                 rl.delivered, rl.client_id); continue; end if;
    select * into mrl from tandem.realization_ledger where uid = rl.uid for update;
    if mrl.id is null then
      insert into tandem.realization_ledger (entry_date, client_id, delivered, paid, returned, note, created_by, created_at, uid,
             cancelled_at, cancel_reason, cancelled_by)
        values (rl.entry_date, rl.client_id, rl.delivered, rl.paid, rl.returned, rl.note, rl.created_by, rl.created_at, rl.uid,
                rl.cancelled_at, rl.cancel_reason, rl.cancelled_by);
      n := tandem.zapas_inc(n, 'realization_new');
    elsif rl.cancelled_at is not null and mrl.cancelled_at is null then
      update tandem.realization_ledger set cancelled_at = rl.cancelled_at, cancel_reason = rl.cancel_reason, cancelled_by = rl.cancelled_by
       where id = mrl.id;
      n := tandem.zapas_inc(n, 'realization_upd');
    else
      n := tandem.zapas_inc(n, 'realization_same');
    end if;
  end loop;

  return jsonb_build_object('ok', true, 't0', t0, 'copy', p->>'copy', 'copy_at', p->>'copy_at', 'has_base', v_base, 'made', p->>'made', 'n', n,
    'days', (select coalesce(jsonb_agg(distinct e), '[]'::jsonb) from jsonb_array_elements(v_days) e),
    'notes', to_jsonb(v_note), 'manual', to_jsonb(v_hand), 'other', coalesce(p->'other', '[]'::jsonb));
end $$;

-- Провести перенесённый документ: тем, кто провёл на запасном (если он здесь есть и у него есть право), иначе - системой.
-- Удалось - updated_at как на запасном (повтор узнаёт документ); нет - пометка у документа и строка для «сверить вручную».
create or replace function tandem.zapas_post(x jsonb, p_sys tandem.users) returns jsonb language plpgsql
  set search_path to 'tandem', 'public' as $$
declare
  v_user tandem.users;
  v_res  jsonb;
begin
  select * into v_user from tandem.users where id = (x->>'posted_by')::uuid and active;
  if v_user.id is null or not tandem.office_can(v_user.role, 'doc:' || (x->>'type'), 'edit') then v_user := p_sys; end if;
  begin
    v_res := tandem.doc_post((x->>'id')::uuid, v_user);
    if not coalesce((v_res->>'ok')::boolean, false) then raise exception using errcode = 'P0001', message = 'zapas: не проведён'; end if;
  exception when others then
    if v_res is null then v_res := jsonb_build_object('ok', false, 'message', sqlerrm); end if;
  end;
  if coalesce((v_res->>'ok')::boolean, false) then
    update tandem.documents set updated_at = (x->>'updated_at')::timestamptz, sync_note = null where id = (x->>'id')::uuid;
    return jsonb_build_object('ok', true);
  end if;
  update tandem.documents set sync_note = 'Проведён на запасном сервере, здесь не провёлся: ' || coalesce(v_res->>'message', v_res->>'error', '?')
   where id = (x->>'id')::uuid;
  return jsonb_build_object('ok', false, 'message', format('Документ %s от %s проведён на запасном, а здесь не проводится: %s - проведите вручную',
                                                          x->>'number', x->>'day', coalesce(v_res->>'message', v_res->>'error', '?')));
end $$;

-- Отчёт людям: строки текста
create or replace function tandem.zapas_text(r jsonb) returns jsonb language plpgsql stable set search_path to 'tandem', 'public' as $$
declare
  t text[] := '{}';
  k jsonb := coalesce(r->'n', '{}'::jsonb);
  v text;
begin
  if not coalesce((r->>'ok')::boolean, false) then
    return jsonb_build_array('Ошибка: ' || coalesce(r->>'message', r->>'error', 'неизвестно')); end if;
  t := t || case when coalesce((r->>'applied')::boolean, false) then 'Перенесено в рабочую базу.'
                 else 'Проба: рабочая база не изменилась. Перенос - тот же запуск с --perenesti.' end;
  if r ? 'before' then t := t || ('Эту аварию уже переносили ' || (r->>'before') || ': перенос второй раз не пойдёт.'); end if;
  t := t || ('Запасной работал с ' || coalesce(to_char((r->>'t0')::timestamptz at time zone 'Asia/Almaty', 'DD.MM.YYYY HH24:MI'), '?')
             || coalesce(', копия от ' || nullif(r->>'copy', ''), ''));
  if not coalesce((r->>'has_base')::boolean, false) then
    t := t || ('Снимка копии нет (запасной поднят старым сценарием): «менял ли рабочий» - по времени, всё изменённое на рабочем после '
               || coalesce(to_char((r->>'copy_at')::timestamptz at time zone 'Asia/Almaty', 'DD.MM.YYYY HH24:MI'), '?') || ' - в «сверить вручную».');
  end if;
  t := t || format('Чеки: новых %s, обновлено %s, уже были %s', coalesce(k->>'checks_new', '0'), coalesce(k->>'checks_upd', '0'), coalesce(k->>'checks_same', '0'));
  t := t || format('Внесения и изъятия: новых %s, обновлено %s', coalesce(k->>'money_new', '0'), coalesce(k->>'money_upd', '0'));
  t := t || format('Отчёты точек: новых %s, обновлено %s, уже были %s; Z-отчётов %s', coalesce(k->>'reports_new', '0'), coalesce(k->>'reports_upd', '0'),
                   coalesce(k->>'reports_same', '0'), coalesce(k->>'z', '0'));
  t := t || format('Заявки: новых %s, обновлено %s, убрано %s, уже были %s', coalesce(k->>'orders_new', '0'), coalesce(k->>'orders_upd', '0'),
                   coalesce(k->>'orders_del', '0'), coalesce(k->>'orders_same', '0'));
  t := t || format('Складские документы: новых %s, обновлено %s, проведено %s, уже были %s', coalesce(k->>'docs_new', '0'), coalesce(k->>'docs_upd', '0'),
                   coalesce(k->>'docs_posted', '0'), coalesce(k->>'docs_same', '0'));
  t := t || format('Отзывы: новых %s, закрыто %s; реализация: новых %s, отмен %s', coalesce(k->>'feedback_new', '0'), coalesce(k->>'feedback_upd', '0'),
                   coalesce(k->>'realization_new', '0'), coalesce(k->>'realization_upd', '0'));
  select string_agg(coalesce(p.name, e->>'point') || ' ' || to_char((e->>'date')::date, 'DD.MM.YYYY'), ', ' order by e->>'date', p.name) into v
    from jsonb_array_elements(coalesce(r->'days', '[]'::jsonb)) e left join tandem.points p on p.id = e->>'point';
  if v is not null then t := t || ('Пересобраны деньги и продажи: ' || v); end if;
  if jsonb_array_length(coalesce(r->'notes', '[]'::jsonb)) > 0 then
    t := t || 'Заметки:'::text;
    t := t || array(select '  - ' || e from jsonb_array_elements_text(r->'notes') e);
  end if;
  if jsonb_array_length(coalesce(r->'manual', '[]'::jsonb)) > 0 then
    t := t || 'СВЕРИТЬ ВРУЧНУЮ:'::text;
    t := t || array(select '  - ' || e from jsonb_array_elements_text(r->'manual') e);
  else
    t := t || 'Сверять вручную нечего.'::text;
  end if;
  if jsonb_array_length(coalesce(r->'other', '[]'::jsonb)) > 0 then
    t := t || 'На запасном меняли, сюда не переносится - повторите руками:'::text;
    t := t || array(select '  - ' || (e->>'t') || ': ' || (e->>'n')
                           || coalesce(' (' || (select string_agg(l, ', ') from jsonb_array_elements_text(e->'labels') l)
                                       || case when (e->>'n')::int > jsonb_array_length(coalesce(e->'labels', '[]'::jsonb)) then ' и др.' else '' end || ')', '')
                      from jsonb_array_elements(r->'other') e);
  end if;
  return to_jsonb(t);
end $$;

drop function if exists tandem.zapas_import(jsonb, boolean);
create or replace function tandem.zapas_import(p jsonb, p_apply boolean default false)
returns jsonb language plpgsql set search_path to 'tandem', 'public' as $$
declare
  v_rep    jsonb;
  v_before timestamptz;
begin
  if p is null or p->>'kind' is distinct from 'tandem-zapas' then
    v_rep := tandem.err('validation', 'Это не выгрузка запасного сервера (server/zapas/vygruzka.sql)');
  elsif coalesce(p->>'v', '') <> '2' then
    v_rep := tandem.err('validation', 'Выгрузка другой версии (' || coalesce(p->>'v', 'без версии') || '), нужна 2 - снимите её заново');
  elsif p->>'t0' is null then
    v_rep := tandem.err('validation', 'В выгрузке нет начала работы запасного (t0)');
  else
    perform pg_advisory_xact_lock(hashtext('tandem.zapas_import'));
    select applied_at into v_before from tandem.zapas_imports where t0 = (p->>'t0')::timestamptz;
    if p_apply and v_before is not null then
      v_rep := tandem.err('validation', 'Эту аварию уже переносили ' || to_char(v_before at time zone 'Asia/Almaty', 'DD.MM.YYYY HH24:MI')
                          || ': второй перенос вернул бы то, что на рабочем удалили после переноса. Что сейчас отличается, покажет проба');
    else
      begin
        v_rep := tandem.zapas_apply(p);
        -- проба: всё сделано и откатывается вместе с этим блоком, отчёт остаётся в переменной
        if not p_apply then raise exception using errcode = 'P0001', message = 'zapas: проба'; end if;
      exception when others then
        if sqlerrm is distinct from 'zapas: проба' then raise; end if;
      end;
      if p_apply then
        insert into tandem.zapas_imports (t0, made, n) values ((p->>'t0')::timestamptz, (p->>'made')::timestamptz, v_rep->'n');
      end if;
      v_rep := v_rep || jsonb_build_object('applied', p_apply);
      if v_before is not null then v_rep := v_rep || jsonb_build_object('before', to_char(v_before at time zone 'Asia/Almaty', 'DD.MM.YYYY HH24:MI')); end if;
    end if;
  end if;
  return v_rep || jsonb_build_object('text', tandem.zapas_text(v_rep));
end $$;

revoke all on table tandem.zapas_imports from public;
revoke all on function tandem.zapas_inc(jsonb, text) from public;
revoke all on function tandem.zapas_chk(tandem.checks) from public;
revoke all on function tandem.zapas_apply(jsonb) from public;
revoke all on function tandem.zapas_post(jsonb, tandem.users) from public;
revoke all on function tandem.zapas_text(jsonb) from public;
revoke all on function tandem.zapas_import(jsonb, boolean) from public;
