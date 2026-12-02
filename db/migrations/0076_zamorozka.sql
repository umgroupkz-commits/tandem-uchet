-- 0076: заморозка. Выпечку для точек делают партиями и морозят, а потом отгружают по заявкам. До этой правки кнопка
-- «Создать производство и перемещения» ставила в акт всё заявленное, и сырьё замороженной партии списывалось второй раз.
-- Теперь заявку сначала закрывает готовое, которое уже лежит на складе кухни, а в акт идёт только нехватка:
--   «Со склада» = сколько заявленного закроет остаток кухни (само; можно уменьшить руками, больше остатка нельзя);
--   «Испечь»    = заявлено - со склада; акт производства - на выпуск, если он отмечен, иначе на «Испечь»;
--   на точки    = заявленное, но не больше, чем «со склада» + выпуск. Выпекли больше - лишнее остаётся на складе кухни
--                 (раньше всё выпеченное делилось по точкам), выпекли меньше - делится по заявкам, как и было.
-- Остаток считается за вычетом обещанного черновиками перемещений других дней плана. Взятое со склада запоминается в
-- order_plan.used_qty при создании документов: «Досоздать документы» и план дня после проведения опираются на него, а не
-- на опустевший склад. Дни, документы которых созданы до 0076, считаются по-старому (со склада - 0).
-- Партию в морозилку заводят обычным актом производства на склад кухни.

alter table tandem.order_plan add column if not exists take_qty numeric;   -- «со склада» руками; пусто - считает программа
alter table tandem.order_plan add column if not exists used_qty numeric;   -- сколько взяли со склада, когда создали документы
do $c$ begin
  if not exists (select 1 from pg_constraint where conname = 'order_plan_take_qty_check') then
    alter table tandem.order_plan add constraint order_plan_take_qty_check check (take_qty >= 0);
  end if;
end $c$;

-- Сколько готового на складе кухни свободно для заявок дня: остаток минус обещанное черновиками других дней плана
-- (перемещения за вычетом акта того же дня: акт ещё привезёт своё).
create or replace function tandem.order_stock(p_store uuid, p_item text, p_for_date date)
 returns numeric
 language sql
 stable
 set search_path to 'tandem', 'public'
as $function$
  select greatest(0,
    coalesce((select sb.qty from tandem.stock_balances sb where sb.store_id = p_store and sb.item_code = p_item), 0)
    - coalesce((select sum(greatest(0, x.net)) from (
        select sum(case when d.doc_type = 'transfer' then l.qty else -l.qty end) as net
          from tandem.documents d join tandem.document_lines l on l.document_id = d.id and l.line_kind = 'item'
         where d.source_kind = 'orders' and d.status = 'draft' and d.doc_type in ('transfer', 'production')
           and d.store_from = p_store and l.item_code = p_item
           and d.source_id not like '%/clients-%' and split_part(d.source_id, '/', 1) <> p_for_date::text
         group by split_part(d.source_id, '/', 1)) x), 0))
$function$;

-- План дня по позициям: заявлено, свободно на кухне, взять со склада, испечь, выпуск. Один расчёт на отчёт и документы.
create or replace function tandem.order_plan_calc(p_for_date date, p_store uuid, p_training boolean)
 returns table(item_code text, qty numeric, stock numeric, take numeric, bake numeric, fact numeric, take_set numeric)
 language sql
 stable
 set search_path to 'tandem', 'public'
as $function$
  with o as (
    select l.item_code, sum(l.qty) as qty
      from tandem.order_lines l join tandem.orders o on o.id = l.order_id join tandem.points p on p.id = o.point_id
     where o.for_date = p_for_date and p.training = p_training group by l.item_code
  ), s as (
    select o.item_code, o.qty, i.unit_id in ('шт', 'порц') as whole, pl.fact_qty, pl.take_qty, pl.used_qty,
           case when p_store is null then 0 else tandem.order_stock(p_store, o.item_code, p_for_date) end as stock
      from o join tandem.items i on i.code = o.item_code
      left join tandem.order_plan pl on pl.for_date = p_for_date and pl.item_code = o.item_code
  ), k as (
    select s.*, case when tandem.order_locked(p_for_date) then coalesce(s.used_qty, 0)
                     else least(s.qty, s.stock, coalesce(s.take_qty, s.stock)) end as t0 from s
  ), m as (
    select k.*, case when k.whole then floor(k.t0) else trunc(k.t0, 3) end as take from k
  )
  select m.item_code, m.qty, m.stock, m.take, m.qty - m.take, m.fact_qty, m.take_qty from m
$function$;

create or replace function tandem.orders_make_docs(p_for_date date, p_user tandem.users, p_force boolean default false, p_store uuid default null::uuid)
 returns jsonb
 language plpgsql
 set search_path to 'tandem', 'public'
as $function$
declare
  v_tr    boolean := coalesce(p_user.training, false);   -- 0066: чей план - учебный или рабочий
  v_store uuid := coalesce(p_store, nullif((select value from tandem.settings
                                             where key = case when coalesce(p_user.training, false) then 'training_orders_store_id' else 'orders_store_id' end), '')::uuid);
  v_lines jsonb;
  v_r     jsonb;
  v_made  int := 0;
  v_skip  text := '';
  v_bad   text;
  pt      record;
begin
  perform pg_advisory_xact_lock(hashtext('tandem.orders:' || p_for_date::text));
  if p_store is not null and not exists (select 1 from tandem.stores where id = p_store and active) then
    return tandem.err('validation', 'Склад кухни не найден или выключен'); end if;
  if v_store is null or not exists (select 1 from tandem.stores where id = v_store and active) then
    return tandem.err('validation', case when v_tr then 'Не выбран учебный склад кухни для учебных заявок - попросите администратора'
                                         else 'Не выбран склад кухни, с которого отгружаются заявки' end); end if;
  if not exists (select 1 from tandem.orders o join tandem.points p on p.id = o.point_id where o.for_date = p_for_date and p.training = v_tr) then
    return tandem.err('validation', 'На этот день заявок нет'); end if;
  if tandem.order_open(p_for_date) and not p_force then
    return tandem.err('validation', 'Приём заявок на этот день ещё открыт — точки могут поправить заявки. Создать документы всё равно?'); end if;
  -- Дробный выпуск штучных, отмеченный до 0041, при раскладке тихо терялся — пусть его исправят.
  select string_agg(i.name, ', ' order by i.name) into v_bad
    from tandem.order_plan pl join tandem.items i on i.code = pl.item_code
   where pl.for_date = p_for_date and i.unit_id in ('шт', 'порц') and pl.fact_qty <> trunc(pl.fact_qty);
  if v_bad is not null then
    return tandem.err('validation', 'Штучные позиции — выпуск только целым числом, исправьте выпуск: ' || v_bad); end if;

  -- 0076: готовое со склада кухни закрывает заявку первым; made - выпуск (в акт), ship - сколько уедет на точки
  create temp table if not exists _ord_plan (item_code text, qty numeric, take numeric, made numeric, ship numeric) on commit drop;
  truncate _ord_plan;
  insert into _ord_plan
    select c.item_code, c.qty, c.take, coalesce(c.fact, c.bake), least(c.qty, c.take + coalesce(c.fact, c.bake))
      from tandem.order_plan_calc(p_for_date, v_store, v_tr) c;
  if not tandem.order_locked(p_for_date) then
    insert into tandem.order_plan (for_date, item_code, used_qty) select p_for_date, p.item_code, p.take from _ord_plan p
      on conflict (for_date, item_code) do update set used_qty = excluded.used_qty;
  end if;

  create temp table if not exists _ord_alloc (point_id text, item_code text, qty numeric) on commit drop;
  truncate _ord_alloc;
  insert into _ord_alloc
  with b as (
    select o.point_id, l.item_code, l.qty, i.unit_id in ('шт', 'порц') as whole, p.qty as total, p.ship
      from tandem.order_lines l join tandem.orders o on o.id = l.order_id
      join tandem.points tp on tp.id = o.point_id
      join tandem.items i on i.code = l.item_code
      join _ord_plan p on p.item_code = l.item_code
     where o.for_date = p_for_date and tp.training = v_tr
  ), e as (
    select *, case when ship = total then qty else qty * ship / total end as exact from b
  ), f as (
    -- База: заявка как есть, если её хватает закрыть; иначе доля того, что есть, - у штучных целая часть, у весовых
    -- с точностью 0,001 вниз. Остаток раздаётся ниже шагом 1 или 0,001 тем, у кого отброшенная часть больше, -
    -- сумма по точкам равна отгрузке (у весовых прежде терялось до 0,001 на точку).
    select *, case when ship = total then round(exact, 3)
                   when whole then floor(exact)
                   else trunc(exact, 3) end as base from e
  ), r as (
    select *, row_number() over (partition by item_code order by exact - base desc, point_id) as rn,
           case when ship = total then 0
                when whole then ship - sum(base) over (partition by item_code)
                else round((ship - sum(base) over (partition by item_code)) * 1000) end as rest
      from f
  )
  select point_id, item_code, base + case when rn <= rest then case when whole then 1 else 0.001 end else 0 end from r;

  -- Документы плана датируются днём плана, а он бывает и позже завтрашнего: окно дат doc_save
  -- (не позже завтра) на время этого вызова открыто. Настройка живёт до конца транзакции,
  -- и выставить её можно только изнутри базы — через бэк-офис её не передать.
  perform set_config('tandem.orders_docs', '1', true);

  if not exists (select 1 from tandem.documents where source_kind = 'orders' and source_id = p_for_date::text || '/production') then
    select coalesce(jsonb_agg(jsonb_build_object('item_code', p.item_code, 'qty', p.made)), '[]'::jsonb) into v_lines
      from _ord_plan p where p.made > 0 and tandem.active_chart(p.item_code, p_for_date) is not null;
    if jsonb_array_length(v_lines) > 0 then
      v_r := tandem.office_stock('doc_save', jsonb_build_object('doc_type', 'production', 'doc_date', p_for_date,
               'store_from', v_store, 'comment', 'План выпечки на ' || to_char(p_for_date, 'DD.MM.YYYY'), 'lines', v_lines), p_user);
      if not coalesce((v_r->>'ok')::boolean, false) then
        raise exception using errcode = 'P0001', message = 'Акт производства не создан: ' || coalesce(v_r->>'message', v_r->>'error', 'ошибка'); end if;
      update tandem.documents set source_kind = 'orders', source_id = p_for_date::text || '/production' where id = (v_r->>'id')::uuid;
      -- Строки «готовым» (кухня — склад точки) ставит проведение акта, а не черновик (второй круг V4).
      v_made := v_made + 1;
    end if;
  end if;

  for pt in select o.point_id, p.name, p.default_store_id from tandem.orders o join tandem.points p on p.id = o.point_id
             where o.for_date = p_for_date and p.training = v_tr order by p.sort_order loop
    continue when exists (select 1 from tandem.documents where source_kind = 'orders' and source_id = p_for_date::text || '/' || pt.point_id);
    if pt.default_store_id is null or pt.default_store_id = v_store then
      v_skip := v_skip || case when v_skip = '' then '' else ', ' end || pt.name; continue; end if;
    select coalesce(jsonb_agg(jsonb_build_object('item_code', item_code, 'qty', qty)), '[]'::jsonb) into v_lines
      from _ord_alloc where point_id = pt.point_id and qty > 0;
    continue when jsonb_array_length(v_lines) = 0;
    v_r := tandem.office_stock('doc_save', jsonb_build_object('doc_type', 'transfer', 'doc_date', p_for_date,
             'store_from', v_store, 'store_to', pt.default_store_id, 'comment', 'Заявка «' || pt.name || '» на ' || to_char(p_for_date, 'DD.MM.YYYY'),
             'lines', v_lines), p_user);
    if not coalesce((v_r->>'ok')::boolean, false) then
      raise exception using errcode = 'P0001', message = 'Перемещение для «' || pt.name || '» не создано: ' || coalesce(v_r->>'message', v_r->>'error', 'ошибка'); end if;
    update tandem.documents set source_kind = 'orders', source_id = p_for_date::text || '/' || pt.point_id where id = (v_r->>'id')::uuid;
    -- Позиции с картой склад точки получает готовыми с дня плана — строку ставит проведение перемещения
    -- по его фактическим строкам, а не черновик (второй круг V4).
    v_made := v_made + 1;
  end loop;
  perform set_config('tandem.orders_docs', '', true);
  return jsonb_build_object('ok', true, 'made', v_made, 'skipped', nullif(v_skip, ''));
end $function$;

-- Отчёт дня: у позиций плана - свободно на кухне (stock), со склада (take, take_set - впечатано руками), испечь (bake).
drop function if exists tandem.orders_report(date);
create or replace function tandem.orders_report(p_for_date date, p_store uuid default null::uuid)
 returns jsonb
 language sql
 stable
 set search_path to 'tandem', 'public'
as $function$
  with tr as (select coalesce((tandem.office_session(nullif(current_setting('tandem.token', true), ''))).training, false) as tr),
  me as (select tr.tr, (select value from tandem.settings where key = case when tr.tr then 'training_orders_store_id' else 'orders_store_id' end) as store from tr)
  select jsonb_build_object('ok', true, 'for_date', p_for_date, 'open', tandem.order_open(p_for_date), 'locked', tandem.order_locked(p_for_date),
    'cutoff', coalesce((select value from tandem.settings where key = 'orders_cutoff'), '20:00'),
    'store_id', me.store,
    'orders', (select coalesce(jsonb_agg(jsonb_build_object('point_id', o.point_id, 'point_name', p.name, 'sent_by', o.sent_by,
        'comment', o.comment, 'updated_at', o.updated_at, 'has_store', p.default_store_id is not null,
        'lines', (select count(*) from tandem.order_lines l where l.order_id = o.id)) order by p.sort_order), '[]'::jsonb)
      from tandem.orders o join tandem.points p on p.id = o.point_id where o.for_date = p_for_date and p.training = me.tr),
    'plan', (select coalesce(jsonb_agg(jsonb_build_object('item_code', c.item_code, 'name', i.name, 'unit', i.unit_id, 'qty', c.qty,
        'stock', c.stock, 'take', c.take, 'take_set', c.take_set, 'bake', c.bake,
        'fact', c.fact, 'has_chart', tandem.active_chart(c.item_code, p_for_date) is not null,
        'by_point', (select jsonb_object_agg(o.point_id, l.qty) from tandem.order_lines l join tandem.orders o on o.id = l.order_id
                       join tandem.points p on p.id = o.point_id
                      where o.for_date = p_for_date and p.training = me.tr and l.item_code = c.item_code)) order by i.name), '[]'::jsonb)
      from tandem.order_plan_calc(p_for_date, coalesce(p_store, nullif(me.store, '')::uuid), me.tr) c
      join tandem.items i on i.code = c.item_code),
    'docs', (select coalesce(jsonb_agg(jsonb_build_object('id', d.id, 'number', d.number, 'doc_type', d.doc_type, 'status', d.status,
        'source_id', d.source_id) order by d.doc_type, d.number), '[]'::jsonb)
      from tandem.documents d where d.source_kind = 'orders' and d.source_id like p_for_date::text || '/%'
       and coalesce((select s.training from tandem.stores s where s.id = d.store_from), false) = me.tr),
    -- 0051: заказы клиентов дня — по позициям (колонка «Клиенты») и списком
    'clients', (select coalesce(jsonb_agg(jsonb_build_object('item_code', x.item_code, 'name', i.name, 'unit', i.unit_id, 'qty', x.q,
        'in_act', x.q_act, 'has_chart', tandem.active_chart(x.item_code, p_for_date) is not null) order by i.name), '[]'::jsonb)
      from (select l.item_code, sum(l.qty) q, coalesce(sum(l.qty) filter (where (o.production_doc is not null or o.act_at is not null)), 0) q_act
              from tandem.client_order_lines l join tandem.client_orders o on o.id = l.order_id
              join tandem.points p on p.id = o.point_id
             where o.for_date = p_for_date and o.status = any(tandem.corder_kitchen()) and p.training = me.tr group by l.item_code) x
      join tandem.items i on i.code = x.item_code),
    'client_orders', (select coalesce(jsonb_agg(jsonb_build_object('id', o.id, 'no', o.no, 'point_id', o.point_id, 'point_name', p.name,
        'kind', o.kind, 'ready_by', to_char(o.ready_by, 'HH24:MI'), 'status', o.status, 'status_name', tandem.corder_status_name(o.status),
        'in_act', (o.production_doc is not null or o.act_at is not null), 'client_name', o.client_name,
        'lines', (select jsonb_agg(jsonb_build_object('title', l.title, 'qty', l.qty, 'unit', l.unit) order by l.id)
                    from tandem.client_order_lines l where l.order_id = o.id)) order by o.ready_by, o.no), '[]'::jsonb)
      from tandem.client_orders o join tandem.points p on p.id = o.point_id
     where o.for_date = p_for_date and o.status = any(tandem.corder_kitchen()) and p.training = me.tr))
  from me
$function$;

-- Вызовы в office_stock_ext: склад для расчёта и «со склада» в сохранении плана.
do $mig$
declare
  v text; n int;
  r1a constant text := $r$    return tandem.orders_report(coalesce(nullif(payload->>'for_date','')::date, tandem.local_now()::date + 1));$r$;
  r1b constant text := $r$    return tandem.orders_report(coalesce(nullif(payload->>'for_date','')::date, tandem.local_now()::date + 1),   /* 0076 */
                                case when tandem.user_store_ok(v_user.id, v_store) then v_store end);$r$;
  s1a constant text := $r$    delete from tandem.order_plan p using jsonb_array_elements(coalesce(payload->'rows', '[]'::jsonb)) x
     where p.for_date = v_d1 and p.item_code = x->>'item_code' and nullif(x->>'fact', '') is null;
    insert into tandem.order_plan (for_date, item_code, fact_qty)
      select v_d1, x->>'item_code', (x->>'fact')::numeric from jsonb_array_elements(coalesce(payload->'rows', '[]'::jsonb)) x
       where nullif(x->>'fact', '') is not null
      on conflict (for_date, item_code) do update set fact_qty = excluded.fact_qty;
    return tandem.orders_report(v_d1);$r$;
  s1b constant text := $r$    -- 0076: «со склада» - сколько заявленного закрыть готовым с кухни. Пусто - программа считает сама. Нет ключа take
    -- (старый экран) или fact - это поле не трогаем; строка плана живёт, пока в ней есть хоть одно значение.
    if not tandem.user_store_ok(v_user.id, v_store) then v_store := null; end if;
    if exists (select 1 from jsonb_array_elements(coalesce(payload->'rows', '[]'::jsonb)) x
                where coalesce(x->>'take', '') <> '' and x->>'take' !~ '^[0-9]+([.][0-9]+)?$') then
      return tandem.err('validation', '«Со склада» — число не меньше нуля'); end if;
    select string_agg(i.name, ', ' order by i.name) into v_bad
      from jsonb_array_elements(coalesce(payload->'rows', '[]'::jsonb)) x join tandem.items i on i.code = x->>'item_code'
     where i.unit_id in ('шт', 'порц')
       and case when nullif(x->>'take', '') is null then false
                else (x->>'take')::numeric <> trunc((x->>'take')::numeric) end;
    if v_bad is not null then
      return tandem.err('validation', 'Штучные позиции — со склада только целым числом: ' || v_bad); end if;
    select string_agg(i.name || case when (x->>'take')::numeric > c.qty
                                     then ' — заявлено ' || trim_scale(c.qty) else ' — на складе кухни ' || trim_scale(c.stock) end, '; ' order by i.name) into v_bad
      from jsonb_array_elements(coalesce(payload->'rows', '[]'::jsonb)) x
      join tandem.order_plan_calc(v_d1, coalesce(v_store, nullif((select value from tandem.settings
             where key = case when coalesce(v_user.training, false) then 'training_orders_store_id' else 'orders_store_id' end), '')::uuid),
             coalesce(v_user.training, false)) c on c.item_code = x->>'item_code'
      join tandem.items i on i.code = c.item_code
     where case when nullif(x->>'take', '') is null then false else (x->>'take')::numeric > least(c.qty, c.stock) end;
    if v_bad is not null then
      return tandem.err('validation', 'Со склада — не больше заявки и остатка: ' || v_bad
        || '. Заморозили больше, чем видит программа, — сначала проведите акт производства на эту партию'); end if;
    insert into tandem.order_plan (for_date, item_code)
      select v_d1, x->>'item_code' from jsonb_array_elements(coalesce(payload->'rows', '[]'::jsonb)) x on conflict (for_date, item_code) do nothing;
    update tandem.order_plan p
       set fact_qty = case when x ? 'fact' or not x ? 'take' then nullif(x->>'fact', '')::numeric else p.fact_qty end,
           take_qty = case when x ? 'take' then nullif(x->>'take', '')::numeric else p.take_qty end
      from jsonb_array_elements(coalesce(payload->'rows', '[]'::jsonb)) x
     where p.for_date = v_d1 and p.item_code = x->>'item_code';
    delete from tandem.order_plan where for_date = v_d1 and fact_qty is null and take_qty is null and used_qty is null;
    return tandem.orders_report(v_d1, v_store);$r$;
begin
  v := pg_get_functiondef('tandem.office_stock_ext(text,jsonb,tandem.users)'::regprocedure);
  if position('/* 0076 */' in v) > 0 then return; end if;
  n := (length(v) - length(replace(v, r1a, ''))) / length(r1a);
  if n <> 1 then raise exception '0076: отчёт заявок в office_stock_ext: найдено %, ждали 1', n; end if;
  v := replace(v, r1a, r1b);
  n := (length(v) - length(replace(v, s1a, ''))) / length(s1a);
  if n <> 1 then raise exception '0076: сохранение выпуска в office_stock_ext: найдено %, ждали 1', n; end if;
  execute replace(v, s1a, s1b);
end $mig$;
