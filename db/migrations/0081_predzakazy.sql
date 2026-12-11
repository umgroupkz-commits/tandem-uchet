-- 0081: предзаказы (11.12.2026). Заказы клиентов, в том числе на праздники, магазин ведёт в программе вместо бумажек:
-- точка записывает заказ сама (канал 'manual', в ту же таблицу, что заказы бота из WhatsApp), видит календарь месяца,
-- заказы дня и «Что приготовить» - все блюда дня одним списком, сеты разложены по техкарте. Бот ручной заказ не трогает:
-- у него нет диалога WhatsApp (uzel_dialog_id пуст), а бот (bot/src/watcher.ts) такие заказы пропускает целиком.
--   corder_new   - ручной заказ: правила те же, что у бота (corder_check); имя и телефон обязательны, телефон приводится
--                  к 7XXXXXXXXXX; статус сразу «подтверждён», «ждёт предоплаты» или «оплачен»; повтор с тем же uid - тот же заказ.
--   corder_month - число заказов и сумма по дням месяца; corder_day - заказы дня и сводка; corder_prep - сама сводка.
--   corder_edit  - у ручного заказа правятся и при предоплате состав, дата, время (сумму назвал сам магазин), а также имя
--                  и телефон; у заказа бота - как раньше.
--   corder_set_status - выдача ручного заказа в одно касание: самовывоз сразу «выдан», доставка сразу «передан курьеру».
--   orders_report - план кухни получает clients_prep: что приготовить по заказам клиентов с разложенными сетами.

alter table tandem.client_orders drop constraint if exists client_orders_channel_check;
alter table tandem.client_orders add constraint client_orders_channel_check check (channel in ('whatsapp', 'manual'));

alter table tandem.client_order_moves add column if not exists only_manual boolean not null default false;
comment on column tandem.client_order_moves.only_manual is '0081: шаг только для заказа, записанного вручную (channel = manual)';
insert into tandem.client_order_moves (status_from, status_to, kinds, need, only_kind, only_manual) values
  ('confirmed', 'issued', '{point}', 'pay', 'pickup', true),
  ('paid', 'issued', '{point}', 'pay', 'pickup', true),
  ('cooking', 'issued', '{point}', 'pay', 'pickup', true),
  ('assembled', 'issued', '{point}', 'pay', 'pickup', true),
  ('confirmed', 'handed_to_courier', '{point}', 'courier', 'delivery', true),
  ('paid', 'handed_to_courier', '{point}', 'courier', 'delivery', true),
  ('cooking', 'handed_to_courier', '{point}', 'courier', 'delivery', true)
on conflict do nothing;

-- Телефон клиента: «8 701 123 45 67» и «+7 (701) 123-45-67» -> 77011234567, «701 123 45 67» (10 цифр) -> 77011234567;
-- иностранный номер с кодом страны (11-15 цифр) - как есть. Иначе null.
create or replace function tandem.corder_phone(p text)
returns text language sql immutable set search_path to 'tandem', 'public' as $$
  select case when d ~ '^8[0-9]{10}$' then '7' || substr(d, 2)
              when d ~ '^[0-9]{10}$' then '7' || d
              when d ~ '^[0-9]{11,15}$' then d end
    from (select regexp_replace(coalesce(p, ''), '\D', '', 'g') d) x
$$;

create or replace function tandem.corder_new(p_point text, payload jsonb, p_kind text, p_by text)
returns jsonb language plpgsql set search_path to 'tandem', 'public' as $$
declare
  v_uid    uuid;
  v_by     text := left(nullif(btrim(coalesce(p_by, '')), ''), 100);
  v_name   text := left(nullif(btrim(coalesce(payload->>'client_name', '')), ''), 100);
  v_phone  text := tandem.corder_phone(payload->>'client_phone');
  v_status text := case coalesce(nullif(payload->>'prepay', ''), 'none')
                     when 'none' then 'confirmed' when 'wait' then 'awaiting_prepay' when 'paid' then 'paid' end;
  v_q      jsonb;
  v_day    date := tandem.local_now()::date;
  v_id     bigint;
  v_no     int;
begin
  begin v_uid := (payload->>'uid')::uuid; exception when others then v_uid := null; end;
  if v_uid is null then return tandem.err('validation', 'Нужен uid заказа'); end if;
  if v_by is null then return tandem.err('validation', 'Кто принял заказ - впишите своё имя'); end if;
  -- та же блокировка, что у бота: повтор с тем же uid ждёт первый вызов, номер дня не двоится
  perform pg_advisory_xact_lock(hashtext('tandem.client_orders:create'));
  select id into v_id from tandem.client_orders where uid = v_uid and (p_point is null or point_id = p_point);
  if v_id is not null then return jsonb_build_object('ok', true, 'repeat', true, 'order', tandem.corder_json(v_id)); end if;
  if exists (select 1 from tandem.client_orders where uid = v_uid) then return tandem.err('validation', 'Нужен новый uid заказа'); end if;
  if v_name is null then return tandem.err('validation', 'Укажите имя клиента'); end if;
  if v_phone is null then return tandem.err('validation', 'Телефон клиента - 10 или 11 цифр, например 8 701 123 45 67'); end if;
  if v_status is null then return tandem.err('validation', 'Предоплата - без предоплаты, ждёт предоплаты или получена'); end if;
  v_q := tandem.corder_check(payload || jsonb_build_object('point_id', p_point));
  if not coalesce((v_q->>'ok')::boolean, false) then return v_q; end if;
  v_q := v_q->'quote';
  select coalesce(max(no), 0) + 1 into v_no from tandem.client_orders where no_date = v_day;
  insert into tandem.client_orders (uid, no, no_date, point_id, channel, client_phone, client_name, lang, kind, address, comment,
                                    for_date, ready_by, total, prepay_suggested, prepay_required, status, confirmed_by, confirmed_at)
  values (v_uid, v_no, v_day, v_q->>'point_id', 'manual', v_phone, v_name, 'ru', v_q->>'kind', left(v_q->>'address', 300),
          left(nullif(btrim(coalesce(payload->>'comment', '')), ''), 500), (v_q->>'for_date')::date, (v_q->>'ready_by')::time,
          (v_q->>'total')::numeric, (v_q->>'prepay_suggested')::boolean, v_status in ('awaiting_prepay', 'paid'), v_status, v_by, now())
  returning id into v_id;
  insert into tandem.client_order_lines (order_id, item_code, title, unit, qty, price, sum)
    select v_id, l->>'item_code', l->>'title', l->>'unit', (l->>'qty')::numeric, (l->>'price')::numeric, (l->>'sum')::numeric
      from jsonb_array_elements(v_q->'lines') l;
  perform tandem.corder_event(v_id, null, v_status, p_kind, v_by, jsonb_build_object('manual', true));
  return jsonb_build_object('ok', true, 'order', tandem.corder_json(v_id));
end $$;

-- «Что приготовить»: строки заказов дня в заданных статусах. Строка с единицей «сет» раскладывается по действующей
-- техкарте позиции на дату (сетов × нетто / выход); упаковка (товар без техкарты, не в продаже) не показывается;
-- сет без техкарты остаётся строкой с пометкой no_chart. Сводка - по позиции и единице: всего и «из них в сетах».
create or replace function tandem.corder_prep(p_point text, p_date date, p_statuses text[], p_training boolean)
returns jsonb language sql stable set search_path to 'tandem', 'public' as $$
  with ln as (
    select l.item_code, l.unit, l.qty
      from tandem.client_order_lines l
      join tandem.client_orders o on o.id = l.order_id
      join tandem.points p on p.id = o.point_id
     where o.for_date = p_date and o.status = any(p_statuses) and coalesce(p.training, false) = p_training
       and (p_point is null or o.point_id = p_point)),
  st as (
    select ln.item_code, sum(ln.qty) qty, tandem.active_chart(ln.item_code, p_date) chart
      from ln where ln.unit = 'сет' group by ln.item_code),
  parts as (
    select ln.item_code, ln.unit, ln.qty, 0::numeric in_sets, ln.unit = 'сет' no_chart
      from ln left join st on st.item_code = ln.item_code
     where ln.unit <> 'сет' or st.chart is null
    union all
    select cl.ingredient_code, i.unit_id, st.qty * coalesce(nullif(cl.netto, 0), cl.brutto) / c.output_amount,
           st.qty * coalesce(nullif(cl.netto, 0), cl.brutto) / c.output_amount, false
      from st join tandem.charts c on c.id = st.chart
      join tandem.chart_lines cl on cl.chart_id = c.id
      join tandem.items i on i.code = cl.ingredient_code
     where c.output_amount > 0
       and not (i.item_type in ('goods', 'service') and not i.for_sale and tandem.active_chart(i.code, p_date) is null)),
  agg as (
    select x.item_code, x.unit, round(sum(x.qty), 3) qty, round(sum(x.in_sets), 3) in_sets, bool_or(x.no_chart) no_chart,
           coalesce((select m.title_ru from tandem.order_menu m where m.item_code = x.item_code),
                    (select coalesce(nullif(btrim(i.sale_name), ''), i.name) from tandem.items i where i.code = x.item_code), x.item_code) name
      from parts x group by x.item_code, x.unit)
  select jsonb_build_object(
    'items', coalesce((select jsonb_agg(jsonb_build_object('item_code', a.item_code, 'name', a.name, 'unit', a.unit, 'qty', a.qty,
               'in_sets', a.in_sets, 'no_chart', a.no_chart) order by a.no_chart, a.name) from agg a), '[]'::jsonb),
    'sets', coalesce((select jsonb_agg(jsonb_build_object('item_code', s.item_code, 'qty', s.qty, 'has_chart', s.chart is not null,
               'name', coalesce((select m.title_ru from tandem.order_menu m where m.item_code = s.item_code), s.item_code)) order by s.item_code)
             from st s), '[]'::jsonb))
$$;

-- Календарь: по дням месяца - заказы без отказов и отмен, их сумма, сколько ждут подтверждения (new) и предоплаты.
create or replace function tandem.corder_month(p_point text, p_month text, p_training boolean)
returns jsonb language plpgsql stable set search_path to 'tandem', 'public' as $$
declare v_m date := case when coalesce(p_month, '') ~ '^\d{4}-\d{2}$' then tandem.to_date(p_month || '-01') end;
begin
  if v_m is null then return tandem.err('validation', 'Месяц - в виде ГГГГ-ММ'); end if;
  return jsonb_build_object('ok', true, 'month', to_char(v_m, 'YYYY-MM'),
    'days', coalesce((select jsonb_agg(jsonb_build_object('date', x.d, 'n', x.n, 'sum', x.s, 'new', x.nw, 'wait', x.w) order by x.d) from (
      select o.for_date d, count(*) n, sum(o.total) s, count(*) filter (where o.status = 'new') nw,
             count(*) filter (where o.status = 'awaiting_prepay') w
        from tandem.client_orders o join tandem.points p on p.id = o.point_id
       where o.for_date >= v_m and o.for_date < (v_m + interval '1 month')::date
         and o.status not in ('rejected', 'cancelled') and coalesce(p.training, false) = p_training
         and (p_point is null or o.point_id = p_point)
       group by o.for_date) x), '[]'::jsonb));
end $$;

-- День: все заказы (отказы и отмены - в конце) и «Что приготовить» без отказов и отмен.
create or replace function tandem.corder_day(p_point text, p_date date, p_training boolean)
returns jsonb language plpgsql stable set search_path to 'tandem', 'public' as $$
begin
  if p_date is null then return tandem.err('validation', 'Дата - в виде ГГГГ-ММ-ДД'); end if;
  return jsonb_build_object('ok', true, 'date', p_date,
    'orders', coalesce((select jsonb_agg(tandem.corder_json(o.id) order by o.status in ('rejected', 'cancelled'), o.ready_by, o.no)
                          from tandem.client_orders o join tandem.points p on p.id = o.point_id
                         where o.for_date = p_date and coalesce(p.training, false) = p_training
                           and (p_point is null or o.point_id = p_point)), '[]'::jsonb),
    'prep', tandem.corder_prep(p_point, p_date, array['new', 'awaiting_prepay', 'paid', 'confirmed', 'cooking', 'assembled',
              'handed_to_courier', 'on_the_way', 'delivered', 'awaiting_pickup', 'issued', 'not_collected'], p_training));
end $$;

revoke all on function tandem.corder_phone(text) from public;
revoke all on function tandem.corder_new(text, jsonb, text, text) from public;
revoke all on function tandem.corder_prep(text, date, text[], boolean) from public;
revoke all on function tandem.corder_month(text, text, boolean) from public;
revoke all on function tandem.corder_day(text, date, boolean) from public;

-- Правка тела существующих функций: каждый образец должен найтись ровно один раз; уже наложенное (метка 0081) - пропуск.
create or replace function pg_temp.mig0081(p_fn text, p_pairs text[]) returns void language plpgsql as $f$
declare v text; n int; i int;
begin
  v := pg_get_functiondef(p_fn::regprocedure);
  if position('/* 0081 */' in v) > 0 then return; end if;
  for i in 1 .. array_length(p_pairs, 1) / 2 loop
    n := (length(v) - length(replace(v, p_pairs[2 * i - 1], ''))) / length(p_pairs[2 * i - 1]);
    if n <> 1 then raise exception '0081: в % образец № % найден % раз', p_fn, i, n; end if;
    v := replace(v, p_pairs[2 * i - 1], p_pairs[2 * i]);
  end loop;
  execute v;
end $f$;

-- Выдача в одно касание - только у ручного заказа: у заказа бота клиент ждёт сообщение «готов к выдаче», и для него
-- этих шагов нет вовсе (ответ «уже в другом статусе», как раньше)
select pg_temp.mig0081('tandem.corder_set_status(bigint,text,text,text,jsonb,text)', array[
$a$  select * into t from tandem.client_order_moves where status_from = o.status and status_to = p_to;$a$,
$b$  select * into t from tandem.client_order_moves where status_from = o.status and status_to = p_to
     and (not only_manual or o.channel = 'manual');   /* 0081 */$b$]);

-- Точка: запись заказа, календарь и день - только точке выдачи заказов, имя того, кто принял, обязательно
select pg_temp.mig0081('tandem.corder_point(text,text,jsonb)', array[
$a$  if action in ('cmenu_point_list', 'cmenu_stop') and not v_pickup then$a$,
$b$  if action in ('corder_new', 'corder_month', 'corder_day') then   /* 0081 */
    if not v_pickup then return tandem.err('forbidden', 'Эта точка заказы клиентов не принимает'); end if;
    if action = 'corder_new' then
      if nullif(btrim(coalesce(payload->>'seller', '')), '') is null then
        return tandem.err('validation', 'Кто принял заказ - впишите своё имя'); end if;
      return tandem.corder_new(p_point, payload - 'pin' - 'point_id' - 'seller', 'point', v_by);
    end if;
    if action = 'corder_month' then
      return tandem.corder_month(p_point, payload->>'month', coalesce((select training from tandem.points where id = p_point), false));
    end if;
    return tandem.corder_day(p_point, tandem.to_date(payload->>'date'), coalesce((select training from tandem.points where id = p_point), false));
  end if;
  if action in ('cmenu_point_list', 'cmenu_stop') and not v_pickup then$b$]);

select pg_temp.mig0081('public.tandem_api(text,jsonb)', array[
$a$'order_save','corder_list','corder_get','corder_status','corder_edit','cmenu_point_list','cmenu_stop') then$a$,
$b$'order_save','corder_list','corder_get','corder_status','corder_edit','cmenu_point_list','cmenu_stop','corder_new','corder_month','corder_day') then   /* 0081 */$b$,
$a$  if action in ('corder_list','corder_get','corder_status','corder_edit','cmenu_point_list','cmenu_stop') then$a$,
$b$  if action in ('corder_list','corder_get','corder_status','corder_edit','cmenu_point_list','cmenu_stop','corder_new','corder_month','corder_day') then$b$]);

-- Бэк-офис: календарь и день (раздел «Заказы клиентов», просмотр); учебная учётка видит только учебные точки
select pg_temp.mig0081('tandem.office_corders(text,jsonb,tandem.users)', array[
$a$  if action = 'corder_status' then return tandem.corder_set_status(v_id, payload->>'to', 'office', v_user.name, payload, null); end if;$a$,
$b$  if action = 'corder_cal_get' then   /* 0081 */
    return tandem.corder_month(nullif(payload->>'point_id', ''), payload->>'month', coalesce(v_user.training, false));
  end if;
  if action = 'corder_day_get' then
    return tandem.corder_day(nullif(payload->>'point_id', ''), tandem.to_date(payload->>'date'), coalesce(v_user.training, false));
  end if;
  if action = 'corder_status' then return tandem.corder_set_status(v_id, payload->>'to', 'office', v_user.name, payload, null); end if;$b$]);

-- Правка: ручной заказ с предоплатой правится целиком; имя и телефон - только у ручного заказа
select pg_temp.mig0081('tandem.corder_edit(bigint,jsonb,text,text,text)', array[
$a$  pl       tandem.client_order_lines;
begin$a$,
$b$  pl       tandem.client_order_lines;
  v_name   text;      /* 0081 */
  v_phone  text;
  v_who    boolean := false;
begin$b$,
$a$    return tandem.err('validation', 'Заказ уже готовится - правка только словами с кухней'); end if;
$a$,
$b$    return tandem.err('validation', 'Заказ уже готовится - правка только словами с кухней'); end if;
  -- 0081: имя и телефон клиента - только у ручного заказа (у заказа бота это номер WhatsApp); пустое имя не стирает прежнее
  if payload ? 'client_name' or payload ? 'client_phone' then
    if o.channel <> 'manual' then
      return tandem.err('validation', 'Имя и телефон клиента меняются только у заказа, записанного вручную'); end if;
    v_name := coalesce(left(nullif(btrim(coalesce(payload->>'client_name', '')), ''), 100), o.client_name);
    v_phone := case when payload ? 'client_phone' then tandem.corder_phone(payload->>'client_phone') else o.client_phone end;
    if v_phone is null then return tandem.err('validation', 'Телефон клиента - 10 или 11 цифр, например 8 701 123 45 67'); end if;
    v_who := v_name is distinct from o.client_name or v_phone is distinct from o.client_phone;
  end if;
$b$,
$a$  if v_big and o.status in ('awaiting_prepay', 'paid') then$a$,
$b$  if v_big and o.status in ('awaiting_prepay', 'paid') and o.channel <> 'manual' then$b$,
$a$  -- в журнале - что было и что стало: деньги и текст бота восстанавливаются по журналу$a$,
$b$  if v_who then
    update tandem.client_orders set client_name = v_name, client_phone = v_phone, updated_at = now() where id = o.id;
  end if;
  -- в журнале - что было и что стало: деньги и текст бота восстанавливаются по журналу$b$,
$a$'address_from', o.address, 'address_to', n.address)) from tandem.client_orders n where n.id = o.id));$a$,
$b$'address_from', o.address, 'address_to', n.address,
    'client_name_from', case when v_who then o.client_name end, 'client_name_to', case when v_who then n.client_name end,
    'client_phone_from', case when v_who then o.client_phone end, 'client_phone_to', case when v_who then n.client_phone end))
    from tandem.client_orders n where n.id = o.id));$b$]);

-- План кухни: что приготовить по заказам клиентов (кухонные статусы), сеты разложены
select pg_temp.mig0081('tandem.orders_report(date,uuid)', array[
$a$    'client_orders', (select coalesce(jsonb_agg(jsonb_build_object('id', o.id, 'no', o.no, 'point_id', o.point_id, 'point_name', p.name,$a$,
$b$    'clients_prep', tandem.corder_prep(null, p_for_date, tandem.corder_kitchen(), me.tr),   /* 0081 */
    'client_orders', (select coalesce(jsonb_agg(jsonb_build_object('id', o.id, 'no', o.no, 'point_id', o.point_id, 'point_name', p.name,$b$]);
