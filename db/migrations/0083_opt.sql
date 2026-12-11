-- 0083: опт - заявки магазинов на полуфабрикаты, отгрузка и долги (решение Андрея 11.12.2026: «делаем всё, потом
-- инструкция, проверят в работе»). Ответов Светланы ещё нет, поэтому умолчания, которые меняются в бэк-офисе:
--   оптовая цена = цена кассы Енешки (item_prices точки opt_retail_point, иначе items.price) минус скидка 25%,
--   округление до 10 ₸; своя цена позиции (own_price) - для всех; у покупателя своя скидка и акция до даты;
--   заявки на завтра водитель записывает до 16:00 (opt_cutoff); заявка сверх лимита долга ждёт решения
--   собственника; отгрузка - со склада опта (opt_store_id, по умолчанию склад заявок кухни orders_store_id).
-- Устройство:
--   opt_buyers - магазины опта; у каждого свой контрагент (покупатель в расходной накладной) и строка развоза
--     (realization_clients): долг считается в том же журнале, что видит экран развоза водителя;
--   opt_prices - оптовый прайс: название для накладной, группа, кг в пачке, своя цена, в опте или нет;
--   opt_orders / opt_order_lines - заявки: на какой день заказали (want_date) и на какой везём (plan_date),
--     принято и отгружено по строкам, решение по долгу, отгрузка, отметка «в долг», ЭСФ;
--   opt_cash - деньги, которые водитель сдал наличными (собрал - оплаты с его кода в журнале развоза);
--   realization_ledger: способ оплаты (method) и заявка опта (opt_order_id).
-- Отгрузка создаёт и проводит расходную накладную (0071) - сырьё уходит со склада по техкарте, строки расхода хранят
-- себестоимость: из них отчёт считает маржу. Отменяется отгрузка только в разделе «Опт»: накладная удаляется, запись
-- «отвёз» в журнале отменяется (раздел «Склад» такую накладную не отменяет и не удаляет).
-- Страница водителя opt.html - action 'opt' шлюза (код водителя или собственника, счётчик неверных кодов как у развоза),
-- бэк-офис - раздел 'opt' (действия opt_*). Повторный прогон ничего не меняет: таблицы - if not exists, правки функций
-- помечены /* 0083 */ и второй раз не применяются.

-- ---------- таблицы ----------
create table if not exists tandem.opt_buyers (
  id bigint generated always as identity primary key,
  name text not null,
  address text,
  contact text,
  phone text,
  bin text,
  days int[] not null default '{}',                 -- дни доставки, 1 = понедельник
  debt_limit numeric check (debt_limit is null or debt_limit >= 0),
  esf boolean not null default false,               -- покупателю нужна ЭСФ
  discount numeric check (discount is null or (discount >= 0 and discount < 100)),
  promo_discount numeric check (promo_discount is null or (promo_discount >= 0 and promo_discount < 100)),
  promo_until date,
  note text,
  active boolean not null default true,
  sort_order int not null default 100,
  counteragent_id uuid not null references tandem.counteragents(id),
  realization_client_id text not null references tandem.realization_clients(id),
  created_by text,
  created_at timestamptz not null default now(),
  updated_by text,
  updated_at timestamptz
);
create unique index if not exists opt_buyers_rc_idx on tandem.opt_buyers (realization_client_id);
create unique index if not exists opt_buyers_ca_idx on tandem.opt_buyers (counteragent_id);
comment on table tandem.opt_buyers is '0083: магазины опта; долг - в журнале развоза (realization_client_id), покупатель накладной - counteragent_id';

create table if not exists tandem.opt_prices (
  item_code text primary key references tandem.items(code),
  title text not null,                              -- название для опта и накладной
  grp text not null default 'Прочее',               -- группа опта: Пельмени, Вареники, Блины...
  pack_kg numeric check (pack_kg is null or pack_kg > 0),
  own_price numeric check (own_price is null or own_price > 0),
  active boolean not null default true,
  sort_order int not null default 100,
  updated_by text,
  updated_at timestamptz
);
comment on table tandem.opt_prices is '0083: оптовый прайс; цена - своя (own_price) или касса Енешки минус скидка покупателя';

create table if not exists tandem.opt_orders (
  id bigint generated always as identity primary key,
  uid uuid unique,                                  -- ключ устройства: повтор не создаёт вторую заявку
  buyer_id bigint not null references tandem.opt_buyers(id),
  want_date date not null,                          -- на какой день заказали (не меняется переносом)
  plan_date date not null,                          -- на какой день везём
  status text not null default 'new' check (status in ('hold', 'new', 'accepted', 'partial', 'shipped', 'cancelled')),
  note text,
  hold_reason text,
  approved_by text,
  approved_at timestamptz,
  status_note text,
  status_by text,
  status_at timestamptz,
  invoice_id uuid references tandem.documents(id),
  shipped_at timestamptz,
  shipped_by text,
  debt_marked_at timestamptz,                       -- водитель отметил «в долг»
  debt_marked_by text,
  esf_done_at timestamptz,
  esf_done_by text,
  esf_number text,
  cancel_reason text,
  created_by text not null,
  created_at timestamptz not null default now(),
  updated_at timestamptz
);
create index if not exists opt_orders_plan_idx on tandem.opt_orders (plan_date);
create index if not exists opt_orders_buyer_idx on tandem.opt_orders (buyer_id, plan_date);
create unique index if not exists opt_orders_invoice_idx on tandem.opt_orders (invoice_id) where invoice_id is not null;

create table if not exists tandem.opt_order_lines (
  order_id bigint not null references tandem.opt_orders(id) on delete cascade,
  item_code text not null references tandem.items(code),
  qty numeric not null check (qty > 0),
  price numeric not null check (price >= 0),
  accepted_qty numeric check (accepted_qty is null or accepted_qty >= 0),   -- null - принято всё
  shipped_qty numeric check (shipped_qty is null or shipped_qty >= 0),      -- null - ещё не отгружали
  sort_order int not null default 0,
  primary key (order_id, item_code)
);

create table if not exists tandem.opt_cash (
  id bigint generated always as identity primary key,
  uid uuid unique,
  day date not null,
  amount numeric not null check (amount > 0),
  note text,
  created_by text not null,
  created_at timestamptz not null default now(),
  cancelled_at timestamptz,
  cancelled_by text,
  cancel_reason text
);
create index if not exists opt_cash_day_idx on tandem.opt_cash (day);
comment on table tandem.opt_cash is '0083: водитель сдал наличные (принял офис); собрал - оплаты с кода водителя в журнале развоза';

alter table tandem.realization_ledger add column if not exists method text;
alter table tandem.realization_ledger add column if not exists opt_order_id bigint;
do $$
begin
  if not exists (select 1 from pg_constraint where conname = 'realization_ledger_method_check') then
    alter table tandem.realization_ledger add constraint realization_ledger_method_check
      check (method is null or method in ('cash', 'kaspi', 'transfer'));
  end if;
  if not exists (select 1 from pg_constraint where conname = 'realization_ledger_opt_order_fkey') then
    alter table tandem.realization_ledger add constraint realization_ledger_opt_order_fkey
      foreign key (opt_order_id) references tandem.opt_orders(id) on delete set null;
  end if;
end $$;
create index if not exists realization_ledger_opt_idx on tandem.realization_ledger (opt_order_id) where opt_order_id is not null;
create index if not exists realization_ledger_client_idx on tandem.realization_ledger (client_id);
comment on column tandem.realization_ledger.method is '0083: способ оплаты: cash, kaspi, transfer; пусто у старых записей - наличные';
comment on column tandem.realization_ledger.opt_order_id is '0083: заявка опта (отгрузка или оплата по ней)';

alter table tandem.opt_buyers enable row level security;
alter table tandem.opt_prices enable row level security;
alter table tandem.opt_orders enable row level security;
alter table tandem.opt_order_lines enable row level security;
alter table tandem.opt_cash enable row level security;

insert into tandem.settings (key, value)
select k, v from (values ('opt_cutoff', '16:00'), ('opt_discount', '25'), ('opt_capacity_kg', '45'),
                         ('opt_small_groups', 'Пельмени,Вареники'), ('opt_retail_point', 'eneshka'),
                         ('opt_store_id', coalesce((select value from tandem.settings where key = 'orders_store_id'), ''))) x(k, v)
on conflict (key) do nothing;

-- Права раздела «Опт»: собственник, администратор, заведующая (кладовщик), технолог-бухгалтер - смотрят и ведут;
-- бухгалтер смотрит и отмечает ЭСФ (остальную правку раздел ему не даёт); технолог видит план кухни и заявки.
insert into tandem.role_permissions (role, section, action)
select v.r, 'opt', v.a from (values ('owner', 'view'), ('owner', 'edit'), ('admin', 'view'), ('admin', 'edit'),
                                    ('storekeeper', 'view'), ('storekeeper', 'edit'), ('techbuh', 'view'), ('techbuh', 'edit'),
                                    ('accountant', 'view'), ('accountant', 'edit'), ('technologist', 'view')) v(r, a)
 where not exists (select 1 from tandem.role_permissions p where p.role = v.r and p.section = 'opt' and p.action = v.a);

-- ---------- справочные функции ----------
create or replace function tandem.opt_money(p numeric) returns text language sql immutable as $$
  select regexp_replace(round(coalesce(p, 0))::bigint::text, '(\d)(?=(\d{3})+$)', '\1 ', 'g')
$$;

create or replace function tandem.opt_store() returns uuid language sql stable set search_path to 'tandem', 'public' as $$
  select s.id from tandem.stores s
   where s.id::text = coalesce(tandem.setting('opt_store_id'), tandem.setting('orders_store_id'))
$$;

create or replace function tandem.opt_retail(p_item text) returns numeric language sql stable set search_path to 'tandem', 'public' as $$
  select coalesce((select pp.price from tandem.item_prices pp
                    where pp.point_id = tandem.setting('opt_retail_point', 'eneshka') and pp.item_code = p_item and pp.price > 0),
                  (select i.price from tandem.items i where i.code = p_item and i.price > 0))
$$;

-- Скидка покупателя на дату: акция (до promo_until включительно, без даты - без конца), иначе своя, иначе общая
create or replace function tandem.opt_discount(p_buyer bigint, p_date date) returns numeric language sql stable
set search_path to 'tandem', 'public' as $$
  select coalesce((select case when b.promo_discount is not null and (b.promo_until is null or p_date <= b.promo_until)
                               then b.promo_discount else b.discount end
                     from tandem.opt_buyers b where b.id = p_buyer),
                  tandem.to_num(tandem.setting('opt_discount')), 25)
$$;

-- Оптовая цена позиции для покупателя на дату: своя цена позиции, иначе касса минус скидка с округлением до 10 ₸.
-- Нет позиции в прайсе или нет ни одной цены - null (в заявку не берётся).
create or replace function tandem.opt_price(p_item text, p_buyer bigint, p_date date) returns numeric language sql stable
set search_path to 'tandem', 'public' as $$
  select coalesce(op.own_price, round(tandem.opt_retail(op.item_code) * (100 - tandem.opt_discount(p_buyer, p_date)) / 100 / 10) * 10)
    from tandem.opt_prices op where op.item_code = p_item
$$;

create or replace function tandem.opt_price_json(op tandem.opt_prices, p_buyer bigint, p_date date) returns jsonb language sql stable
set search_path to 'tandem', 'public' as $$
  select jsonb_build_object('item_code', op.item_code, 'title', op.title, 'name', i.name, 'grp', op.grp, 'pack_kg', op.pack_kg,
    'retail', tandem.opt_retail(op.item_code), 'own_price', op.own_price, 'price', tandem.opt_price(op.item_code, p_buyer, p_date),
    'active', op.active, 'sort_order', op.sort_order,
    'has_chart', exists (select 1 from tandem.chart_lines cl where cl.chart_id = tandem.active_chart(op.item_code, p_date)),
    'stock', coalesce((select b.qty from tandem.stock_balances b where b.store_id = tandem.opt_store() and b.item_code = op.item_code), 0))
    from tandem.items i where i.code = op.item_code
$$;

-- Чем покрыта каждая отгрузка клиента журнала развоза: оплата по заявке гасит свою отгрузку, остальные оплаты и возвраты -
-- самые старые отгрузки (FIFO). По этому - статус оплаты заявки и сколько дней висит долг.
create or replace function tandem.opt_cover(p_client text)
returns table (ledger_id bigint, opt_order_id bigint, entry_date date, delivered numeric, covered numeric)
language sql stable set search_path to 'tandem', 'public' as $$
  with led as (select * from tandem.realization_ledger where client_id = p_client and cancelled_at is null),
  d as (select l.id, l.opt_order_id, l.entry_date, l.delivered,
               case when l.opt_order_id is null then 0::numeric
                    else least(l.delivered, coalesce((select sum(p.paid) from led p
                                                       where p.opt_order_id = l.opt_order_id and p.paid > 0 and p.delivered = 0), 0)) end as linked
          from led l where l.delivered > 0),
  pool as (select coalesce((select sum(paid + returned) from led), 0) - coalesce((select sum(linked) from d), 0) as free),
  r as (select d.*, d.delivered - d.linked as rem, sum(d.delivered - d.linked) over (order by d.entry_date, d.id) as cum from d)
  select r.id, r.opt_order_id, r.entry_date, r.delivered,
         r.linked + greatest(0::numeric, least(r.rem, (select free from pool) - (r.cum - r.rem)))
    from r
$$;

create or replace function tandem.opt_debt(p_client text) returns numeric language sql stable set search_path to 'tandem', 'public' as $$
  select coalesce(sum(delivered - paid - returned), 0) from tandem.realization_ledger where client_id = p_client and cancelled_at is null
$$;

create or replace function tandem.opt_buyer_json(b tandem.opt_buyers) returns jsonb language sql stable
set search_path to 'tandem', 'public' as $$
  select jsonb_build_object('id', b.id, 'name', b.name, 'address', b.address, 'contact', b.contact, 'phone', b.phone, 'bin', b.bin,
    'days', to_jsonb(b.days), 'debt_limit', b.debt_limit, 'debt', tandem.opt_debt(b.realization_client_id),
    'debt_age_days', (select tandem.local_now()::date - min(c.entry_date) from tandem.opt_cover(b.realization_client_id) c
                       where c.covered < c.delivered),
    'esf', b.esf, 'discount', b.discount, 'promo_discount', b.promo_discount, 'promo_until', b.promo_until, 'note', b.note,
    'active', b.active, 'sort_order', b.sort_order, 'today', extract(isodow from tandem.local_now())::int = any(b.days),
    'last_order_date', (select max(o.plan_date) from tandem.opt_orders o where o.buyer_id = b.id and o.status <> 'cancelled'),
    'counteragent_id', b.counteragent_id, 'realization_client_id', b.realization_client_id, 'created_at', b.created_at)
$$;

create or replace function tandem.opt_order_json(p_id bigint) returns jsonb language sql stable set search_path to 'tandem', 'public' as $$
  select jsonb_build_object(
      'id', o.id, 'no', o.id, 'uid', o.uid, 'buyer_id', o.buyer_id, 'buyer_name', b.name, 'buyer_phone', b.phone,
      'buyer_address', b.address, 'buyer_bin', b.bin, 'want_date', o.want_date, 'plan_date', o.plan_date, 'moved', o.plan_date <> o.want_date,
      'status', o.status,
      'status_name', case o.status when 'hold' then 'ждёт решения по долгу' when 'new' then 'новая' when 'accepted' then 'принята'
                                   when 'partial' then 'частично' when 'shipped' then 'отгружена' else 'отменена' end,
      'status_note', o.status_note, 'status_by', o.status_by, 'status_at', o.status_at, 'hold_reason', o.hold_reason,
      'approved_by', o.approved_by, 'approved_at', o.approved_at, 'note', o.note,
      'created_by', o.created_by, 'created_at', o.created_at, 'cancel_reason', o.cancel_reason)
    || jsonb_build_object(
      'total', t.total, 'accepted_total', t.accepted_total, 'shipped_total', case when o.status = 'shipped' then t.shipped_total end,
      'pay_status', ps.st,
      'pay_status_name', case ps.st when 'paid' then 'оплачено' when 'part' then 'оплачено частично' when 'debt' then 'в долг' end,
      'paid', ps.paid, 'debt_marked', o.debt_marked_at is not null,
      'invoice_id', o.invoice_id, 'invoice_number', dd.number, 'invoice_date', dd.doc_date, 'store_name', s.name,
      'shipped_at', o.shipped_at, 'shipped_by', o.shipped_by,
      'esf', b.esf, 'esf_done', o.esf_done_at is not null, 'esf_number', o.esf_number, 'esf_by', o.esf_done_by, 'esf_at', o.esf_done_at,
      'on_time', case when o.status = 'shipped' then t.is_full and dd.doc_date <= o.want_date end,
      'lines', t.lines)
    from tandem.opt_orders o
    join tandem.opt_buyers b on b.id = o.buyer_id
    left join tandem.documents dd on dd.id = o.invoice_id
    left join tandem.stores s on s.id = dd.store_from
    cross join lateral (
      select coalesce(sum(l.qty * l.price), 0) total,
             coalesce(sum(coalesce(l.accepted_qty, l.qty) * l.price), 0) accepted_total,
             coalesce(sum(coalesce(l.shipped_qty, 0) * l.price), 0) shipped_total,
             coalesce(bool_and(coalesce(l.shipped_qty, 0) >= l.qty), false) is_full,
             coalesce(jsonb_agg(jsonb_build_object('item_code', l.item_code, 'title', coalesce(op.title, i.name), 'name', i.name,
                 'grp', op.grp, 'pack_kg', op.pack_kg, 'qty', l.qty, 'accepted_qty', l.accepted_qty, 'shipped_qty', l.shipped_qty,
                 'price', l.price, 'sum', round(l.qty * l.price, 2)) order by l.sort_order, i.name), '[]'::jsonb) lines
        from tandem.opt_order_lines l join tandem.items i on i.code = l.item_code
        left join tandem.opt_prices op on op.item_code = l.item_code
       where l.order_id = o.id) t
    -- оплачено по отгруженной заявке - чем покрыта её отгрузка: свои оплаты и доля оплат долга (самые старые отгрузки
    -- гасятся первыми, opt_cover), поэтому «осталось» по заявкам сходится с долгом магазина; до отгрузки - свои оплаты
    left join lateral (select c.delivered, c.covered from tandem.opt_cover(b.realization_client_id) c
                        where c.opt_order_id = o.id limit 1) cv on true
    cross join lateral (
      select case when cv.delivered is not null then cv.covered
                  else coalesce((select sum(p.paid) from tandem.realization_ledger p
                                  where p.opt_order_id = o.id and p.cancelled_at is null and p.paid > 0 and p.delivered = 0), 0) end paid,
             case when cv.delivered is null then null
                  when cv.covered >= cv.delivered then 'paid' when cv.covered > 0 then 'part'
                  when o.debt_marked_at is not null then 'debt' end st) ps
   where o.id = p_id
$$;

-- Деньги дня: оплаты в журнале развоза (все - для списка; собрал водитель - только записанные с его кода), сдача наличных
create or replace function tandem.opt_cash_day(p_date date) returns jsonb language sql stable set search_path to 'tandem', 'public' as $$
  with pay as (select l.*, c.name client_name from tandem.realization_ledger l join tandem.realization_clients c on c.id = l.client_id
                where l.entry_date = p_date and l.paid > 0),
  drv as (select coalesce(method, 'cash') m, paid from pay where cancelled_at is null and created_by = 'водитель'),
  h as (select * from tandem.opt_cash where day = p_date),
  s as (select coalesce((select sum(paid) from drv where m = 'cash'), 0) cash,
               coalesce((select sum(paid) from drv where m = 'kaspi'), 0) kaspi,
               coalesce((select sum(paid) from drv where m = 'transfer'), 0) transfer,
               coalesce((select sum(amount) from h where cancelled_at is null), 0) handed)
  select jsonb_build_object('date', p_date,
    'collected', jsonb_build_object('cash', s.cash, 'kaspi', s.kaspi, 'transfer', s.transfer),
    'handed', s.handed, 'to_hand', s.cash - s.handed,
    'payments', coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'at', p.created_at, 'buyer_name', p.client_name,
                   'order_no', p.opt_order_id, 'amount', p.paid, 'method', coalesce(p.method, 'cash'), 'by', p.created_by,
                   'note', p.note, 'cancelled_at', p.cancelled_at, 'cancel_reason', p.cancel_reason) order by p.created_at, p.id)
                  from pay p), '[]'::jsonb),
    'handovers', coalesce((select jsonb_agg(jsonb_build_object('id', x.id, 'amount', x.amount, 'by', x.created_by, 'at', x.created_at,
                   'note', x.note, 'cancelled_at', x.cancelled_at, 'cancel_reason', x.cancel_reason) order by x.created_at, x.id)
                  from h x), '[]'::jsonb))
    from s
$$;

-- ---------- общие действия (страница водителя и бэк-офис) ----------
-- Заявка: новая или правка. p_mode: driver (код водителя: даты от сегодня до +30, завтра - до отсечки), owner (код
-- собственника на странице: даты те же, без отсечки), office (бэк-офис: ±60 дней), office_approver (собственник или
-- администратор в бэк-офисе). Сверх лимита долга заявка водителя и офиса ждёт решения; собственник и администратор
-- решают сами - их заявка сразу новая.
create or replace function tandem.opt_order_put(p jsonb, p_who text, p_mode text) returns jsonb language plpgsql
set search_path to 'tandem', 'public' as $$
declare
  o tandem.opt_orders; b tandem.opt_buyers;
  v_uid uuid; v_id bigint; v_want date; v_today date := tandem.local_now()::date;
  v_cut text := tandem.setting('opt_cutoff', '16:00'); v_bad text; v_total numeric; v_old numeric := 0; v_debt numeric;
  v_status text; v_hold text; v_appr boolean := p_mode in ('owner', 'office_approver'); v_over boolean;
begin
  if nullif(btrim(coalesce(p->>'uid', '')), '') is not null then
    begin v_uid := (p->>'uid')::uuid;
    exception when others then return tandem.err('validation', 'Неверный номер заявки (uid)'); end;
  end if;
  v_id := case when coalesce(p->>'id', '') ~ '^[0-9]{1,18}$' then (p->>'id')::bigint end;
  if v_id is null and v_uid is not null then
    -- повтор после потерянного ответа: тот же uid - та же заявка
    perform pg_advisory_xact_lock(hashtext('tandem.opt_uid:' || v_uid::text));
    select id into v_id from tandem.opt_orders where uid = v_uid;
    if v_id is not null then return jsonb_build_object('ok', true, 'order', tandem.opt_order_json(v_id), 'repeat', true); end if;
  end if;
  if v_id is not null then
    select * into o from tandem.opt_orders where id = v_id for update;
    if o.id is null then return tandem.err('not_found', 'Заявка не найдена - обновите список'); end if;
    if o.status = 'shipped' then return tandem.err('validation', 'Заявка уже отгружена - сначала отмените отгрузку'); end if;
    if o.status = 'cancelled' then return tandem.err('validation', 'Заявка отменена'); end if;
    if p_mode in ('driver', 'owner') and o.status not in ('hold', 'new') then
      return tandem.err('validation', 'Заявку уже приняли - изменить её может заведующая в бэк-офисе'); end if;
    select coalesce(sum(qty * price), 0) into v_old from tandem.opt_order_lines where order_id = o.id;
  end if;

  select * into b from tandem.opt_buyers
   where id = case when coalesce(p->>'buyer_id', '') ~ '^[0-9]{1,18}$' then (p->>'buyer_id')::bigint end;
  if b.id is null or not b.active then return tandem.err('validation', 'Выберите магазин из списка'); end if;

  v_want := tandem.to_date(p->>'want_date');
  if v_want is null then return tandem.err('validation', 'Дата заявки - в виде ГГГГ-ММ-ДД'); end if;
  if p_mode in ('driver', 'owner') then
    if v_want < v_today and (o.id is null or o.want_date <> v_want) then
      return tandem.err('validation', 'Дата заявки - сегодня или позже'); end if;
    if v_want > v_today + 30 then return tandem.err('validation', 'Заявку можно записать не дальше чем на 30 дней вперёд'); end if;
    if p_mode = 'driver' and v_want = v_today + 1 and to_char(tandem.local_now(), 'HH24:MI') >= v_cut then
      return tandem.err('validation', 'Заявки на завтра принимаются до ' || v_cut
                                      || '. Запишите на послезавтра или договоритесь с заведующей'); end if;
  elsif v_want < v_today - 60 or v_want > v_today + 60 then
    return tandem.err('validation', 'Дата заявки - не дальше 60 дней от сегодня');
  end if;

  if jsonb_typeof(p->'lines') is distinct from 'array' then return tandem.err('validation', 'Добавьте хотя бы одну позицию'); end if;
  if jsonb_array_length(p->'lines') = 0 then return tandem.err('validation', 'Добавьте хотя бы одну позицию'); end if;
  if jsonb_array_length(p->'lines') > 200 then return tandem.err('validation', 'Слишком много строк в заявке'); end if;
  select string_agg(coalesce(i.name, x->>'item_code', '?'), ', ') into v_bad
    from jsonb_array_elements(p->'lines') x left join tandem.items i on i.code = x->>'item_code'
   where coalesce(tandem.to_num(x->>'qty'), 0) <= 0 or tandem.to_num(x->>'qty') > 100000;
  if v_bad is not null then return tandem.err('validation', 'Количество - число больше нуля: ' || v_bad); end if;
  select string_agg(coalesce(i.name, x->>'item_code', '?'), ', ') into v_bad
    from jsonb_array_elements(p->'lines') x
    left join tandem.items i on i.code = x->>'item_code'
    left join tandem.opt_prices op on op.item_code = x->>'item_code'
   where op.item_code is null or not op.active or tandem.opt_price(op.item_code, b.id, v_want) is null;
  if v_bad is not null then return tandem.err('validation', 'Позиции нет в оптовом прайсе: ' || v_bad); end if;
  select string_agg(coalesce(i.name, z.c), ', ') into v_bad
    from (select x->>'item_code' c from jsonb_array_elements(p->'lines') x group by 1 having count(*) > 1) z
    left join tandem.items i on i.code = z.c;
  if v_bad is not null then return tandem.err('validation', 'Позиция повторяется - объедините строки: ' || v_bad); end if;

  select sum(tandem.to_num(x->>'qty') * tandem.opt_price(x->>'item_code', b.id, v_want)) into v_total
    from jsonb_array_elements(p->'lines') x;
  v_debt := tandem.opt_debt(b.realization_client_id);
  v_over := b.debt_limit is not null and v_debt + v_total > b.debt_limit;
  if v_over and not v_appr and not (o.id is not null and o.approved_at is not null and o.buyer_id = b.id and v_total <= v_old) then
    v_status := 'hold';
    v_hold := 'долг ' || tandem.opt_money(v_debt) || ' + заявка ' || tandem.opt_money(v_total)
              || ' больше лимита ' || tandem.opt_money(b.debt_limit);
  elsif o.id is null or o.status in ('hold', 'new') then v_status := 'new';
  else v_status := 'accepted';   -- правка принятой заявки в бэк-офисе: принята в новом виде
  end if;

  if o.id is null then
    insert into tandem.opt_orders (uid, buyer_id, want_date, plan_date, status, note, hold_reason, approved_by, approved_at, created_by)
    values (v_uid, b.id, v_want, v_want, v_status, left(nullif(btrim(coalesce(p->>'note', '')), ''), 500), v_hold,
            case when v_over and v_status <> 'hold' then p_who end, case when v_over and v_status <> 'hold' then now() end, p_who)
    returning * into o;
  else
    update tandem.opt_orders set buyer_id = b.id, want_date = v_want,
           plan_date = case when plan_date = want_date then v_want else plan_date end,
           status = v_status, note = case when p ? 'note' then left(nullif(btrim(coalesce(p->>'note', '')), ''), 500) else note end,
           hold_reason = v_hold,
           approved_by = case when v_status = 'hold' then null when v_over and approved_at is null then p_who else approved_by end,
           approved_at = case when v_status = 'hold' then null when v_over and approved_at is null then now() else approved_at end,
           status_by = p_who, status_at = now(), updated_at = now()
     where id = o.id returning * into o;
    delete from tandem.opt_order_lines where order_id = o.id;
  end if;
  insert into tandem.opt_order_lines (order_id, item_code, qty, price, sort_order)
    select o.id, x->>'item_code', tandem.to_num(x->>'qty'), tandem.opt_price(x->>'item_code', b.id, v_want), (t.ord - 1)::int
      from jsonb_array_elements(p->'lines') with ordinality t(x, ord);
  return jsonb_build_object('ok', true, 'order', tandem.opt_order_json(o.id));
end $$;

-- Решение по заявке сверх лимита: разрешить (заявка новая) или отказать (отменена)
create or replace function tandem.opt_approve(p_id bigint, p_ok boolean, p_note text, p_who text) returns jsonb language plpgsql
set search_path to 'tandem', 'public' as $$
declare o tandem.opt_orders; v_note text := left(nullif(btrim(coalesce(p_note, '')), ''), 500);
begin
  select * into o from tandem.opt_orders where id = p_id for update;
  if o.id is null then return tandem.err('not_found', 'Заявка не найдена - обновите список'); end if;
  if o.status <> 'hold' then return tandem.err('validation', 'Заявка уже не ждёт решения - обновите список'); end if;
  if p_ok then
    update tandem.opt_orders set status = 'new', approved_by = p_who, approved_at = now(),
           status_note = coalesce(v_note, status_note), status_by = p_who, status_at = now(), updated_at = now() where id = o.id;
  else
    update tandem.opt_orders set status = 'cancelled', cancel_reason = coalesce(v_note, 'Отказ по долгу'),
           status_note = coalesce(v_note, 'Отказ по долгу'), status_by = p_who, status_at = now(), updated_at = now() where id = o.id;
  end if;
  return jsonb_build_object('ok', true, 'order', tandem.opt_order_json(o.id));
end $$;

-- Оплата: по заявке (order_id) или в счёт долга. Повтор с тем же uid не задваивает.
create or replace function tandem.opt_pay(p jsonb, p_who text, p_office boolean) returns jsonb language plpgsql
set search_path to 'tandem', 'public' as $$
declare b tandem.opt_buyers; o tandem.opt_orders; v_uid uuid; v_amount numeric; v_method text := p->>'method';
        v_date date := tandem.local_now()::date; v_oid bigint;
begin
  if nullif(btrim(coalesce(p->>'uid', '')), '') is not null then
    begin v_uid := (p->>'uid')::uuid;
    exception when others then return tandem.err('validation', 'Неверный номер оплаты (uid)'); end;
  end if;
  v_oid := case when coalesce(p->>'order_id', '') ~ '^[0-9]{1,18}$' then (p->>'order_id')::bigint end;
  if v_oid is not null then
    select * into o from tandem.opt_orders where id = v_oid;
    if o.id is null then return tandem.err('not_found', 'Заявка не найдена - обновите список'); end if;
    if o.status = 'cancelled' then return tandem.err('validation', 'Заявка отменена - запишите оплату в счёт долга'); end if;
  end if;
  select * into b from tandem.opt_buyers
   where id = coalesce(case when coalesce(p->>'buyer_id', '') ~ '^[0-9]{1,18}$' then (p->>'buyer_id')::bigint end, o.buyer_id);
  if b.id is null then return tandem.err('validation', 'Выберите магазин'); end if;
  if o.id is not null and o.buyer_id <> b.id then return tandem.err('validation', 'Заявка другого магазина'); end if;
  v_amount := tandem.to_num(p->>'amount');
  if v_amount is null or v_amount <= 0 or v_amount > 100000000 then
    return tandem.err('validation', 'Сумма оплаты - число больше нуля'); end if;
  if v_method is null or v_method not in ('cash', 'kaspi', 'transfer') then
    return tandem.err('validation', 'Способ оплаты: наличные, Kaspi или перевод'); end if;
  if p_office and nullif(p->>'date', '') is not null then
    v_date := tandem.to_date(p->>'date');
    if v_date is null or v_date > tandem.local_now()::date or v_date < tandem.local_now()::date - 60 then
      return tandem.err('validation', 'Дата оплаты - не позже сегодня и не раньше 60 дней назад'); end if;
  end if;
  insert into tandem.realization_ledger (uid, entry_date, client_id, paid, note, created_by, method, opt_order_id)
  values (v_uid, v_date, b.realization_client_id, round(v_amount, 2),
          'Опт: оплата' || coalesce(' по заявке №' || o.id, ' долга') || ', '
            || case v_method when 'cash' then 'наличные' when 'kaspi' then 'Kaspi' else 'перевод' end,
          p_who, v_method, o.id)
  on conflict (uid) do nothing;
  return jsonb_build_object('ok', true, 'debt', tandem.opt_debt(b.realization_client_id))
         || case when o.id is not null then jsonb_build_object('order', tandem.opt_order_json(o.id)) else '{}'::jsonb end;
end $$;

-- «В долг»: отгружена, денег не взяли - отметка водителя (долг уже в журнале с отгрузки)
create or replace function tandem.opt_mark_debt(p_order bigint, p_who text) returns jsonb language plpgsql
set search_path to 'tandem', 'public' as $$
declare o tandem.opt_orders;
begin
  select * into o from tandem.opt_orders where id = p_order for update;
  if o.id is null then return tandem.err('not_found', 'Заявка не найдена - обновите список'); end if;
  if o.status <> 'shipped' then return tandem.err('validation', 'В долг можно отметить только отгруженную заявку'); end if;
  if o.debt_marked_at is null then
    update tandem.opt_orders set debt_marked_at = now(), debt_marked_by = p_who, updated_at = now() where id = o.id;
  end if;
  return jsonb_build_object('ok', true, 'order', tandem.opt_order_json(o.id));
end $$;

-- Покупатель: новый или правка. p_full - бэк-офис (все поля); иначе страница водителя (название, адрес, контакт,
-- телефон, дни). Поля, которых нет в запросе, при правке не меняются.
create or replace function tandem.opt_buyer_put(p jsonb, p_who text, p_full boolean) returns jsonb language plpgsql
set search_path to 'tandem', 'public' as $$
declare
  b tandem.opt_buyers; v_id bigint; v_name text; v_days int[]; v_ca uuid; v_rc text;
  v_limit numeric; v_disc numeric; v_promo numeric; v_until date; v_bad boolean;
begin
  v_id := case when p_full and coalesce(p->>'id', '') ~ '^[0-9]{1,18}$' then (p->>'id')::bigint end;
  if v_id is not null then
    select * into b from tandem.opt_buyers where id = v_id for update;
    if b.id is null then return tandem.err('not_found', 'Магазин не найден - обновите список'); end if;
  end if;
  v_name := left(regexp_replace(btrim(coalesce(p->>'name', b.name, '')), '\s+', ' ', 'g'), 120);
  if v_name = '' then return tandem.err('validation', 'Введите название магазина'); end if;
  if exists (select 1 from tandem.opt_buyers x where lower(x.name) = lower(v_name) and x.id is distinct from v_id) then
    return tandem.err('validation', 'Магазин «' || v_name || '» уже есть в списке'); end if;
  if p ? 'days' then
    if jsonb_typeof(p->'days') is distinct from 'array' then return tandem.err('validation', 'Дни доставки - списком'); end if;
    select bool_or(x !~ '^[1-7]$') into v_bad from jsonb_array_elements_text(p->'days') x;
    if coalesce(v_bad, false) then return tandem.err('validation', 'Дни доставки - числа от 1 (пн) до 7 (вс)'); end if;
    select coalesce(array_agg(distinct x::int order by x::int), '{}') into v_days from jsonb_array_elements_text(p->'days') x;
  else
    v_days := coalesce(b.days, '{}');
  end if;
  if p_full then
    v_limit := case when p ? 'debt_limit' then tandem.to_num(p->>'debt_limit') else b.debt_limit end;
    if p ? 'debt_limit' and nullif(btrim(coalesce(p->>'debt_limit', '')), '') is not null and (v_limit is null or v_limit < 0) then
      return tandem.err('validation', 'Лимит долга - число от нуля или пусто (без лимита)'); end if;
    v_disc := case when p ? 'discount' then tandem.to_num(p->>'discount') else b.discount end;
    v_promo := case when p ? 'promo_discount' then tandem.to_num(p->>'promo_discount') else b.promo_discount end;
    if (p ? 'discount' and nullif(btrim(coalesce(p->>'discount', '')), '') is not null and (v_disc is null or v_disc < 0 or v_disc >= 100))
       or (p ? 'promo_discount' and nullif(btrim(coalesce(p->>'promo_discount', '')), '') is not null
           and (v_promo is null or v_promo < 0 or v_promo >= 100)) then
      return tandem.err('validation', 'Скидка - от 0 до 99%'); end if;
    v_until := case when p ? 'promo_until' then tandem.to_date(p->>'promo_until') else b.promo_until end;
    if p ? 'promo_until' and nullif(p->>'promo_until', '') is not null and v_until is null then
      return tandem.err('validation', 'Дата конца акции - в виде ГГГГ-ММ-ДД'); end if;
  end if;

  if b.id is null then
    insert into tandem.counteragents (name, kind, bin, phone, note)
    values (v_name, 'customer', left(nullif(btrim(coalesce(p->>'bin', '')), ''), 20), left(nullif(btrim(coalesce(p->>'phone', '')), ''), 40),
            'Опт: покупатель (0083)')
    returning id into v_ca;
    v_rc := 'opt_' || substr(md5(random()::text || clock_timestamp()::text), 1, 10);
    insert into tandem.realization_clients (id, name, active, sort_order)
    values (v_rc, v_name, true, coalesce((select max(sort_order) from tandem.realization_clients), 0) + 10);
    insert into tandem.opt_buyers (name, address, contact, phone, bin, days, debt_limit, esf, discount, promo_discount, promo_until,
                                   note, active, sort_order, counteragent_id, realization_client_id, created_by)
    values (v_name, left(nullif(btrim(coalesce(p->>'address', '')), ''), 300), left(nullif(btrim(coalesce(p->>'contact', '')), ''), 120),
            left(nullif(btrim(coalesce(p->>'phone', '')), ''), 40), left(nullif(btrim(coalesce(p->>'bin', '')), ''), 20), v_days,
            v_limit, coalesce((p->>'esf')::boolean, false), v_disc, v_promo, v_until,
            left(nullif(btrim(coalesce(p->>'note', '')), ''), 500), coalesce((p->>'active')::boolean, true),
            coalesce(tandem.to_num(p->>'sort_order')::int, 100), v_ca, v_rc, p_who)
    returning * into b;
  else
    update tandem.opt_buyers set name = v_name,
           address = case when p ? 'address' then left(nullif(btrim(coalesce(p->>'address', '')), ''), 300) else address end,
           contact = case when p ? 'contact' then left(nullif(btrim(coalesce(p->>'contact', '')), ''), 120) else contact end,
           phone = case when p ? 'phone' then left(nullif(btrim(coalesce(p->>'phone', '')), ''), 40) else phone end,
           bin = case when p ? 'bin' then left(nullif(btrim(coalesce(p->>'bin', '')), ''), 20) else bin end,
           days = v_days, debt_limit = v_limit,
           esf = case when p ? 'esf' then coalesce((p->>'esf')::boolean, false) else esf end,
           discount = v_disc, promo_discount = v_promo, promo_until = v_until,
           note = case when p ? 'note' then left(nullif(btrim(coalesce(p->>'note', '')), ''), 500) else note end,
           active = case when p ? 'active' then coalesce((p->>'active')::boolean, true) else active end,
           sort_order = case when p ? 'sort_order' then coalesce(tandem.to_num(p->>'sort_order')::int, 100) else sort_order end,
           updated_by = p_who, updated_at = now()
     where id = b.id returning * into b;
    update tandem.counteragents set name = b.name, bin = b.bin, phone = b.phone where id = b.counteragent_id;
    update tandem.realization_clients set name = b.name, active = b.active where id = b.realization_client_id;
  end if;
  return jsonb_build_object('ok', true, 'buyer', tandem.opt_buyer_json(b));
end $$;

-- ---------- страница водителя: action 'opt' шлюза ----------
create or replace function tandem.opt_driver(p_pin text, p_op text, p_data jsonb) returns jsonb language plpgsql
set search_path to 'tandem', 'public' as $$
declare
  v_who text; v_today date := tandem.local_now()::date; v_cut text := tandem.setting('opt_cutoff', '16:00'); v_open boolean;
  v_id bigint; v_buyer bigint; v_date date; o tandem.opt_orders; v_reason text;
begin
  if coalesce(p_pin, '') = '' or p_pin ilike 'CHANGE-ME%' then return jsonb_build_object('ok', false, 'error', 'Нет доступа'); end if;
  if p_pin = (select value from tandem.settings where key = 'owner_pin') then v_who := 'собственник';
  elsif p_pin = (select value from tandem.settings where key = 'driver_pin') then v_who := 'водитель';
  else return jsonb_build_object('ok', false, 'error', 'Нет доступа');
  end if;
  p_data := coalesce(p_data, '{}'::jsonb);

  if p_op = 'home' then
    v_open := to_char(tandem.local_now(), 'HH24:MI') < v_cut;
    return jsonb_build_object('ok', true, 'who', v_who, 'today', v_today, 'now', to_char(tandem.local_now(), 'HH24:MI'),
      'cutoff', v_cut, 'tomorrow_open', v_open, 'default_date', v_today + case when v_open then 1 else 2 end,
      'store_name', (select name from tandem.stores where id = tandem.opt_store()),
      'buyers', coalesce((select jsonb_agg(tandem.opt_buyer_json(b) order by b.sort_order, b.name)
                            from tandem.opt_buyers b where b.active), '[]'::jsonb),
      'orders', coalesce((select jsonb_agg(tandem.opt_order_json(o2.id) order by o2.plan_date desc, o2.id desc)
                            from tandem.opt_orders o2
                           where o2.plan_date >= v_today - 7
                              or o2.id in (select c.opt_order_id from tandem.opt_buyers b2
                                             cross join lateral tandem.opt_cover(b2.realization_client_id) c
                                            where c.opt_order_id is not null and c.covered < c.delivered)), '[]'::jsonb),
      'cash', tandem.opt_cash_day(v_today),
      'holds', case when v_who = 'собственник'
                    then coalesce((select jsonb_agg(tandem.opt_order_json(o3.id) order by o3.created_at)
                                     from tandem.opt_orders o3 where o3.status = 'hold'), '[]'::jsonb)
                    else '[]'::jsonb end);
  end if;

  if p_op = 'prices' then
    v_buyer := case when coalesce(p_data->>'buyer_id', '') ~ '^[0-9]{1,18}$' then (p_data->>'buyer_id')::bigint end;
    v_date := coalesce(tandem.to_date(p_data->>'date'), v_today + 1);
    return jsonb_build_object('ok', true, 'date', v_date,
      'items', coalesce((select jsonb_agg(x.j order by x.j->>'grp', (x.j->>'sort_order')::int, x.j->>'title')
                           from (select tandem.opt_price_json(op, v_buyer, v_date) j from tandem.opt_prices op
                                  join tandem.items i on i.code = op.item_code
                                 where op.active and i.active and not coalesce(i.training, false)) x
                          where x.j->>'price' is not null), '[]'::jsonb));
  end if;

  if p_op = 'order_save' then
    return tandem.opt_order_put(p_data, v_who, case when v_who = 'собственник' then 'owner' else 'driver' end);
  end if;

  if p_op = 'order_cancel' then
    v_id := case when coalesce(p_data->>'id', '') ~ '^[0-9]{1,18}$' then (p_data->>'id')::bigint end;
    v_reason := left(nullif(btrim(coalesce(p_data->>'reason', '')), ''), 300);
    if v_reason is null then return tandem.err('validation', 'Укажите причину отмены'); end if;
    select * into o from tandem.opt_orders where id = v_id for update;
    if o.id is null then return tandem.err('not_found', 'Заявка не найдена - обновите список'); end if;
    if o.status not in ('hold', 'new') then
      return tandem.err('validation', 'Заявку уже приняли - отменить её может заведующая'); end if;
    update tandem.opt_orders set status = 'cancelled', cancel_reason = v_reason, status_note = v_reason,
           status_by = v_who, status_at = now(), updated_at = now() where id = o.id;
    return jsonb_build_object('ok', true, 'order', tandem.opt_order_json(o.id));
  end if;

  if p_op = 'pay' then return tandem.opt_pay(p_data, v_who, false); end if;

  if p_op = 'debt' then
    return tandem.opt_mark_debt(case when coalesce(p_data->>'order_id', '') ~ '^[0-9]{1,18}$' then (p_data->>'order_id')::bigint end, v_who);
  end if;

  if p_op = 'buyer_add' then
    return tandem.opt_buyer_put(p_data - 'id' - 'debt_limit' - 'discount' - 'promo_discount' - 'promo_until' - 'esf' - 'active', v_who, false);
  end if;

  if p_op = 'approve' then
    if v_who <> 'собственник' then return tandem.err('forbidden', 'Решение по долгу принимает собственник'); end if;
    return tandem.opt_approve(case when coalesce(p_data->>'id', '') ~ '^[0-9]{1,18}$' then (p_data->>'id')::bigint end,
                              coalesce((p_data->>'ok')::boolean, false), p_data->>'note', v_who);
  end if;

  return tandem.err('validation', 'Неизвестное действие страницы опта');
end $$;

-- ---------- отчёт: строки заявок периода с отгрузкой и сырьём ----------
create or replace function tandem.opt_report_lines(p_from date, p_to date)
returns table (order_id bigint, buyer_id bigint, plan_date date, want_date date, status text, ship_date date,
               item_code text, title text, grp text, pack_kg numeric, qty numeric, shipped numeric, price numeric,
               cost numeric, no_cost boolean)
language sql stable set search_path to 'tandem', 'public' as $$
  select o.id, o.buyer_id, o.plan_date, o.want_date, o.status, d.doc_date,
         l.item_code, coalesce(op.title, i.name), coalesce(op.grp, 'Прочее'), op.pack_kg, l.qty,
         case when o.status = 'shipped' then coalesce(l.shipped_qty, 0) else 0 end, l.price,
         coalesce(c.cost, 0), coalesce(c.no_cost, false)
    from tandem.opt_orders o
    join tandem.opt_order_lines l on l.order_id = o.id
    join tandem.items i on i.code = l.item_code
    left join tandem.opt_prices op on op.item_code = l.item_code
    left join tandem.documents d on d.id = o.invoice_id
    left join lateral (select coalesce(sum(cl.sum), 0) cost, (bool_or(coalesce(cl.price, 0) <= 0) or count(*) = 0) no_cost
                         from tandem.document_lines cl
                        where cl.document_id = o.invoice_id and cl.line_kind = 'consume' and cl.note = l.item_code) c
           on o.status = 'shipped' and coalesce(l.shipped_qty, 0) > 0
   where o.plan_date between p_from and p_to and o.status <> 'cancelled'
$$;

-- ---------- бэк-офис: раздел 'opt' ----------
create or replace function tandem.office_opt(action text, payload jsonb, v_user tandem.users) returns jsonb language plpgsql
set search_path to 'tandem', 'public' as $$
declare
  v_appr boolean := v_user.role in ('owner', 'admin');
  v_esf boolean := v_user.role in ('owner', 'admin', 'accountant', 'techbuh');
  v_view boolean := action like '%\_list' or action like '%\_get' or action like '%\_report';
  v_today date := tandem.local_now()::date;
  o tandem.opt_orders; b tandem.opt_buyers; op tandem.opt_prices;
  v_id bigint; v_from date; v_to date; v_date date; v_note text; v_to_st text; v_bad text; v_store uuid; v_doc uuid;
  v_res jsonb; v_det text; v_lines jsonb; v_total numeric; v_num text; v_s jsonb; v_grp text[]; v_small text[];
  v_cut text; v_disc numeric; v_cap numeric; v_kg numeric;
begin
  if v_user.role = 'accountant' and not v_view and action <> 'opt_esf_save' then
    return tandem.err('forbidden', 'Бухгалтер в опте отмечает только ЭСФ'); end if;
  v_id := case when coalesce(payload->>'id', '') ~ '^[0-9]{1,18}$' then (payload->>'id')::bigint end;

  if action = 'opt_home_get' then
    v_store := tandem.opt_store();
    return jsonb_build_object('ok', true, 'today', v_today,
      'settings', jsonb_build_object('cutoff', tandem.setting('opt_cutoff', '16:00'),
         'discount', coalesce(tandem.to_num(tandem.setting('opt_discount')), 25), 'store_id', v_store,
         'store_name', (select name from tandem.stores where id = v_store),
         'capacity_kg', coalesce(tandem.to_num(tandem.setting('opt_capacity_kg')), 45),
         'small_groups', to_jsonb(coalesce((select array_agg(btrim(x)) from unnest(string_to_array(tandem.setting('opt_small_groups', ''), ',')) x
                                             where btrim(x) <> ''), '{}'::text[]))),
      'can', jsonb_build_object('approve', v_appr, 'esf', v_esf, 'settings', v_appr,
         'edit', tandem.office_can(v_user.role, 'opt', 'edit') and v_user.role <> 'accountant',
         'kitchen', tandem.office_can(v_user.role, 'opt', 'edit') and v_user.role <> 'accountant',
         'ship', tandem.office_can(v_user.role, 'opt', 'edit') and v_user.role <> 'accountant'
                 and tandem.office_can(v_user.role, 'doc:invoice_out', 'edit')),
      'holds_count', (select count(*) from tandem.opt_orders where status = 'hold'));
  end if;

  if action = 'opt_orders_list' then
    v_from := coalesce(tandem.to_date(payload->>'date_from'), v_today);
    v_to := coalesce(tandem.to_date(payload->>'date_to'), v_from + 6);
    if v_to < v_from or v_to - v_from > 93 then return tandem.err('validation', 'Период - не больше 3 месяцев'); end if;
    return jsonb_build_object('ok', true, 'date_from', v_from, 'date_to', v_to,
      'orders', coalesce((select jsonb_agg(tandem.opt_order_json(x.id) order by x.plan_date, x.status = 'cancelled', x.id)
                            from tandem.opt_orders x where x.plan_date between v_from and v_to), '[]'::jsonb),
      'days', coalesce((select jsonb_agg(jsonb_build_object('date', z.plan_date, 'count', z.n, 'total', z.total,
                                                            'holds', z.holds) order by z.plan_date)
                          -- сумма дня - как в списке дня: отгруженная заявка по накладной, остальные по принятому (или заказанному)
                          from (select x.plan_date, count(distinct x.id) n, count(distinct x.id) filter (where x.status = 'hold') holds,
                                       coalesce(sum(l.price * case when x.status = 'shipped' then coalesce(l.shipped_qty, 0)
                                                                   else coalesce(l.accepted_qty, l.qty) end), 0) total
                                  from tandem.opt_orders x left join tandem.opt_order_lines l on l.order_id = x.id
                                 where x.plan_date between v_from and v_to and x.status <> 'cancelled'
                                 group by x.plan_date) z), '[]'::jsonb),
      'holds', coalesce((select jsonb_agg(tandem.opt_order_json(x.id) order by x.created_at) from tandem.opt_orders x
                          where x.status = 'hold'), '[]'::jsonb));
  end if;

  if action = 'opt_order_get' then
    if not exists (select 1 from tandem.opt_orders where id = v_id) then return tandem.err('not_found', 'Заявка не найдена'); end if;
    return jsonb_build_object('ok', true, 'order', tandem.opt_order_json(v_id));
  end if;

  if action = 'opt_order_save' then
    return tandem.opt_order_put(payload, v_user.name, case when v_appr then 'office_approver' else 'office' end);
  end if;

  if action = 'opt_order_status' then
    v_to_st := payload->>'to';
    v_note := left(nullif(btrim(coalesce(payload->>'note', '')), ''), 500);
    if v_to_st in ('approved', 'rejected') then
      if not v_appr then return tandem.err('forbidden', 'Решение по долгу принимает собственник или администратор'); end if;
      return tandem.opt_approve(v_id, v_to_st = 'approved', v_note, v_user.name);
    end if;
    select * into o from tandem.opt_orders where id = v_id for update;
    if o.id is null then return tandem.err('not_found', 'Заявка не найдена - обновите список'); end if;
    if o.status = 'shipped' then return tandem.err('validation', 'Заявка уже отгружена - сначала отмените отгрузку'); end if;
    if o.status = 'cancelled' then return tandem.err('validation', 'Заявка отменена'); end if;
    if o.status = 'hold' and v_to_st in ('accepted', 'partial') then
      return tandem.err('validation', 'Заявка ждёт решения по долгу'); end if;
    if v_to_st = 'accepted' then
      update tandem.opt_order_lines set accepted_qty = null where order_id = o.id;
      update tandem.opt_orders set status = 'accepted', status_note = coalesce(v_note, status_note), status_by = v_user.name,
             status_at = now(), updated_at = now() where id = o.id;
    elsif v_to_st = 'partial' then
      if v_note is null then return tandem.err('validation', 'Напишите, чего не будет и что предлагаете взамен'); end if;
      if jsonb_typeof(payload->'lines') is distinct from 'array' then return tandem.err('validation', 'Укажите, сколько принято по строкам'); end if;
      if jsonb_array_length(payload->'lines') = 0 then return tandem.err('validation', 'Укажите, сколько принято по строкам'); end if;
      select string_agg(coalesce(i.name, x->>'item_code', '?'), ', ') into v_bad
        from jsonb_array_elements(payload->'lines') x
        left join tandem.opt_order_lines l on l.order_id = o.id and l.item_code = x->>'item_code'
        left join tandem.items i on i.code = x->>'item_code'
       where l.item_code is null or tandem.to_num(x->>'accepted_qty') is null or tandem.to_num(x->>'accepted_qty') < 0
          or tandem.to_num(x->>'accepted_qty') > l.qty;
      if v_bad is not null then
        return tandem.err('validation', 'Принято - число от нуля до заказанного, позиция - из заявки: ' || v_bad); end if;
      update tandem.opt_order_lines l set accepted_qty = tandem.to_num(x->>'accepted_qty')
        from jsonb_array_elements(payload->'lines') x where l.order_id = o.id and l.item_code = x->>'item_code';
      update tandem.opt_orders set status = 'partial', status_note = v_note, status_by = v_user.name, status_at = now(),
             updated_at = now() where id = o.id;
    elsif v_to_st = 'moved' then
      v_date := tandem.to_date(payload->>'plan_date');
      if v_date is null or v_date < v_today - 7 or v_date > v_today + 60 then
        return tandem.err('validation', 'Новая дата - в виде ГГГГ-ММ-ДД, не дальше 60 дней'); end if;
      if v_note is null then return tandem.err('validation', 'Напишите причину переноса'); end if;
      update tandem.opt_orders set plan_date = v_date, status_note = v_note, status_by = v_user.name, status_at = now(),
             updated_at = now() where id = o.id;
    elsif v_to_st = 'cancelled' then
      if v_note is null then return tandem.err('validation', 'Укажите причину отмены'); end if;
      update tandem.opt_orders set status = 'cancelled', cancel_reason = v_note, status_note = v_note, status_by = v_user.name,
             status_at = now(), updated_at = now() where id = o.id;
    else
      return tandem.err('validation', 'Неизвестный статус заявки');
    end if;
    return jsonb_build_object('ok', true, 'order', tandem.opt_order_json(o.id));
  end if;

  -- Отгрузка: расходная накладная со склада опта, проведение, «отвёз» в журнал развоза. Ошибка накладной или проведения
  -- откатывает всё (подтранзакция): заявка остаётся неотгруженной, документа нет.
  if action = 'opt_ship' then
    select * into o from tandem.opt_orders where id = v_id for update;
    if o.id is null then return tandem.err('not_found', 'Заявка не найдена - обновите список'); end if;
    if o.status = 'shipped' then return tandem.err('validation', 'Заявка уже отгружена'); end if;
    if o.status = 'cancelled' then return tandem.err('validation', 'Заявка отменена'); end if;
    if o.status = 'hold' then return tandem.err('validation', 'Заявка ждёт решения по долгу - отгружать рано'); end if;
    v_store := tandem.opt_store();
    if v_store is null then return tandem.err('validation', 'Не выбран склад опта - задайте его во вкладке «Прайс»'); end if;
    select * into b from tandem.opt_buyers where id = o.buyer_id;
    v_date := coalesce(tandem.to_date(payload->>'date'), v_today);
    if v_date > v_today or v_date < v_today - 30 then
      return tandem.err('validation', 'Дата отгрузки - сегодня или не раньше 30 дней назад'); end if;
    if payload ? 'lines' and jsonb_typeof(payload->'lines') = 'array' then
      select string_agg(coalesce(i.name, x->>'item_code', '?'), ', ') into v_bad
        from jsonb_array_elements(payload->'lines') x
        left join tandem.opt_order_lines l on l.order_id = o.id and l.item_code = x->>'item_code'
        left join tandem.items i on i.code = x->>'item_code'
       where l.item_code is null or tandem.to_num(x->>'qty') is null or tandem.to_num(x->>'qty') < 0;
      if v_bad is not null then
        return tandem.err('validation', 'Отгружено - число от нуля, позиция - из заявки: ' || v_bad); end if;
    end if;
    -- факт строки: присланное количество, иначе принятое, иначе заказанное
    select jsonb_agg(jsonb_build_object('item_code', f.item_code, 'qty', f.fact, 'price', f.price) order by f.sort_order)
      into v_lines
      from (select l.item_code, l.price, l.sort_order,
                   coalesce((select tandem.to_num(x->>'qty') from jsonb_array_elements(case when jsonb_typeof(payload->'lines') = 'array'
                                                                                              then payload->'lines' else '[]'::jsonb end) x
                              where x->>'item_code' = l.item_code limit 1),
                            case when jsonb_typeof(payload->'lines') = 'array' then 0 end,
                            coalesce(l.accepted_qty, l.qty)) fact
              from tandem.opt_order_lines l where l.order_id = o.id) f
     where f.fact > 0;
    if v_lines is null then return tandem.err('validation', 'Нечего отгружать: все количества - ноль'); end if;
    begin
      v_res := tandem.office_stock('doc_save', jsonb_build_object('doc_type', 'invoice_out', 'doc_date', v_date, 'store_from', v_store,
                 'counteragent_id', b.counteragent_id, 'comment', 'Опт: заявка №' || o.id || ', ' || b.name,
                 'client_key', 'opt:' || o.id, 'lines', v_lines), v_user);
      if not coalesce((v_res->>'ok')::boolean, false) then raise exception 'opt_fail' using detail = v_res::text; end if;
      v_doc := (v_res->>'id')::uuid;
      update tandem.documents set source_kind = 'opt', source_id = o.id::text where id = v_doc;
      v_res := tandem.doc_post(v_doc, v_user);
      if not coalesce((v_res->>'ok')::boolean, false) then raise exception 'opt_fail' using detail = v_res::text; end if;
    exception when raise_exception then
      if sqlerrm = 'opt_fail' then
        get stacked diagnostics v_det = pg_exception_detail;
        return v_det::jsonb;
      end if;
      raise;
    end;
    update tandem.opt_order_lines l set shipped_qty = coalesce((select (x->>'qty')::numeric from jsonb_array_elements(v_lines) x
                                                                  where x->>'item_code' = l.item_code limit 1), 0)
     where l.order_id = o.id;
    select number, total_sum into v_num, v_total from tandem.documents where id = v_doc;
    update tandem.opt_orders set status = 'shipped', invoice_id = v_doc, shipped_at = now(), shipped_by = v_user.name,
           debt_marked_at = null, debt_marked_by = null, updated_at = now() where id = o.id;
    insert into tandem.realization_ledger (uid, entry_date, client_id, delivered, note, created_by, opt_order_id)
    values (gen_random_uuid(), v_date, b.realization_client_id, v_total, 'Опт: заявка №' || o.id || ', накладная ' || v_num,
            v_user.name, o.id);
    return jsonb_build_object('ok', true, 'order', tandem.opt_order_json(o.id),
      'invoice', jsonb_build_object('id', v_doc, 'number', v_num, 'date', v_date, 'total', v_total),
      'warnings', coalesce(v_res->'warnings', '[]'::jsonb));
  end if;

  if action = 'opt_unship' then
    v_note := left(nullif(btrim(coalesce(payload->>'reason', '')), ''), 300);
    if v_note is null then return tandem.err('validation', 'Укажите причину отмены отгрузки'); end if;
    select * into o from tandem.opt_orders where id = v_id for update;
    if o.id is null then return tandem.err('not_found', 'Заявка не найдена - обновите список'); end if;
    if o.status <> 'shipped' then return tandem.err('validation', 'Заявка не отгружена'); end if;
    if o.esf_done_at is not null then
      return tandem.err('validation', 'По отгрузке уже выписана ЭСФ - сначала снимите отметку во вкладке «ЭСФ»'); end if;
    begin
      if o.invoice_id is not null then
        v_res := tandem.doc_unpost(o.invoice_id, v_user);
        if not coalesce((v_res->>'ok')::boolean, false) then raise exception 'opt_fail' using detail = v_res::text; end if;
        update tandem.opt_orders set invoice_id = null where id = o.id;
        delete from tandem.documents where id = o.invoice_id;
      end if;
    exception when raise_exception then
      if sqlerrm = 'opt_fail' then
        get stacked diagnostics v_det = pg_exception_detail;
        return v_det::jsonb;
      end if;
      raise;
    end;
    update tandem.realization_ledger set cancelled_at = now(), cancel_reason = 'Отгрузку отменили: ' || v_note, cancelled_by = v_user.name
     where opt_order_id = o.id and delivered > 0 and cancelled_at is null;
    update tandem.opt_order_lines set shipped_qty = null where order_id = o.id;
    update tandem.opt_orders set status = case when exists (select 1 from tandem.opt_order_lines l where l.order_id = o.id
                                                             and l.accepted_qty is not null) then 'partial' else 'accepted' end,
           invoice_id = null, shipped_at = null, shipped_by = null, debt_marked_at = null, debt_marked_by = null,
           status_note = 'Отгрузку отменили: ' || v_note, status_by = v_user.name, status_at = now(), updated_at = now()
     where id = o.id;
    return jsonb_build_object('ok', true, 'order', tandem.opt_order_json(o.id));
  end if;

  if action = 'opt_pay' then return tandem.opt_pay(payload, v_user.name, true); end if;

  if action = 'opt_pay_debt' then
    return tandem.opt_mark_debt(case when coalesce(payload->>'order_id', '') ~ '^[0-9]{1,18}$' then (payload->>'order_id')::bigint end,
                                v_user.name);
  end if;

  if action = 'opt_pay_cancel' then
    if not v_appr then return tandem.err('forbidden', 'Отменить оплату может собственник или администратор'); end if;
    v_note := left(nullif(btrim(coalesce(payload->>'reason', '')), ''), 300);
    if v_note is null then return tandem.err('validation', 'Укажите причину отмены'); end if;
    update tandem.realization_ledger set cancelled_at = coalesce(cancelled_at, now()), cancel_reason = coalesce(cancel_reason, v_note),
           cancelled_by = coalesce(cancelled_by, v_user.name)
     where id = v_id and paid > 0 and delivered = 0;
    if not found then return tandem.err('not_found', 'Оплата не найдена - обновите список'); end if;
    return jsonb_build_object('ok', true);
  end if;

  if action = 'opt_buyers_list' then
    return jsonb_build_object('ok', true, 'buyers', coalesce((select jsonb_agg(tandem.opt_buyer_json(x) order by x.active desc, x.sort_order, x.name)
                                                                from tandem.opt_buyers x), '[]'::jsonb));
  end if;

  if action = 'opt_buyer_save' then return tandem.opt_buyer_put(payload, v_user.name, true); end if;

  if action = 'opt_prices_list' then
    return jsonb_build_object('ok', true, 'discount', coalesce(tandem.to_num(tandem.setting('opt_discount')), 25),
      'items', coalesce((select jsonb_agg(tandem.opt_price_json(x, null, v_today) order by x.grp, x.sort_order, x.title)
                           from tandem.opt_prices x), '[]'::jsonb),
      'groups', coalesce((select jsonb_agg(g order by g) from (select distinct grp g from tandem.opt_prices) z), '[]'::jsonb));
  end if;

  if action = 'opt_price_save' then
    if not exists (select 1 from tandem.items where code = payload->>'item_code' and not coalesce(training, false)) then
      return tandem.err('validation', 'Позиция не найдена'); end if;
    if nullif(btrim(coalesce(payload->>'own_price', '')), '') is not null
       and (tandem.to_num(payload->>'own_price') is null or tandem.to_num(payload->>'own_price') <= 0) then
      return tandem.err('validation', 'Своя цена - число больше нуля или пусто'); end if;
    if nullif(btrim(coalesce(payload->>'pack_kg', '')), '') is not null
       and (tandem.to_num(payload->>'pack_kg') is null or tandem.to_num(payload->>'pack_kg') <= 0 or tandem.to_num(payload->>'pack_kg') > 100) then
      return tandem.err('validation', 'Кг в пачке - число больше нуля или пусто'); end if;
    if tandem.to_num(payload->>'own_price') is null and tandem.opt_retail(payload->>'item_code') is null then
      return tandem.err('validation', 'У позиции нет цены кассы - задайте свою оптовую цену'); end if;
    insert into tandem.opt_prices as x (item_code, title, grp, pack_kg, own_price, active, sort_order, updated_by, updated_at)
    values (payload->>'item_code',
            left(coalesce(nullif(btrim(coalesce(payload->>'title', '')), ''), (select name from tandem.items where code = payload->>'item_code')), 200),
            left(coalesce(nullif(btrim(coalesce(payload->>'grp', '')), ''), 'Прочее'), 60),
            tandem.to_num(payload->>'pack_kg'), tandem.to_num(payload->>'own_price'), coalesce((payload->>'active')::boolean, true),
            coalesce(tandem.to_num(payload->>'sort_order')::int, 100), v_user.name, now())
    on conflict (item_code) do update set title = excluded.title, grp = excluded.grp, pack_kg = excluded.pack_kg,
           own_price = excluded.own_price, active = excluded.active,
           sort_order = case when payload ? 'sort_order' then excluded.sort_order else x.sort_order end,
           updated_by = excluded.updated_by, updated_at = now()
    returning * into op;
    return jsonb_build_object('ok', true, 'item', tandem.opt_price_json(op, null, v_today));
  end if;

  if action = 'opt_settings_save' then
    if not v_appr then return tandem.err('forbidden', 'Настройки опта меняет собственник или администратор'); end if;
    if payload ? 'cutoff' then
      v_cut := btrim(coalesce(payload->>'cutoff', ''));
      if v_cut !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$' then return tandem.err('validation', 'Отсечка - время ЧЧ:ММ, от 00:00 до 23:59'); end if;
    end if;
    if payload ? 'discount' then
      v_disc := tandem.to_num(payload->>'discount');
      if v_disc is null or v_disc < 0 or v_disc >= 100 then return tandem.err('validation', 'Скидка - от 0 до 99%'); end if;
    end if;
    if payload ? 'capacity_kg' then
      v_cap := tandem.to_num(payload->>'capacity_kg');
      if v_cap is null or v_cap < 0 or v_cap > 100000 then return tandem.err('validation', 'Мощность цеха - кг в день, число от нуля'); end if;
    end if;
    if payload ? 'store_id' and nullif(payload->>'store_id', '') is not null
       and not exists (select 1 from tandem.stores where id::text = payload->>'store_id' and active) then
      return tandem.err('validation', 'Склад не найден или выключен'); end if;
    if payload ? 'small_groups' then
      if jsonb_typeof(payload->'small_groups') = 'array' then
        select array_agg(left(btrim(x), 60)) into v_small from jsonb_array_elements_text(payload->'small_groups') x where btrim(x) <> '';
      else
        select array_agg(left(btrim(x), 60)) into v_small from unnest(string_to_array(coalesce(payload->>'small_groups', ''), ',')) x
         where btrim(x) <> '';
      end if;
    end if;
    insert into tandem.settings (key, value)
    select k, v from (values ('opt_cutoff', case when payload ? 'cutoff' then v_cut end),
                             ('opt_discount', case when payload ? 'discount' then v_disc::text end),
                             ('opt_capacity_kg', case when payload ? 'capacity_kg' then v_cap::text end),
                             ('opt_store_id', case when payload ? 'store_id' then coalesce(payload->>'store_id', '') end),
                             ('opt_small_groups', case when payload ? 'small_groups' then coalesce(array_to_string(v_small, ','), '') end)) z(k, v)
     where v is not null
    on conflict (key) do update set value = excluded.value;
    return tandem.office_opt('opt_home_get', '{}'::jsonb, v_user) - 'can' - 'holds_count' - 'today';
  end if;

  -- План кухни на день: заявки опта (кроме отменённых) - отгружено, иначе принято, иначе заказано; кг по пачкам
  if action = 'opt_plan_get' then
    v_date := tandem.to_date(payload->>'date');
    if v_date is null then return tandem.err('validation', 'Дата - в виде ГГГГ-ММ-ДД'); end if;
    select coalesce(array_agg(btrim(x)), '{}') into v_small from unnest(string_to_array(tandem.setting('opt_small_groups', ''), ',')) x
     where btrim(x) <> '';
    return (with q as (
        select o2.id, o2.status, l.item_code, coalesce(op2.title, i.name) title, coalesce(op2.grp, 'Прочее') grp, op2.pack_kg,
               case when o2.status = 'shipped' then coalesce(l.shipped_qty, 0) else coalesce(l.accepted_qty, l.qty) end qty
          from tandem.opt_orders o2 join tandem.opt_order_lines l on l.order_id = o2.id
          join tandem.items i on i.code = l.item_code left join tandem.opt_prices op2 on op2.item_code = l.item_code
         where o2.plan_date = v_date and o2.status <> 'cancelled')
      select jsonb_build_object('ok', true, 'date', v_date,
        'items', coalesce((select jsonb_agg(jsonb_build_object('item_code', z.item_code, 'title', z.title, 'grp', z.grp, 'qty', z.qty,
                                                               'kg', z.kg) order by z.grp, z.title)
                             from (select item_code, title, grp, sum(qty) qty, sum(qty * pack_kg) kg from q where qty > 0
                                    group by 1, 2, 3) z), '[]'::jsonb),
        'groups', coalesce((select jsonb_agg(jsonb_build_object('grp', z.grp, 'qty', z.qty, 'kg', z.kg) order by z.grp)
                              from (select grp, sum(qty) qty, coalesce(sum(qty * pack_kg), 0) kg from q where qty > 0 group by 1) z), '[]'::jsonb),
        'total_kg', (select coalesce(sum(qty * pack_kg), 0) from q),
        'small_kg', (select coalesce(sum(qty * pack_kg), 0) from q where grp = any(v_small)),
        'small_groups', to_jsonb(v_small),
        'capacity_kg', coalesce(tandem.to_num(tandem.setting('opt_capacity_kg')), 45),
        'no_kg', coalesce((select jsonb_agg(distinct title) from q where pack_kg is null and qty > 0), '[]'::jsonb),
        'orders', coalesce((select jsonb_agg(jsonb_build_object('no', o3.id, 'buyer_name', b3.name, 'status', o3.status,
                     'status_name', (tandem.opt_order_json(o3.id))->>'status_name', 'moved', o3.plan_date <> o3.want_date,
                     'lines', (select jsonb_agg(jsonb_build_object('title', q2.title, 'qty', q2.qty) order by q2.title)
                                 from q q2 where q2.id = o3.id and q2.qty > 0)) order by b3.name, o3.id)
                              from tandem.opt_orders o3 join tandem.opt_buyers b3 on b3.id = o3.buyer_id
                             where o3.plan_date = v_date and o3.status <> 'cancelled'), '[]'::jsonb)));
  end if;

  if action = 'opt_cash_list' then
    v_from := coalesce(tandem.to_date(payload->>'date_from'), v_today - 6);
    v_to := coalesce(tandem.to_date(payload->>'date_to'), v_today);
    if v_to < v_from or v_to - v_from > 62 then return tandem.err('validation', 'Период - не больше двух месяцев'); end if;
    return jsonb_build_object('ok', true, 'days', (select jsonb_agg(tandem.opt_cash_day(d::date) order by d)
                                                     from generate_series(v_from, v_to, interval '1 day') d));
  end if;

  if action = 'opt_cash_save' then
    v_date := coalesce(tandem.to_date(payload->>'date'), v_today);
    if v_date > v_today or v_date < v_today - 31 then return tandem.err('validation', 'Дата - не позже сегодня и не раньше месяца назад'); end if;
    v_total := tandem.to_num(payload->>'amount');
    if v_total is null or v_total <= 0 or v_total > 100000000 then return tandem.err('validation', 'Сумма - число больше нуля'); end if;
    begin
      insert into tandem.opt_cash (uid, day, amount, note, created_by)
      values (nullif(btrim(coalesce(payload->>'uid', '')), '')::uuid, v_date, round(v_total, 2),
              left(nullif(btrim(coalesce(payload->>'note', '')), ''), 300), v_user.name)
      on conflict (uid) do nothing;
    exception when invalid_text_representation then
      return tandem.err('validation', 'Неверный номер записи (uid)');
    end;
    return jsonb_build_object('ok', true, 'day', tandem.opt_cash_day(v_date));
  end if;

  if action = 'opt_cash_cancel' then
    if not v_appr then return tandem.err('forbidden', 'Отменить сдачу денег может собственник или администратор'); end if;
    v_note := left(nullif(btrim(coalesce(payload->>'reason', '')), ''), 300);
    if v_note is null then return tandem.err('validation', 'Укажите причину отмены'); end if;
    update tandem.opt_cash set cancelled_at = coalesce(cancelled_at, now()), cancelled_by = coalesce(cancelled_by, v_user.name),
           cancel_reason = coalesce(cancel_reason, v_note) where id = v_id;
    if not found then return tandem.err('not_found', 'Запись не найдена - обновите список'); end if;
    return jsonb_build_object('ok', true);
  end if;

  if action = 'opt_report' then
    v_from := tandem.to_date(payload->>'date_from');
    v_to := tandem.to_date(payload->>'date_to');
    if v_from is null or v_to is null or v_to < v_from or v_to - v_from > 370 then
      return tandem.err('validation', 'Период - даты ГГГГ-ММ-ДД, не больше года'); end if;
    return (with ln as (select * from tandem.opt_report_lines(v_from, v_to)),
      ord as (select ln.order_id, ln.buyer_id, ln.status, ln.plan_date, ln.want_date, ln.ship_date,
                     sum(ln.qty * ln.price) ordered, sum(ln.shipped * ln.price) shipped_sum, sum(ln.cost) cost,
                     bool_and(ln.shipped >= ln.qty) is_full
                from ln group by 1, 2, 3, 4, 5, 6),
      ordx as (select ord.*, (ord.status = 'shipped' and ord.is_full and ord.ship_date <= ord.want_date) on_time,
                      (ord.status = 'shipped' or ord.plan_date <= v_today) due
                 from ord),
      pay as (select l.entry_date, coalesce(l.method, 'cash') m, l.paid from tandem.realization_ledger l
               where l.entry_date between v_from and v_to and l.paid > 0 and l.cancelled_at is null and l.created_by = 'водитель'),
      cash as (select c.day, sum(c.amount) amount from tandem.opt_cash c
                where c.day between v_from and v_to and c.cancelled_at is null group by 1),
      tot as (select count(*) n, coalesce(sum(ordered), 0) ordered, coalesce(sum(shipped_sum), 0) shipped,
                     coalesce(sum(case when due then ordered - shipped_sum else 0 end), 0) shortfall,
                     coalesce(sum(case when status = 'shipped' then cost else 0 end), 0) cost,
                     count(*) filter (where on_time) ot_n, count(*) filter (where due) due_n
                from ordx)
      select jsonb_build_object('ok', true, 'date_from', v_from, 'date_to', v_to,
        'totals', (select jsonb_build_object('orders', tot.n, 'ordered_sum', tot.ordered, 'shipped_sum', tot.shipped,
                     'shortfall_sum', tot.shortfall,
                     'on_time_pct', case when tot.due_n > 0 then round(100.0 * tot.ot_n / tot.due_n) end,
                     'margin', tot.shipped - tot.cost,
                     'margin_pct', case when tot.shipped > 0 then round(100.0 * (tot.shipped - tot.cost) / tot.shipped, 1) end,
                     'markup_pct', case when tot.cost > 0 then round(100.0 * (tot.shipped - tot.cost) / tot.cost, 1) end,
                     'kg_shipped', (select coalesce(sum(shipped * pack_kg), 0) from ln),
                     'collected', jsonb_build_object('cash', (select coalesce(sum(paid), 0) from pay where m = 'cash'),
                                                     'kaspi', (select coalesce(sum(paid), 0) from pay where m = 'kaspi'),
                                                     'transfer', (select coalesce(sum(paid), 0) from pay where m = 'transfer')),
                     'handed', (select coalesce(sum(amount), 0) from cash),
                     'debt_total', (select coalesce(sum(tandem.opt_debt(x.realization_client_id)), 0) from tandem.opt_buyers x))
                   from tot),
        'by_buyer', coalesce((select jsonb_agg(jsonb_build_object('buyer_id', z.buyer_id, 'name', bx.name, 'orders', z.n,
                       'ordered_sum', z.ordered, 'shipped_sum', z.shipped, 'shortfall_sum', z.shortfall, 'on_time', z.ot_n,
                       'late', z.late_n, 'partial', z.part_n, 'not_shipped', z.ns_n, 'margin', z.shipped - z.cost,
                       'debt', tandem.opt_debt(bx.realization_client_id), 'debt_age_days', (tandem.opt_buyer_json(bx))->'debt_age_days')
                       order by z.shipped desc, bx.name)
                     from (select buyer_id, count(*) n, sum(ordered) ordered, sum(shipped_sum) shipped,
                                  sum(case when due then ordered - shipped_sum else 0 end) shortfall,
                                  sum(case when status = 'shipped' then cost else 0 end) cost,
                                  count(*) filter (where on_time) ot_n,
                                  count(*) filter (where status = 'shipped' and is_full and not on_time) late_n,
                                  count(*) filter (where status = 'shipped' and not is_full) part_n,
                                  count(*) filter (where status <> 'shipped' and plan_date <= v_today) ns_n
                             from ordx group by 1) z join tandem.opt_buyers bx on bx.id = z.buyer_id), '[]'::jsonb),
        'by_item', coalesce((select jsonb_agg(jsonb_build_object('item_code', z.item_code, 'title', z.title, 'grp', z.grp,
                       'ordered_qty', z.ordered_qty, 'shipped_qty', z.shipped_qty, 'shortfall_qty', z.shortfall_qty, 'kg', z.kg,
                       'sum', z.sum, 'cost', z.cost, 'margin', z.sum - z.cost,
                       'markup_pct', case when z.cost > 0 then round(100.0 * (z.sum - z.cost) / z.cost, 1) end,
                       'no_cost', z.no_cost) order by z.sum desc, z.title)
                     from (select ln.item_code, min(ln.title) title, min(ln.grp) grp, sum(ln.qty) ordered_qty, sum(ln.shipped) shipped_qty,
                                  sum(case when ln.status = 'shipped' or ln.plan_date <= v_today then ln.qty - ln.shipped else 0 end) shortfall_qty,
                                  coalesce(sum(ln.shipped * ln.pack_kg), 0) kg, sum(ln.shipped * ln.price) sum, sum(ln.cost) cost,
                                  bool_or(ln.no_cost) no_cost
                             from ln group by ln.item_code) z), '[]'::jsonb),
        'by_group', coalesce((select jsonb_agg(jsonb_build_object('grp', z.grp, 'sum', z.sum, 'kg', z.kg, 'margin', z.sum - z.cost,
                       'share_pct', case when (select shipped from tot) > 0 then round(100.0 * z.sum / (select shipped from tot), 1) end)
                       order by z.sum desc, z.grp)
                     from (select ln.grp, sum(ln.shipped * ln.price) sum, coalesce(sum(ln.shipped * ln.pack_kg), 0) kg, sum(ln.cost) cost
                             from ln group by ln.grp) z), '[]'::jsonb),
        'on_time', (select jsonb_build_object('total', count(*), 'on_time', count(*) filter (where on_time),
                       'late', count(*) filter (where status = 'shipped' and is_full and not on_time),
                       'partial', count(*) filter (where status = 'shipped' and not is_full),
                       'not_shipped', count(*) filter (where status <> 'shipped' and plan_date <= v_today),
                       'cancelled', (select count(*) from tandem.opt_orders c where c.plan_date between v_from and v_to
                                       and c.status = 'cancelled'))
                      from ordx),
        'production', coalesce((select jsonb_agg(jsonb_build_object('date', z.d, 'kg', z.kg, 'shipped_kg', z.skg, 'groups', z.groups)
                         order by z.d)
                       from (select dd.d, coalesce((select sum(pl.qty * px.pack_kg) from tandem.documents pd
                                                      join tandem.document_lines pl on pl.document_id = pd.id and pl.line_kind = 'item'
                                                      join tandem.opt_prices px on px.item_code = pl.item_code
                                                     where pd.doc_type = 'production' and pd.status = 'posted' and pd.doc_date = dd.d
                                                       and pd.store_from = tandem.opt_store()), 0) kg,
                                    coalesce((select sum(ln2.shipped * ln2.pack_kg) from ln ln2 where ln2.ship_date = dd.d), 0) skg,
                                    coalesce((select jsonb_object_agg(g.grp, g.kg) from (
                                                select px.grp, sum(pl.qty * px.pack_kg) kg from tandem.documents pd
                                                  join tandem.document_lines pl on pl.document_id = pd.id and pl.line_kind = 'item'
                                                  join tandem.opt_prices px on px.item_code = pl.item_code
                                                 where pd.doc_type = 'production' and pd.status = 'posted' and pd.doc_date = dd.d
                                                   and pd.store_from = tandem.opt_store() and px.pack_kg is not null group by 1) g), '{}'::jsonb) groups
                               from (select generate_series(v_from, v_to, interval '1 day')::date d) dd) z
                      where z.kg > 0 or z.skg > 0), '[]'::jsonb),
        'driver', coalesce((select jsonb_agg(jsonb_build_object('date', z.d, 'cash', z.cash, 'kaspi', z.kaspi, 'transfer', z.transfer,
                       'handed', z.handed, 'diff', z.cash - z.handed) order by z.d)
                     from (select dd.d, coalesce((select sum(paid) from pay where entry_date = dd.d and m = 'cash'), 0) cash,
                                  coalesce((select sum(paid) from pay where entry_date = dd.d and m = 'kaspi'), 0) kaspi,
                                  coalesce((select sum(paid) from pay where entry_date = dd.d and m = 'transfer'), 0) transfer,
                                  coalesce((select amount from cash where day = dd.d), 0) handed
                             from (select generate_series(v_from, v_to, interval '1 day')::date d) dd) z
                    where z.cash + z.kaspi + z.transfer + z.handed > 0), '[]'::jsonb),
        'new_buyers', coalesce((select jsonb_agg(jsonb_build_object('id', x.id, 'name', x.name, 'created_at', x.created_at) order by x.created_at)
                         from tandem.opt_buyers x
                        where ((x.created_at at time zone 'UTC') + interval '5 hours')::date between v_from and v_to), '[]'::jsonb),
        'idle_buyers', coalesce((select jsonb_agg(jsonb_build_object('id', x.id, 'name', x.name, 'last_order_date', z.last) order by z.last nulls first, x.name)
                         from tandem.opt_buyers x
                         left join lateral (select max(y.plan_date) last from tandem.opt_orders y
                                             where y.buyer_id = x.id and y.status <> 'cancelled' and y.plan_date <= v_to) z on true
                        where x.active and (z.last is null or z.last < v_to - 13)), '[]'::jsonb))
      from (select 1) one);
  end if;

  if action = 'opt_esf_list' then
    v_from := coalesce(tandem.to_date(payload->>'date_from'), v_today - 30);
    v_to := coalesce(tandem.to_date(payload->>'date_to'), v_today);
    if v_to < v_from or v_to - v_from > 370 then return tandem.err('validation', 'Период - не больше года'); end if;
    return jsonb_build_object('ok', true, 'rows', coalesce((select jsonb_agg(jsonb_build_object('order_id', x.id, 'no', x.id,
               'date', d.doc_date, 'buyer_name', bx.name, 'bin', bx.bin, 'total', d.total_sum, 'invoice_number', d.number,
               'invoice_id', d.id, 'esf_done', x.esf_done_at is not null, 'esf_number', x.esf_number, 'esf_by', x.esf_done_by,
               'esf_at', x.esf_done_at) order by d.doc_date, d.number)
             from tandem.opt_orders x join tandem.opt_buyers bx on bx.id = x.buyer_id join tandem.documents d on d.id = x.invoice_id
            where x.status = 'shipped' and bx.esf and d.doc_date between v_from and v_to), '[]'::jsonb));
  end if;

  if action = 'opt_esf_save' then
    if not v_esf then return tandem.err('forbidden', 'Отметку ЭСФ ставит бухгалтер, собственник или администратор'); end if;
    select * into o from tandem.opt_orders where id = case when coalesce(payload->>'order_id', '') ~ '^[0-9]{1,18}$'
                                                           then (payload->>'order_id')::bigint end for update;
    if o.id is null then return tandem.err('not_found', 'Заявка не найдена - обновите список'); end if;
    if o.status <> 'shipped' then return tandem.err('validation', 'ЭСФ отмечают у отгруженной заявки'); end if;
    if coalesce((payload->>'done')::boolean, false) then
      update tandem.opt_orders set esf_done_at = coalesce(esf_done_at, now()), esf_done_by = coalesce(esf_done_by, v_user.name),
             esf_number = coalesce(left(nullif(btrim(coalesce(payload->>'esf_number', '')), ''), 60), esf_number) where id = o.id;
    else
      update tandem.opt_orders set esf_done_at = null, esf_done_by = null, esf_number = null where id = o.id;
    end if;
    return jsonb_build_object('ok', true, 'order', tandem.opt_order_json(o.id));
  end if;

  return tandem.err('unknown_action', 'Неизвестное действие: ' || action);
end $$;

revoke all on function tandem.opt_money(numeric) from public;
revoke all on function tandem.opt_store() from public;
revoke all on function tandem.opt_retail(text) from public;
revoke all on function tandem.opt_discount(bigint, date) from public;
revoke all on function tandem.opt_price(text, bigint, date) from public;
revoke all on function tandem.opt_price_json(tandem.opt_prices, bigint, date) from public;
revoke all on function tandem.opt_cover(text) from public;
revoke all on function tandem.opt_debt(text) from public;
revoke all on function tandem.opt_buyer_json(tandem.opt_buyers) from public;
revoke all on function tandem.opt_order_json(bigint) from public;
revoke all on function tandem.opt_cash_day(date) from public;
revoke all on function tandem.opt_order_put(jsonb, text, text) from public;
revoke all on function tandem.opt_approve(bigint, boolean, text, text) from public;
revoke all on function tandem.opt_pay(jsonb, text, boolean) from public;
revoke all on function tandem.opt_mark_debt(bigint, text) from public;
revoke all on function tandem.opt_buyer_put(jsonb, text, boolean) from public;
revoke all on function tandem.opt_driver(text, text, jsonb) from public;
revoke all on function tandem.opt_report_lines(date, date) from public;
revoke all on function tandem.office_opt(text, jsonb, tandem.users) from public;

-- ---------- правки существующих функций ----------
-- Каждый образец должен встретиться в функции ровно один раз, иначе миграция останавливается; уже наложенное - пропуск.
create or replace function pg_temp.mig0083(p_fn text, p_pairs text[]) returns void language plpgsql as $f$
declare v text; n int; i int;
begin
  v := pg_get_functiondef(p_fn::regprocedure);
  if position('/* 0083 */' in v) > 0 then return; end if;
  for i in 1 .. array_length(p_pairs, 1) / 2 loop
    n := (length(v) - length(replace(v, p_pairs[2 * i - 1], ''))) / length(p_pairs[2 * i - 1]);
    if n <> 1 then raise exception '0083: в % образец № % найден % раз', p_fn, i, n; end if;
    v := replace(v, p_pairs[2 * i - 1], p_pairs[2 * i]);
  end loop;
  execute v;
end $f$;

-- Шлюз: страница водителя опта (action 'opt') - код водителя или собственника, неверный код считается, как у развоза;
-- учебный код сводки опт не открывает (там настоящие магазины, долги и деньги)
select pg_temp.mig0083('public.tandem_gate(text,jsonb)', array[
$a$      when 'realization'  then public.tandem_realization(v_pin, coalesce(payload->>'op','list'), coalesce(payload->'data','{}'::jsonb))$a$,
$b$      when 'realization'  then public.tandem_realization(v_pin, coalesce(payload->>'op','list'), coalesce(payload->'data','{}'::jsonb))
      when 'opt'          then tandem.opt_driver(v_pin, coalesce(payload->>'op','home'), coalesce(payload->'data','{}'::jsonb))   /* 0083 */$b$,
$a$  elsif v_train_ok and action in ('realization', 'save_aliases') then$a$,
$b$  elsif v_train_ok and action in ('realization', 'save_aliases', 'opt') then$b$]);

-- Экран развоза: строку «отвёз» отгрузки опта собственник там не отменяет - иначе заявка «отгружена», а долга нет.
-- Отгрузку отменяют в бэк-офисе (накладная и запись журнала уходят вместе). Оплаты по опту отменять можно, как раньше.
select pg_temp.mig0083('public.tandem_realization(text,text,jsonb)', array[
$a$    v_id := case when coalesce(p_data->>'id', '') ~ '^[0-9]{1,18}$' then (p_data->>'id')::bigint end;
    update tandem.realization_ledger set cancelled_at = coalesce(cancelled_at, now()),$a$,
$b$    v_id := case when coalesce(p_data->>'id', '') ~ '^[0-9]{1,18}$' then (p_data->>'id')::bigint end;
    if exists (select 1 from tandem.realization_ledger where id = v_id and opt_order_id is not null and delivered > 0
                  and cancelled_at is null) then   /* 0083 */
      return jsonb_build_object('ok', false, 'error',
        'Это отгрузка опта: её отменяют в бэк-офисе, раздел «Опт», кнопкой «Отменить отгрузку»'); end if;
    update tandem.realization_ledger set cancelled_at = coalesce(cancelled_at, now()),$b$]);

-- Бэк-офис: раздел «Опт» - действия opt_*
select pg_temp.mig0083('public.tandem_office(text,jsonb)', array[
$a$    when action like 'lead%'         then 'leads'$a$,
$b$    when action like 'lead%'         then 'leads'
    when action like 'opt\_%'        then 'opt'   /* 0083 */$b$,
$a$  elsif v_section = 'leads' then
    return tandem.office_leads(action, payload, v_user);$a$,
$b$  elsif v_section = 'leads' then
    return tandem.office_leads(action, payload, v_user);
  elsif v_section = 'opt' then
    return tandem.office_opt(action, payload, v_user);$b$]);

-- Учебная учётная запись опт не открывает и на чтение: настоящие магазины, телефоны, долги и деньги
select pg_temp.mig0083('tandem.training_guard(text,text,jsonb,tandem.users)', array[
$a$  if p_action like 'lead%' or p_action like 'corder%' or p_action like 'cmenu%' or p_action = 'client_settings_save' then$a$,
$b$  if p_action like 'opt\_%' then   /* 0083 */
    return tandem.err('forbidden', 'Учебная учётная запись не открывает опт: там настоящие магазины, долги и деньги');
  end if;
  if p_action like 'lead%' or p_action like 'corder%' or p_action like 'cmenu%' or p_action = 'client_settings_save' then$b$]);

-- Склад: накладную опта не проводят, не отменяют и не удаляют руками - только раздел «Опт» (иначе разойдётся долг)
select pg_temp.mig0083('tandem.office_stock(text,jsonb,tandem.users)', array[
$a$    -- Продажа — зеркало отчёта точки: её не проводят, не отменяют и не удаляют руками,$a$,
$b$    if v_doc.source_kind = 'opt' and action <> 'doc_preview' then   /* 0083 */
      return tandem.err('validation', 'Это отгрузка опта: отменяется в разделе «Опт» кнопкой «Отменить отгрузку»'); end if;
    -- Продажа — зеркало отчёта точки: её не проводят, не отменяют и не удаляют руками,$b$]);

-- Уборка дымового теста: опт тестовых магазинов и позиций - до документов, позиций и контрагентов
select pg_temp.mig0083('public.tandem_test_cleanup(text)', array[
$a$  -- Движения держат документ (stock_moves_document_id_fkey on delete restrict) — с 0018$a$,
$b$  -- 0083: опт тестовых магазинов и позиций (заявки ссылаются на накладные, позиции, контрагентов и развоз)
  if to_regclass('tandem.opt_orders') is not null then   /* 0083 */
    delete from tandem.realization_ledger
     where client_id in (select realization_client_id from tandem.opt_buyers where name like 'ZZ\_TEST\_%')
        or client_id in (select id from tandem.realization_clients where name like 'ZZ\_TEST\_%');
    delete from tandem.opt_orders
     where buyer_id in (select id from tandem.opt_buyers where name like 'ZZ\_TEST\_%')
        or id in (select l.order_id from tandem.opt_order_lines l join tandem.items i on i.code = l.item_code
                   where i.name like 'ZZ\_TEST\_%' or i.code like 'ZZ\_TEST\_%');
    delete from tandem.opt_buyers where name like 'ZZ\_TEST\_%';
    delete from tandem.realization_clients where name like 'ZZ\_TEST\_%';
    delete from tandem.opt_prices where item_code in (select code from tandem.items where name like 'ZZ\_TEST\_%' or code like 'ZZ\_TEST\_%');
    delete from tandem.opt_cash where note like 'ZZ\_TEST\_%';
    update tandem.settings set value = '' where key = 'opt_store_id'
       and value in (select id::text from tandem.stores where name like 'ZZ\_TEST\_%');
  end if;
  -- Движения держат документ (stock_moves_document_id_fkey on delete restrict) — с 0018$b$]);
