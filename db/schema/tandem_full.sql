-- Полный снимок схемы учёта Тандем KZ (схема tandem + функции public.tandem_*).
-- Снят из боевой базы каталогом PostgreSQL 2026-12-14 запросом db/schema/snapshot-query.sql
-- и собран tools/build-schema-snapshot.mjs. Данных не содержит.
-- Назначение: поднять пустую базу на собственном сервере одной командой
--   psql -v ON_ERROR_STOP=1 -f db/schema/tandem_full.sql
-- затем db/schema/tandem_seed.sql. Проверяется подъёмом в Docker и дымовым тестом (server/README.md).

set check_function_bodies = off;   -- функции ссылаются друг на друга и на таблицы: порядок создания не важен
create extension if not exists pgcrypto;
create extension if not exists btree_gist;
create schema if not exists tandem;
-- На Supabase pgcrypto живёт в схеме extensions, и функции ищут её в search_path; на своём сервере
-- схемы нет — создаём пустую, чтобы set search_path в функциях не ругался.
create schema if not exists extensions;

-- ---------------------------------------------------------------- последовательности
create sequence if not exists tandem.client_order_events_id_seq as bigint increment 1 minvalue 1 maxvalue 9223372036854775807 start 1;
create sequence if not exists tandem.client_order_lines_id_seq as bigint increment 1 minvalue 1 maxvalue 9223372036854775807 start 1;
create sequence if not exists tandem.client_orders_id_seq as bigint increment 1 minvalue 1 maxvalue 9223372036854775807 start 1;
create sequence if not exists tandem.item_code_seq as bigint increment 1 minvalue 1 maxvalue 9223372036854775807 start 90000;
create sequence if not exists tandem.stock_moves_id_seq as bigint increment 1 minvalue 1 maxvalue 9223372036854775807 start 1;
create sequence if not exists tandem.wa_leads_id_seq as bigint increment 1 minvalue 1 maxvalue 9223372036854775807 start 1;

-- ---------------------------------------------------------------- таблицы
create table if not exists tandem.assets (
  name text not null,
  content text not null,
  updated_at timestamp with time zone default now() not null
);

create table if not exists tandem.cash_expenses (
  id bigint generated always as identity not null,
  report_id bigint not null,
  purpose text not null,
  amount numeric not null,
  receipt_no text
);

create table if not exists tandem.catalog_1c (
  code text not null,
  name text not null,
  unit text,
  account text
);

create table if not exists tandem.chart_lines (
  id uuid default gen_random_uuid() not null,
  chart_id uuid not null,
  ingredient_code text not null,
  brutto numeric not null,
  netto numeric not null,
  output numeric not null,
  sort_order integer default 0 not null,
  note text
);

create table if not exists tandem.charts (
  id uuid default gen_random_uuid() not null,
  item_code text not null,
  date_from date default CURRENT_DATE not null,
  date_to date,
  output_amount numeric not null,
  technology text,
  note text,
  source text default 'office'::text not null,
  iiko_id uuid,
  created_by uuid,
  created_at timestamp with time zone default now() not null,
  updated_by uuid,
  updated_at timestamp with time zone default now() not null
);

create table if not exists tandem.check_lines (
  id bigint generated always as identity not null,
  check_id bigint not null,
  item_code text not null,
  item_name text not null,
  qty numeric not null,
  price numeric not null,
  price_list numeric
);

create table if not exists tandem.checks (
  id bigint generated always as identity not null,
  uid uuid not null,
  point_id text not null,
  check_date date not null,
  no integer not null,
  seller text,
  pay_kind text not null,
  total numeric default 0 not null,
  status text default 'active'::text not null,
  void_reason text,
  edited boolean default false not null,
  created_at timestamp with time zone default now() not null,
  updated_at timestamp with time zone default now() not null,
  first_total numeric,
  first_pay_kind text,
  fiscal_status text,
  fiscal_number text,
  fiscal_dt text,
  fiscal_rnm text,
  fiscal_shift integer,
  fiscal_url text,
  fiscal_offline boolean,
  fiscal_error text,
  fiscal_tries integer default 0 not null,
  fiscal_at timestamp with time zone,
  fiscal_return_status text,
  fiscal_return_number text,
  fiscal_return_url text,
  fiscal_return_error text,
  fiscal_return_at timestamp with time zone,
  fiscal_return_try_at timestamp with time zone
);

create table if not exists tandem.client_order_events (
  id bigint default nextval('tandem.client_order_events_id_seq'::regclass) not null,
  order_id bigint not null,
  at timestamp with time zone default now() not null,
  status_from text,
  status_to text not null,
  by_kind text not null,
  by_name text not null,
  payload jsonb default '{}'::jsonb not null
);

create table if not exists tandem.client_order_lines (
  id bigint default nextval('tandem.client_order_lines_id_seq'::regclass) not null,
  order_id bigint not null,
  item_code text not null,
  title text not null,
  unit text not null,
  qty numeric(10,3) not null,
  price numeric(12,2) not null,
  sum numeric(12,2) not null
);

create table if not exists tandem.client_order_moves (
  status_from text not null,
  status_to text not null,
  kinds text[] not null,
  need text,
  only_kind text,
  only_manual boolean default false not null
);

create table if not exists tandem.client_orders (
  id bigint default nextval('tandem.client_orders_id_seq'::regclass) not null,
  uid uuid not null,
  no integer not null,
  no_date date not null,
  point_id text not null,
  channel text default 'whatsapp'::text not null,
  uzel_dialog_id text,
  client_phone text not null,
  client_name text,
  lang text default 'ru'::text not null,
  kind text not null,
  address text,
  comment text,
  for_date date not null,
  ready_by time without time zone not null,
  total numeric(12,2) not null,
  delivery_fee numeric(12,2) default 0 not null,
  prepay_suggested boolean default false not null,
  prepay_required boolean default false not null,
  pay_kind text,
  courier text,
  status text default 'new'::text not null,
  reason text,
  check_uid uuid,
  confirmed_by text,
  confirmed_at timestamp with time zone,
  created_at timestamp with time zone default now() not null,
  updated_at timestamp with time zone default now() not null,
  production_doc uuid,
  act_at timestamp with time zone
);

create table if not exists tandem.counteragents (
  id uuid default gen_random_uuid() not null,
  name text not null,
  kind text default 'other'::text not null,
  bin text,
  phone text,
  note text,
  active boolean default true not null,
  iiko_id uuid
);

create table if not exists tandem.daily_reports (
  id bigint generated always as identity not null,
  point_id text not null,
  report_date date not null,
  shift_by text,
  cash numeric default 0 not null,
  kaspi_qr numeric default 0 not null,
  transfer numeric default 0 not null,
  qr_statement numeric,
  tr_statement numeric,
  cash_open numeric default 0 not null,
  cash_handed numeric default 0 not null,
  cash_counted numeric,
  comment text,
  created_at timestamp with time zone default now() not null,
  updated_at timestamp with time zone default now() not null,
  card numeric default 0 not null,
  closed_at timestamp with time zone,
  first_saved_at timestamp with time zone,
  saved_at timestamp with time zone,
  fiscal_z_at timestamp with time zone,
  fiscal_z_shift integer,
  fiscal_z_error text
);

create table if not exists tandem.doc_counters (
  doc_type text not null,
  year integer not null,
  last_no integer default 0 not null
);

create table if not exists tandem.document_lines (
  id uuid default gen_random_uuid() not null,
  document_id uuid not null,
  line_kind text default 'item'::text not null,
  item_code text not null,
  qty numeric default 0 not null,
  unit_id text,
  price numeric,
  sum numeric,
  fact_qty numeric,
  calc_qty numeric,
  note text,
  sort_order integer default 0 not null,
  prev_cost jsonb
);

create table if not exists tandem.documents (
  id uuid default gen_random_uuid() not null,
  doc_type text not null,
  number text not null,
  doc_date date default CURRENT_DATE not null,
  status text default 'draft'::text not null,
  store_from uuid,
  store_to uuid,
  counteragent_id uuid,
  reason text,
  comment text,
  total_sum numeric,
  created_by uuid,
  created_at timestamp with time zone default now() not null,
  updated_by uuid,
  updated_at timestamp with time zone default now() not null,
  posted_by uuid,
  posted_at timestamp with time zone,
  source_kind text,
  source_id text,
  ext_number text,
  ext_date date,
  sync_note text,
  client_key text,
  first_posted_at timestamp with time zone
);

create table if not exists tandem.feedback (
  id bigint generated always as identity not null,
  created_at timestamp with time zone default now() not null,
  source text not null,
  author text,
  role text,
  page text,
  message text not null,
  context jsonb,
  status text default 'new'::text not null,
  done_at timestamp with time zone,
  done_by text,
  answer text
);

create table if not exists tandem.fiscal_money (
  id bigint generated always as identity not null,
  point_id text not null,
  ext text not null,
  kind text not null,
  sum numeric(14,2) not null,
  reason text,
  seller text,
  auto boolean default false not null,
  ok boolean default false not null,
  error text,
  shift integer,
  data jsonb,
  created_at timestamp with time zone default now() not null,
  done_at timestamp with time zone
);

create table if not exists tandem.item_aliases (
  alias text not null,
  item_code text not null,
  created_at timestamp with time zone default now()
);

create table if not exists tandem.item_groups (
  id uuid default gen_random_uuid() not null,
  parent_id uuid,
  name text not null,
  sort_order integer default 0 not null,
  active boolean default true not null,
  iiko_id uuid
);

create table if not exists tandem.item_prices (
  point_id text not null,
  item_code text not null,
  price numeric not null,
  source text default 'price_list_2026_08_21'::text
);

create table if not exists tandem.item_rank (
  point_id text not null,
  item_code text not null,
  rank integer not null,
  source text default 'iiko_olap_2026_08_21'::text not null,
  in_short_list boolean default false not null
);

create table if not exists tandem.items (
  code text not null,
  name text not null,
  category text,
  unit text default 'шт'::text not null,
  step numeric default 1 not null,
  cost numeric,
  price numeric,
  active boolean default true not null,
  source text,
  point_hint text,
  group_name text,
  artikul text,
  iiko_code text,
  note text,
  product_type text,
  has_chart boolean default false,
  synced_at timestamp with time zone,
  pack_factor numeric,
  pack_unit text,
  pack_price numeric,
  group_id uuid,
  unit_id text not null,
  item_type text default 'dish'::text not null,
  iiko_id uuid,
  for_sale boolean default false not null,
  cost_price numeric,
  cost_date date,
  cost_source text,
  code_1c text,
  k_1c numeric,
  training boolean default false not null,
  ntin text,
  gtin text,
  position_type smallint default 0 not null,
  gtin_source text,
  off_reason text,
  off_at timestamp with time zone,
  sale_name text
);

create table if not exists tandem.opt_buyers (
  id bigint generated always as identity not null,
  name text not null,
  address text,
  contact text,
  phone text,
  bin text,
  days integer[] default '{}'::integer[] not null,
  debt_limit numeric,
  esf boolean default false not null,
  discount numeric,
  promo_discount numeric,
  promo_until date,
  note text,
  active boolean default true not null,
  sort_order integer default 100 not null,
  counteragent_id uuid not null,
  realization_client_id text not null,
  created_by text,
  created_at timestamp with time zone default now() not null,
  updated_by text,
  updated_at timestamp with time zone
);

create table if not exists tandem.opt_cash (
  id bigint generated always as identity not null,
  uid uuid,
  day date not null,
  amount numeric not null,
  note text,
  created_by text not null,
  created_at timestamp with time zone default now() not null,
  cancelled_at timestamp with time zone,
  cancelled_by text,
  cancel_reason text
);

create table if not exists tandem.opt_order_lines (
  order_id bigint not null,
  item_code text not null,
  qty numeric not null,
  price numeric not null,
  accepted_qty numeric,
  shipped_qty numeric,
  sort_order integer default 0 not null
);

create table if not exists tandem.opt_orders (
  id bigint generated always as identity not null,
  uid uuid,
  buyer_id bigint not null,
  want_date date not null,
  plan_date date not null,
  status text default 'new'::text not null,
  note text,
  hold_reason text,
  approved_by text,
  approved_at timestamp with time zone,
  status_note text,
  status_by text,
  status_at timestamp with time zone,
  invoice_id uuid,
  shipped_at timestamp with time zone,
  shipped_by text,
  debt_marked_at timestamp with time zone,
  debt_marked_by text,
  esf_done_at timestamp with time zone,
  esf_done_by text,
  esf_number text,
  cancel_reason text,
  created_by text not null,
  created_at timestamp with time zone default now() not null,
  updated_at timestamp with time zone
);

create table if not exists tandem.opt_prices (
  item_code text not null,
  title text not null,
  grp text default 'Прочее'::text not null,
  pack_kg numeric,
  own_price numeric,
  active boolean default true not null,
  sort_order integer default 100 not null,
  updated_by text,
  updated_at timestamp with time zone
);

create table if not exists tandem.order_lines (
  order_id bigint not null,
  item_code text not null,
  qty numeric not null
);

create table if not exists tandem.order_menu (
  item_code text not null,
  title_ru text not null,
  title_kz text,
  composition_ru text,
  composition_kz text,
  unit_label text default 'шт'::text not null,
  price numeric(12,2) not null,
  min_qty numeric(10,3) default 1 not null,
  step numeric(10,3) default 1 not null,
  section text default 'Выпечка'::text not null,
  ready_kind text default 'stock'::text not null,
  price_checked_by text,
  price_checked_at timestamp with time zone,
  stop_until date,
  sort_order integer default 0 not null,
  active boolean default true not null,
  updated_at timestamp with time zone default now() not null,
  updated_by text,
  shop_only boolean default false not null
);

create table if not exists tandem.order_plan (
  for_date date not null,
  item_code text not null,
  fact_qty numeric,
  take_qty numeric,
  used_qty numeric
);

create table if not exists tandem.orders (
  id bigint generated always as identity not null,
  point_id text not null,
  for_date date not null,
  sent_by text,
  comment text,
  created_at timestamp with time zone default now() not null,
  updated_at timestamp with time zone default now() not null
);

create table if not exists tandem.pin_failures (
  id bigint generated always as identity not null,
  key text not null,
  at timestamp with time zone default now() not null,
  ip text
);

create table if not exists tandem.points (
  id text not null,
  name text not null,
  legal_entity text,
  mode text not null,
  sort_order integer default 100 not null,
  pin text not null,
  active boolean default true not null,
  note text,
  item_scopes text[] default '{}'::text[],
  item_categories text[],
  default_store_id uuid,
  training boolean default false not null,
  fiscal_enabled boolean default false not null,
  fiscal_cashbox text,
  fiscal_vat numeric,
  fiscal_paper smallint default 58 not null,
  fiscal_since timestamp with time zone
);

create table if not exists tandem.realization_clients (
  id text not null,
  name text not null,
  active boolean default true not null,
  sort_order integer default 100
);

create table if not exists tandem.realization_ledger (
  id bigint generated always as identity not null,
  entry_date date default CURRENT_DATE not null,
  client_id text not null,
  delivered numeric default 0 not null,
  paid numeric default 0 not null,
  returned numeric default 0 not null,
  note text,
  created_by text,
  created_at timestamp with time zone default now(),
  uid uuid,
  cancelled_at timestamp with time zone,
  cancel_reason text,
  cancelled_by text,
  method text,
  opt_order_id bigint
);

create table if not exists tandem.role_permissions (
  role text not null,
  section text not null,
  action text not null
);

create table if not exists tandem.sale_lines (
  id bigint generated always as identity not null,
  report_id bigint not null,
  item_code text,
  item_name text not null,
  qty numeric default 0 not null,
  price numeric,
  price_list numeric
);

create table if not exists tandem.sessions (
  token text not null,
  user_id uuid not null,
  created_at timestamp with time zone default now() not null,
  expires_at timestamp with time zone not null
);

create table if not exists tandem.settings (
  key text not null,
  value text not null
);

create table if not exists tandem.stock_balances (
  store_id uuid not null,
  item_code text not null,
  qty numeric default 0 not null,
  avg_cost numeric default 0 not null,
  updated_at timestamp with time zone default now() not null,
  value numeric default 0 not null
);

create table if not exists tandem.stock_moves (
  id bigint default nextval('tandem.stock_moves_id_seq'::regclass) not null,
  document_id uuid not null,
  line_id uuid,
  store_id uuid not null,
  item_code text not null,
  qty numeric not null,
  unit_cost numeric default 0 not null,
  move_date date not null,
  posted_at timestamp with time zone default now() not null,
  adj numeric default 0 not null
);

create table if not exists tandem.store_ready (
  store_id uuid not null,
  item_code text not null,
  date_from date not null,
  source text default 'manual'::text not null,
  created_at timestamp with time zone default now() not null
);

create table if not exists tandem.stores (
  id uuid default gen_random_uuid() not null,
  name text not null,
  point_id text,
  organization_id uuid,
  active boolean default true not null,
  sort_order integer default 0 not null,
  iiko_id uuid,
  training boolean default false not null
);

create table if not exists tandem.takeout_lines (
  id bigint generated always as identity not null,
  report_id bigint not null,
  item_code text,
  item_name text not null,
  unit text default 'шт'::text not null,
  issued numeric default 0 not null,
  returned numeric default 0 not null,
  price numeric
);

create table if not exists tandem.units (
  id text not null,
  name text not null,
  "precision" integer default 0 not null,
  iiko_id uuid
);

create table if not exists tandem.user_stores (
  user_id uuid not null,
  store_id uuid not null
);

create table if not exists tandem.users (
  id uuid default gen_random_uuid() not null,
  login text not null,
  name text not null,
  role text not null,
  pin_hash text not null,
  must_change_pin boolean default true not null,
  active boolean default true not null,
  created_at timestamp with time zone default now() not null,
  failed_attempts integer default 0 not null,
  locked_until timestamp with time zone,
  training boolean default false not null
);

create table if not exists tandem.wa_leads (
  id bigint default nextval('tandem.wa_leads_id_seq'::regclass) not null,
  dialog_id text not null,
  episode_start timestamp with time zone not null,
  client_phone text,
  client_name text,
  lang text default 'ru'::text not null,
  first_text text,
  last_msg_at timestamp with time zone not null,
  msgs_in integer default 0 not null,
  msgs_out integer default 0 not null,
  first_reply_at timestamp with time zone,
  source text,
  outcome text default 'pending'::text not null,
  stage text default 'in_work'::text not null,
  city text,
  other_city boolean default false not null,
  items jsonb default '[]'::jsonb not null,
  total numeric(12,2),
  total_menu numeric(12,2),
  kind text,
  for_date date,
  reason text,
  summary text,
  analyzed_at timestamp with time zone,
  model text,
  created_at timestamp with time zone default now() not null,
  updated_at timestamp with time zone default now() not null
);

create table if not exists tandem.zapas_imports (
  t0 timestamp with time zone not null,
  made timestamp with time zone,
  applied_at timestamp with time zone default now() not null,
  n jsonb
);


-- ---------------------------------------------------------------- ограничения
alter table tandem.assets add constraint assets_pkey PRIMARY KEY (name);
alter table tandem.cash_expenses add constraint cash_expenses_amount_check CHECK ((amount > (0)::numeric));
alter table tandem.cash_expenses add constraint cash_expenses_pkey PRIMARY KEY (id);
alter table tandem.catalog_1c add constraint catalog_1c_pkey PRIMARY KEY (code);
alter table tandem.chart_lines add constraint chart_lines_brutto_check CHECK ((brutto >= (0)::numeric));
alter table tandem.chart_lines add constraint chart_lines_netto_check CHECK ((netto >= (0)::numeric));
alter table tandem.chart_lines add constraint chart_lines_output_check CHECK ((output >= (0)::numeric));
alter table tandem.chart_lines add constraint chart_lines_pkey PRIMARY KEY (id);
alter table tandem.charts add constraint charts_dates CHECK (((date_to IS NULL) OR (date_to >= date_from)));
alter table tandem.charts add constraint charts_iiko_id_key UNIQUE (iiko_id);
alter table tandem.charts add constraint charts_no_overlap EXCLUDE USING gist (item_code WITH =, daterange(date_from, date_to, '[]'::text) WITH &&);
alter table tandem.charts add constraint charts_output_amount_check CHECK ((output_amount > (0)::numeric));
alter table tandem.charts add constraint charts_pkey PRIMARY KEY (id);
alter table tandem.charts add constraint charts_source_check CHECK ((source = ANY (ARRAY['office'::text, 'iiko'::text])));
alter table tandem.check_lines add constraint check_lines_pkey PRIMARY KEY (id);
alter table tandem.check_lines add constraint check_lines_price_check CHECK ((price >= (0)::numeric));
alter table tandem.check_lines add constraint check_lines_qty_check CHECK ((qty > (0)::numeric));
alter table tandem.checks add constraint checks_pay_kind_check CHECK ((pay_kind = ANY (ARRAY['cash'::text, 'kaspi_qr'::text, 'transfer'::text, 'card'::text])));
alter table tandem.checks add constraint checks_pkey PRIMARY KEY (id);
alter table tandem.checks add constraint checks_point_id_check_date_no_key UNIQUE (point_id, check_date, no);
alter table tandem.checks add constraint checks_status_check CHECK ((status = ANY (ARRAY['active'::text, 'void'::text])));
alter table tandem.checks add constraint checks_uid_key UNIQUE (uid);
alter table tandem.client_order_events add constraint client_order_events_by_kind_check CHECK ((by_kind = ANY (ARRAY['bot'::text, 'point'::text, 'office'::text, 'telegram'::text])));
alter table tandem.client_order_events add constraint client_order_events_pkey PRIMARY KEY (id);
alter table tandem.client_order_lines add constraint client_order_lines_pkey PRIMARY KEY (id);
alter table tandem.client_order_lines add constraint client_order_lines_price_check CHECK ((price >= (0)::numeric));
alter table tandem.client_order_lines add constraint client_order_lines_qty_check CHECK ((qty > (0)::numeric));
alter table tandem.client_order_moves add constraint client_order_moves_need_check CHECK ((need = ANY (ARRAY['reason'::text, 'courier'::text, 'pay'::text])));
alter table tandem.client_order_moves add constraint client_order_moves_only_kind_check CHECK ((only_kind = ANY (ARRAY['delivery'::text, 'pickup'::text])));
alter table tandem.client_order_moves add constraint client_order_moves_pkey PRIMARY KEY (status_from, status_to);
alter table tandem.client_orders add constraint client_orders_channel_check CHECK ((channel = ANY (ARRAY['whatsapp'::text, 'manual'::text])));
alter table tandem.client_orders add constraint client_orders_client_phone_check CHECK ((client_phone ~ '^[0-9]{10,15}$'::text));
alter table tandem.client_orders add constraint client_orders_kind_check CHECK ((kind = ANY (ARRAY['delivery'::text, 'pickup'::text])));
alter table tandem.client_orders add constraint client_orders_lang_check CHECK ((lang = ANY (ARRAY['ru'::text, 'kz'::text])));
alter table tandem.client_orders add constraint client_orders_no_date_no_key UNIQUE (no_date, no);
alter table tandem.client_orders add constraint client_orders_pay_kind_check CHECK ((pay_kind = ANY (ARRAY['cash'::text, 'kaspi_qr'::text, 'transfer'::text, 'card'::text])));
alter table tandem.client_orders add constraint client_orders_pkey PRIMARY KEY (id);
alter table tandem.client_orders add constraint client_orders_status_check CHECK ((status = ANY (ARRAY['new'::text, 'awaiting_prepay'::text, 'paid'::text, 'confirmed'::text, 'cooking'::text, 'assembled'::text, 'handed_to_courier'::text, 'on_the_way'::text, 'delivered'::text, 'awaiting_pickup'::text, 'issued'::text, 'rejected'::text, 'cancelled'::text, 'not_collected'::text])));
alter table tandem.client_orders add constraint client_orders_total_check CHECK ((total >= (0)::numeric));
alter table tandem.client_orders add constraint client_orders_uid_key UNIQUE (uid);
alter table tandem.counteragents add constraint counteragents_iiko_id_key UNIQUE (iiko_id);
alter table tandem.counteragents add constraint counteragents_kind_check CHECK ((kind = ANY (ARRAY['supplier'::text, 'customer'::text, 'employee'::text, 'other'::text])));
alter table tandem.counteragents add constraint counteragents_pkey PRIMARY KEY (id);
alter table tandem.daily_reports add constraint daily_reports_pkey PRIMARY KEY (id);
alter table tandem.daily_reports add constraint daily_reports_point_id_report_date_key UNIQUE (point_id, report_date);
alter table tandem.doc_counters add constraint doc_counters_pkey PRIMARY KEY (doc_type, year);
alter table tandem.document_lines add constraint document_lines_line_kind_check CHECK ((line_kind = ANY (ARRAY['item'::text, 'consume'::text, 'back'::text])));
alter table tandem.document_lines add constraint document_lines_pkey PRIMARY KEY (id);
alter table tandem.document_lines add constraint document_lines_qty_check CHECK ((qty >= (0)::numeric));
alter table tandem.documents add constraint documents_doc_type_check CHECK ((doc_type = ANY (ARRAY['invoice_in'::text, 'invoice_out'::text, 'transfer'::text, 'writeoff'::text, 'production'::text, 'inventory'::text, 'sale'::text, 'resort'::text])));
alter table tandem.documents add constraint documents_number_key UNIQUE (number);
alter table tandem.documents add constraint documents_pkey PRIMARY KEY (id);
alter table tandem.documents add constraint documents_reason_check CHECK (((reason IS NULL) OR (reason = ANY (ARRAY['spoilage'::text, 'tasting'::text, 'staff_meals'::text, 'other'::text, 'defect'::text, 'hospitality'::text, 'internal'::text])) OR ((reason = 'opening'::text) AND (doc_type = 'inventory'::text))));
alter table tandem.documents add constraint documents_status_check CHECK ((status = ANY (ARRAY['draft'::text, 'posted'::text])));
alter table tandem.documents add constraint documents_stores_by_type CHECK (
CASE doc_type
    WHEN 'invoice_in'::text THEN ((store_to IS NOT NULL) AND (counteragent_id IS NOT NULL))
    WHEN 'transfer'::text THEN ((store_from IS NOT NULL) AND (store_to IS NOT NULL) AND (store_from <> store_to))
    ELSE (store_from IS NOT NULL)
END);
alter table tandem.feedback add constraint feedback_pkey PRIMARY KEY (id);
alter table tandem.feedback add constraint feedback_source_check CHECK ((source = ANY (ARRAY['office'::text, 'stock'::text, 'kassa'::text, 'point'::text, 'order'::text, 'owner'::text, 'driver'::text])));
alter table tandem.feedback add constraint feedback_status_check CHECK ((status = ANY (ARRAY['new'::text, 'done'::text])));
alter table tandem.fiscal_money add constraint fiscal_money_ext_key UNIQUE (ext);
alter table tandem.fiscal_money add constraint fiscal_money_kind_check CHECK ((kind = ANY (ARRAY['in'::text, 'out'::text])));
alter table tandem.fiscal_money add constraint fiscal_money_pkey PRIMARY KEY (id);
alter table tandem.fiscal_money add constraint fiscal_money_sum_check CHECK ((sum > (0)::numeric));
alter table tandem.item_aliases add constraint item_aliases_pkey PRIMARY KEY (alias);
alter table tandem.item_groups add constraint item_groups_iiko_id_key UNIQUE (iiko_id);
alter table tandem.item_groups add constraint item_groups_pkey PRIMARY KEY (id);
alter table tandem.item_prices add constraint item_prices_pkey PRIMARY KEY (point_id, item_code);
alter table tandem.item_rank add constraint item_rank_pkey PRIMARY KEY (point_id, item_code);
alter table tandem.items add constraint items_cost_source_check CHECK (((cost_source IS NULL) OR (cost_source = ANY (ARRAY['iiko_invoice'::text, 'manual'::text, 'document'::text]))));
alter table tandem.items add constraint items_iiko_id_key UNIQUE (iiko_id);
alter table tandem.items add constraint items_item_type_check CHECK ((item_type = ANY (ARRAY['goods'::text, 'dish'::text, 'prepared'::text, 'service'::text])));
alter table tandem.items add constraint items_pkey PRIMARY KEY (code);
alter table tandem.opt_buyers add constraint opt_buyers_debt_limit_check CHECK (((debt_limit IS NULL) OR (debt_limit >= (0)::numeric)));
alter table tandem.opt_buyers add constraint opt_buyers_discount_check CHECK (((discount IS NULL) OR ((discount >= (0)::numeric) AND (discount < (100)::numeric))));
alter table tandem.opt_buyers add constraint opt_buyers_pkey PRIMARY KEY (id);
alter table tandem.opt_buyers add constraint opt_buyers_promo_discount_check CHECK (((promo_discount IS NULL) OR ((promo_discount >= (0)::numeric) AND (promo_discount < (100)::numeric))));
alter table tandem.opt_cash add constraint opt_cash_amount_check CHECK ((amount > (0)::numeric));
alter table tandem.opt_cash add constraint opt_cash_pkey PRIMARY KEY (id);
alter table tandem.opt_cash add constraint opt_cash_uid_key UNIQUE (uid);
alter table tandem.opt_order_lines add constraint opt_order_lines_accepted_qty_check CHECK (((accepted_qty IS NULL) OR (accepted_qty >= (0)::numeric)));
alter table tandem.opt_order_lines add constraint opt_order_lines_pkey PRIMARY KEY (order_id, item_code);
alter table tandem.opt_order_lines add constraint opt_order_lines_price_check CHECK ((price >= (0)::numeric));
alter table tandem.opt_order_lines add constraint opt_order_lines_qty_check CHECK ((qty > (0)::numeric));
alter table tandem.opt_order_lines add constraint opt_order_lines_shipped_qty_check CHECK (((shipped_qty IS NULL) OR (shipped_qty >= (0)::numeric)));
alter table tandem.opt_orders add constraint opt_orders_pkey PRIMARY KEY (id);
alter table tandem.opt_orders add constraint opt_orders_status_check CHECK ((status = ANY (ARRAY['hold'::text, 'new'::text, 'accepted'::text, 'partial'::text, 'shipped'::text, 'cancelled'::text])));
alter table tandem.opt_orders add constraint opt_orders_uid_key UNIQUE (uid);
alter table tandem.opt_prices add constraint opt_prices_own_price_check CHECK (((own_price IS NULL) OR (own_price > (0)::numeric)));
alter table tandem.opt_prices add constraint opt_prices_pack_kg_check CHECK (((pack_kg IS NULL) OR (pack_kg > (0)::numeric)));
alter table tandem.opt_prices add constraint opt_prices_pkey PRIMARY KEY (item_code);
alter table tandem.order_lines add constraint order_lines_pkey PRIMARY KEY (order_id, item_code);
alter table tandem.order_lines add constraint order_lines_qty_check CHECK ((qty > (0)::numeric));
alter table tandem.order_menu add constraint order_menu_min_qty_check CHECK ((min_qty > (0)::numeric));
alter table tandem.order_menu add constraint order_menu_pkey PRIMARY KEY (item_code);
alter table tandem.order_menu add constraint order_menu_price_check CHECK ((price > (0)::numeric));
alter table tandem.order_menu add constraint order_menu_ready_kind_check CHECK ((ready_kind = ANY (ARRAY['fresh'::text, 'stock'::text])));
alter table tandem.order_menu add constraint order_menu_section_check CHECK ((btrim(section) <> ''::text));
alter table tandem.order_menu add constraint order_menu_step_check CHECK ((step > (0)::numeric));
alter table tandem.order_menu add constraint order_menu_title_ru_check CHECK ((btrim(title_ru) <> ''::text));
alter table tandem.order_menu add constraint order_menu_unit_label_check CHECK ((unit_label = ANY (ARRAY['кг'::text, 'шт'::text, 'сет'::text])));
alter table tandem.order_plan add constraint order_plan_fact_qty_check CHECK ((fact_qty >= (0)::numeric));
alter table tandem.order_plan add constraint order_plan_pkey PRIMARY KEY (for_date, item_code);
alter table tandem.order_plan add constraint order_plan_take_qty_check CHECK ((take_qty >= (0)::numeric));
alter table tandem.orders add constraint orders_pkey PRIMARY KEY (id);
alter table tandem.orders add constraint orders_point_id_for_date_key UNIQUE (point_id, for_date);
alter table tandem.pin_failures add constraint pin_failures_pkey PRIMARY KEY (id);
alter table tandem.points add constraint points_mode_check CHECK ((mode = ANY (ARRAY['position'::text, 'takeout'::text, 'import'::text, 'manual'::text, 'checks'::text])));
alter table tandem.points add constraint points_pkey PRIMARY KEY (id);
alter table tandem.realization_clients add constraint realization_clients_pkey PRIMARY KEY (id);
alter table tandem.realization_ledger add constraint realization_ledger_method_check CHECK (((method IS NULL) OR (method = ANY (ARRAY['cash'::text, 'kaspi'::text, 'transfer'::text]))));
alter table tandem.realization_ledger add constraint realization_ledger_pkey PRIMARY KEY (id);
alter table tandem.role_permissions add constraint role_permissions_action_check CHECK ((action = ANY (ARRAY['view'::text, 'edit'::text])));
alter table tandem.role_permissions add constraint role_permissions_pkey PRIMARY KEY (role, section, action);
alter table tandem.sale_lines add constraint sale_lines_pkey PRIMARY KEY (id);
alter table tandem.sale_lines add constraint sale_lines_report_id_item_name_key UNIQUE (report_id, item_name);
alter table tandem.sessions add constraint sessions_pkey PRIMARY KEY (token);
alter table tandem.settings add constraint settings_pkey PRIMARY KEY (key);
alter table tandem.stock_balances add constraint stock_balances_pkey PRIMARY KEY (store_id, item_code);
alter table tandem.stock_moves add constraint stock_moves_pkey PRIMARY KEY (id);
alter table tandem.store_ready add constraint store_ready_pkey PRIMARY KEY (store_id, item_code);
alter table tandem.store_ready add constraint store_ready_source_check CHECK ((source = ANY (ARRAY['orders'::text, 'manual'::text, 'auto'::text])));
alter table tandem.stores add constraint stores_iiko_id_key UNIQUE (iiko_id);
alter table tandem.stores add constraint stores_pkey PRIMARY KEY (id);
alter table tandem.takeout_lines add constraint takeout_lines_pkey PRIMARY KEY (id);
alter table tandem.takeout_lines add constraint takeout_lines_report_id_item_name_key UNIQUE (report_id, item_name);
alter table tandem.units add constraint units_iiko_id_key UNIQUE (iiko_id);
alter table tandem.units add constraint units_pkey PRIMARY KEY (id);
alter table tandem.user_stores add constraint user_stores_pkey PRIMARY KEY (user_id, store_id);
alter table tandem.users add constraint users_login_key UNIQUE (login);
alter table tandem.users add constraint users_pkey PRIMARY KEY (id);
alter table tandem.users add constraint users_role_check CHECK ((role = ANY (ARRAY['admin'::text, 'owner'::text, 'accountant'::text, 'technologist'::text, 'storekeeper'::text, 'smm'::text, 'techbuh'::text])));
alter table tandem.wa_leads add constraint wa_leads_client_phone_check CHECK ((client_phone ~ '^[0-9]{10,15}$'::text));
alter table tandem.wa_leads add constraint wa_leads_dialog_id_episode_start_key UNIQUE (dialog_id, episode_start);
alter table tandem.wa_leads add constraint wa_leads_kind_check CHECK ((kind = ANY (ARRAY['delivery'::text, 'pickup'::text])));
alter table tandem.wa_leads add constraint wa_leads_lang_check CHECK ((lang = ANY (ARRAY['ru'::text, 'kz'::text])));
alter table tandem.wa_leads add constraint wa_leads_outcome_check CHECK ((outcome = ANY (ARRAY['pending'::text, 'order'::text, 'no_order'::text, 'unclear'::text, 'internal'::text, 'followup'::text])));
alter table tandem.wa_leads add constraint wa_leads_pkey PRIMARY KEY (id);
alter table tandem.wa_leads add constraint wa_leads_stage_check CHECK ((stage = ANY (ARRAY['in_work'::text, 'ignored'::text, 'done'::text])));
alter table tandem.zapas_imports add constraint zapas_imports_pkey PRIMARY KEY (t0);

-- ---------------------------------------------------------------- индексы
CREATE INDEX chart_lines_chart_idx ON tandem.chart_lines USING btree (chart_id);
CREATE INDEX chart_lines_ingredient_idx ON tandem.chart_lines USING btree (ingredient_code);
CREATE INDEX charts_item_idx ON tandem.charts USING btree (item_code, date_from DESC);
CREATE INDEX check_lines_check_idx ON tandem.check_lines USING btree (check_id);
CREATE INDEX client_order_events_order_idx ON tandem.client_order_events USING btree (order_id);
CREATE INDEX client_order_lines_order_idx ON tandem.client_order_lines USING btree (order_id);
CREATE INDEX client_orders_phone_idx ON tandem.client_orders USING btree (client_phone, created_at DESC);
CREATE INDEX client_orders_point_date_idx ON tandem.client_orders USING btree (point_id, for_date);
CREATE INDEX document_lines_doc_idx ON tandem.document_lines USING btree (document_id, line_kind, sort_order);
CREATE UNIQUE INDEX documents_client_key_idx ON tandem.documents USING btree (client_key) WHERE (client_key IS NOT NULL);
CREATE INDEX documents_date_idx ON tandem.documents USING btree (doc_date DESC, created_at DESC);
CREATE UNIQUE INDEX documents_source_idx ON tandem.documents USING btree (source_kind, source_id) WHERE (source_kind IS NOT NULL);
CREATE INDEX documents_type_status_idx ON tandem.documents USING btree (doc_type, status);
CREATE INDEX feedback_created_idx ON tandem.feedback USING btree (created_at DESC);
CREATE INDEX items_group_idx ON tandem.items USING btree (group_name);
CREATE INDEX items_point_idx ON tandem.items USING btree (point_hint);
CREATE UNIQUE INDEX opt_buyers_ca_idx ON tandem.opt_buyers USING btree (counteragent_id);
CREATE UNIQUE INDEX opt_buyers_rc_idx ON tandem.opt_buyers USING btree (realization_client_id);
CREATE INDEX opt_cash_day_idx ON tandem.opt_cash USING btree (day);
CREATE INDEX opt_orders_buyer_idx ON tandem.opt_orders USING btree (buyer_id, plan_date);
CREATE UNIQUE INDEX opt_orders_invoice_idx ON tandem.opt_orders USING btree (invoice_id) WHERE (invoice_id IS NOT NULL);
CREATE INDEX opt_orders_plan_idx ON tandem.opt_orders USING btree (plan_date);
CREATE INDEX pin_failures_at ON tandem.pin_failures USING btree (at);
CREATE INDEX pin_failures_ip_at ON tandem.pin_failures USING btree (ip, at) WHERE (ip IS NOT NULL);
CREATE INDEX pin_failures_key_at ON tandem.pin_failures USING btree (key, at);
CREATE INDEX realization_ledger_client_idx ON tandem.realization_ledger USING btree (client_id);
CREATE INDEX realization_ledger_opt_idx ON tandem.realization_ledger USING btree (opt_order_id) WHERE (opt_order_id IS NOT NULL);
CREATE UNIQUE INDEX realization_ledger_uid_key ON tandem.realization_ledger USING btree (uid);
CREATE INDEX sessions_user_idx ON tandem.sessions USING btree (user_id);
CREATE INDEX stock_moves_doc_idx ON tandem.stock_moves USING btree (document_id);
CREATE INDEX stock_moves_replay_idx ON tandem.stock_moves USING btree (store_id, item_code, id);
CREATE INDEX stock_moves_store_item_idx ON tandem.stock_moves USING btree (store_id, item_code, move_date, id);
CREATE INDEX wa_leads_episode_idx ON tandem.wa_leads USING btree (episode_start);

-- ---------------------------------------------------------------- внешние ключи
alter table tandem.cash_expenses add constraint cash_expenses_report_id_fkey FOREIGN KEY (report_id) REFERENCES tandem.daily_reports(id) ON DELETE CASCADE;
alter table tandem.chart_lines add constraint chart_lines_chart_id_fkey FOREIGN KEY (chart_id) REFERENCES tandem.charts(id) ON DELETE CASCADE;
alter table tandem.chart_lines add constraint chart_lines_ingredient_code_fkey FOREIGN KEY (ingredient_code) REFERENCES tandem.items(code);
alter table tandem.charts add constraint charts_created_by_fkey FOREIGN KEY (created_by) REFERENCES tandem.users(id);
alter table tandem.charts add constraint charts_item_code_fkey FOREIGN KEY (item_code) REFERENCES tandem.items(code);
alter table tandem.charts add constraint charts_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES tandem.users(id);
alter table tandem.check_lines add constraint check_lines_check_id_fkey FOREIGN KEY (check_id) REFERENCES tandem.checks(id) ON DELETE CASCADE;
alter table tandem.check_lines add constraint check_lines_item_code_fkey FOREIGN KEY (item_code) REFERENCES tandem.items(code);
alter table tandem.checks add constraint checks_point_id_fkey FOREIGN KEY (point_id) REFERENCES tandem.points(id);
alter table tandem.client_order_events add constraint client_order_events_order_id_fkey FOREIGN KEY (order_id) REFERENCES tandem.client_orders(id) ON DELETE CASCADE;
alter table tandem.client_order_lines add constraint client_order_lines_item_code_fkey FOREIGN KEY (item_code) REFERENCES tandem.items(code) ON UPDATE CASCADE;
alter table tandem.client_order_lines add constraint client_order_lines_order_id_fkey FOREIGN KEY (order_id) REFERENCES tandem.client_orders(id) ON DELETE CASCADE;
alter table tandem.client_orders add constraint client_orders_point_id_fkey FOREIGN KEY (point_id) REFERENCES tandem.points(id);
alter table tandem.client_orders add constraint client_orders_production_doc_fkey FOREIGN KEY (production_doc) REFERENCES tandem.documents(id) ON DELETE SET NULL;
alter table tandem.daily_reports add constraint daily_reports_point_id_fkey FOREIGN KEY (point_id) REFERENCES tandem.points(id);
alter table tandem.document_lines add constraint document_lines_document_id_fkey FOREIGN KEY (document_id) REFERENCES tandem.documents(id) ON DELETE CASCADE;
alter table tandem.document_lines add constraint document_lines_item_code_fkey FOREIGN KEY (item_code) REFERENCES tandem.items(code);
alter table tandem.document_lines add constraint document_lines_unit_id_fkey FOREIGN KEY (unit_id) REFERENCES tandem.units(id);
alter table tandem.documents add constraint documents_counteragent_id_fkey FOREIGN KEY (counteragent_id) REFERENCES tandem.counteragents(id);
alter table tandem.documents add constraint documents_created_by_fkey FOREIGN KEY (created_by) REFERENCES tandem.users(id);
alter table tandem.documents add constraint documents_posted_by_fkey FOREIGN KEY (posted_by) REFERENCES tandem.users(id);
alter table tandem.documents add constraint documents_store_from_fkey FOREIGN KEY (store_from) REFERENCES tandem.stores(id);
alter table tandem.documents add constraint documents_store_to_fkey FOREIGN KEY (store_to) REFERENCES tandem.stores(id);
alter table tandem.documents add constraint documents_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES tandem.users(id);
alter table tandem.fiscal_money add constraint fiscal_money_point_id_fkey FOREIGN KEY (point_id) REFERENCES tandem.points(id);
alter table tandem.item_groups add constraint item_groups_parent_id_fkey FOREIGN KEY (parent_id) REFERENCES tandem.item_groups(id);
alter table tandem.item_prices add constraint item_prices_point_id_fkey FOREIGN KEY (point_id) REFERENCES tandem.points(id) ON DELETE CASCADE;
alter table tandem.item_rank add constraint item_rank_point_id_fkey FOREIGN KEY (point_id) REFERENCES tandem.points(id) ON DELETE CASCADE;
alter table tandem.items add constraint items_code_1c_fkey FOREIGN KEY (code_1c) REFERENCES tandem.catalog_1c(code);
alter table tandem.items add constraint items_group_id_fkey FOREIGN KEY (group_id) REFERENCES tandem.item_groups(id);
alter table tandem.items add constraint items_unit_id_fkey FOREIGN KEY (unit_id) REFERENCES tandem.units(id);
alter table tandem.opt_buyers add constraint opt_buyers_counteragent_id_fkey FOREIGN KEY (counteragent_id) REFERENCES tandem.counteragents(id);
alter table tandem.opt_buyers add constraint opt_buyers_realization_client_id_fkey FOREIGN KEY (realization_client_id) REFERENCES tandem.realization_clients(id);
alter table tandem.opt_order_lines add constraint opt_order_lines_item_code_fkey FOREIGN KEY (item_code) REFERENCES tandem.items(code);
alter table tandem.opt_order_lines add constraint opt_order_lines_order_id_fkey FOREIGN KEY (order_id) REFERENCES tandem.opt_orders(id) ON DELETE CASCADE;
alter table tandem.opt_orders add constraint opt_orders_buyer_id_fkey FOREIGN KEY (buyer_id) REFERENCES tandem.opt_buyers(id);
alter table tandem.opt_orders add constraint opt_orders_invoice_id_fkey FOREIGN KEY (invoice_id) REFERENCES tandem.documents(id);
alter table tandem.opt_prices add constraint opt_prices_item_code_fkey FOREIGN KEY (item_code) REFERENCES tandem.items(code);
alter table tandem.order_lines add constraint order_lines_item_code_fkey FOREIGN KEY (item_code) REFERENCES tandem.items(code);
alter table tandem.order_lines add constraint order_lines_order_id_fkey FOREIGN KEY (order_id) REFERENCES tandem.orders(id) ON DELETE CASCADE;
alter table tandem.order_menu add constraint order_menu_item_code_fkey FOREIGN KEY (item_code) REFERENCES tandem.items(code) ON UPDATE CASCADE ON DELETE CASCADE;
alter table tandem.order_plan add constraint order_plan_item_code_fkey FOREIGN KEY (item_code) REFERENCES tandem.items(code);
alter table tandem.orders add constraint orders_point_id_fkey FOREIGN KEY (point_id) REFERENCES tandem.points(id);
alter table tandem.points add constraint points_default_store_id_fkey FOREIGN KEY (default_store_id) REFERENCES tandem.stores(id);
alter table tandem.realization_ledger add constraint realization_ledger_client_id_fkey FOREIGN KEY (client_id) REFERENCES tandem.realization_clients(id);
alter table tandem.realization_ledger add constraint realization_ledger_opt_order_fkey FOREIGN KEY (opt_order_id) REFERENCES tandem.opt_orders(id) ON DELETE SET NULL;
alter table tandem.sale_lines add constraint sale_lines_item_code_fkey FOREIGN KEY (item_code) REFERENCES tandem.items(code);
alter table tandem.sale_lines add constraint sale_lines_report_id_fkey FOREIGN KEY (report_id) REFERENCES tandem.daily_reports(id) ON DELETE CASCADE;
alter table tandem.sessions add constraint sessions_user_id_fkey FOREIGN KEY (user_id) REFERENCES tandem.users(id) ON DELETE CASCADE;
alter table tandem.stock_balances add constraint stock_balances_item_code_fkey FOREIGN KEY (item_code) REFERENCES tandem.items(code);
alter table tandem.stock_balances add constraint stock_balances_store_id_fkey FOREIGN KEY (store_id) REFERENCES tandem.stores(id);
alter table tandem.stock_moves add constraint stock_moves_document_id_fkey FOREIGN KEY (document_id) REFERENCES tandem.documents(id) ON DELETE RESTRICT;
alter table tandem.stock_moves add constraint stock_moves_item_code_fkey FOREIGN KEY (item_code) REFERENCES tandem.items(code);
alter table tandem.stock_moves add constraint stock_moves_line_id_fkey FOREIGN KEY (line_id) REFERENCES tandem.document_lines(id) ON DELETE SET NULL;
alter table tandem.stock_moves add constraint stock_moves_store_id_fkey FOREIGN KEY (store_id) REFERENCES tandem.stores(id);
alter table tandem.store_ready add constraint store_ready_item_code_fkey FOREIGN KEY (item_code) REFERENCES tandem.items(code) ON DELETE CASCADE;
alter table tandem.store_ready add constraint store_ready_store_id_fkey FOREIGN KEY (store_id) REFERENCES tandem.stores(id) ON DELETE CASCADE;
alter table tandem.stores add constraint stores_point_id_fkey FOREIGN KEY (point_id) REFERENCES tandem.points(id);
alter table tandem.takeout_lines add constraint takeout_lines_item_code_fkey FOREIGN KEY (item_code) REFERENCES tandem.items(code);
alter table tandem.takeout_lines add constraint takeout_lines_report_id_fkey FOREIGN KEY (report_id) REFERENCES tandem.daily_reports(id) ON DELETE CASCADE;
alter table tandem.user_stores add constraint user_stores_store_id_fkey FOREIGN KEY (store_id) REFERENCES tandem.stores(id) ON DELETE CASCADE;
alter table tandem.user_stores add constraint user_stores_user_id_fkey FOREIGN KEY (user_id) REFERENCES tandem.users(id) ON DELETE CASCADE;

-- ---------------------------------------------------------------- владельцы последовательностей
alter sequence tandem.client_order_events_id_seq owned by tandem.client_order_events.id;
alter sequence tandem.client_order_lines_id_seq owned by tandem.client_order_lines.id;
alter sequence tandem.client_orders_id_seq owned by tandem.client_orders.id;
alter sequence tandem.stock_moves_id_seq owned by tandem.stock_moves.id;
alter sequence tandem.wa_leads_id_seq owned by tandem.wa_leads.id;

-- ---------------------------------------------------------------- функции
CREATE OR REPLACE FUNCTION public.tandem_api(action text, payload jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'tandem', 'public'
 SET jit TO 'off'
AS $function$
declare
  v_pin        text := coalesce(payload->>'pin','');
  v_point      text := payload->>'point_id';
  v_date       date;
  v_owner_pin  text;
  v_driver_pin text;
  v_id         bigint;
  v_res        jsonb;
  v_scopes     text[];
  v_cats       text[];
  v_q          text := btrim(coalesce(payload->>'q',''));
  v_from       date;
  v_to         date;
  v_today      date := tandem.local_now()::date;   -- местная дата (UTC+5): «сегодня» и «вчера» точек и сводки
  v_exp        jsonb;
  v_tko        jsonb;
  v_sal        jsonb;
  v_lbl        text;
  v_val        text;
  v_prev_id    bigint;        -- save_report: строка отчёта до сохранения
  v_prev_first timestamptz;   -- save_report: первая сдача до этого сохранения
  v_before     jsonb;         -- save_report: содержимое отчёта до сохранения
  v_own        boolean;       -- items: у точки загружены свои цены (K2)
  v_train      boolean;       -- 0048: учебный код сводки (settings.training_owner_pin)
  v_tp         text[];        -- 0048: учебные точки (points.training) — всё, что открывает учебный код сводки
begin
  select value into v_owner_pin  from tandem.settings where key = 'owner_pin';
  select value into v_driver_pin from tandem.settings where key = 'driver_pin';
  -- 0048: учебный код сводки работает как код собственника, но только по учебным точкам: в ответах нет
  -- настоящих точек, их отчёты, смены и заявки ему закрыты.
  v_train := coalesce(v_pin <> '' and v_pin = (select value from tandem.settings where key = 'training_owner_pin')
                      and v_pin is distinct from v_owner_pin and v_pin is distinct from v_driver_pin, false);
  if v_train then v_tp := array(select id from tandem.points where training); end if;

  -- 0066: список точек для входа - без служебных zz_*, учебные - только в режиме обучения (tandem.login_points)
  if action = 'points' then
    return tandem.login_points(payload);
  end if;

  if action = 'login' then
    if v_pin = v_owner_pin then
      return jsonb_build_object('ok', true, 'role', 'owner');
    end if;
    if v_pin = v_driver_pin then
      return jsonb_build_object('ok', true, 'role', 'driver');
    end if;
    if v_train then
      return jsonb_build_object('ok', true, 'role', 'owner', 'training', true);
    end if;
    if exists (select 1 from tandem.points where id = v_point and pin = v_pin and active) then
      return jsonb_build_object('ok', true, 'role', 'point',
        'point', (select jsonb_build_object('id',id,'name',name,'mode',mode,
                  'fiscal',(fiscal_enabled and mode = 'checks' and coalesce(btrim(fiscal_cashbox), '') <> ''),'fiscal_paper',fiscal_paper,'training',coalesce(training,false))
                  from tandem.points where id = v_point));
    end if;
    return jsonb_build_object('ok', false, 'error', 'Неверный код');
  end if;

  if action in ('items','get_report','save_report','aliases','check_save','check_void','check_list','fiscal_prepare','order_get','order_save','corder_list','corder_get','corder_status','corder_edit','cmenu_point_list','cmenu_stop','corder_new','corder_month','corder_day') then   /* 0081 */
    -- 0048: учебный код сводки — только учебные точки
    if v_train and not coalesce(v_point = any(v_tp), false) then
      return jsonb_build_object('ok', false, 'error', 'Учебный код сводки открывает только учебные точки', 'code', 'forbidden');
    end if;
    if v_pin is distinct from v_owner_pin and not v_train
       and not exists (select 1 from tandem.points where id = v_point and pin = v_pin and active) then
      return jsonb_build_object('ok', false, 'error', 'Нет доступа');
    end if;
  end if;

  if action = 'items' then
    select item_scopes, item_categories into v_scopes, v_cats
      from tandem.points where id = v_point;
    -- K2 (admin 2): у точки со своими ценами (загружен прейскурант — есть хоть одна строка item_prices)
    -- позиция без своей цены идёт с price = null — касса и экран точки пишут «цена не задана». Цена по
    -- умолчанию из номенклатуры там часто себестоимость из iiko («Блин с творогом фабрика 40,58 ₸»).
    -- У точки без своих цен — по-прежнему цена по умолчанию.
    v_own := exists (select 1 from tandem.item_prices where point_id = v_point);
    return jsonb_build_object('ok', true, 'items', (
      select coalesce(jsonb_agg(jsonb_build_object(
        'code', code, 'name', name, 'category', category, 'folder', folder, 'unit', unit,   /* 0073 */
        'price', price, 'artikul', artikul, 'iiko_code', iiko_code,
        'rank', rank, 'short', short, 'has_chart', has_chart,
        'pack_factor', pack_factor, 'pack_unit', pack_unit, 'pack_price', pack_price)
        || case when name2 <> name then jsonb_build_object('name2', name2) else '{}'::jsonb end   /* 0077: прежнее название */
        order by category, name), '[]'::jsonb)
      from (
        select i.code, tandem.sale_title(i) as name, i.name as name2, i.category, tandem.group_label(i.group_id) as folder, i.unit,
               case when v_own then pp.price else coalesce(pp.price, i.price) end as price,
               i.artikul, i.iiko_code, r.rank,
               coalesce(r.in_short_list,false) as short,
               coalesce(i.has_chart,false)     as has_chart,
               i.pack_factor, i.pack_unit, i.pack_price
        from tandem.items i
        left join tandem.item_rank   r  on r.item_code  = i.code and r.point_id  = v_point
        left join tandem.item_prices pp on pp.item_code = i.code and pp.point_id = v_point
        where i.active and i.for_sale
          -- 0048: учебные позиции (заведены учебными учётками) — только в меню учебных точек
          and (not i.training or exists (select 1 from tandem.points tp where tp.id = v_point and tp.training))
          and (
            case
              when v_cats is not null and cardinality(v_cats) > 0 then i.category = any(v_cats)
              when v_scopes is null or cardinality(v_scopes) = 0 then true
              else i.point_hint = any(v_scopes)
            end
          )
          and (v_q = '' or i.name ilike '%' || v_q || '%' or i.sale_name ilike '%' || v_q || '%')
        order by i.category, i.name
        limit 5000   -- было 1200: у Актау после включения штучных товаров 1231 позиция, хвост списка пропадал
      ) s));
  end if;

  -- Карта соответствий для импорта: названия чужой программы → код номенклатуры.
  if action = 'aliases' then
    return jsonb_build_object('ok', true, 'aliases', (
      select coalesce(jsonb_object_agg(alias, item_code), '{}'::jsonb) from tandem.item_aliases));
  end if;

  if action = 'get_report' then
    v_date := tandem.to_date(payload->>'date');
    if v_date is null then return jsonb_build_object('ok', false, 'error', 'Неверная дата отчёта'); end if;
    -- 0066: подсказки дня - незакрытая смена кассы за прошлые дни, несданный вчерашний отчёт (tandem.report_hints)
    if coalesce(payload->>'brief', '') = 'true' then
      return jsonb_build_object('ok', true) || tandem.report_hints(v_point, v_date);
    end if;
    select to_jsonb(v) into v_res from tandem.v_daily v
      where v.point_id = v_point and v.report_date = v_date;
    if v_res is null then
      return jsonb_build_object('ok', true, 'report', null, 'expenses','[]'::jsonb,
                                'takeout','[]'::jsonb, 'sales','[]'::jsonb, 'voids','[]'::jsonb)
             || tandem.report_hints(v_point, v_date);
    end if;
    select id into v_id from tandem.daily_reports
      where point_id = v_point and report_date = v_date;
    -- P/Д1, K1: чеки после закрытия смены (late_checks, late_sum, late_cash, late_kaspi, late_card,
    -- late_transfer) и отметка правки отчёта (edited_at) — экран закрытия смены считает «должно» на момент
    -- закрытия и показывает «после закрытия пробито N чеков — закройте смену заново»
    v_res := v_res || coalesce(tandem.report_marks(v_id), '{}'::jsonb);
    return jsonb_build_object('ok', true, 'report', v_res,
      'expenses', (select coalesce(jsonb_agg(jsonb_build_object(
          'purpose',purpose,'amount',amount,'receipt_no',receipt_no) order by id),'[]'::jsonb)
        from tandem.cash_expenses where report_id = v_id),
      'takeout', (select coalesce(jsonb_agg(jsonb_build_object(
          'item_code',item_code,'item_name',item_name,'unit',unit,
          'issued',issued,'returned',returned,'price',price) order by id),'[]'::jsonb)
        from tandem.takeout_lines where report_id = v_id),
      'sales', (select coalesce(jsonb_agg(jsonb_build_object(
          'item_code',item_code,'item_name',item_name,'qty',qty,
          'price',price,'price_list',price_list) order by id),'[]'::jsonb)
        from tandem.sale_lines where report_id = v_id),
      -- Отменённые и исправленные чеки дня (касса): кто, когда, на сколько и почему. first_total и
      -- first_pay_kind — как чек был пробит впервые (было → стало); edited — правили ли и отменённый чек.
      'voids', (select coalesce(jsonb_agg(jsonb_build_object(
          'kind', case when c.status = 'void' then 'void' else 'edited' end, 'no', c.no, 'total', c.total,
          'pay_kind', c.pay_kind, 'first_total', coalesce(c.first_total, c.total),
          'first_pay_kind', coalesce(c.first_pay_kind, c.pay_kind), 'edited', c.edited,
          'reason', c.void_reason, 'seller', c.seller, 'at', c.updated_at)
          order by c.updated_at desc), '[]'::jsonb)
        from tandem.checks c
        where c.point_id = v_point and c.check_date = v_date and (c.status = 'void' or c.edited)))
      || tandem.report_hints(v_point, v_date);   -- 0066
  end if;

  if action = 'save_report' then
    -- Всё, что может отказать, проверяется до записи; ни одно присланное поле не роняет функцию исключением.
    v_date := tandem.to_date(payload->>'date');
    if v_date is null then return jsonb_build_object('ok', false, 'error', 'Не указана дата отчёта'); end if;
    if not exists (select 1 from tandem.points where id = v_point) then
      return jsonb_build_object('ok', false, 'error', 'Не указана точка'); end if;
    -- 0066: окно дат, как у документов склада: код точки сдаёт отчёт не раньше 01.01.2024 и не позже завтрашнего
    -- (местного) дня - неверный год или «завтра» в календаре телефона больше не ставят отчёт и складскую продажу на
    -- чужую дату. Собственник (и учебный код сводки у учебных точек) исправляет любой день.
    if v_pin is distinct from v_owner_pin and not v_train
       and (v_date < date '2024-01-01' or v_date > v_today + 1) then
      return jsonb_build_object('ok', false, 'error', 'Дата отчёта ' || to_char(v_date, 'DD.MM.YYYY')
        || ' не подходит: отчёт сдают не раньше 01.01.2024 и не позже завтрашнего дня. Проверьте дату');
    end if;
    -- 0066 (касса, 0065): не пробитые в налоговой продажи дня - закрыть смену нельзя (tandem.fiscal_unfiscal)
    if v_pin is distinct from v_owner_pin and not v_train
       and (select mode from tandem.points where id = v_point) = 'checks'
       and tandem.fiscal_unfiscal(v_point, v_date) > 0 then
      return jsonb_build_object('ok', false, 'unfiscal', tandem.fiscal_unfiscal(v_point, v_date),
        'error', 'Не пробиты в налоговой: ' || tandem.fiscal_unfiscal(v_point, v_date)
          || ' - откройте кассу (вкладка «Смена»), нажмите «Проверить в налоговой» или отмените такой чек');
    end if;
    v_exp := tandem.jlist(payload->'expenses');
    v_tko := tandem.jlist(payload->'takeout');
    v_sal := tandem.jlist(payload->'sales');
    if v_exp is null or v_tko is null or v_sal is null then
      return jsonb_build_object('ok', false, 'error', 'Неверный формат отчёта: расходы, заборный лист и продажи — списками'); end if;

    -- Числа: пробелы и запятая — как на экране точки (num()), мусор — отказ с именем поля.
    select f.label, f.val into v_lbl, v_val from (
      select 0 as g, v.n::bigint as ord, v.label, v.val from (values
        (1, 'Наличные'::text, payload->>'cash'), (2, 'Kaspi', payload->>'kaspi_qr'),   /* 0075 */
        (3, 'Перевод', payload->>'transfer'), (4, 'Народный', payload->>'card'),
        (5, 'Kaspi по выписке', payload->>'qr_statement'), (6, 'Народный по выписке', payload->>'tr_statement'),
        (7, 'Остаток на начало', payload->>'cash_open'), (8, 'Сдано / инкассация', payload->>'cash_handed'),
        (9, 'Фактически пересчитано', payload->>'cash_counted')) v(n, label, val)
      union all
      select 1, e.ord, 'Расходы, ' || coalesce(nullif(left(btrim(e.x->>'purpose'), 40), ''), 'строка ' || e.ord) || ': сумма', e.x->>'amount'
        from jsonb_array_elements(v_exp) with ordinality e(x, ord)
      union all
      select 2, t.ord * 10 + c.n, 'Заборный лист, ' || coalesce(tandem.sale_title(i), left(btrim(t.x->>'item_name'), 40)) || ': ' || c.label, c.val
        from jsonb_array_elements(v_tko) with ordinality t(x, ord)
        left join tandem.items i on i.code = nullif(btrim(t.x->>'item_code'), '')
        cross join lateral (values (1, 'выдано'::text, t.x->>'issued'), (2, 'остаток', t.x->>'returned'), (3, 'цена', t.x->>'price')) c(n, label, val)
       where coalesce(i.name, nullif(btrim(t.x->>'item_name'), '')) is not null
      union all
      select 3, s.ord * 10 + c.n, 'Продажи, ' || coalesce(tandem.sale_title(i), left(btrim(s.x->>'item_name'), 40)) || ': ' || c.label, c.val
        from jsonb_array_elements(v_sal) with ordinality s(x, ord)
        left join tandem.items i on i.code = nullif(btrim(s.x->>'item_code'), '')
        cross join lateral (values (1, 'количество'::text, s.x->>'qty'), (2, 'цена', s.x->>'price'), (3, 'цена прейскуранта', s.x->>'price_list')) c(n, label, val)
       where coalesce(i.name, nullif(btrim(s.x->>'item_name'), '')) is not null
    ) f where not tandem.num_ok(f.val) order by f.g, f.ord limit 1;
    if v_lbl is not null then
      return jsonb_build_object('ok', false, 'error', 'Неверное число в поле «' || v_lbl || '»: ' || left(v_val, 40));
    end if;

    -- Код позиции, которой нет в справочнике, раньше ронял сохранение ошибкой внешнего ключа.
    select x.code into v_val from (
      select nullif(btrim(t->>'item_code'), '') as code from jsonb_array_elements(v_tko) t
      union all
      select nullif(btrim(s->>'item_code'), '') from jsonb_array_elements(v_sal) s) x
     where x.code is not null and not exists (select 1 from tandem.items i where i.code = x.code)
     limit 1;
    if v_val is not null then
      return jsonb_build_object('ok', false, 'error', 'Позиции с кодом «' || left(v_val, 40) || '» нет в справочнике — обновите страницу');
    end if;

    -- P4 (owner13): каким был отчёт до этого сохранения — чтобы отличить правку сданного отчёта от
    -- повторной отправки той же формы. У кассы строка есть с первого чека, но сдачей это ещё не было.
    select id, first_saved_at into v_prev_id, v_prev_first from tandem.daily_reports
     where point_id = v_point and report_date = v_date;
    if v_prev_first is not null then v_before := tandem.report_content(v_prev_id); end if;

    insert into tandem.daily_reports as d
      (point_id, report_date, shift_by, cash, kaspi_qr, transfer, card,
       qr_statement, tr_statement, cash_open, cash_handed, cash_counted, comment)
    values (v_point, v_date, left(payload->>'shift_by', 200),
       coalesce(tandem.to_num(payload->>'cash'), 0),
       coalesce(tandem.to_num(payload->>'kaspi_qr'), 0),
       coalesce(tandem.to_num(payload->>'transfer'), 0),
       coalesce(tandem.to_num(payload->>'card'), 0),
       tandem.to_num(payload->>'qr_statement'),
       tandem.to_num(payload->>'tr_statement'),
       coalesce(tandem.to_num(payload->>'cash_open'), 0),
       coalesce(tandem.to_num(payload->>'cash_handed'), 0),
       tandem.to_num(payload->>'cash_counted'),
       left(payload->>'comment', 2000))
    on conflict (point_id, report_date) do update set
       shift_by = excluded.shift_by, cash = excluded.cash,
       kaspi_qr = excluded.kaspi_qr, transfer = excluded.transfer, card = excluded.card,
       qr_statement = excluded.qr_statement, tr_statement = excluded.tr_statement,
       cash_open = excluded.cash_open, cash_handed = excluded.cash_handed,
       cash_counted = excluded.cash_counted, comment = excluded.comment,
       updated_at = now()
    returning d.id into v_id;

    -- Расход без суммы (пустая добавленная строка) пропускается.
    delete from tandem.cash_expenses where report_id = v_id;
    insert into tandem.cash_expenses (report_id, purpose, amount, receipt_no)
    select v_id, left(coalesce(e->>'purpose', ''), 500), tandem.to_num(e->>'amount'), left(nullif(e->>'receipt_no',''), 100)
    from jsonb_array_elements(v_exp) e
    where coalesce(tandem.to_num(e->>'amount'), 0) > 0;

    -- Название строки с кодом — из справочника (0077: понятное, как на кассе), а не из запроса: текст точки
    -- уходит на экран собственника.
    -- Одна позиция дважды складывается в одну строку (название в отчёте уникально); два кода с одним
    -- названием различаются кодом в скобках, как в отчёте кассы.
    delete from tandem.takeout_lines where report_id = v_id;
    insert into tandem.takeout_lines (report_id, item_code, item_name, unit, issued, returned, price)
    select v_id, g.code,
           case when g.code is not null and count(*) over (partition by g.name) > 1 then g.name || ' [' || g.code || ']' else g.name end,
           g.unit, g.issued, g.returned, g.price
      from (select i.code, coalesce(tandem.sale_title(i), left(nullif(btrim(t->>'item_name'), ''), 200)) as name,
                   min(coalesce(i.unit, left(nullif(btrim(t->>'unit'), ''), 20), 'шт')) as unit,
                   sum(coalesce(tandem.to_num(t->>'issued'), 0)) as issued,
                   sum(coalesce(tandem.to_num(t->>'returned'), 0)) as returned,
                   max(tandem.to_num(t->>'price')) as price
              from jsonb_array_elements(v_tko) t
              left join tandem.items i on i.code = nullif(btrim(t->>'item_code'), '')
             group by 1, 2) g
     where g.name is not null;

    delete from tandem.sale_lines where report_id = v_id;
    insert into tandem.sale_lines (report_id, item_code, item_name, qty, price, price_list)
    select v_id, g.code,
           case when g.code is not null and count(*) over (partition by g.name) > 1 then g.name || ' [' || g.code || ']' else g.name end,
           g.qty, g.price, g.price_list
      from (select s.code, s.name, sum(s.qty) as qty,
                   case when count(*) = 1 then max(s.price)
                        else round(sum(s.qty * s.price) / nullif(sum(s.qty) filter (where s.price is not null), 0), 2) end as price,
                   max(s.price_list) as price_list
              from (select i.code, coalesce(tandem.sale_title(i), left(nullif(btrim(x->>'item_name'), ''), 200)) as name,
                           coalesce(tandem.to_num(x->>'qty'), 0) as qty,
                           tandem.to_num(x->>'price') as price, tandem.to_num(x->>'price_list') as price_list
                      from jsonb_array_elements(v_sal) x
                      left join tandem.items i on i.code = nullif(btrim(x->>'item_code'), '')) s
             where s.name is not null and s.qty <> 0
             group by s.code, s.name
            having sum(s.qty) <> 0) g;

    -- Касса (режим «чеки»): первичка — чеки. Деньги по каналам и строки продаж отчёта
    -- пересобираются из них, присланное формой не учитывается; сохранение отчёта = закрытие смены.
    if (select mode from tandem.points where id = v_point) = 'checks' then
      perform tandem.check_rollup(v_point, v_date);
      update tandem.daily_reports set closed_at = now() where id = v_id;
    end if;

    -- P4: первая сдача запоминается один раз; saved_at двигается, только если отчёт и правда изменился
    -- (деньги, расходы, заборный лист, продажи, комментарий). Чеки кассы, пришедшие после закрытия,
    -- правкой отчёта не считаются — для них late_checks; они уже были в «до» (check_rollup на каждом чеке).
    update tandem.daily_reports set
        first_saved_at = coalesce(first_saved_at, now()),
        saved_at = case when v_prev_first is null then now()
                        when v_before is distinct from tandem.report_content(v_id) then now()
                        else coalesce(saved_at, now()) end
     where id = v_id;

    -- Подпроект 4: отчёт порождает складской документ «Продажа». Сбой склада не должен
    -- мешать точке сдать отчёт — деньги важнее, продажу пересчитают из бэк-офиса.
    -- Сбой не прячется: пометка на документе (если он уже есть) и состояние в списке продаж.
    begin
      perform tandem.sale_sync(v_id);
    exception when others then
      begin
        update tandem.documents set sync_note = 'Сбой при сохранении отчёта: ' || sqlerrm
               || ' — нажмите «Провести продажи за период»'
          where source_kind = 'daily_report' and source_id = v_id::text;
      exception when others then
        null;
      end;
    end;

    select to_jsonb(v) || coalesce(tandem.report_marks(v.id), '{}'::jsonb) into v_res from tandem.v_daily v where v.id = v_id;
    return jsonb_build_object('ok', true, 'report', v_res);
  end if;

  -- ---------- заявки точки на завтра (миграция 0038) ----------
  if action = 'order_get' then
    return tandem.order_get(v_point, coalesce(tandem.to_date(payload->>'for_date'), v_today + 1));
  end if;
  if action = 'order_save' then return tandem.order_save(v_point, payload); end if;

  -- ---------- заказы клиентов (0050) ----------
  if action in ('corder_list','corder_get','corder_status','corder_edit','cmenu_point_list','cmenu_stop','corder_new','corder_month','corder_day') then
    return tandem.corder_point(action, v_point, payload);
  end if;

  -- ---------- касса: чеки в течение дня ----------
  if action in ('check_save','check_void','check_list','fiscal_prepare') then
    if (select mode from tandem.points where id = v_point) is distinct from 'checks' then
      return jsonb_build_object('ok', false, 'error', 'У этой точки касса не включена');
    end if;
    if action = 'fiscal_prepare' then   -- 0060: признак учебной точки - серверу, чтобы выбрать стенд Webkassa
      return tandem.fiscal_prepare(v_point, payload)
        || jsonb_build_object('training', coalesce((select training from tandem.points where id = v_point), false));
    end if;
    if action = 'check_save' then return tandem.check_save(v_point, payload); end if;
    if action = 'check_void' then return tandem.check_void(v_point, payload); end if;
    return tandem.check_list(v_point, coalesce(tandem.to_date(payload->>'date'), v_today));
  end if;

  -- ---------- открыть смену кассы заново (собственник) ----------
  -- Чек, вошедший в закрытие смены, уже не меняется (check_save/check_void; поздний чек — можно, K1).
  -- Собственник снимает закрытие, касса исправляет или отменяет чек (правка видна в voids как «было →
  -- стало»), затем закрывает смену снова.
  if action = 'reopen_shift' then
    if v_pin is distinct from v_owner_pin and not v_train then
      return jsonb_build_object('ok', false, 'error', 'Нет доступа');
    end if;
    -- 0048: учебный код сводки открывает смену только учебной точки
    if v_train and not coalesce(v_point = any(v_tp), false) then
      return jsonb_build_object('ok', false, 'error', 'Учебный код сводки открывает только учебные точки', 'code', 'forbidden');
    end if;
    v_date := tandem.to_date(payload->>'date');
    if v_date is null then return jsonb_build_object('ok', false, 'error', 'Неверная дата отчёта'); end if;
    update tandem.daily_reports set closed_at = null, updated_at = now()
     where point_id = v_point and report_date = v_date and closed_at is not null
    returning id into v_id;
    if v_id is null then return jsonb_build_object('ok', false, 'error', 'Смена не закрыта'); end if;
    return jsonb_build_object('ok', true);
  end if;

  if action = 'dashboard' then
    if v_pin is distinct from v_owner_pin and not v_train then
      return jsonb_build_object('ok', false, 'error', 'Нет доступа');
    end if;
    -- Даты периода фронт шлёт местные; по умолчанию - местные же, не дата сервера (UTC).
    v_from := coalesce(tandem.to_date(payload->>'from'), v_today - 30);
    v_to   := coalesce(tandem.to_date(payload->>'to'), v_today);
    -- 0066: разделы сводки - в tandem.owner_dashboard. Какие точки: учебный код - только учебные (0048);
    -- экран собственника (only_real) - без учебных и служебных zz_*; вызов без признака (дымовые тесты) - все.
    return tandem.owner_dashboard(v_from, v_to,
      case when v_train then v_tp
           when coalesce(payload->>'only_real', '') = 'true'
             then array(select id from tandem.points where not training and id not like 'zz\_%') end,
      v_train, v_today);
  end if;

  return jsonb_build_object('ok', false, 'error', 'Неизвестное действие: ' || action);
end;
$function$
;

CREATE OR REPLACE FUNCTION public.tandem_asset(p_name text)
 RETURNS text
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'tandem', 'public'
AS $function$
  select content from tandem.assets where name = p_name;
$function$
;

CREATE OR REPLACE FUNCTION public.tandem_charts(p_pin text, p_point text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'tandem', 'public'
AS $function$
declare
  v_owner text;
  v_cats  text[];
  v_train text;   -- 0048: учебный код сводки — как код собственника, но только у учебной точки
begin
  select value into v_owner from tandem.settings where key = 'owner_pin';
  select value into v_train from tandem.settings where key = 'training_owner_pin';
  if p_pin is distinct from v_owner
     and not coalesce(p_pin <> '' and p_pin = v_train
                      and exists (select 1 from tandem.points where id = p_point and training), false)
     and not exists (select 1 from tandem.points where id = p_point and pin = p_pin and active) then
    return jsonb_build_object('ok', false, 'error', 'Нет доступа');
  end if;
  select item_categories into v_cats from tandem.points where id = p_point;
  return jsonb_build_object('ok', true, 'charts', (
    select coalesce(jsonb_object_agg(item_code, lines), '{}'::jsonb)
    from (
      select c.item_code,
             jsonb_agg(jsonb_build_object('n', ing.name, 'a', round(cl.brutto / c.output_amount, 4), 'u', ing.unit_id) order by cl.brutto desc) as lines
      from tandem.charts c
      join tandem.items i on i.code = c.item_code and i.active and i.for_sale
      join tandem.chart_lines cl on cl.chart_id = c.id
      join tandem.items ing on ing.code = cl.ingredient_code
      where c.id = tandem.active_chart(c.item_code, current_date)
        and (v_cats is null or cardinality(v_cats) = 0 or i.category = any(v_cats))
        -- 0048: учебные позиции — только у учебных точек, как в меню (tandem_api, items)
        and (not i.training or exists (select 1 from tandem.points tp where tp.id = p_point and tp.training))
      group by c.item_code
    ) t));
end $function$
;

CREATE OR REPLACE FUNCTION public.tandem_fiscal_config()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'tandem', 'public'
AS $function$
declare v jsonb;
begin
  if to_regclass('vault.decrypted_secrets') is null then return '{}'::jsonb; end if;
  execute $q$select coalesce(jsonb_object_agg(substr(name, 10), decrypted_secret), '{}'::jsonb)
                from vault.decrypted_secrets where name like 'webkassa\_%'$q$ into v;
  return v;
end $function$
;

CREATE OR REPLACE FUNCTION public.tandem_fiscal_store(p_point text, p_uid uuid, p_op text, p_ok boolean, p_data jsonb, p_error text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'tandem', 'public'
AS $function$
declare
  v_chk tandem.checks;
  v_num text := coalesce(p_data->>'CheckNumber', p_data->>'Number');
  v_url text := p_data->>'TicketUrl';
  v_m tandem.fiscal_money;
  v_state text;      -- 0065: исход продажи: ok, error, unknown, mismatch
  v_has boolean;     -- 0065: в ответе данные фискального чека (пробит или найден в истории)
begin
  if p_op = 'z' then
    update tandem.daily_reports set fiscal_z_at = case when p_ok then now() else fiscal_z_at end,
           fiscal_z_shift = case when p_ok then coalesce((p_data->>'ShiftNumber')::int, fiscal_z_shift) else fiscal_z_shift end,
           fiscal_z_error = case when p_ok then null else left(p_error, 500) end
     where point_id = p_point and report_date = coalesce((p_data->>'report_date')::date, tandem.local_now()::date);
    return jsonb_build_object('ok', true);
  end if;
  -- 0056: внесение/изъятие. p_data: ext, kind, sum, reason, seller, auto и ответ Webkassa в response.
  if p_op = 'money' then
    insert into tandem.fiscal_money as m (point_id, ext, kind, sum, reason, seller, auto, ok, error, shift, data, done_at)
      values (p_point, p_data->>'ext', p_data->>'kind', (p_data->>'sum')::numeric, p_data->>'reason', p_data->>'seller',
              coalesce((p_data->>'auto')::boolean, false), p_ok, case when p_ok then null else left(p_error, 500) end,
              (p_data->'response'->>'ShiftNumber')::int, p_data->'response', now())
      on conflict (ext) do update set ok = m.ok or excluded.ok,
              error = case when m.ok or excluded.ok then null else excluded.error end,
              shift = coalesce(excluded.shift, m.shift), data = coalesce(excluded.data, m.data), done_at = now()
      returning * into v_m;
    return jsonb_build_object('ok', true, 'money', to_jsonb(v_m) - 'data');
  end if;
  select * into v_chk from tandem.checks where uid = p_uid and point_id = p_point for update;
  if v_chk.id is null then return tandem.err('not_found', 'Чек не найден'); end if;
  if p_op = 'sale' then
    if v_chk.fiscal_status = 'ok' then return jsonb_build_object('ok', true, 'fiscal', tandem.fiscal_json(v_chk)); end if;
    -- 0065: error - Webkassa отказала, чека в налоговой нет; unknown - ответа нет или «уже есть», а чек не нашёлся
    -- (мог уйти в налоговую); mismatch - в налоговой этот чек на другую сумму или с другой оплатой
    v_state := case when p_ok then 'ok' when p_data->>'state' in ('unknown', 'mismatch') then p_data->>'state' else 'error' end;
    v_has := v_state in ('ok', 'mismatch');
    update tandem.checks set
      fiscal_status = v_state,
      fiscal_number = case when v_has then v_num end,
      fiscal_dt = case when v_has then coalesce(p_data->>'DateTime', p_data->>'RegistratedOn') end,
      -- 0065: РНМ - из ответа; у найденного в истории его кладёт сервер из списка касс, иначе - с прошлых чеков точки
      fiscal_rnm = case when v_has then coalesce(p_data->'Cashbox'->>'RegistrationNumber', p_data->>'CashboxRegistrationNumber',
                     (select c2.fiscal_rnm from tandem.checks c2 where c2.point_id = p_point and c2.fiscal_rnm is not null
                       order by c2.fiscal_at desc nulls last limit 1)) end,
      fiscal_shift = case when v_has then (p_data->>'ShiftNumber')::int end,
      fiscal_url = case when v_has then v_url end,
      fiscal_offline = case when v_has then coalesce((p_data->>'OfflineMode')::boolean, (p_data->>'IsOffline')::boolean, false) end,
      fiscal_error = case when v_state = 'ok' then null else left(p_error, 500) end,
      fiscal_tries = fiscal_tries + 1, fiscal_at = now(),
      fiscal_return_status = case
        when status <> 'void' then fiscal_return_status
        -- 0056: чек отменили, пока он пробивался, - продажа в налоговой есть, нужен чек возврата (0065: и после проверки)
        when v_state = 'ok' then case when fiscal_return_status is null or fiscal_return_status = 'check' then 'pending' else fiscal_return_status end
        when v_state = 'mismatch' then 'manual'
        -- 0065: проверка отменённого: в истории Webkassa продажи нет и та же продажа получила отказ - возврат не нужен
        when v_state = 'error' and fiscal_return_status = 'check' then null
        else fiscal_return_status end
     where id = v_chk.id returning * into v_chk;
  elsif p_op = 'return' then
    if v_chk.fiscal_return_status = 'ok' then return jsonb_build_object('ok', true, 'fiscal', tandem.fiscal_json(v_chk)); end if;
    update tandem.checks set
      -- 0065: неудача не снимает «проверить продажу» (check): возврат решится после проверки
      fiscal_return_status = case when p_ok then 'ok' when fiscal_return_status = 'check' then 'check' else 'error' end,
      fiscal_return_number = case when p_ok then v_num end,
      fiscal_return_url = case when p_ok then v_url end,
      fiscal_return_error = case when p_ok then null else left(p_error, 500) end,
      fiscal_return_at = case when p_ok then now() end,
      fiscal_return_try_at = null
     where id = v_chk.id returning * into v_chk;
  else
    return tandem.err('validation', 'Неизвестная операция');
  end if;
  return jsonb_build_object('ok', true, 'fiscal', tandem.fiscal_json(v_chk));
end $function$
;

CREATE OR REPLACE FUNCTION public.tandem_gate(action text, payload jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'tandem', 'public', 'extensions'
AS $function$
declare
  v_pin   text := coalesce(payload->>'pin', '');
  -- IP клиента кладёт Edge Function или прокси своего сервера, перезаписывая присланное клиентом.
  v_ip    text := left(nullif(btrim(coalesce(payload->>'_ip', '')), ''), 64);
  v_key   text;
  v_res   jsonb;
  v_hash  text;
  v_owner text;
  v_service boolean := action in ('migrate','fiscal_config_set','schema_snapshot','test_cleanup','sync_items','sync_prices','recalc_ranks','set_packaging','set_short_list','bot_menu','bot_order_quote','bot_order_create','bot_order_events','bot_order_get','bot_order_cancel','bot_card_status','bot_client_history','bot_lead_upsert','bot_lead_report');
  v_busy  jsonb := jsonb_build_object('ok', false, 'error', 'Слишком много неверных кодов. Подождите 5 минут', 'code', 'throttled');
  v_svc_ok   boolean := false;   -- служебное действие с верным ключом
  v_point_ok boolean := false;   -- верный код присланной активной точки
  v_staff    boolean := false;   -- верный код собственника или водителя
  v_train_ok boolean := false;   -- 0048: верный учебный код сводки (training_owner_pin)
  v_known    boolean := false;   -- 0085: вход заперт, но с этого устройства этим кодом уже входили
  v_dev      text;               -- 0085: новое значение куки устройства
begin
  if action like 'office\_%' then
    -- Токен текущей сессии — в настройку транзакции: триггер смены PIN закроет все сессии
    -- пользователя, кроме этой (см. tandem.users_pin_sessions).
    perform set_config('tandem.token', coalesce(payload->>'token', ''), true);
    if action = 'office_login' then
      -- Вход в бэк-офис: у логина свой замок (5 ошибок — 15 минут), сверху — порог по адресу, иначе
      -- перебор шёл бы по многим логинам параллельно и без конца.
      if tandem.pin_ip_blocked(v_ip) then
        return jsonb_build_object('ok', false, 'error', 'throttled', 'code', 'throttled',
                                  'message', 'Слишком много неверных попыток входа с этого адреса. Подождите 10 минут');
      end if;
      v_res := public.tandem_office('login', payload);
      if (v_res->>'ok') = 'false' then
        insert into tandem.pin_failures (key, ip)
          values ('office:' || left(lower(btrim(coalesce(payload->>'login', ''))), 40), v_ip);
        delete from tandem.pin_failures where at < now() - interval '1 day';
      end if;
      return v_res;
    end if;
    -- Замечания тестировщиков (0044): записать может любой вошедший, список и «разобрано» — администратор
    -- и собственник; tandem_office (разделы и права по имени действия) их не знает.
    if action in ('office_feedback_save', 'office_feedback_list', 'office_feedback_done') then
      return tandem.feedback_office(substr(action, 8), payload);
    end if;
    -- 0048: учебные учётные записи настраивает администратор (функция раздела, как у замечаний).
    if action in ('office_training_setup', 'office_training_get') then
      return tandem.training_office(substr(action, 8), payload);
    end if;
    return public.tandem_office(substr(action, 8), payload);
  end if;

  -- Список точек для экрана входа кода не требует и не запирается: иначе чужие ошибки оставили бы
  -- все точки без выбора точки.
  if action = 'points' then
    return public.tandem_api(action, payload);
  end if;

  -- 0048: страница обучения — учебные входы по коду обучения. Кода точки нет, счётчики точек не трогаются:
  -- у кода обучения свой ключ 'training' (10 неверных за 5 минут — пауза), порог по адресу — общий.
  if action = 'training_info' then
    return tandem.training_info(payload->>'code', v_ip);
  end if;

  -- Ключ счётчика — настоящая точка из запроса; всё остальное (вход собственника и водителя,
  -- выдуманные точки) падает в общий ключ «-».
  v_key := case when v_service then 'service'
                else coalesce((select p.id from tandem.points p
                                where p.id = coalesce(nullif(payload->>'point_id',''), nullif(payload->>'point',''))), '-') end;
  -- Что из присланного верно — до порогов: порог по адресу и замок 'master' пропускают верный код точки
  -- и верный служебный ключ, а верный код собственника и водителя не засчитывают неудачей.
  if v_service then
    select value into v_hash from tandem.settings
     where key = case when action like 'bot\_%' and coalesce((select value from tandem.settings where key = 'bot_key_hash'), '') <> ''
                      then 'bot_key_hash' else 'service_key_hash' end;
    v_svc_ok := v_hash is not null and coalesce(payload->>'service_key', '') <> ''
                and encode(digest(payload->>'service_key', 'sha256'), 'hex') = v_hash;
  elsif v_pin <> '' and v_pin not ilike 'CHANGE-ME%' then
    v_point_ok := exists (select 1 from tandem.points p where p.id = v_key and p.pin = v_pin and p.active);
    -- 0048: учебный код сводки — как код собственника: верный неудачей не считается
    v_train_ok := v_pin in (select value from tandem.settings where key = 'training_owner_pin');
    v_staff := v_pin in (select value from tandem.settings where key in ('owner_pin', 'driver_pin')) or v_train_ok;
  end if;
  -- 1) ключ запроса: 10 за 5 минут. С 0068 - раньше порога по адресу: у запертой точки один ответ на любой код,
  -- верный он или нет.
  -- 0085: каждый замок (1-3) сначала спрашивает, узнанное ли это устройство (tandem.device_known): ему чужие ошибки не мешают.
  if not v_svc_ok and tandem.pin_key_full(v_key) then
    v_known := tandem.device_known(payload->>'_dev', v_pin, v_point_ok or v_staff);
    if not v_known then
      return v_busy;
    end if;
  end if;
  -- 0084: очередь (см. tandem.pin_turn). Одновременные запросы не видели ошибок друг друга, и пачка проверяла больше
  -- десяти кодов. После очереди ключ сверяется ещё раз, и все счётчики ниже точные. Запертый ключ отвечает выше, без
  -- очереди: поток неверных кодов её не забивает.
  if not v_service and v_pin <> '' and not v_known then
    perform tandem.pin_turn(v_point_ok or v_staff);
    if tandem.pin_key_full(v_key) then
      v_known := tandem.device_known(payload->>'_dev', v_pin, v_point_ok or v_staff);
      if not v_known then
        return v_busy;
      end if;
    end if;
  end if;
  -- 2) адрес клиента: 30 неверных за 10 минут. Верный служебный ключ и верный код присланной активной
  -- точки проходят: общий адрес (мобильный CGNAT, NAT офиса) не запирает точку и уборку дымового теста.
  -- 0068: неверный код настоящей точки с запертого адреса засчитывается её ключу и master (раньше - отказ без
  -- записи, и запертый адрес перебирал коды точки без счёта: неверный получал «подождите», верный проходил).
  -- Перебор теперь упирается в замок точки: 10 за 5 минут. Код собственника и водителя здесь не пишется - их
  -- верный код получает тот же отказ, подсказки нет. Общего порога на всю сеть нет: он позволял анонимно
  -- запереть все точки, в том числе с верным кодом.
  if not v_svc_ok and not v_point_ok and not v_known and tandem.pin_ip_blocked(v_ip) then
    v_known := tandem.device_known(payload->>'_dev', v_pin, v_staff);
    if not v_known then
      if not v_service and v_pin <> '' and v_key <> '-' and not v_staff then
        insert into tandem.pin_failures (key, ip) values (v_key, v_ip), ('master', v_ip);
      end if;
      return jsonb_build_object('ok', false, 'error', 'Слишком много неверных кодов с этого адреса. Подождите 10 минут', 'code', 'throttled');
    end if;
  end if;
  -- 3) 'master' — все неверные коды сети: любой из них мог быть попыткой кода собственника или водителя,
  -- и разнести перебор по ключам точек больше нельзя. Пока он заперт, проходит только верный код
  -- присланной точки: точки работают, а код собственника и водителя получает тот же отказ, что и неверный.
  -- Неверный код точки при этом засчитывается её ключу — иначе замок дал бы перебирать коды точек даром.
  -- Верный код собственника или водителя (раскрытие отчёта точки в уже открытой сводке) неудачей не
  -- считается: иначе обычные клики собственника запирали бы точку и продлевали сам замок.
  if not v_service and not v_point_ok and not v_known
     and (select count(*) from tandem.pin_failures f where f.key = 'master' and f.at > now() - interval '5 minutes') >= 10 then
    v_known := tandem.device_known(payload->>'_dev', v_pin, v_staff);
    if not v_known then
      if v_pin <> '' and v_key <> '-' and not v_staff then
        insert into tandem.pin_failures (key, ip) values (v_key, v_ip), ('master', v_ip);
      end if;
      return v_busy;
    end if;
  end if;

  if v_service then
    if not v_svc_ok then
      insert into tandem.pin_failures (key, ip) values ('service', v_ip);
      return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Нужен служебный ключ');
    end if;
    select value into v_owner from tandem.settings where key = 'owner_pin';
    -- Уборка теста снимает и неверные коды служебных точек (см. tandem_test_cleanup): иначе проверка
    -- счётчика запирала бы следующий прогон и вход собственника.
    v_res := case action
      when 'migrate'        then public.tandem_migrate(v_owner, coalesce(payload->>'kind',''), coalesce(payload->'rows','[]'::jsonb))
      when 'fiscal_config_set' then tandem.fiscal_config_set(payload)
      when 'schema_snapshot' then tandem.schema_snapshot()
      when 'test_cleanup'   then public.tandem_test_cleanup(v_owner)
      when 'sync_items'     then public.tandem_sync_items(v_owner, coalesce(payload->'items','[]'::jsonb))
      when 'sync_prices'    then public.tandem_sync_prices(v_owner, coalesce(payload->'data','[]'::jsonb))
      when 'recalc_ranks'   then public.tandem_recalc_ranks(v_owner, coalesce((payload->>'days')::int, 30))
      when 'set_packaging'  then public.tandem_set_packaging(v_owner, coalesce(payload->'data','[]'::jsonb))
      when 'set_short_list' then public.tandem_set_short_list(v_owner, coalesce(payload->>'point',''), coalesce(payload->'codes','[]'::jsonb))
      when 'bot_menu'       then tandem.cmenu_bot()
      when 'bot_order_quote'  then tandem.corder_check(payload - 'shop')   /* 0082 */
      when 'bot_order_create' then tandem.corder_create(payload)
      when 'bot_order_events' then tandem.corder_events(coalesce(tandem.to_num(payload->>'after'), 0)::bigint, coalesce(tandem.to_num(payload->>'limit'), 200)::int)
      when 'bot_order_get'    then coalesce((select jsonb_build_object('ok', true, 'order', tandem.corder_json(o.id)) from tandem.client_orders o
                                               where o.id = tandem.to_num(payload->>'id')::bigint or o.uid::text = payload->>'uid' limit 1),
                                             tandem.err('not_found', 'Заказ не найден'))
      when 'bot_order_cancel' then tandem.corder_set_status(tandem.to_num(payload->>'id')::bigint, 'cancelled', 'bot', 'Бот', payload, null)
      when 'bot_card_status'  then tandem.corder_set_status(tandem.to_num(payload->>'order_id')::bigint, payload->>'to', 'telegram', payload->>'by_name', payload, null)
      when 'bot_client_history' then tandem.corder_history(payload->>'phone')
      when 'bot_lead_upsert'  then tandem.lead_upsert(payload)
      when 'bot_lead_report'  then tandem.office_leads('lead_report', payload, null::tandem.users)
    end;
    return v_res;
  end if;

  -- Пустой код и заглушки из публичного seed ('CHANGE-ME-OWNER', 'CHANGE-ME-DRIVER') не открывают ничего,
  -- даже если в настройках так и остались: при переезде без смены кодов они были бы входом собственником.
  if v_pin = '' or v_pin ilike 'CHANGE-ME%' then
    v_res := jsonb_build_object('ok', false, 'error', case when action = 'login' then 'Неверный код' else 'Нет доступа' end);
  -- 0048: развоз и сопоставления названий импорта — настоящие данные, учебный код сводки их не открывает
  elsif v_train_ok and action in ('realization', 'save_aliases', 'opt') then
    v_res := jsonb_build_object('ok', false, 'error', 'Учебный код сводки открывает только учебные точки', 'code', 'forbidden');
  else
    v_res := case action
      when 'charts'       then public.tandem_charts(v_pin, coalesce(payload->>'point_id',''))
      when 'realization'  then public.tandem_realization(v_pin, coalesce(payload->>'op','list'), coalesce(payload->'data','{}'::jsonb))
      when 'opt'          then tandem.opt_driver(v_pin, coalesce(payload->>'op','home'), coalesce(payload->'data','{}'::jsonb))   /* 0083 */
      when 'save_aliases' then public.tandem_save_aliases(v_pin, coalesce(payload->>'point_id',''), coalesce(payload->'data','[]'::jsonb))
      when 'feedback'     then tandem.feedback_point(v_pin, payload)   -- замечание с экрана точки, кассы, заявки (0044)
      else public.tandem_api(action, payload)
    end;
  end if;

  -- Неверный код узнаём по ответу нижележащей функции: их тела не трогаем. Две строки — ключ запроса
  -- и общий 'master' (то же время и адрес: уборка теста снимает их парой).
  -- 0048: верный учебный код сводки неудачей не считается (как код собственника).
  if v_pin <> '' and not v_train_ok and jsonb_typeof(v_res) = 'object' and (v_res->>'ok') = 'false'
     and (v_res->>'error' in ('Неверный код', 'Нет доступа')
          or (v_res->>'error' = 'forbidden' and v_res->>'message' = 'Нет доступа')) then
    insert into tandem.pin_failures (key, ip) values (v_key, v_ip), ('master', v_ip);
    delete from tandem.pin_failures where at < now() - interval '1 day';
  end if;
  -- 0085: верный код с нового устройства - отдать пропуск. Просит его только прокси (payload._dev): он кладёт значение в
  -- куку и убирает из ответа.
  if (v_point_ok or v_staff) and payload ? '_dev' and (v_res->>'ok') = 'true' then
    v_dev := tandem.device_add(payload->>'_dev', v_pin);
    if v_dev is not null then
      v_res := v_res || jsonb_build_object('_dev', v_dev);
    end if;
  end if;
  return v_res;
end $function$
;

CREATE OR REPLACE FUNCTION public.tandem_migrate(p_pin text, p_kind text, p_rows jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'tandem', 'public'
AS $function$
declare
  v_owner text; v_ins int := 0; v_upd int := 0; v_skip int := 0; v_total int; v_g record;
  v_warn text[] := '{}';   -- V13: замечания переноса групп (в ответе warnings — только если есть)
  v_keep uuid[] := '{}';   -- V13: группы, чьё новое имя из iiko занято позициями другой группы
begin
  select value into v_owner from tandem.settings where key = 'owner_pin';
  if p_pin is distinct from v_owner then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Нет доступа');
  end if;
  v_total := jsonb_array_length(coalesce(p_rows, '[]'::jsonb));

  if p_kind = 'groups' then
    -- 42: группа, переименованная в iiko, переносит новое имя в category своих позиций и в фильтры
    -- категорий точек — как group_save в бэк-офисе.
    -- V13: если новым именем уже помечены позиции другой группы, фильтры точек не трогаются, и имя
    -- группы с category её позиций остаются прежними — совпадение уходит в warnings. Принять одно имя
    -- без другого нельзя: точки отбирают позиции по category, и позиции под общим с чужой группой
    -- именем сразу открылись бы точкам той группы (а свои точки их потеряли бы). Следующий перенос
    -- попробует снова — пока группу не переименуют в iiko.
    -- Занятость проверяется в момент переименования, а свободные сначала: цепочка в одной пачке
    -- («Напитки»→«Чай», «Соки»→«Напитки») проходит целиком при любом порядке строк.
    for v_g in
      select g.id, g.name as old_name, n.name as new_name
      from tandem.item_groups g
      join (select distinct on (id) (x->>'id')::uuid id, x->>'name' name
            from jsonb_array_elements(p_rows) x where coalesce(x->>'id','') <> ''
            order by id, coalesce((x->>'deleted')::boolean,false)) n on g.iiko_id = n.id
      where n.name is not null and g.name is distinct from n.name
      order by tandem.group_name_taken(g.id, n.name), n.name, g.id
    loop
      if tandem.group_name_taken(v_g.id, v_g.new_name) then
        v_keep := v_keep || v_g.id;
        v_warn := v_warn || format('группа «%s»: в iiko она «%s», но этим именем уже помечены позиции другой группы — имя не '
          'перенесено, иначе точкам открылись бы чужие позиции; переименуйте одну из групп в iiko', v_g.old_name, v_g.new_name);
      else
        perform tandem.group_rename_sync(v_g.id, v_g.old_name, v_g.new_name);
      end if;
    end loop;
    with inc as (
      select distinct on (id) (x->>'id')::uuid id, x->>'name' name, coalesce((x->>'deleted')::boolean,false) deleted,
             coalesce((x->>'sort')::int, 0) sort
      from jsonb_array_elements(p_rows) x where coalesce(x->>'id','') <> ''
      order by id, deleted
    ),
    upd as (
      update tandem.item_groups g set name = case when g.id = any(v_keep) then g.name else inc.name end,   -- V13
             active = not inc.deleted, sort_order = inc.sort
      from inc where g.iiko_id = inc.id returning 1),
    ins as (
      insert into tandem.item_groups (id, name, active, sort_order, iiko_id)
      select inc.id, inc.name, not inc.deleted, inc.sort, inc.id from inc
      where not exists (select 1 from tandem.item_groups g where g.iiko_id = inc.id) returning 1)
    select (select count(*) from upd), (select count(*) from ins) into v_upd, v_ins;
    -- 0073: вложенность групп из iiko - родитель по полю parent (iiko_id родительской группы).
    update tandem.item_groups g set parent_id = p.id
      from (select distinct on (iid) (x->>'id')::uuid iid, (x->>'parent')::uuid piid
              from jsonb_array_elements(p_rows) x
             where coalesce(x->>'id', '') <> '' and coalesce(x->>'parent', '') <> ''
             order by iid) r
      join tandem.item_groups p on p.iiko_id = r.piid
     where g.iiko_id = r.iid and g.id <> p.id and g.parent_id is distinct from p.id;

  elsif p_kind = 'stores' then
    with inc as (
      select distinct on (id) (x->>'id')::uuid id, x->>'name' name, nullif(x->>'organization_id','')::uuid org,
             coalesce((x->>'deleted')::boolean,false) deleted
      from jsonb_array_elements(p_rows) x where coalesce(x->>'id','') <> ''
      order by id, deleted
    ),
    upd as (
      update tandem.stores s set name = inc.name, organization_id = inc.org, active = s.active and not inc.deleted   /* 0078 */
      from inc where s.iiko_id = inc.id returning 1),
    ins as (
      insert into tandem.stores (id, name, organization_id, active, iiko_id)
      select inc.id, inc.name, inc.org, not inc.deleted, inc.id from inc
      where not exists (select 1 from tandem.stores s where s.iiko_id = inc.id) returning 1)
    select (select count(*) from upd), (select count(*) from ins) into v_upd, v_ins;

  elsif p_kind = 'counteragents' then
    with inc as (
      select distinct on (id) (x->>'id')::uuid id, x->>'name' name,
             case when x->>'kind' in ('supplier','customer','employee') then x->>'kind' else 'other' end kind,
             nullif(x->>'bin','') bin, nullif(x->>'phone','') phone,
             coalesce((x->>'deleted')::boolean,false) deleted
      from jsonb_array_elements(p_rows) x where coalesce(x->>'id','') <> ''
      order by id, deleted
    ),
    upd as (
      update tandem.counteragents c set name = inc.name, kind = inc.kind, bin = inc.bin,
             phone = inc.phone, active = not inc.deleted
      from inc where c.iiko_id = inc.id returning 1),
    ins as (
      insert into tandem.counteragents (id, name, kind, bin, phone, active, iiko_id)
      select inc.id, inc.name, inc.kind, inc.bin, inc.phone, not inc.deleted, inc.id from inc
      where not exists (select 1 from tandem.counteragents c where c.iiko_id = inc.id) returning 1)
    select (select count(*) from upd), (select count(*) from ins) into v_upd, v_ins;

  elsif p_kind = 'items' then
    -- три непересекающихся набора: уже привязанные по iiko_id; старые строки по iiko_code; новые.
    -- 42: при смене группы category ставится по новой группе (на неё смотрят экраны точки, касса и
    -- заявки), новая позиция получает category своей группы сразу.
    -- inc убирает дубли по id, inc2 — дубли по code (в обоих случаях живая строка побеждает
    -- удалённую): без этого две строки одной пачки с одинаковым ключом обе метят в insert
    -- и падают сырой ошибкой unique_violation вместо {ok:false,...}.
    with inc as (
      select distinct on (id) (x->>'id')::uuid id, x->>'code' code, x->>'name' name, nullif(x->>'artikul','') artikul,
             nullif(x->>'group_id','')::uuid group_id,
             case when x->>'unit' in ('шт','кг','л','порц') then x->>'unit' else 'шт' end unit,
             case when x->>'type' in ('goods','dish','prepared','service') then x->>'type' else 'dish' end typ,
             coalesce((x->>'deleted')::boolean,false) deleted,
             nullif(x->>'price','')::numeric price
      from jsonb_array_elements(p_rows) x
      where coalesce(x->>'id','') <> '' and coalesce(x->>'code','') <> ''
      order by id, deleted
    ),
    inc2 as (
      select distinct on (code) * from inc order by code, deleted
    ),
    upd_id as (
      update tandem.items i set name = inc2.name, artikul = coalesce(inc2.artikul, i.artikul),
             group_id = inc2.group_id, unit_id = inc2.unit, unit = inc2.unit, item_type = inc2.typ,
             category = case when i.group_id is distinct from inc2.group_id
                             then (select g.name from tandem.item_groups g where g.id = inc2.group_id) else i.category end,
             active = case when i.off_reason is not null then i.active else not inc2.deleted end, synced_at = now() /* 0069 */
      from inc2 where i.iiko_id = inc2.id and i.source in ('iiko_migrate','iiko_api') returning 1),
    upd_code as (
      update tandem.items i set iiko_id = inc2.id, name = inc2.name, artikul = coalesce(inc2.artikul, i.artikul),
             group_id = inc2.group_id, unit_id = inc2.unit, unit = inc2.unit, item_type = inc2.typ,
             category = case when i.group_id is distinct from inc2.group_id
                             then (select g.name from tandem.item_groups g where g.id = inc2.group_id) else i.category end,
             active = case when i.off_reason is not null then i.active else not inc2.deleted end, synced_at = now() /* 0069 */
      from inc2 where i.iiko_id is null and i.iiko_code = inc2.code
                  and i.source in ('iiko_migrate','iiko_api') returning 1),
    ins as (
      insert into tandem.items (code, name, artikul, iiko_code, iiko_id, group_id, category, unit_id, unit, step,
                                item_type, product_type, price, active, for_sale, source, synced_at)
      select inc2.code, inc2.name, inc2.artikul, inc2.code, inc2.id, inc2.group_id,
             (select g.name from tandem.item_groups g where g.id = inc2.group_id), inc2.unit, inc2.unit,
             case when inc2.unit in ('кг','л') then 0.5 else 1 end,
             inc2.typ, upper(inc2.typ), inc2.price, not inc2.deleted, false, 'iiko_migrate', now()
      from inc2
      where not exists (select 1 from tandem.items i where i.iiko_id = inc2.id or i.code = inc2.code)
      returning 1)
    select (select count(*) from upd_id) + (select count(*) from upd_code), (select count(*) from ins)
      into v_upd, v_ins;

  elsif p_kind = 'chart_candidates' then
    -- по каким позициям вообще имеет смысл спрашивать карты у iiko
    return jsonb_build_object('ok', true, 'rows', (
      select coalesce(jsonb_agg(jsonb_build_object('code', code, 'iiko_id', iiko_id) order by code), '[]'::jsonb)
      from tandem.items where active and iiko_id is not null and item_type in ('dish','prepared')));

  elsif p_kind = 'charts' then
    -- по одной карте: строки состава сопоставляются по items.iiko_id, неизвестные ингредиенты
    -- пропускаются и называются в ответе; пересекающиеся версии того же блюда закрываются.
    -- Правило при совпадении date_from — «побеждает первая записанная», а не пришедшая позже:
    -- перенос ничего не удаляет, новая версия уходит в skipped и называется в errors. Так
    -- повторный прогон той же выгрузки идемпотентен, а карту, заведённую в офисе руками
    -- (source <> 'iiko'), перенос из iiko не затирает никогда.
    declare
      v_row jsonb; v_cid uuid; v_code text; v_from date; v_to date; v_out numeric; v_lines jsonb;
      v_bad int; v_skip_lines int := 0; v_unknown text[] := '{}'; v_errors text[] := '{}';
      v_exists uuid; v_exists_src text; v_c record; v_conf record; v_off record; v_to_in date;
    begin
      for v_row in select * from jsonb_array_elements(coalesce(p_rows, '[]'::jsonb)) loop
        v_cid  := nullif(v_row->>'iiko_id','')::uuid;
        v_code := nullif(v_row->>'code','');
        v_from := coalesce(nullif(v_row->>'date_from','')::date, date '2020-01-01');
        v_to   := nullif(v_row->>'date_to','')::date;
        v_out  := coalesce(nullif(v_row->>'output_amount','')::numeric, 1);
        -- карты бывают только у блюд и полуфабрикатов; на сырьё и услуги их не вешаем
        if v_cid is null or v_code is null
           or not exists (select 1 from tandem.items
                           where code = v_code and item_type in ('dish','prepared')) then
          v_skip := v_skip + 1; continue;
        end if;
        if v_out <= 0 then v_out := 1; end if;
        if v_to is not null and v_to < v_from then v_to := null; end if;

        -- известные строки складываем в v_lines, неизвестные считаем и запоминаем
        select coalesce(jsonb_agg(jsonb_build_object('code', i.code, 'brutto', (l->>'brutto')::numeric,
                 'netto', (l->>'netto')::numeric, 'output', (l->>'output')::numeric,
                 'sort', coalesce((l->>'sort')::int, 0)) order by coalesce((l->>'sort')::int, 0))
                 filter (where i.code is not null), '[]'::jsonb),
               count(*) filter (where i.code is null)
          into v_lines, v_bad
          from jsonb_array_elements(coalesce(v_row->'lines','[]'::jsonb)) l
          left join tandem.items i on i.iiko_id = nullif(l->>'ingredient_iiko_id','')::uuid;
        v_skip_lines := v_skip_lines + v_bad;
        if v_bad > 0 then
          -- список неизвестных: без пустых значений, сразу без повторов и не длиннее 20
          select coalesce(array_agg(distinct u), '{}'::text[]) into v_unknown
            from unnest(v_unknown || (
              select coalesce(array_agg(distinct l->>'ingredient_iiko_id'), '{}'::text[])
                from jsonb_array_elements(coalesce(v_row->'lines','[]'::jsonb)) l
                left join tandem.items i on i.iiko_id = nullif(l->>'ingredient_iiko_id','')::uuid
                where i.code is null and coalesce(l->>'ingredient_iiko_id','') <> '')) u;
          if coalesce(array_length(v_unknown, 1), 0) > 20 then v_unknown := v_unknown[1:20]; end if;
        end if;

        -- строки, где ингредиент — само блюдо, отбрасываем: рекурсия в себя бессмысленна;
        -- они такие же пропущенные строки, как и с неизвестным ингредиентом
        select coalesce(jsonb_agg(x) filter (where x->>'code' is distinct from v_code), '[]'::jsonb),
               count(*) filter (where x->>'code' is not distinct from v_code)
          into v_lines, v_bad
          from jsonb_array_elements(v_lines) x;
        v_skip_lines := v_skip_lines + v_bad;
        if jsonb_array_length(v_lines) = 0 then v_skip := v_skip + 1; continue; end if;

        -- I1: карту, правленную в бэк-офисе, перенос не переписывает. iiko_id у неё остался,
        -- но source стал 'office' — по нему и узнаём: пропускаем и называем в errors.
        select id, source into v_exists, v_exists_src from tandem.charts where iiko_id = v_cid;
        if v_exists is not null and v_exists_src is distinct from 'iiko' then
          v_skip := v_skip + 1;
          if coalesce(array_length(v_errors, 1), 0) < 20 then
            v_errors := v_errors || (v_cid::text || ': правлена в офисе');
          end if;
          continue;
        end if;
        -- чужая версия ровно с той же датой начала: не трогаем её и не пишем свою
        select id, source, iiko_id into v_conf from tandem.charts
          where item_code = v_code and date_from = v_from and (v_exists is null or id <> v_exists)
          limit 1;
        if v_conf.id is not null then
          v_skip := v_skip + 1;
          if coalesce(array_length(v_errors, 1), 0) < 20 then
            v_errors := v_errors || (v_cid::text || case when v_conf.source is distinct from 'iiko'
              then ': совпадает с картой офиса'
              else ': дубль даты начала с ' || coalesce(v_conf.iiko_id::text, '?') end);
          end if;
          continue;
        end if;
        -- 43: карту офиса перенос не закрывает и не меняет. Офисная версия, начавшаяся раньше и ещё
        -- действующая на начало iiko-версии, — iiko-версию не пишем, называем в errors. Проверка до
        -- блока записи: иначе ранние iiko-версии успели бы закрыться ради версии, которой не будет.
        select id, date_from into v_off from tandem.charts
          where item_code = v_code and source is distinct from 'iiko' and (v_exists is null or id <> v_exists)
            and date_from < v_from and daterange(date_from, date_to, '[]') && daterange(v_from, v_to, '[]')
          order by date_from desc limit 1;
        if v_off.id is not null then
          v_skip := v_skip + 1;
          if coalesce(array_length(v_errors, 1), 0) < 20 then
            v_errors := v_errors || (v_cid::text || ': пересекается с картой офиса с ' || to_char(v_off.date_from, 'DD.MM.YYYY'));
          end if;
          continue;
        end if;

        -- ниже всё пишущее: одна кривая карта не должна ронять всю пачку
        begin
          -- пересечения с другими версиями того же блюда: ранние закрываем днём раньше нашего
          -- начала, из-за поздних укорачиваем себя; равное начало отсеяно выше
          v_to_in := v_to;
          for v_c in select id, date_from, date_to from tandem.charts
                     where item_code = v_code and (v_exists is null or id <> v_exists)
                       and daterange(date_from, date_to, '[]') && daterange(v_from, v_to, '[]') loop
            if v_c.date_from < v_from then
              -- сюда доходят только карты iiko: офисная с более ранним началом отсеяна выше
              update tandem.charts set date_to = v_from - 1, updated_at = now() where id = v_c.id and source = 'iiko';
            elsif v_c.date_from > v_from then
              v_to := least(coalesce(v_to, v_c.date_from - 1), v_c.date_from - 1);
            end if;
            -- равных начал здесь не бывает; если бы вдруг были, запись упрётся
            -- в charts_no_overlap и карта уйдёт в errors ниже — данные не пострадают
          end loop;

          -- страховка: сюда не попасть, пока равные начала отсеиваются до блока
          if v_to is not null and v_to < v_from then
            v_skip := v_skip + 1;
          else
            if v_exists is null then
              insert into tandem.charts (item_code, date_from, date_to, output_amount, technology, source, iiko_id)
                values (v_code, v_from, v_to, v_out, nullif(v_row->>'technology',''), 'iiko', v_cid)
                returning id into v_exists;
              v_ins := v_ins + 1;
            else
              update tandem.charts set item_code = v_code, date_from = v_from, date_to = v_to,
                     output_amount = v_out, technology = nullif(v_row->>'technology',''), updated_at = now()
                where id = v_exists;
              delete from tandem.chart_lines where chart_id = v_exists;
              v_upd := v_upd + 1;
            end if;
            insert into tandem.chart_lines (chart_id, ingredient_code, brutto, netto, output, sort_order)
              select v_exists, x->>'code', coalesce((x->>'brutto')::numeric,0), coalesce((x->>'netto')::numeric,0),
                     coalesce((x->>'output')::numeric,0), coalesce((x->>'sort')::int, 0)
              from jsonb_array_elements(v_lines) x;
            -- 43: укоротились из-за поздней карты офиса — записано, но называем: дальше действует она
            if v_to is distinct from v_to_in and coalesce(array_length(v_errors, 1), 0) < 20
               and exists (select 1 from tandem.charts where item_code = v_code and date_from = v_to + 1
                             and source is distinct from 'iiko') then
              v_errors := v_errors || (v_cid::text || ': укорочена до ' || to_char(v_to, 'DD.MM.YYYY')
                                       || ' — дальше действует карта офиса');
            end if;
          end if;
        exception when exclusion_violation then
          v_skip := v_skip + 1;
          if coalesce(array_length(v_errors, 1), 0) < 20 then v_errors := v_errors || v_cid::text; end if;
        end;
      end loop;

      return jsonb_build_object('ok', true, 'inserted', v_ins, 'updated', v_upd, 'skipped', v_skip,
        'skipped_lines', v_skip_lines, 'unknown', to_jsonb(v_unknown), 'errors', to_jsonb(v_errors));
    end;

  elsif p_kind = 'costs' then
    -- цена закупа из iiko. Перенос ставит только 'iiko_invoice': какой бы source ни пришёл
    -- во входе, чужой меткой он не притворяется. И не перебивает цену, поставленную руками
    -- ('manual') или посчитанную по документу склада ('document') — там источник надёжнее.
    with inc as (
      select distinct on (id) (x->>'iiko_id')::uuid id, (x->>'price')::numeric price,
             nullif(x->>'date','')::date d
      from jsonb_array_elements(p_rows) x
      where coalesce(x->>'iiko_id','') <> '' and coalesce(nullif(x->>'price','')::numeric, 0) > 0
      order by id, nullif(x->>'date','')::date desc nulls last
    ),
    upd as (
      update tandem.items i set cost_price = inc.price, cost_date = coalesce(inc.d, current_date),
             cost_source = 'iiko_invoice'
      from inc where i.iiko_id = inc.id
                and (i.cost_source is null or i.cost_source not in ('manual','document'))
      returning 1)
    select count(*) into v_upd from upd;
    return jsonb_build_object('ok', true, 'updated', v_upd, 'skipped', v_total - v_upd);

  elsif p_kind = 'gtin' then
    -- 0059: штрихкоды из iiko; вписанные в бэк-офисе не трогаем
    with inc as (
      select distinct on (id) (x->>'iiko_id')::uuid id, nullif(btrim(coalesce(x->>'gtin', '')), '') gtin
      from jsonb_array_elements(p_rows) x
      where coalesce(x->>'iiko_id', '') <> '' and coalesce(btrim(x->>'gtin'), '') ~ '^([0-9]{8,14})?$'
      order by id),
    upd as (
      update tandem.items i set gtin = inc.gtin, gtin_source = case when inc.gtin is null then null else 'iiko' end
      from inc where i.iiko_id = inc.id and coalesce(i.gtin_source, '') <> 'office'
                 and i.gtin is distinct from inc.gtin
      returning 1)
    select count(*) into v_upd from upd;
    return jsonb_build_object('ok', true, 'updated', v_upd, 'skipped', v_total - v_upd);

  else
    return jsonb_build_object('ok', false, 'error', 'validation', 'message', 'Неизвестный вид: ' || coalesce(p_kind,''));
  end if;

  return jsonb_build_object('ok', true, 'inserted', v_ins, 'updated', v_upd, 'skipped', v_total - v_ins - v_upd)
         || case when cardinality(v_warn) > 0 then jsonb_build_object('warnings', to_jsonb(v_warn)) else '{}'::jsonb end;
exception
  when unique_violation then
    return jsonb_build_object('ok', false, 'error', 'validation', 'message', 'Дубли ключей в пачке: ' || sqlerrm);
  when others then
    -- иначе любая непредусмотренная ошибка уходит наружу как 500 прокси и вызывающий
    -- (скрипт переноса) видит невнятный ответ вместо причины
    return jsonb_build_object('ok', false, 'error', 'internal', 'message', sqlerrm);
end $function$
;

CREATE OR REPLACE FUNCTION public.tandem_office(action text, payload jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'tandem', 'public', 'extensions'
AS $function$
declare
  v_token    text := payload->>'token';
  v_user     tandem.users;
  v_pin      text;
  v_hash     text;
  v_calc     text;
  v_ok       boolean;
  v_section  text;
  v_need     text;
  v_attempts int;
  v_con      text;
  v_res      jsonb;   -- 0048: отказ защиты учебной учётки / ответ номенклатуры
begin
  if action = 'login' then
    v_pin := coalesce(payload->>'pin','');
    -- 0084: пауза - до замка строки и всем одинаково. Под замком паузы складывались в очередь: пачка неверных входов
    -- держала соединения сервера секундами, и кассы ждали.
    perform pg_sleep(0.3);
    -- 0084: строка заперта до конца запроса, одновременные входы под одним логином считаются по очереди. Раньше каждый
    -- писал «прежнее число + 1», и пачка засчитывалась как одна ошибка. Записи, которые на пользователя только
    -- ссылаются (сессии, движения), такой замок не задерживает.
    select * into v_user from tandem.users
      where login = lower(btrim(coalesce(payload->>'login',''))) and active
      for no key update;

    -- crypt считается всегда, отдельными операторами: если сложить всё в одно
    -- выражение, Postgres вправе оборвать вычисление на первом false, и ответ
    -- «такого логина нет» вернётся заметно быстрее ответа «неверный PIN».
    -- Хэш-заглушка — обычный bcrypt-хэш от произвольной строки, не секрет:
    -- он нужен только чтобы crypt было над чем работать.
    v_hash := coalesce(v_user.pin_hash, '$2a$06$nok4o3iwBUM19xMpLFJzoeTS1iAyq43SB1ybN/Yq5Zt2PyGfXmZF6');
    v_calc := crypt(v_pin, v_hash);
    v_ok   := v_user.id is not null and v_calc = v_user.pin_hash;

    -- Пока логин заблокирован, ответ один и тот же при любом PIN — и тот же, что при обычной
    -- ошибке. Отдельный ответ на верный PIN (так было в 0021) давал перебору подсказку:
    -- блокировка не мешала узнать PIN по тексту ответа. Отдельный ответ «заблокирован»
    -- подтверждал бы существование логина. Поэтому про блокировку сказано в самом тексте ошибки.
    if v_user.id is not null and v_user.locked_until > now() then
      -- 0084: под замком считается каждая попытка, верный PIN или нет: счётчик показывает размах подбора, а время
      -- ответа ничего не подсказывает. Срок замка при этом не продлевается.
      update tandem.users set failed_attempts = failed_attempts + 1 where id = v_user.id;
      return tandem.err('unauthorized', 'Неверный логин или PIN. После пяти ошибок подряд вход закрывается на 15 минут');
    end if;

    if not v_ok then
      if v_user.id is not null then
        -- храповик: локом, чей срок уже истёк, счётчик не наследуется, а начинается заново.
        v_attempts := case when v_user.locked_until is not null and v_user.locked_until <= now()
                            then 1 else v_user.failed_attempts + 1 end;
        update tandem.users set
          failed_attempts = v_attempts,
          locked_until = case when v_attempts >= 5 then now() + interval '15 minutes' else null end
        where id = v_user.id;
      end if;   -- 0084: пауза была здесь, под замком строки
      return tandem.err('unauthorized', 'Неверный логин или PIN. После пяти ошибок подряд вход закрывается на 15 минут');
    end if;

    update tandem.users set failed_attempts = 0, locked_until = null where id = v_user.id;
    delete from tandem.sessions where expires_at < now();
    v_token := encode(gen_random_bytes(24), 'hex');
    insert into tandem.sessions (token, user_id, expires_at)
      values (v_token, v_user.id, now() + interval '12 hours');
    return jsonb_build_object('ok', true, 'token', v_token, 'user', tandem.office_user_json(v_user),
      'must_change_pin', v_user.must_change_pin, 'permissions', tandem.office_permissions(v_user.role));
  end if;

  v_user := tandem.office_session(coalesce(v_token,''));
  if v_user.id is null then
    return tandem.err('unauthorized', 'Войдите заново');
  end if;

  -- I2: временный PIN держится на сервере, а не на доброй воле фронта.
  if v_user.must_change_pin and action not in ('me','logout','change_pin') then
    return tandem.err('forbidden', 'Сначала смените временный PIN');
  end if;

  if action = 'logout' then
    delete from tandem.sessions where token = v_token;
    return jsonb_build_object('ok', true);
  end if;

  if action = 'me' then
    return jsonb_build_object('ok', true, 'user', tandem.office_user_json(v_user),
      'must_change_pin', v_user.must_change_pin, 'permissions', tandem.office_permissions(v_user.role));
  end if;

  if action = 'change_pin' then
    -- 0048: PIN учебной учётки показан в обучалке всем, кто учится: сменить его — запереть остальных
    if v_user.training then
      return tandem.err('forbidden', 'У учебной учётной записи PIN не меняется: он показан в обучалке');
    end if;
    v_pin := coalesce(payload->>'pin','');
    if tandem.pin_bad(v_user.role, v_pin) is not null then   -- 0084: длина - по роли
      return tandem.err('validation', tandem.pin_bad(v_user.role, v_pin));
    end if;
    -- Текущий PIN спрашивается всегда, кроме первого входа с временным: оставленная открытой сессия
    -- или утёкший токен не должны уводить учётную запись навсегда. Подбор текущего PIN через сессию
    -- ограничен как вход: пять ошибок подряд — вход закрыт на 15 минут, все сессии пользователя закрыты.
    if not v_user.must_change_pin then
      if coalesce(payload->>'old_pin', '') = '' then
        return tandem.err('validation', 'Введите текущий PIN');
      end if;
      -- 0084: как у входа - пауза до замка строки, счёт под замком. Сессия сверяется заново: пятая ошибка её закрыла,
      -- и остальным запросам той же пачки PIN уже не проверяется.
      perform pg_sleep(0.3);
      perform 1 from tandem.users where id = v_user.id for no key update;
      v_user := tandem.office_session(v_token);
      if v_user.id is null then
        return tandem.err('unauthorized', 'Войдите заново');
      end if;
      if crypt(payload->>'old_pin', v_user.pin_hash) <> v_user.pin_hash then
        -- Счёт — как у входа (храповик): после истёкшего замка начинается заново. Иначе посторонний,
        -- зная логин, «заряжал» бы счётчик неверными входами, и первая же опечатка владельца сессии
        -- запирала бы его и закрывала все сессии.
        v_attempts := case when v_user.locked_until is not null and v_user.locked_until <= now()
                            then 1 else v_user.failed_attempts + 1 end;
        update tandem.users set failed_attempts = v_attempts,
               locked_until = case when v_attempts >= 5 then now() + interval '15 minutes' else null end
         where id = v_user.id;
        if v_attempts >= 5 then
          delete from tandem.sessions where user_id = v_user.id;
        end if;   -- 0084: пауза была здесь, под замком строки
        return tandem.err('validation', 'Неверный текущий PIN');
      end if;
    end if;
    -- Текущую сессию не закрываем: остальные закроет триггер tandem.users_pin_sessions.
    update tandem.users set pin_hash = crypt(v_pin, gen_salt('bf')), must_change_pin = false,
           failed_attempts = 0, locked_until = null
      where id = v_user.id;
    return jsonb_build_object('ok', true, 'must_change_pin', false);
  end if;

  -- раздел и требуемое право выводятся из имени действия
  v_section := case
    -- Склад стоит первым: doc%/stock% и карточка остатков позиции уходят в него,
    -- иначе item_stock перехватил бы правилом item% раздел номенклатуры.
    when action like 'doc%' or action like 'stock%' or action = 'item_stock' then 'stock'
    when action like 'chart%' or action like 'foodcost%' then 'charts'
    when action like 'group%' or action like 'item%'     then 'nomenclature'
    when action like 'store%'        then 'stores'
    when action like 'counteragent%' then 'counteragents'
    when action like 'user%'         then 'users'
    when action = 'corder_docs_save' then 'stock'   -- 0066: акт по заказам клиентов - склад, право акта (doc:production) - в office_corders
    when action like 'cmenu%' or action like 'corder%' or action = 'client_settings_save' then 'clients'
    when action like 'lead%'         then 'leads'
    when action like 'opt\_%'        then 'opt'   /* 0083 */
  end;
  if v_section is null then
    return tandem.err('unknown_action', 'Неизвестное действие: ' || action);
  end if;
  v_need := case when action like '%\_list' or action like '%\_search' or action like '%\_get'
                      or action like '%\_report' or action like '%\_preview'
                      or action in ('stock_balances','stock_moves','item_stock')
                 then 'view' else 'edit' end;
  if not tandem.office_can(v_user.role, v_section, v_need) then
    return tandem.err('forbidden', 'Нет прав на это действие');
  end if;
  -- 0048: учебная учётка поверх прав роли: чтение — как у роли, писать — только на учебных складах и в
  -- учебные позиции (список — tandem.training_guard).
  if v_user.training then
    v_res := tandem.training_guard(action, v_need, payload, v_user);
    if v_res is not null then return v_res; end if;
  end if;

  if v_section = 'nomenclature' then
    v_res := tandem.office_nomenclature(action, payload, v_user);
    -- 0048: позиция, заведённая учебной учёткой, — учебная: её правят учебные учётки, меню настоящих точек её не видит
    if v_user.training and action = 'item_save' and nullif(payload->>'code', '') is null
       and coalesce((v_res->>'ok')::boolean, false) then
      update tandem.items set training = true where code = v_res->>'code';
    end if;
    return v_res;
  elsif v_section = 'charts' then
    return tandem.office_charts(action, payload, v_user);
  elsif v_section = 'stores' then
    return tandem.office_stores(action, payload, v_user);
  elsif v_section = 'counteragents' then
    return tandem.office_counteragents(action, payload, v_user);
  elsif v_section = 'users' then
    return tandem.office_users(action, payload, v_user);
  elsif v_section = 'stock' then
    if action = 'corder_docs_save' then return tandem.office_corders(action, payload, v_user); end if;   -- 0066
    return tandem.office_stock(action, payload, v_user);
  elsif v_section = 'clients' then
    return tandem.office_clients(action, payload, v_user);
  elsif v_section = 'leads' then
    return tandem.office_leads(action, payload, v_user);
  elsif v_section = 'opt' then
    return tandem.office_opt(action, payload, v_user);
  end if;
exception
  -- Minor: кривой uuid/число/boolean в payload — это ошибка ввода, а не сбой базы.
  when invalid_text_representation then
    return tandem.err('validation', 'Неверный формат поля');
  -- ссылка на несуществующий склад/контрагента/позицию — тоже ошибка ввода, не 500.
  when foreign_key_violation then
    return tandem.err('validation', 'Ссылка на несуществующую запись (склад, контрагент или позиция)');
  -- I4: взаимная блокировка двух проведений — не сбой базы, а «повторите»: одна
  -- транзакция снята Postgres'ом, её документ остался черновиком и проводится заново.
  when deadlock_detected then
    return tandem.err('validation', 'Документ проводится параллельно — повторите');
  -- Чужой лок не дождались (lock_timeout) или сработал statement_timeout прокси: пересчёт продаж по складу
  -- (stock_ready_*, doc_sales_sync) ещё идёт в другом запросе. Всё сделанное этим вызовом откатилось.
  -- query_canceled не входит в others — перехватывается только по имени.
  when lock_not_available or query_canceled then
    return tandem.err('validation', 'Пересчёт по этому складу уже идёт — подождите и обновите список');
  -- дата накладной или периода, пришедшая мусором ('31.02.2026', 'вчера').
  when invalid_datetime_format then
    return tandem.err('validation', 'Неверный формат даты');
  -- Несуществующая дата в верном формате (2026-02-31) — тоже ошибка ввода, не 500.
  when datetime_field_overflow then
    return tandem.err('validation', 'Такой даты нет — проверьте число и месяц');
  -- Отрицательное количество, причина не из списка и прочие ограничения таблиц: всё откатывается,
  -- человек видит, что исправить, вместо пустой ошибки «база данных».
  when check_violation then
    get stacked diagnostics v_con = constraint_name;
    return tandem.err('validation', case
      when v_con in ('document_lines_qty_check', 'order_lines_qty_check') then 'Количество не может быть отрицательным'
      when v_con = 'order_plan_fact_qty_check' then 'Выпуск не может быть отрицательным'
      when v_con = 'documents_reason_check' then 'Причина списания не из списка'
      when v_con = 'documents_stores_by_type' then 'Склады не подходят к типу документа'
      when v_con like 'chart\_lines\_%' then 'Брутто, нетто и выход не могут быть отрицательными'
      when v_con = 'charts_output_amount_check' then 'Выход блюда должен быть больше нуля'
      when v_con = 'charts_dates' then 'Дата окончания раньше даты начала'
      when v_con = 'items_item_type_check' then 'Тип позиции не из списка'
      when v_con = 'counteragents_kind_check' then 'Вид контрагента не из списка'
      else 'Недопустимое значение поля' end);
  when numeric_value_out_of_range then
    return tandem.err('validation', 'Слишком большое число');
end $function$
;

CREATE OR REPLACE FUNCTION public.tandem_realization(p_pin text, p_action text, p_data jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'tandem', 'public'
AS $function$
declare
  v_owner  text;
  v_driver text;
  v_who    text;
  v_uid    uuid;
  v_date   date;
  v_lbl    text;
  v_id     bigint;   -- 0066: отмена записи
  v_reason text;
begin
  select value into v_owner  from tandem.settings where key = 'owner_pin';
  select value into v_driver from tandem.settings where key = 'driver_pin';
  if p_pin = v_owner then v_who := 'собственник';
  elsif p_pin = v_driver then v_who := 'водитель';
  else return jsonb_build_object('ok', false, 'error', 'Нет доступа');
  end if;

  if p_action = 'list' then
    return jsonb_build_object('ok', true,
      -- 0066: запись, отменённую собственником, в долг не считаем
      'clients', (select coalesce(jsonb_agg(jsonb_build_object(
          'id', c.id, 'name', c.name,
          'debt', coalesce(t.debt, 0)) order by c.sort_order), '[]'::jsonb)
        from tandem.realization_clients c
        left join (select client_id, sum(delivered - paid - returned) debt
                   from tandem.realization_ledger where cancelled_at is null group by client_id) t on t.client_id = c.id
        where c.active),
      'recent', (select coalesce(jsonb_agg(jsonb_build_object(
          'id', l.id, 'date', l.entry_date, 'client', c.name, 'delivered', l.delivered,
          'paid', l.paid, 'returned', l.returned, 'note', l.note, 'by', l.created_by,
          'cancelled_at', l.cancelled_at, 'cancel_reason', l.cancel_reason, 'cancelled_by', l.cancelled_by)
          order by l.entry_date desc, l.id desc), '[]'::jsonb)
        from (select * from tandem.realization_ledger order by entry_date desc, id desc limit 30) l
        join tandem.realization_clients c on c.id = l.client_id),
      'can_cancel', v_who = 'собственник');
  end if;

  if p_action = 'add' then
    -- uid записи генерирует устройство (crypto.randomUUID): ответ потерялся, водитель нажал ещё раз —
    -- вторая строка не появляется, долг клиента не задваивается.
    if nullif(btrim(coalesce(p_data->>'uid', '')), '') is not null then
      begin v_uid := (p_data->>'uid')::uuid;
      exception when others then
        return jsonb_build_object('ok', false, 'error', 'Неверный номер записи (uid)');
      end;
    end if;
    if nullif(btrim(coalesce(p_data->>'date', '')), '') is not null then
      v_date := tandem.to_date(p_data->>'date');
      if v_date is null then return jsonb_build_object('ok', false, 'error', 'Неверная дата'); end if;
    end if;
    select f.label into v_lbl from (values (1, 'Отвёз по накладной'::text, p_data->>'delivered'),
        (2, 'Принял деньгами', p_data->>'paid'), (3, 'Возврат продукции', p_data->>'returned')) f(n, label, val)
     where not tandem.num_ok(f.val) order by f.n limit 1;
    if v_lbl is not null then
      return jsonb_build_object('ok', false, 'error', 'Неверное число в поле «' || v_lbl || '»'); end if;
    -- 0066: запись из одних нулей ничего не говорит о долге - отказ (экран её не пускал, сервер принимал)
    if coalesce(tandem.to_num(p_data->>'delivered'), 0) = 0 and coalesce(tandem.to_num(p_data->>'paid'), 0) = 0
       and coalesce(tandem.to_num(p_data->>'returned'), 0) = 0 then
      return jsonb_build_object('ok', false, 'error', 'Введите хотя бы одну сумму'); end if;
    if not exists (select 1 from tandem.realization_clients where id = p_data->>'client_id') then
      return jsonb_build_object('ok', false, 'error', 'Выберите, куда возили'); end if;
    insert into tandem.realization_ledger (uid, entry_date, client_id, delivered, paid, returned, note, created_by)
    values (
      v_uid,
      coalesce(v_date, tandem.local_now()::date),
      p_data->>'client_id',
      coalesce(tandem.to_num(p_data->>'delivered'), 0),
      coalesce(tandem.to_num(p_data->>'paid'), 0),
      coalesce(tandem.to_num(p_data->>'returned'), 0),
      left(nullif(p_data->>'note',''), 500),
      v_who)
    on conflict (uid) do nothing;
    return public.tandem_realization(p_pin, 'list');
  end if;

  -- 0066 (находка 15): ошибочную запись водителя отменяет собственник с причиной. Запись остаётся в списке с
  -- пометкой и в долг больше не входит; повторная отмена (ответ потерялся) - не ошибка, причина остаётся первой.
  if p_action = 'cancel' then
    if v_who <> 'собственник' then
      return jsonb_build_object('ok', false, 'error', 'Отменить запись развоза может только собственник', 'code', 'forbidden'); end if;
    v_reason := left(nullif(btrim(coalesce(p_data->>'reason', '')), ''), 300);
    if v_reason is null then return jsonb_build_object('ok', false, 'error', 'Укажите причину отмены'); end if;
    v_id := case when coalesce(p_data->>'id', '') ~ '^[0-9]{1,18}$' then (p_data->>'id')::bigint end;
    if exists (select 1 from tandem.realization_ledger where id = v_id and opt_order_id is not null and delivered > 0
                  and cancelled_at is null) then   /* 0083 */
      return jsonb_build_object('ok', false, 'error',
        'Это отгрузка опта: её отменяют в бэк-офисе, раздел «Опт», кнопкой «Отменить отгрузку»'); end if;
    update tandem.realization_ledger set cancelled_at = coalesce(cancelled_at, now()),
           cancel_reason = coalesce(cancel_reason, v_reason), cancelled_by = coalesce(cancelled_by, v_who)
     where id = v_id;
    if not found then return jsonb_build_object('ok', false, 'error', 'Запись не найдена - обновите список'); end if;
    return public.tandem_realization(p_pin, 'list');
  end if;

  return jsonb_build_object('ok', false, 'error', 'Неизвестное действие');
end;
$function$
;

CREATE OR REPLACE FUNCTION public.tandem_recalc_ranks(p_pin text, p_days integer DEFAULT 30)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'tandem', 'public'
AS $function$
declare
  v_owner text;
  v_n int := 0;
begin
  select value into v_owner from tandem.settings where key = 'owner_pin';
  if p_pin is distinct from v_owner then
    return jsonb_build_object('ok', false, 'error', 'Нет доступа');
  end if;

  with sold as (
    select d.point_id, s.item_code, sum(s.qty) as qty
    from tandem.sale_lines s
    join tandem.daily_reports d on d.id = s.report_id
    where d.report_date >= current_date - p_days and s.item_code is not null
    group by 1,2
    union all
    select d.point_id, t.item_code, sum(t.issued - t.returned)
    from tandem.takeout_lines t
    join tandem.daily_reports d on d.id = t.report_id
    where d.report_date >= current_date - p_days and t.item_code is not null
    group by 1,2
  ),
  agg as (
    select point_id, item_code, sum(qty) q,
           row_number() over (partition by point_id order by sum(qty) desc) rn
    from sold group by 1,2
  ),
  upd as (
    insert into tandem.item_rank (point_id, item_code, rank, source)
    select point_id, item_code, rn, 'own_history'
    from agg where rn <= 40 and q > 0
    on conflict (point_id, item_code) do update
      set rank = excluded.rank, source = 'own_history'
    returning 1
  )
  select count(*) from upd into v_n;

  return jsonb_build_object('ok', true, 'ranked', v_n);
end;
$function$
;

CREATE OR REPLACE FUNCTION public.tandem_save_aliases(p_pin text, p_point text, p_data jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'tandem', 'public'
AS $function$
declare
  v_owner text;
  v_n int := 0;
begin
  select value into v_owner from tandem.settings where key = 'owner_pin';
  if p_pin is distinct from v_owner
     and not exists (select 1 from tandem.points where id = p_point and pin = p_pin and active and mode = 'import') then
    return jsonb_build_object('ok', false, 'error', 'Нет доступа');
  end if;
  with done as (
    insert into tandem.item_aliases (alias, item_code)
    select lower(btrim(x->>'alias')), x->>'code'
    from jsonb_array_elements(p_data) x
    where coalesce(x->>'alias','') <> '' and coalesce(x->>'code','') <> ''
    on conflict (alias) do update set item_code = excluded.item_code
    returning 1
  ) select count(*) from done into v_n;
  return jsonb_build_object('ok', true, 'saved', v_n);
end;
$function$
;

CREATE OR REPLACE FUNCTION public.tandem_set_packaging(p_pin text, p_data jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'tandem', 'public'
AS $function$
declare
  v_owner text;
  v_n int := 0;
begin
  select value into v_owner from tandem.settings where key = 'owner_pin';
  if p_pin is distinct from v_owner then
    return jsonb_build_object('ok', false, 'error', 'Нет доступа');
  end if;

  with incoming as (
    select x->>'code' as code,
           nullif(x->>'factor','')::numeric as factor,
           nullif(x->>'unit','')            as unit,
           nullif(x->>'price','')::numeric  as price
    from jsonb_array_elements(p_data) x
  ),
  upd as (
    update tandem.items i
       set pack_factor = n.factor, pack_unit = n.unit, pack_price = n.price
      from incoming n
     where i.code = n.code
    returning 1
  )
  select count(*) from upd into v_n;

  return jsonb_build_object('ok', true, 'updated', v_n);
end;
$function$
;

CREATE OR REPLACE FUNCTION public.tandem_set_short_list(p_pin text, p_point text, p_codes jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'tandem', 'public'
AS $function$
declare
  v_owner text;
  v_n int := 0;
begin
  select value into v_owner from tandem.settings where key = 'owner_pin';
  if p_pin is distinct from v_owner then
    return jsonb_build_object('ok', false, 'error', 'Нет доступа');
  end if;

  update tandem.item_rank set in_short_list = false where point_id = p_point;

  with incoming as (
    select value #>> '{}' as code, (ordinality)::int as ord
    from jsonb_array_elements(p_codes) with ordinality
  ),
  upd as (
    insert into tandem.item_rank (point_id, item_code, rank, source, in_short_list)
    select p_point, code, ord, 'short_list', true from incoming
    on conflict (point_id, item_code) do update
      set in_short_list = true, rank = excluded.rank, source = 'short_list'
    returning 1
  )
  select count(*) from upd into v_n;

  return jsonb_build_object('ok', true, 'in_list', v_n);
end;
$function$
;

CREATE OR REPLACE FUNCTION public.tandem_sync_items(p_pin text, p_items jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'tandem', 'public'
AS $function$
declare
  v_owner text;
  v_ins   int := 0;
  v_upd   int := 0;
begin
  select value into v_owner from tandem.settings where key = 'owner_pin';
  if p_pin is distinct from v_owner then
    return jsonb_build_object('ok', false, 'error', 'Нет доступа');
  end if;

  with incoming as (
    select
      x->>'c'                              as code,
      x->>'n'                              as name,
      nullif(x->>'a','')                   as artikul,
      nullif(x->>'g','')                   as category,
      nullif(x->>'t','')                   as product_type,
      nullif(x->>'u','')                   as unit,
      nullif(x->>'pr','')::numeric         as price,
      coalesce((x->>'ch')::boolean, false) as has_chart
    from jsonb_array_elements(p_items) x
    where coalesce(x->>'c','') <> '' and coalesce(x->>'n','') <> ''
  ),
  upd as (
    update tandem.items i set
      name         = n.name,
      artikul      = coalesce(n.artikul, i.artikul),
      iiko_code    = n.code,
      category     = coalesce(n.category, i.category),
      product_type = n.product_type,
      unit         = coalesce(n.unit, i.unit),
      price        = coalesce(n.price, i.price),
      has_chart    = n.has_chart,
      active       = case when i.off_reason is not null then i.active else true end,   /* 0069 */
      source       = 'iiko_api',
      synced_at    = now()
    from incoming n
    where i.code = n.code
    returning 1
  ),
  ins as (
    insert into tandem.items (code, name, artikul, iiko_code, category, product_type,
                              unit, unit_id, item_type, group_id, step, price, has_chart,
                              active, for_sale, source, synced_at)
    select n.code, n.name, n.artikul, n.code, n.category, n.product_type,
           coalesce(n.unit,'шт'),
           case when n.unit in ('шт','кг','л','порц') then n.unit else 'шт' end,
           case n.product_type when 'GOODS' then 'goods' when 'PREPARED' then 'prepared'
                               when 'SERVICE' then 'service' else 'dish' end,
           (select g.id from tandem.item_groups g where g.name = n.category limit 1),
           case when n.unit in ('кг','л') then 0.5 else 1 end,
           n.price, n.has_chart, true, true, 'iiko_api', now()
    from incoming n
    where not exists (select 1 from tandem.items i where i.code = n.code)
    returning 1
  )
  select (select count(*) from upd), (select count(*) from ins) into v_upd, v_ins;

  return jsonb_build_object('ok', true, 'updated', v_upd, 'inserted', v_ins);
end $function$
;

CREATE OR REPLACE FUNCTION public.tandem_sync_prices(p_pin text, p_data jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'tandem', 'public'
AS $function$
declare
  v_owner text;
  v_n     int := 0;
  v_miss  int := 0;
begin
  select value into v_owner from tandem.settings where key = 'owner_pin';
  if p_pin is distinct from v_owner then
    return jsonb_build_object('ok', false, 'error', 'Нет доступа');
  end if;

  with incoming as (
    select x->>'pt' as point_id, x->>'a' as artikul, (x->>'p')::numeric as price
    from jsonb_array_elements(p_data) x
  ),
  matched as (
    select n.point_id, i.code, n.price
    from incoming n
    join tandem.items i on i.artikul = n.artikul
    where n.price > 0
  ),
  done as (
    insert into tandem.item_prices (point_id, item_code, price)
    select point_id, code, price from matched
    on conflict (point_id, item_code) do update set price = excluded.price
    returning 1
  )
  select (select count(*) from done),
         (select count(*) from incoming) - (select count(*) from matched)
    into v_n, v_miss;

  return jsonb_build_object('ok', true, 'loaded', v_n, 'unmatched', v_miss);
end;
$function$
;

CREATE OR REPLACE FUNCTION public.tandem_test_cleanup(p_pin text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'tandem', 'public'
AS $function$
declare
  v_owner text;
  v_items int; v_groups int; v_stores int; v_ca int; v_users int; v_charts int; v_left int;
  v_docs int;
begin
  select value into v_owner from tandem.settings where key = 'owner_pin';
  if p_pin is distinct from v_owner then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Нет доступа');
  end if;

  -- 0083: опт тестовых магазинов и позиций (заявки ссылаются на накладные, позиции, контрагентов и развоз)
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
  -- Движения держат документ (stock_moves_document_id_fkey on delete restrict) — с 0018
  -- они больше не уходят каскадом и снимаются здесь явно, до удаления самих документов.
  delete from tandem.stock_moves
    where store_id in (select id from tandem.stores where name like 'ZZ\_TEST\_%')
       or item_code in (select code from tandem.items where name like 'ZZ\_TEST\_%' or code like 'ZZ\_TEST\_%')
       or document_id in (
            select id from tandem.documents
              where store_from in (select id from tandem.stores where name like 'ZZ\_TEST\_%')
                 or store_to   in (select id from tandem.stores where name like 'ZZ\_TEST\_%')
                 or id in (select l.document_id from tandem.document_lines l join tandem.items i on i.code = l.item_code
                           where i.name like 'ZZ\_TEST\_%' or i.code like 'ZZ\_TEST\_%'));

  -- «Готовым со склада» (0041): строки тестовых складов, складов служебных точек и тестовых позиций —
  -- до удаления складов и позиций. Без таблицы (база до 0041) шаг пропускается.
  if to_regclass('tandem.store_ready') is not null then
    delete from tandem.store_ready
      where store_id in (select id from tandem.stores where name like 'ZZ\_TEST\_%' or point_id like 'zz\_%')
         or item_code in (select code from tandem.items where name like 'ZZ\_TEST\_%' or code like 'ZZ\_TEST\_%');
  end if;

  -- Отчёты служебной точки теста zz_test (выключена, на экранах не видна): их продажи сидят
  -- на тестовых складах и уйдут ниже вместе с документами склада. Настоящие точки тест не трогает.
  delete from tandem.checks where point_id = 'zz_kassa';   -- касса теста: чеки, затем отчёты
  -- Заявки служебных точек: факт выпуска их дней снимается, только если позицию в этот день не заказывала
  -- ни одна настоящая точка, — чужой план пекаря тест не трогает. Затем сами заявки (строки — каскадом).
  delete from tandem.order_plan pl
   where exists (select 1 from tandem.order_lines l join tandem.orders o on o.id = l.order_id
                  where left(o.point_id, 3) = 'zz_' and o.for_date = pl.for_date and l.item_code = pl.item_code)
     and not exists (select 1 from tandem.order_lines l join tandem.orders o on o.id = l.order_id
                      where left(o.point_id, 3) <> 'zz_' and o.for_date = pl.for_date and l.item_code = pl.item_code);
  delete from tandem.client_orders where left(point_id, 3) = 'zz_';   -- 0050: заказы клиентов служебных точек
  delete from tandem.orders where left(point_id, 3) = 'zz_';
  delete from tandem.order_plan where item_code in (select code from tandem.items where name like 'ZZ_TEST_%' or code like 'ZZ_TEST_%');
  update tandem.settings set value = '' where key = 'orders_store_id'
     and value in (select id::text from tandem.stores where name like 'ZZ_TEST_%');
  delete from tandem.daily_reports where point_id in ('zz_test', 'zz_kassa');
  -- замечания, оставленные дымовым тестом (0044)
  if to_regclass('tandem.feedback') is not null then delete from tandem.feedback where message like 'ZZ\_TEST\_%'; end if;

  -- Неверные коды служебных точек вместе с парной строкой общего счётчика 'master' (то же время и адрес)
  -- и неудачные входы тестовых логинов бэк-офиса: замок, который тест ставит себе сам, иначе держал бы
  -- вход собственника и следующий прогон.
  with z as (delete from tandem.pin_failures where key like 'zz\_%' returning at, ip)
  delete from tandem.pin_failures m
   using (select distinct at, ip from z) zz
   where m.key = 'master' and m.at = zz.at and m.ip is not distinct from zz.ip;
  delete from tandem.pin_failures where key like 'office:zz\_test\_%';

  -- Документы тестовых складов и позиций уходят первыми: на них ссылаются строки,
  -- а сами документы держат FK на stores и items.
  with d as (delete from tandem.documents
      where store_from in (select id from tandem.stores where name like 'ZZ\_TEST\_%')
         or store_to   in (select id from tandem.stores where name like 'ZZ\_TEST\_%')
         or id in (select l.document_id from tandem.document_lines l join tandem.items i on i.code = l.item_code
                   where i.name like 'ZZ\_TEST\_%' or i.code like 'ZZ\_TEST\_%')
      returning 1)
    select count(*) into v_docs from d;
  delete from tandem.stock_balances
    where store_id in (select id from tandem.stores where name like 'ZZ\_TEST\_%')
       or item_code in (select code from tandem.items where name like 'ZZ\_TEST\_%' or code like 'ZZ\_TEST\_%');
  -- Счётчики номеров (doc_counters) не трогаем: номера документов не должны повторяться.

  delete from tandem.item_prices where item_code in
    (select code from tandem.items where name like 'ZZ\_TEST\_%' or code like 'ZZ\_TEST\_%');
  delete from tandem.item_rank where item_code in
    (select code from tandem.items where name like 'ZZ\_TEST\_%' or code like 'ZZ\_TEST\_%');

  -- Техкарты: сначала строки, где тестовая позиция стоит ингредиентом (в том числе в чужих
  -- картах — иначе FK не даст удалить позицию), затем сами карты тестовых блюд (строки уйдут каскадом).
  delete from tandem.chart_lines where ingredient_code in
    (select code from tandem.items where name like 'ZZ\_TEST\_%' or code like 'ZZ\_TEST\_%');
  with d as (delete from tandem.charts where item_code in
      (select code from tandem.items where name like 'ZZ\_TEST\_%' or code like 'ZZ\_TEST\_%') returning 1)
    select count(*) into v_charts from d;

  with d as (delete from tandem.items where name like 'ZZ\_TEST\_%' or code like 'ZZ\_TEST\_%' returning 1)
    select count(*) into v_items from d;

  -- склад по умолчанию точки ссылается на stores: сначала отвязать, иначе delete упрётся в FK
  update tandem.points set default_store_id = null
    where default_store_id in (select id from tandem.stores where name like 'ZZ\_TEST\_%');

  with d as (delete from tandem.item_groups where name like 'ZZ\_TEST\_%' returning 1)
    select count(*) into v_groups from d;
  with d as (delete from tandem.stores where name like 'ZZ\_TEST\_%' returning 1)
    select count(*) into v_stores from d;
  with d as (delete from tandem.counteragents where name like 'ZZ\_TEST\_%' returning 1)
    select count(*) into v_ca from d;
  -- сессии тестовых пользователей уходят каскадом (sessions_user_id_fkey on delete cascade)
  with d as (delete from tandem.users where login like 'zz\_test\_%' returning 1)
    select count(*) into v_users from d;

  delete from tandem.sessions where expires_at < now();

  select (select count(*) from tandem.items where name like 'ZZ\_TEST\_%' or code like 'ZZ\_TEST\_%')
       + (select count(*) from tandem.item_groups where name like 'ZZ\_TEST\_%')
       + (select count(*) from tandem.stores where name like 'ZZ\_TEST\_%')
       + (select count(*) from tandem.counteragents where name like 'ZZ\_TEST\_%')
       + (select count(*) from tandem.users where login like 'zz\_test\_%')
       + (select count(*) from tandem.client_orders where left(point_id, 3) = 'zz_')
    into v_left;

  return jsonb_build_object('ok', true, 'deleted', jsonb_build_object(
    'items', v_items, 'groups', v_groups, 'stores', v_stores,
    'counteragents', v_ca, 'users', v_users, 'charts', v_charts, 'documents', v_docs), 'leftovers', v_left);
end $function$
;

CREATE OR REPLACE FUNCTION tandem.active_chart(p_code text, p_date date)
 RETURNS uuid
 LANGUAGE sql
 STABLE
AS $function$
  select id from tandem.charts
  where item_code = p_code and date_from <= p_date and (date_to is null or date_to >= p_date)
  order by date_from desc limit 1
$function$
;

CREATE OR REPLACE FUNCTION tandem.apply_move(p_doc uuid, p_line uuid, p_store uuid, p_item text, p_qty numeric, p_cost numeric, p_date date)
 RETURNS void
 LANGUAGE plpgsql
AS $function$
declare v_qty numeric; v_val numeric; v_avg numeric; v_cost numeric := coalesce(p_cost, 0); s record;
begin
  if p_qty = 0 then return; end if;
  -- I2: сначала пара (склад, позиция) заводится и берётся под лок, и только потом пишется
  -- движение. В прежнем порядке два параллельных проведения успевали вставить движения
  -- до взаимной блокировки, и средняя считалась каждым по своему, уже устаревшему остатку.
  -- on conflict do nothing дожидается параллельной вставки той же пары, поэтому строка
  -- к моменту select … for update заведомо существует.
  insert into tandem.stock_balances (store_id, item_code, qty, avg_cost) values (p_store, p_item, 0, 0)
    on conflict (store_id, item_code) do nothing;
  select qty, value, avg_cost into v_qty, v_val, v_avg from tandem.stock_balances
    where store_id = p_store and item_code = p_item for update;
  -- Стоимость остатка (0041, ревью п. 9, второй круг V2): value — сумма движений пары вместе с
  -- поправками, правило шага — tandem.move_step, тот же, что в rebuild_balance.
  select * into s from tandem.move_step(v_qty, v_val, v_avg, p_qty, v_cost);
  if s.o_adj <> 0 then
    -- переоценка остатка — отдельной строкой того же документа, строки и даты, до самого прихода
    insert into tandem.stock_moves (document_id, line_id, store_id, item_code, qty, unit_cost, adj, move_date)
      values (p_doc, p_line, p_store, p_item, 0, 0, s.o_adj, p_date);
  end if;
  insert into tandem.stock_moves (document_id, line_id, store_id, item_code, qty, unit_cost, move_date)
    values (p_doc, p_line, p_store, p_item, p_qty, v_cost, p_date);
  update tandem.stock_balances set qty = s.o_qty, value = s.o_val, avg_cost = s.o_avg, updated_at = now()
    where store_id = p_store and item_code = p_item;
end $function$
;

CREATE OR REPLACE FUNCTION tandem.chart_date(p text)
 RETURNS date
 LANGUAGE plpgsql
 IMMUTABLE
AS $function$
begin
  if p is null or btrim(p) = '' then return null; end if;
  if btrim(p) !~ '^\d{4}-\d{2}-\d{2}$' then
    raise exception using errcode = 'invalid_datetime_format', message = 'Дата — в формате ГГГГ-ММ-ДД';
  end if;
  begin
    return btrim(p)::date;   -- ГГГГ-ММ-ДД читается одинаково при любом DateStyle
  exception when datetime_field_overflow or invalid_datetime_format then
    raise exception using errcode = 'invalid_datetime_format', message = 'Дата — в формате ГГГГ-ММ-ДД';
  end;
end $function$
;

CREATE OR REPLACE FUNCTION tandem.chart_raw(p_item text, p_date date)
 RETURNS TABLE(item_code text, k numeric)
 LANGUAGE sql
 STABLE
 SET search_path TO 'tandem', 'public'
AS $function$
  with recursive w (node, k, depth, path, open) as (
    select cl.ingredient_code, cl.brutto / c.output_amount, 1, array[p_item],
           cl.ingredient_code <> p_item
             and exists (select 1 from tandem.items i where i.code = cl.ingredient_code and i.item_type in ('dish', 'prepared'))
             and exists (select 1 from tandem.chart_lines x where x.chart_id = tandem.active_chart(cl.ingredient_code, p_date))
      from tandem.charts c join tandem.chart_lines cl on cl.chart_id = c.id
     where c.id = tandem.active_chart(p_item, p_date)
    union all
    select cl.ingredient_code, w.k * cl.brutto / c.output_amount, w.depth + 1, w.path || w.node,
           w.depth + 1 < 10 and not (cl.ingredient_code = any(w.path || w.node))
             and exists (select 1 from tandem.items i where i.code = cl.ingredient_code and i.item_type in ('dish', 'prepared'))
             and exists (select 1 from tandem.chart_lines x where x.chart_id = tandem.active_chart(cl.ingredient_code, p_date))
      from w join tandem.charts c on c.id = tandem.active_chart(w.node, p_date)
      join tandem.chart_lines cl on cl.chart_id = c.id
     where w.open
  )
  select w.node, sum(w.k) from w where not w.open group by w.node
$function$
;

CREATE OR REPLACE FUNCTION tandem.chart_reaches_during(p_from text, p_target text, p_d1 date, p_d2 date)
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE
AS $function$
declare v_d date;
begin
  if tandem.chart_reaches(p_from, p_target, p_d1) then return true; end if;
  for v_d in
    with recursive r as (
      select p_from as node, 0 as depth
      union
      select cl.ingredient_code, r.depth + 1
      from r join tandem.charts c on c.item_code = r.node
                and daterange(c.date_from, c.date_to, '[]') && daterange(p_d1, p_d2, '[]')
             join tandem.chart_lines cl on cl.chart_id = c.id
      where r.depth < 10
    )
    select distinct c.date_from from tandem.charts c
    where c.item_code in (select node from r) and c.date_from > p_d1
      and (p_d2 is null or c.date_from <= p_d2)
    order by 1
  loop
    if tandem.chart_reaches(p_from, p_target, v_d) then return true; end if;
  end loop;
  return false;
end $function$
;

CREATE OR REPLACE FUNCTION tandem.chart_reaches(p_from text, p_target text, p_date date DEFAULT CURRENT_DATE)
 RETURNS boolean
 LANGUAGE sql
 STABLE
AS $function$
  with recursive w as (
    select cl.ingredient_code as node, 1 as depth
    from tandem.chart_lines cl where cl.chart_id = tandem.active_chart(p_from, p_date)
    union all
    select cl.ingredient_code, w.depth + 1
    from w join tandem.chart_lines cl on cl.chart_id = tandem.active_chart(w.node, p_date)
    where w.depth < 10
  )
  select exists (select 1 from w where node = p_target)
$function$
;

CREATE OR REPLACE FUNCTION tandem.check_apply(p_point text, p_date date)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO 'tandem', 'public'
AS $function$
declare
  v_id bigint;
begin
  v_id := tandem.check_rollup(p_point, p_date);
  begin
    perform tandem.sale_sync(v_id);
  exception when others then
    begin
      update tandem.documents set sync_note = 'Сбой при сохранении чека: ' || sqlerrm
             || ' — нажмите «Провести продажи за период»'
        where source_kind = 'daily_report' and source_id = v_id::text;
    exception when others then null;
    end;
  end;
end $function$
;

CREATE OR REPLACE FUNCTION tandem.check_list(p_point text, p_date date)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO 'tandem', 'public'
AS $function$
  -- P/Д1, K1: late_checks/late_sum и late_cash/late_kaspi/late_card/late_transfer — активные чеки дня,
  -- пробитые после закрытия смены: закрытый отчёт их не видел, смену нужно закрыть заново (касса
  -- принимает такой чек, чтобы продажа не потерялась). У чека late = true — его продавец может исправить
  -- и отменить, пока смену не закрыли заново (check_save, check_void); вошедший в закрытие — нет.
  with r as (select (select closed_at from tandem.daily_reports where point_id = p_point and report_date = p_date) as closed_at)
  select jsonb_build_object('ok', true, 'date', p_date, 'closed_at', r.closed_at)
    || tandem.late_totals(p_point, p_date, r.closed_at)
    || jsonb_build_object(
    'totals', (select jsonb_build_object(
        'count', count(*), 'total', coalesce(sum(total), 0),
        'cash', coalesce(sum(total) filter (where pay_kind = 'cash'), 0),
        'kaspi_qr', coalesce(sum(total) filter (where pay_kind = 'kaspi_qr'), 0),
        'transfer', coalesce(sum(total) filter (where pay_kind = 'transfer'), 0),
        'card', coalesce(sum(total) filter (where pay_kind = 'card'), 0))
      from tandem.checks where point_id = p_point and check_date = p_date and status = 'active'),
    'checks', (select coalesce(jsonb_agg(jsonb_build_object(
        'uid', c.uid, 'no', c.no, 'seller', c.seller, 'pay_kind', c.pay_kind, 'total', c.total,
        'status', c.status, 'void_reason', c.void_reason, 'edited', c.edited, 'created_at', c.created_at,
        'late', coalesce(c.created_at > r.closed_at, false),
        'fiscal', case when c.fiscal_status is not null or c.fiscal_return_status is not null then tandem.fiscal_json(c)
                     when c.created_at < (select p.fiscal_since from tandem.points p where p.id = c.point_id)
                     then jsonb_build_object('status', 'off') end,
        'lines', (select coalesce(jsonb_agg(jsonb_build_object('item_code', l.item_code, 'item_name', l.item_name,
                    'qty', l.qty, 'price', l.price, 'price_list', l.price_list) order by l.id), '[]'::jsonb)
                  from tandem.check_lines l where l.check_id = c.id)) order by c.no desc), '[]'::jsonb)
      from tandem.checks c where c.point_id = p_point and c.check_date = p_date))
  from r;
$function$
;

CREATE OR REPLACE FUNCTION tandem.check_rollup(p_point text, p_date date)
 RETURNS bigint
 LANGUAGE plpgsql
 SET search_path TO 'tandem', 'public'
AS $function$
declare
  v_id bigint;
begin
  insert into tandem.daily_reports (point_id, report_date) values (p_point, p_date)
    on conflict (point_id, report_date) do nothing;
  select id into v_id from tandem.daily_reports where point_id = p_point and report_date = p_date for update;
  update tandem.daily_reports d set
      cash     = coalesce((select sum(total) from tandem.checks where point_id = p_point and check_date = p_date and status = 'active' and pay_kind = 'cash'), 0),
      kaspi_qr = coalesce((select sum(total) from tandem.checks where point_id = p_point and check_date = p_date and status = 'active' and pay_kind = 'kaspi_qr'), 0),
      transfer = coalesce((select sum(total) from tandem.checks where point_id = p_point and check_date = p_date and status = 'active' and pay_kind = 'transfer'), 0),
      card     = coalesce((select sum(total) from tandem.checks where point_id = p_point and check_date = p_date and status = 'active' and pay_kind = 'card'), 0),
      updated_at = now()
    where d.id = v_id;
  delete from tandem.sale_lines where report_id = v_id;
  insert into tandem.sale_lines (report_id, item_code, item_name, qty, price, price_list)
    -- Одна строка на позицию (в sale_lines название уникально внутри отчёта): цена — средняя по чекам,
    -- скидка видна как разница с ценой прейскуранта. Два кода с одним названием различаются кодом в скобках.
    select v_id, g.item_code,
           g.item_name || case when count(*) over (partition by g.item_name) > 1 then ' [' || g.item_code || ']' else '' end,
           g.qty, g.price, g.price_list
      from (select l.item_code, min(l.item_name) as item_name, sum(l.qty) as qty,
                   round(sum(l.qty * l.price) / sum(l.qty), 2) as price, max(l.price_list) as price_list
              from tandem.check_lines l join tandem.checks c on c.id = l.check_id
             where c.point_id = p_point and c.check_date = p_date and c.status = 'active'
             group by l.item_code) g
     order by g.item_name;
  return v_id;
end $function$
;

CREATE OR REPLACE FUNCTION tandem.check_save(p_point text, payload jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'tandem', 'public'
AS $function$
declare
  v_uid    uuid;
  v_date   date := tandem.to_date(payload->>'date');
  v_pay    text := payload->>'pay_kind';
  v_chk    tandem.checks;
  v_id     bigint;
  v_bad    text;
  v_total  numeric;
  v_was    text;
  v_new    text;
  v_today  date := tandem.local_now()::date;   -- окно дат — по местному времени, не по часам сервера (UTC)
  v_closed timestamptz;   -- K1: закрытие смены, в которое вошёл этот чек (поздний чек — null)
  v_own    boolean;       -- K2: у точки загружены свои цены
begin
  begin v_uid := (payload->>'uid')::uuid; exception when others then v_uid := null; end;
  if v_uid is null then return jsonb_build_object('ok', false, 'error', 'У чека нет номера устройства (uid)'); end if;
  if v_pay is null or v_pay not in ('cash','kaspi_qr','transfer','card') then
    return jsonb_build_object('ok', false, 'error', 'Не выбран способ оплаты'); end if;
  if jsonb_typeof(payload->'lines') is distinct from 'array' or jsonb_array_length(payload->'lines') = 0 then
    return jsonb_build_object('ok', false, 'error', 'В чеке нет позиций'); end if;
  -- Числа строк — безопасным разбором: мусор вместо числа — отказ, а не исключение.
  if exists (select 1 from jsonb_array_elements(payload->'lines') x
              where not tandem.num_ok(x->>'qty') or not tandem.num_ok(x->>'price')
                 or coalesce(tandem.to_num(x->>'qty'), 0) <= 0 or coalesce(tandem.to_num(x->>'price'), 0) < 0) then
    return jsonb_build_object('ok', false, 'error', 'Количество должно быть больше нуля, цена — не меньше нуля'); end if;
  select string_agg(coalesce((select tandem.sale_title(o) from tandem.items o where o.code = x->>'item_code'), x->>'item_code', '—'), ', ') into v_bad   /* 0077 */
    from jsonb_array_elements(payload->'lines') x
    left join tandem.items i on i.code = x->>'item_code' and i.active and i.for_sale
   where i.code is null;
  if v_bad is not null then
    return jsonb_build_object('ok', false, 'error', 'Позиции нет в продаже: ' || v_bad); end if;

  perform 1 from tandem.points where id = p_point for update;   -- нумерация чеков дня — по очереди
  v_own := exists (select 1 from tandem.item_prices where point_id = p_point);
  -- 0065: строка чека под замком: fiscal_prepare берёт её так же, и правка не проскочит между «пробивается»
  -- и телом запроса в Webkassa
  select * into v_chk from tandem.checks where uid = v_uid for update;
  if v_chk.id is not null and v_chk.point_id <> p_point then
    return jsonb_build_object('ok', false, 'error', 'Чек принадлежит другой точке'); end if;
  if v_chk.id is not null and v_chk.status = 'void' then
    return jsonb_build_object('ok', false, 'error', 'Чек отменён, исправить его нельзя'); end if;
  if v_chk.id is null then
    -- День чека присылает планшет; принимаем только соседние с местным сегодняшним. Новый чек в закрытую
    -- смену принимается: это опоздавшая досылка, продажа не должна теряться.
    if v_date is null or v_date < v_today - 2 or v_date > v_today + 1 then
      return jsonb_build_object('ok', false, 'error', 'Дата чека не похожа на сегодняшнюю — проверьте дату на планшете'); end if;
    insert into tandem.checks (uid, point_id, check_date, no, seller, pay_kind, first_pay_kind)
      values (v_uid, p_point, v_date,
              coalesce((select max(no) from tandem.checks where point_id = p_point and check_date = v_date), 0) + 1,
              left(nullif(btrim(coalesce(payload->>'seller','')), ''), 100), v_pay, v_pay)
      returning id into v_id;
  else
    v_id := v_chk.id; v_date := v_chk.check_date;
    -- «Исправлен» ставится, только если чек действительно изменился: досылка после обрыва связи — не правка.
    select v_chk.pay_kind || '|' || string_agg(item_code || ':' || qty::text || ':' || price::text, ',' order by id) into v_was
      from tandem.check_lines where check_id = v_id;
    -- Закрытую смену и старые дни чек уже не меняет: деньги и продажа такого дня сданы, иначе «пробил,
    -- взял наличные, исправил» прошло бы без следа задним числом. Досылка без изменений — проходит.
    -- K1: поздний чек (пробит после закрытия) закрытие не держит — в закрытом отчёте его нет.
    select closed_at into v_closed from tandem.daily_reports where point_id = p_point and report_date = v_date;
    if v_chk.created_at > v_closed then v_closed := null; end if;
    -- 0065: правку держат и «пробивается» любой давности, и «неизвестно, пробит ли» (чек мог уйти в налоговую),
    -- и чек, который в налоговой пробит на другую сумму
    if v_closed is not null or v_date < v_today - 2 or v_chk.fiscal_status in ('ok', 'pending', 'unknown', 'mismatch') then
      select v_pay || '|' || string_agg(i.code || ':' || tandem.to_num(x->>'qty')::text || ':'
                                        || coalesce(tandem.to_num(x->>'price'), pp.price, case when not v_own then i.price end, 0)::text,
                                        ',' order by ord) into v_new
        from jsonb_array_elements(payload->'lines') with ordinality t(x, ord)
        join tandem.items i on i.code = x->>'item_code'
        left join tandem.item_prices pp on pp.item_code = i.code and pp.point_id = p_point;
      if v_new is not distinct from v_was then
        return jsonb_build_object('ok', true, 'check', (select jsonb_build_object('uid', uid, 'no', no, 'total', total,
                 'date', check_date, 'edited', edited) from tandem.checks where id = v_id));
      end if;
      -- 0053: пробитый в налоговой чек не меняется - его отменяют (чек возврата) и пробивают новый.
      if v_chk.fiscal_status = 'ok' then
        return jsonb_build_object('ok', false, 'error', 'Чек уже пробит в налоговой: исправить его нельзя. Отмените чек (будет чек возврата) и пробейте заново'); end if;
      -- 0065: в налоговой этот чек на другую сумму - только отмена и офис
      if v_chk.fiscal_status = 'mismatch' then
        return jsonb_build_object('ok', false, 'error', 'Чек уже пробит в налоговой, и там другая сумма: исправить его нельзя. Отмените чек и позвоните в офис'); end if;
      -- 0056, 0065: ответ Webkassa ещё не пришёл - фискальный чек выйдет по прежним строкам
      if v_chk.fiscal_status = 'pending' then
        return jsonb_build_object('ok', false, 'error', 'Чек пробивается в налоговой: исправить его нельзя. Дождитесь ответа; изменить продажу - отменить чек и пробить новый'); end if;
      -- 0065: Webkassa не ответила - чек мог уйти в налоговую
      if v_chk.fiscal_status = 'unknown' then
        return jsonb_build_object('ok', false, 'error', 'Неизвестно, пробит ли чек в налоговой (Webkassa не ответила): исправить его нельзя. '
                                  || 'Нажмите у чека «Проверить в налоговой»; если продажи не было - отмените чек'); end if;
      -- Начало «Смена закрыта» / «Чек слишком старый» не менять: по нему касса узнаёт отказ правки (LOCKED).
      if v_closed is not null then
        return jsonb_build_object('ok', false, 'error', 'Смена закрыта — этот чек уже в закрытом отчёте. Исправить или отменить его можно, '
                                  || 'если собственник откроет смену: сводка по точкам → отчёт дня → «Открыть смену для исправления»'); end if;
      return jsonb_build_object('ok', false, 'error', 'Чек слишком старый — исправление через офис');
    end if;
    -- Чек, пробитый старой функцией во время миграции (first_* пусты), запоминает сумму и оплату до правки.
    update tandem.checks set first_total = coalesce(first_total, total), first_pay_kind = coalesce(first_pay_kind, pay_kind),
           pay_kind = v_pay, updated_at = now() where id = v_id;
    delete from tandem.check_lines where check_id = v_id;
  end if;

  -- K2: у точки со своими ценами цена по умолчанию (i.price) не подставляется — ни в цену, ни в прейскурант.
  insert into tandem.check_lines (check_id, item_code, item_name, qty, price, price_list)
    select v_id, i.code, tandem.sale_title(i), tandem.to_num(x->>'qty'),   /* 0077 */
           coalesce(tandem.to_num(x->>'price'), pp.price, case when not v_own then i.price end, 0),
           case when v_own then pp.price else coalesce(pp.price, i.price) end
      from jsonb_array_elements(payload->'lines') with ordinality t(x, ord)
      join tandem.items i on i.code = x->>'item_code'
      left join tandem.item_prices pp on pp.item_code = i.code and pp.point_id = p_point
     order by ord;
  select coalesce(sum(round(qty * price, 2)), 0) into v_total from tandem.check_lines where check_id = v_id;
  -- first_total ставится первым сохранением и дальше не меняется (правка видна как «было → стало»).
  update tandem.checks set total = v_total, first_total = coalesce(first_total, v_total),
         edited = edited or (v_was is not null and v_was <> (select v_pay || '|' || string_agg(item_code || ':' || qty::text || ':' || price::text, ',' order by id)
                                                              from tandem.check_lines where check_id = v_id))
   where id = v_id;

  perform tandem.check_apply(p_point, v_date);
  return jsonb_build_object('ok', true, 'check', (select jsonb_build_object('uid', uid, 'no', no, 'total', total,
           'date', check_date, 'edited', edited) from tandem.checks where id = v_id));
end $function$
;

CREATE OR REPLACE FUNCTION tandem.check_void(p_point text, payload jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'tandem', 'public'
AS $function$
declare
  v_uid    uuid;
  v_chk    tandem.checks;
  v_reason text := left(nullif(btrim(coalesce(payload->>'reason','')), ''), 500);
begin
  begin v_uid := (payload->>'uid')::uuid; exception when others then v_uid := null; end;
  -- Отмена без причины не принимается: собственник видит отмены в сводке, пустая причина там ничего не объясняет.
  if v_reason is null then return jsonb_build_object('ok', false, 'error', 'Укажите причину отмены'); end if;
  perform 1 from tandem.points where id = p_point for update;
  select * into v_chk from tandem.checks where uid = v_uid and point_id = p_point for update;   -- 0065: как в fiscal_prepare
  if v_chk.id is null then return jsonb_build_object('ok', false, 'error', 'Чек не найден'); end if;
  if v_chk.status = 'active' then
    -- Как и правка: закрытую смену и старые дни отмена не переписывает. K1: поздний чек (пробит после
    -- закрытия) в закрытом отчёте не учтён — его отменить можно, пока смену не закрыли заново.
    if exists (select 1 from tandem.daily_reports where point_id = p_point and report_date = v_chk.check_date
                                                    and closed_at is not null and v_chk.created_at <= closed_at) then
      return jsonb_build_object('ok', false, 'error', 'Смена закрыта — этот чек уже в закрытом отчёте. Исправить или отменить его можно, '
                                || 'если собственник откроет смену: сводка по точкам → отчёт дня → «Открыть смену для исправления»'); end if;
    if v_chk.check_date < tandem.local_now()::date - 2 then
      return jsonb_build_object('ok', false, 'error', 'Чек слишком старый — исправление через офис'); end if;
    -- 0056: продажа сейчас пробивается в налоговой - отмена подождёт ответа, иначе возврат не встанет в очередь
    if v_chk.fiscal_status = 'pending' and v_chk.fiscal_at > now() - interval '2 minutes' then
      return jsonb_build_object('ok', false, 'error', 'Чек пробивается в налоговой - отмените его через минуту'); end if;
    -- 0065: возврат пробитого - в очередь; «неизвестно, пробит ли» и зависший «пробивается» - сначала проверка
    -- в Webkassa (check): возврат будет, только если продажа там есть; пробитый на другую сумму - через офис
    update tandem.checks set status = 'void', updated_at = now(), void_reason = v_reason,
           fiscal_return_status = case when fiscal_status = 'ok' then 'pending'
                                       when fiscal_status in ('unknown', 'pending') then 'check'
                                       when fiscal_status = 'mismatch' then 'manual' end
     where id = v_chk.id;
    perform tandem.check_apply(p_point, v_chk.check_date);
  end if;
  return jsonb_build_object('ok', true);
end $function$
;

CREATE OR REPLACE FUNCTION tandem.client_settings()
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO 'tandem', 'public'
AS $function$
  select coalesce(jsonb_object_agg(key, value), '{}'::jsonb) from tandem.settings
   where key like 'client\_%' or key in ('stock_ready_minutes', 'kaspi_details_ru', 'kaspi_details_kz', 'couriers')
$function$
;

CREATE OR REPLACE FUNCTION tandem.cmenu_bot()
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO 'tandem', 'public'
AS $function$
  select jsonb_build_object('ok', true,
    'now', to_char(tandem.local_now(), 'YYYY-MM-DD"T"HH24:MI'),
    'settings', tandem.client_settings(),
    'points', coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'name', p.name) order by p.sort_order)
                          from tandem.points p
                         where p.id = any(string_to_array(replace(tandem.setting('client_pickup_points', 'eneshka'), ' ', ''), ','))), '[]'::jsonb),
    'items', coalesce((select jsonb_agg(tandem.cmenu_json(m) - 'kassa_price' - 'price_checked_by' - 'price_checked_at' - 'item_name' - 'updated_by' - 'item_ok' - 'shop_only'   /* 0082 */
                                        order by m.section, m.sort_order, m.title_ru)
                         from tandem.order_menu m join tandem.items i on i.code = m.item_code
                        where m.active and m.price_checked_at is not null and i.active and i.for_sale and not i.training and not m.shop_only), '[]'::jsonb))
$function$
;

CREATE OR REPLACE FUNCTION tandem.cmenu_json(m tandem.order_menu)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO 'tandem', 'public'
AS $function$
  select jsonb_build_object('item_code', m.item_code, 'item_name', i.name, 'item_ok', coalesce(i.active and i.for_sale, false),
    'title_ru', m.title_ru, 'title_kz', m.title_kz, 'composition_ru', m.composition_ru, 'composition_kz', m.composition_kz,
    'unit_label', m.unit_label, 'price', m.price, 'min_qty', m.min_qty, 'step', m.step, 'section', m.section,
    'ready_kind', m.ready_kind, 'checked', m.price_checked_at is not null,
    'price_checked_by', m.price_checked_by, 'price_checked_at', m.price_checked_at,
    'stop_until', m.stop_until, 'stopped', m.stop_until is not null and m.stop_until >= tandem.local_now()::date,
    'sort_order', m.sort_order, 'active', m.active, 'updated_by', m.updated_by, 'shop_only', m.shop_only,   /* 0082 */
    'kassa_price', coalesce((select pp.price from tandem.item_prices pp where pp.point_id = 'eneshka' and pp.item_code = m.item_code), i.price))
  from tandem.items i where i.code = m.item_code
$function$
;

CREATE OR REPLACE FUNCTION tandem.cmenu_stop(p_code text, p_until text, p_by text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'tandem', 'public'
AS $function$
declare v_d date;
begin
  if nullif(btrim(coalesce(p_until, '')), '') is not null then
    v_d := tandem.to_date(p_until);
    if v_d is null then return tandem.err('validation', 'Дата стопа не похожа на дату'); end if;
  end if;
  update tandem.order_menu set stop_until = v_d, updated_at = now(), updated_by = left(p_by, 100) where item_code = p_code;
  if not found then return tandem.err('not_found', 'Позиции нет в меню заказов'); end if;
  return jsonb_build_object('ok', true, 'row', (select tandem.cmenu_json(m) from tandem.order_menu m where m.item_code = p_code));
end $function$
;

CREATE OR REPLACE FUNCTION tandem.corder_check(payload jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SET search_path TO 'tandem', 'public'
AS $function$
declare
  v_now    timestamp := tandem.local_now();
  v_today  date := v_now::date;
  v_date   date := tandem.to_date(payload->>'for_date');
  v_ready  time;
  v_kind   text := coalesce(payload->>'kind', '');
  v_point  text := nullif(btrim(coalesce(payload->>'point_id', '')), '');
  v_points text[] := string_to_array(replace(tandem.setting('client_pickup_points', 'eneshka'), ' ', ''), ',');
  v_from   time := tandem.setting('client_hours_from', '09:00')::time;
  v_to     time := tandem.setting('client_hours_to', '18:00')::time;
  v_cut    time := tandem.setting('client_fresh_cutoff', '12:00')::time;
  v_fready time := tandem.setting('client_fresh_ready', '18:00')::time;
  v_mins   int := tandem.setting('stock_ready_minutes', '120')::int;
  v_days   int := tandem.setting('client_max_days_ahead', '14')::int;
  v_min    numeric := tandem.setting('client_min_order', '7000')::numeric;
  v_rule   text := tandem.setting('client_prepay_rule', 'off');
  v_lines  jsonb := '[]'::jsonb;
  v_total  numeric := 0;
  v_fresh  boolean := false;
  v_stock  boolean := false;
  v_first  timestamp;
  v_qty    numeric;
  x        jsonb;
  m        record;
begin
  begin v_ready := (payload->>'ready_by')::time; exception when others then v_ready := null; end;
  if v_kind not in ('delivery', 'pickup') then return tandem.err('validation', 'Способ получения — доставка или самовывоз'); end if;
  v_point := coalesce(v_point, v_points[1]);
  if not (v_point = any(v_points) or left(v_point, 3) = 'zz_') or not exists (select 1 from tandem.points where id = v_point) then
    return tandem.err('validation', 'Эта точка заказы не выдаёт'); end if;
  if v_date is null or v_date < v_today or v_date > v_today + v_days then
    return tandem.err('validation', format('Дата заказа — с сегодняшнего дня и не дальше %s дней', v_days)); end if;
  if v_ready is null or v_ready < v_from or v_ready > v_to then
    return tandem.err('validation', format('Время готовности — с %s до %s', to_char(v_from, 'HH24:MI'), to_char(v_to, 'HH24:MI'))); end if;
  if jsonb_typeof(payload->'lines') is distinct from 'array' or jsonb_array_length(payload->'lines') = 0 then
    return tandem.err('validation', 'В заказе нет позиций'); end if;

  for x in select * from jsonb_array_elements(payload->'lines') loop
    select mm.*, (i.active and i.for_sale and not i.training) as sellable into m
      from tandem.order_menu mm join tandem.items i on i.code = mm.item_code
     where mm.item_code = x->>'item_code';
    if m.item_code is null or not m.active or m.price_checked_at is null or not m.sellable then
      return tandem.err('validation', 'Позиции нет в меню заказов: ' || coalesce(x->>'item_code', '—')); end if;
    if m.shop_only and coalesce(payload->>'shop', '') <> 'true' then   /* 0082: только магазин - не для бота */
      return tandem.err('validation', 'Позиции нет в меню заказов: ' || coalesce(x->>'item_code', '-')); end if;
    if m.stop_until is not null and m.stop_until >= v_date then
      return tandem.err('stopped', format('«%s» на %s нет', m.title_ru, to_char(v_date, 'DD.MM'))); end if;
    v_qty := round(tandem.to_num(x->>'qty'), 3);   -- как хранится (numeric(10,3)): сумма считается от того же числа
    if v_qty is null or v_qty <= 0 then return tandem.err('validation', format('Количество «%s» — число больше нуля', m.title_ru)); end if;
    if m.unit_label <> 'кг' and v_qty <> trunc(v_qty) then return tandem.err('validation', format('«%s» — только целым числом', m.title_ru)); end if;
    if v_qty < m.min_qty then
      return tandem.err('validation', format('Минимум «%s» — %s %s', m.title_ru, replace(trim_scale(m.min_qty)::text, '.', ','), m.unit_label)); end if;
    if abs(round((v_qty - m.min_qty) / m.step) * m.step - (v_qty - m.min_qty)) > 0.0005 then
      return tandem.err('validation', format('«%s» — шагом %s %s от %s', m.title_ru, replace(trim_scale(m.step)::text, '.', ','), m.unit_label, replace(trim_scale(m.min_qty)::text, '.', ','))); end if;
    if exists (select 1 from jsonb_array_elements(v_lines) l where l->>'item_code' = m.item_code) then
      return tandem.err('validation', format('«%s» указан дважды', m.title_ru)); end if;
    v_fresh := v_fresh or m.ready_kind = 'fresh';
    v_stock := v_stock or m.ready_kind = 'stock';
    v_lines := v_lines || jsonb_build_array(jsonb_build_object('item_code', m.item_code, 'title', m.title_ru, 'title_kz', m.title_kz,
      'unit', m.unit_label, 'qty', v_qty, 'price', m.price, 'sum', round(v_qty * m.price, 2), 'ready_kind', m.ready_kind));
    v_total := v_total + round(v_qty * m.price, 2);
  end loop;

  if v_date = v_today then
    if v_fresh and (v_now::time >= v_cut or v_ready < v_fready) then
      return tandem.err('slot', format('Свежие пироги на сегодня — заказ до %s, готовность к %s. Позже — на завтра',
                                       to_char(v_cut, 'HH24:MI'), to_char(v_fready, 'HH24:MI'))); end if;
    v_first := greatest(v_now, v_today + v_from) + make_interval(mins => v_mins);
    if v_stock and v_first > v_today + v_to then
      return tandem.err('slot', 'Сегодня уже не успеем — выберите завтра'); end if;
    if v_stock and v_today + v_ready < v_first then
      return tandem.err('slot', format('Сегодня — не раньше %s', to_char(v_first, 'HH24:MI'))); end if;
  end if;

  if v_kind = 'delivery' then
    if nullif(btrim(coalesce(payload->>'address', '')), '') is null then return tandem.err('validation', 'Для доставки нужен адрес'); end if;
    if v_total < v_min then
      return tandem.err('min_order', format('Доставка — от %s ₸, в заказе %s ₸. Можно забрать самому', trim_scale(v_min), trim_scale(v_total))); end if;
  end if;

  return jsonb_build_object('ok', true, 'quote', jsonb_build_object(
    'point_id', v_point, 'point_name', (select name from tandem.points where id = v_point),
    'kind', v_kind, 'for_date', v_date, 'ready_by', to_char(v_ready, 'HH24:MI'),
    'address', case when v_kind = 'delivery' then btrim(payload->>'address') end,
    'lines', v_lines, 'total', v_total, 'delivery_fee', 0,
    'prepay_suggested', (v_rule = 'fresh' and v_fresh) or (v_rule like 'from\_sum:%' and v_total >= substr(v_rule, 10)::numeric)));
end $function$
;

CREATE OR REPLACE FUNCTION tandem.corder_create(payload jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'tandem', 'public'
AS $function$
declare
  v_uid   uuid;
  v_phone text := regexp_replace(coalesce(payload->>'client_phone', ''), '\D', '', 'g');
  v_q     jsonb;
  v_day   date := tandem.local_now()::date;
  v_id    bigint;
  v_no    int;
begin
  begin v_uid := (payload->>'uid')::uuid; exception when others then v_uid := null; end;
  if v_uid is null then return tandem.err('validation', 'Нужен uid заказа'); end if;
  -- одна блокировка на создание: повтор бота с тем же uid ждёт первый вызов и получает тот же заказ, а номер дня не двоится
  perform pg_advisory_xact_lock(hashtext('tandem.client_orders:create'));
  select id into v_id from tandem.client_orders where uid = v_uid;
  if v_id is not null then return jsonb_build_object('ok', true, 'repeat', true, 'order', tandem.corder_json(v_id)); end if;
  if length(v_phone) < 10 or length(v_phone) > 15 then return tandem.err('validation', 'Нужен телефон клиента'); end if;
  v_q := tandem.corder_check(payload - 'shop');   /* 0082 */
  if not coalesce((v_q->>'ok')::boolean, false) then return v_q; end if;
  v_q := v_q->'quote';
  select coalesce(max(no), 0) + 1 into v_no from tandem.client_orders where no_date = v_day;
  insert into tandem.client_orders (uid, no, no_date, point_id, uzel_dialog_id, client_phone, client_name, lang, kind, address,
                                    comment, for_date, ready_by, total, prepay_suggested)
  values (v_uid, v_no, v_day, v_q->>'point_id', nullif(btrim(coalesce(payload->>'uzel_dialog_id', '')), ''), v_phone,
          left(nullif(btrim(coalesce(payload->>'client_name', '')), ''), 100),
          case when payload->>'lang' = 'kz' then 'kz' else 'ru' end, v_q->>'kind', left(v_q->>'address', 300),
          left(nullif(btrim(coalesce(payload->>'comment', '')), ''), 500),
          (v_q->>'for_date')::date, (v_q->>'ready_by')::time, (v_q->>'total')::numeric, (v_q->>'prepay_suggested')::boolean)
  returning id into v_id;
  insert into tandem.client_order_lines (order_id, item_code, title, unit, qty, price, sum)
    select v_id, l->>'item_code', l->>'title', l->>'unit', (l->>'qty')::numeric, (l->>'price')::numeric, (l->>'sum')::numeric
      from jsonb_array_elements(v_q->'lines') l;
  perform tandem.corder_event(v_id, null, 'new', 'bot', 'Бот', null);
  return jsonb_build_object('ok', true, 'order', tandem.corder_json(v_id));
end $function$
;

CREATE OR REPLACE FUNCTION tandem.corder_day(p_point text, p_date date, p_training boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SET search_path TO 'tandem', 'public'
AS $function$
begin
  if p_date is null then return tandem.err('validation', 'Дата - в виде ГГГГ-ММ-ДД'); end if;
  return jsonb_build_object('ok', true, 'date', p_date,
    'orders', coalesce((select jsonb_agg(tandem.corder_json(o.id) order by o.status in ('rejected', 'cancelled'), o.ready_by, o.no)
                          from tandem.client_orders o join tandem.points p on p.id = o.point_id
                         where o.for_date = p_date and coalesce(p.training, false) = p_training
                           and (p_point is null or o.point_id = p_point)), '[]'::jsonb),
    'prep', tandem.corder_prep(p_point, p_date, array['new', 'awaiting_prepay', 'paid', 'confirmed', 'cooking', 'assembled',
              'handed_to_courier', 'on_the_way', 'delivered', 'awaiting_pickup', 'issued', 'not_collected'], p_training));
end $function$
;

CREATE OR REPLACE FUNCTION tandem.corder_edit(p_id bigint, payload jsonb, p_kind text, p_by text, p_point text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'tandem', 'public'
AS $function$
declare
  o        tandem.client_orders;
  v_by     text := left(nullif(btrim(coalesce(p_by, '')), ''), 100);
  v_now    timestamp := tandem.local_now();
  v_today  date := v_now::date;
  v_from   time := tandem.setting('client_hours_from', '09:00')::time;
  v_to     time := tandem.setting('client_hours_to', '18:00')::time;
  v_cut    time := tandem.setting('client_fresh_cutoff', '12:00')::time;
  v_fready time := tandem.setting('client_fresh_ready', '18:00')::time;
  v_mins   int := tandem.setting('stock_ready_minutes', '120')::int;
  v_days   int := tandem.setting('client_max_days_ahead', '14')::int;
  v_min    numeric := tandem.setting('client_min_order', '7000')::numeric;
  v_rule   text := tandem.setting('client_prepay_rule', 'off');
  v_date   date;
  v_ready  time;
  v_kind   text;
  v_addr   text;
  v_in     jsonb;
  v_lines  jsonb := '[]'::jsonb;
  v_total  numeric := 0;
  v_fresh  boolean := false;
  v_stock  boolean := false;
  v_first  timestamp;
  v_qty    numeric;
  v_dch    boolean;
  v_tch    boolean;
  v_kch    boolean;
  v_lch    boolean := false;
  v_big    boolean;
  v_old    jsonb;
  x        jsonb;
  m        record;
  pl       tandem.client_order_lines;
  v_name   text;      /* 0081 */
  v_phone  text;
  v_who    boolean := false;
begin
  select * into o from tandem.client_orders where id = p_id for update;
  if o.id is null or (p_point is not null and o.point_id <> p_point) then return tandem.err('not_found', 'Заказ не найден'); end if;
  if v_by is null then return tandem.err('validation', 'Кто правит - имя обязательно'); end if;
  if o.status not in ('new', 'awaiting_prepay', 'paid', 'confirmed') then
    return tandem.err('validation', 'Заказ уже готовится - правка только словами с кухней'); end if;
  -- 0081: имя и телефон клиента - только у ручного заказа (у заказа бота это номер WhatsApp); пустое имя не стирает прежнее
  if payload ? 'client_name' or payload ? 'client_phone' then
    if o.channel <> 'manual' then
      return tandem.err('validation', 'Имя и телефон клиента меняются только у заказа, записанного вручную'); end if;
    v_name := coalesce(left(nullif(btrim(coalesce(payload->>'client_name', '')), ''), 100), o.client_name);
    v_phone := case when payload ? 'client_phone' then tandem.corder_phone(payload->>'client_phone') else o.client_phone end;
    if v_phone is null then return tandem.err('validation', 'Телефон клиента - 10 или 11 цифр, например 8 701 123 45 67'); end if;
    v_who := v_name is distinct from o.client_name or v_phone is distinct from o.client_phone;
  end if;

  -- что меняется: дата, время, способ получения, строки
  if nullif(btrim(coalesce(payload->>'for_date', '')), '') is null then v_date := o.for_date;
  else
    v_date := tandem.to_date(btrim(payload->>'for_date'));
    if v_date is null then return tandem.err('validation', 'Дата заказа - в виде ГГГГ-ММ-ДД'); end if;
  end if;
  if nullif(btrim(coalesce(payload->>'ready_by', '')), '') is null then v_ready := o.ready_by;
  else
    begin v_ready := (btrim(payload->>'ready_by'))::time; exception when others then v_ready := null; end;
    if v_ready is null then return tandem.err('validation', 'Время готовности - в виде ЧЧ:ММ'); end if;
  end if;
  v_kind := coalesce(nullif(btrim(coalesce(payload->>'kind', '')), ''), o.kind);
  if v_kind not in ('delivery', 'pickup') then return tandem.err('validation', 'Способ получения - доставка или самовывоз'); end if;
  v_old := (select jsonb_agg(jsonb_build_object('item_code', item_code, 'qty', qty) order by id) from tandem.client_order_lines where order_id = o.id);
  if payload ? 'lines' then
    if jsonb_typeof(payload->'lines') is distinct from 'array' or jsonb_array_length(payload->'lines') = 0 then
      return tandem.err('validation', 'В заказе нет позиций'); end if;
    v_in := payload->'lines';
    -- набор «позиция: количество» (количество - как хранится, до 0,001) против прежнего
    v_lch := (select string_agg(s, ',' order by s) from (
                select coalesce(je->>'item_code', '') || ':' || coalesce(trim_scale(round(tandem.to_num(je->>'qty'), 3))::text, '?') s
                  from jsonb_array_elements(v_in) je) a)
             is distinct from
             (select string_agg(s, ',' order by s) from (
                select l.item_code || ':' || trim_scale(l.qty)::text s from tandem.client_order_lines l where l.order_id = o.id) b);
  else
    v_in := v_old;
  end if;
  v_dch := v_date is distinct from o.for_date;
  v_tch := v_ready is distinct from o.ready_by;
  v_kch := v_kind is distinct from o.kind;
  v_big := v_dch or v_tch or v_kch or v_lch;
  -- сумма, о которой клиенту написали реквизиты или которую он уже оплатил, не меняется: только адрес и комментарий
  if v_big and o.status in ('awaiting_prepay', 'paid') and o.channel <> 'manual' then
    return tandem.err('validation', 'Заказ с предоплатой: состав, дату и время не правим - отмените и оформите заново'); end if;
  if v_big and (o.production_doc is not null or o.act_at is not null) then
    return tandem.err('validation', 'Заказ уже в акте производства - состав и время не правятся'); end if;
  -- адрес: присланный непустой или прежний; у доставки обязателен
  if v_kind = 'delivery' and payload ? 'address' and nullif(btrim(coalesce(payload->>'address', '')), '') is null then
    return tandem.err('validation', 'Для доставки нужен адрес'); end if;
  v_addr := coalesce(left(nullif(btrim(coalesce(payload->>'address', '')), ''), 300), o.address);
  if v_kind = 'delivery' and v_addr is null then return tandem.err('validation', 'Для доставки нужен адрес'); end if;

  if not v_big then
    update tandem.client_orders set address = v_addr,
           comment = coalesce(left(nullif(btrim(coalesce(payload->>'comment', '')), ''), 500), comment), updated_at = now()
     where id = o.id;
  else
    if v_dch and (v_date < v_today or v_date > v_today + v_days) then
      return tandem.err('validation', format('Дата заказа - с сегодняшнего дня и не дальше %s дней', v_days)); end if;
    if v_tch and (v_ready < v_from or v_ready > v_to) then
      return tandem.err('validation', format('Время готовности - с %s до %s', to_char(v_from, 'HH24:MI'), to_char(v_to, 'HH24:MI'))); end if;
    for x in select * from jsonb_array_elements(v_in) loop
      v_qty := round(tandem.to_num(x->>'qty'), 3);
      select * into pl from tandem.client_order_lines l where l.order_id = o.id and l.item_code = x->>'item_code' order by l.id limit 1;
      select mm.*, (i.active and i.for_sale and not i.training) as sellable into m
        from tandem.order_menu mm join tandem.items i on i.code = mm.item_code
       where mm.item_code = x->>'item_code';
      if exists (select 1 from jsonb_array_elements(v_lines) l where l->>'item_code' = x->>'item_code') then
        return tandem.err('validation', format('«%s» указан дважды', coalesce(pl.title, m.title_ru, x->>'item_code'))); end if;
      if v_qty is null or v_qty <= 0 then
        return tandem.err('validation', format('Количество «%s» - число больше нуля', coalesce(pl.title, m.title_ru, x->>'item_code'))); end if;
      -- новая позиция или больше прежнего - только из меню заказов, как у нового заказа
      if (pl.id is null or v_qty > pl.qty)
         and (m.item_code is null or not m.active or m.price_checked_at is null or not m.sellable) then
        return tandem.err('validation', 'Позиции нет в меню заказов: ' || coalesce(pl.title, x->>'item_code', '-')); end if;
      if coalesce(m.unit_label, pl.unit) <> 'кг' and v_qty <> trunc(v_qty) then
        return tandem.err('validation', format('«%s» - только целым числом', coalesce(pl.title, m.title_ru))); end if;
      if v_qty is distinct from pl.qty and m.item_code is not null then
        if v_qty < m.min_qty then
          return tandem.err('validation', format('Минимум «%s» - %s %s', m.title_ru, replace(trim_scale(m.min_qty)::text, '.', ','), m.unit_label)); end if;
        if abs(round((v_qty - m.min_qty) / m.step) * m.step - (v_qty - m.min_qty)) > 0.0005 then
          return tandem.err('validation', format('«%s» - шагом %s %s от %s', m.title_ru, replace(trim_scale(m.step)::text, '.', ','), m.unit_label,
                                                 replace(trim_scale(m.min_qty)::text, '.', ','))); end if;
      end if;
      -- стоп на дату заказа: добавить или увеличить позицию на стопе нельзя, перенести заказ на день её стопа - тоже
      if m.stop_until is not null and m.stop_until >= v_date and (pl.id is null or v_qty > pl.qty or v_dch) then
        return tandem.err('stopped', format('«%s» на %s нет', coalesce(m.title_ru, pl.title), to_char(v_date, 'DD.MM'))); end if;
      v_fresh := v_fresh or coalesce(m.ready_kind, 'stock') = 'fresh';
      v_stock := v_stock or coalesce(m.ready_kind, 'stock') = 'stock';
      -- цена: у прежней позиции - та, по которой заказ приняли; у новой - цена меню заказов
      v_lines := v_lines || jsonb_build_array(jsonb_build_object('item_code', x->>'item_code',
        'title', coalesce(pl.title, m.title_ru), 'unit', coalesce(pl.unit, m.unit_label), 'qty', v_qty,
        'price', coalesce(pl.price, m.price), 'sum', round(v_qty * coalesce(pl.price, m.price), 2)));
      v_total := v_total + round(v_qty * coalesce(pl.price, m.price), 2);
    end loop;
    -- новые дата или время на сегодня - «не раньше», как у нового заказа
    if (v_dch or v_tch) and v_date = v_today then
      if v_fresh and (v_now::time >= v_cut or v_ready < v_fready) then
        return tandem.err('slot', format('Свежие пироги на сегодня - заказ до %s, готовность к %s. Позже - на завтра',
                                         to_char(v_cut, 'HH24:MI'), to_char(v_fready, 'HH24:MI'))); end if;
      v_first := greatest(v_now, v_today + v_from) + make_interval(mins => v_mins);
      if v_stock and v_first > v_today + v_to then
        return tandem.err('slot', 'Сегодня уже не успеем - выберите завтра'); end if;
      if v_stock and v_today + v_ready < v_first then
        return tandem.err('slot', format('Сегодня - не раньше %s', to_char(v_first, 'HH24:MI'))); end if;
    end if;
    -- доставка - от суммы минимального заказа, если меняли состав или способ получения
    if v_kind = 'delivery' and (v_lch or v_kch) and v_total < v_min then
      return tandem.err('min_order', format('Доставка - от %s ₸, в заказе %s ₸. Можно забрать самому', trim_scale(v_min), trim_scale(v_total))); end if;
    update tandem.client_orders set kind = v_kind, for_date = v_date, ready_by = v_ready,
           address = case when v_kind = 'delivery' then v_addr end, total = v_total,
           prepay_suggested = (v_rule = 'fresh' and v_fresh) or (v_rule like 'from\_sum:%' and v_total >= substr(v_rule, 10)::numeric),
           comment = coalesce(left(nullif(btrim(coalesce(payload->>'comment', '')), ''), 500), comment), updated_at = now()
     where id = o.id;
    delete from tandem.client_order_lines where order_id = o.id;
    insert into tandem.client_order_lines (order_id, item_code, title, unit, qty, price, sum)
      select o.id, l->>'item_code', l->>'title', l->>'unit', (l->>'qty')::numeric, (l->>'price')::numeric, (l->>'sum')::numeric
        from jsonb_array_elements(v_lines) l;
  end if;
  if v_who then
    update tandem.client_orders set client_name = v_name, client_phone = v_phone, updated_at = now() where id = o.id;
  end if;
  -- в журнале - что было и что стало: деньги и текст бота восстанавливаются по журналу
  perform tandem.corder_event(o.id, o.status, o.status, p_kind, v_by, (select jsonb_strip_nulls(jsonb_build_object('edited', true,
    'total_from', o.total, 'total_to', n.total, 'lines_from', v_old,
    'lines_to', (select jsonb_agg(jsonb_build_object('item_code', item_code, 'qty', qty) order by id) from tandem.client_order_lines where order_id = o.id),
    'for_date_from', o.for_date, 'for_date_to', n.for_date, 'ready_by_from', to_char(o.ready_by, 'HH24:MI'), 'ready_by_to', to_char(n.ready_by, 'HH24:MI'),
    'address_from', o.address, 'address_to', n.address,
    'client_name_from', case when v_who then o.client_name end, 'client_name_to', case when v_who then n.client_name end,
    'client_phone_from', case when v_who then o.client_phone end, 'client_phone_to', case when v_who then n.client_phone end))
    from tandem.client_orders n where n.id = o.id));
  return jsonb_build_object('ok', true, 'order', tandem.corder_json(o.id));
end $function$
;

CREATE OR REPLACE FUNCTION tandem.corder_event(p_order bigint, p_from text, p_to text, p_kind text, p_by text, p_payload jsonb)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO 'tandem', 'public'
AS $function$
begin
  perform pg_advisory_xact_lock(hashtext('tandem.client_order_events'));
  insert into tandem.client_order_events (order_id, status_from, status_to, by_kind, by_name, payload)
    values (p_order, p_from, p_to, p_kind, p_by, coalesce(p_payload, '{}'::jsonb));
end $function$
;

CREATE OR REPLACE FUNCTION tandem.corder_events(p_after bigint, p_limit integer)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO 'tandem', 'public'
AS $function$
  with e as (select * from tandem.client_order_events where id > coalesce(p_after, 0) order by id limit least(greatest(coalesce(p_limit, 200), 1), 500))
  select jsonb_build_object('ok', true,
    'events', coalesce((select jsonb_agg(jsonb_build_object('id', e.id, 'at', e.at, 'status_from', e.status_from, 'status_to', e.status_to,
                  'by_kind', e.by_kind, 'by_name', e.by_name, 'payload', e.payload, 'order', tandem.corder_json(e.order_id)) order by e.id) from e), '[]'::jsonb),
    'last', coalesce((select max(id) from e), coalesce(p_after, 0)))
$function$
;

CREATE OR REPLACE FUNCTION tandem.corder_history(p_phone text)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO 'tandem', 'public'
AS $function$
  with o as (select * from tandem.client_orders where client_phone = regexp_replace(coalesce(p_phone, ''), '\D', '', 'g')
              order by created_at desc limit 20)
  select jsonb_build_object('ok', true,
    'name', (select client_name from o where client_name is not null limit 1),
    'lang', (select lang from o limit 1),
    'orders', (select count(*) from o),
    'addresses', coalesce((select jsonb_agg(a) from (select address a, max(created_at) at from o where address is not null
                             group by address order by max(created_at) desc limit 3) x), '[]'::jsonb))
$function$
;

CREATE OR REPLACE FUNCTION tandem.corder_json(p_id bigint)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO 'tandem', 'public'
AS $function$
  select jsonb_build_object('id', o.id, 'uid', o.uid, 'no', o.no, 'no_date', o.no_date, 'point_id', o.point_id,
    'point_name', p.name, 'point_mode', p.mode, 'channel', o.channel, 'uzel_dialog_id', o.uzel_dialog_id,
    'client_phone', o.client_phone, 'client_name', o.client_name, 'lang', o.lang, 'kind', o.kind, 'address', o.address,
    'comment', o.comment, 'for_date', o.for_date, 'ready_by', to_char(o.ready_by, 'HH24:MI'), 'total', o.total,
    'delivery_fee', o.delivery_fee, 'prepay_suggested', o.prepay_suggested, 'prepay_required', o.prepay_required,
    'pay_kind', o.pay_kind, 'courier', o.courier, 'status', o.status, 'status_name', tandem.corder_status_name(o.status),
    'reason', o.reason, 'check_uid', o.check_uid, 'created_at', o.created_at, 'confirmed_by', o.confirmed_by,
    'confirmed_at', o.confirmed_at,
    'in_act', (o.production_doc is not null or o.act_at is not null),
    'lines', coalesce((select jsonb_agg(jsonb_build_object('item_code', l.item_code, 'title', l.title, 'unit', l.unit,
                         'qty', l.qty, 'price', l.price, 'sum', l.sum) order by l.id)
                       from tandem.client_order_lines l where l.order_id = o.id), '[]'::jsonb),
    'last_by', (select e.by_name from tandem.client_order_events e where e.order_id = o.id order by e.id desc limit 1))
  from tandem.client_orders o join tandem.points p on p.id = o.point_id where o.id = p_id
$function$
;

CREATE OR REPLACE FUNCTION tandem.corder_kitchen()
 RETURNS text[]
 LANGUAGE sql
 IMMUTABLE
AS $function$
  select array['confirmed', 'paid', 'cooking', 'assembled', 'handed_to_courier', 'on_the_way', 'delivered',
               'awaiting_pickup', 'issued', 'not_collected']
$function$
;

CREATE OR REPLACE FUNCTION tandem.corder_list(p_point text, p_from date, p_to date)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO 'tandem', 'public'
AS $function$
  select jsonb_build_object('ok', true, 'orders', coalesce(jsonb_agg(tandem.corder_json(o.id)
           order by (o.status = 'new') desc, o.for_date, o.ready_by, o.no), '[]'::jsonb))
    from tandem.client_orders o
   where (p_point is null or o.point_id = p_point)
     and (o.for_date between p_from and p_to
          or o.status <> all(array['delivered', 'issued', 'rejected', 'cancelled', 'not_collected']))   -- 0066: незакрытый - на любую дату
$function$
;

CREATE OR REPLACE FUNCTION tandem.corder_make_docs(p_for_date date, p_user tandem.users, p_store uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'tandem', 'public'
AS $function$
declare
  v_tr     boolean := coalesce(p_user.training, false);
  v_store  uuid := coalesce(p_store, nullif((select value from tandem.settings
                                              where key = case when coalesce(p_user.training, false) then 'training_orders_store_id' else 'orders_store_id' end), '')::uuid);
  pt       record;
  v_lines  jsonb;
  v_bake   jsonb;
  v_r      jsonb;
  v_act    uuid;
  v_move   uuid;
  v_key    text;
  v_made   int := 0;
  v_skip   text := '';
  v_n      int;
  v_orphan uuid;
begin
  if p_for_date is null then return tandem.err('validation', 'Нужна дата'); end if;
  if p_store is not null and not exists (select 1 from tandem.stores where id = p_store and active) then
    return tandem.err('validation', 'Склад кухни не найден или выключен'); end if;
  if v_store is null or not exists (select 1 from tandem.stores where id = v_store and active) then
    return tandem.err('validation', 'Не выбран склад кухни, на которой пекут заказы - его выбирают в настройках плана выпечки'); end if;
  perform pg_advisory_xact_lock(hashtext('tandem.orders:' || p_for_date::text));
  -- документы плана датируются днём плана: окно дат doc_save на время вызова открыто (как в orders_make_docs)
  perform set_config('tandem.orders_docs', '1', true);

  -- черновик акта без своего перемещения (перемещение удалили) - заказ снова ждёт, акт создастся заново вместе с ним
  for v_orphan in select a.id from tandem.documents a
                   where a.source_kind = 'orders' and a.status = 'draft' and a.doc_type = 'production'
                     and left(a.source_id, length(p_for_date::text || '/clients-')) = p_for_date::text || '/clients-'
                     and a.source_id like '%/act'
                     and not exists (select 1 from tandem.documents t where t.source_kind = 'orders' and t.source_id = regexp_replace(a.source_id, '/act$', '')) loop
    v_r := tandem.office_stock('doc_delete', jsonb_build_object('id', v_orphan), p_user);
    if not coalesce((v_r->>'ok')::boolean, false) then
      raise exception using errcode = 'P0001', message = 'Не удалён лишний черновик акта по заказам: ' || coalesce(v_r->>'message', v_r->>'error', 'ошибка'); end if;
  end loop;

  for pt in select o.point_id, p.name, p.default_store_id, array_agg(o.id) ids
              from tandem.client_orders o join tandem.points p on p.id = o.point_id
             where o.for_date = p_for_date and o.status = any(tandem.corder_kitchen()) and o.production_doc is null and o.act_at is null
               and p.training = v_tr
             group by o.point_id, p.name, p.default_store_id, p.sort_order order by p.sort_order loop
    if pt.default_store_id is null then
      v_skip := v_skip || case when v_skip = '' then '' else ', ' end || pt.name; continue; end if;
    select coalesce(jsonb_agg(jsonb_build_object('item_code', x.item_code, 'qty', x.q) order by x.item_code), '[]'::jsonb) into v_lines
      from (select l.item_code, sum(l.qty) q from tandem.client_order_lines l
             where l.order_id = any(pt.ids) and tandem.active_chart(l.item_code, p_for_date) is not null
             group by l.item_code) x;
    if jsonb_array_length(v_lines) > 0 then
      -- следующий номер - за наибольшим (удалённый черновик не даёт повтора: source_id уникален); префикс без like
      select coalesce(max(substring(source_id from '-([0-9]+)(/act)?$')::int), 0) + 1 into v_n from tandem.documents
       where source_kind = 'orders' and left(source_id, length(p_for_date::text || '/clients-' || pt.point_id || '-'))
                                        = p_for_date::text || '/clients-' || pt.point_id || '-';
      v_key := p_for_date::text || '/clients-' || pt.point_id || '-' || v_n;
      -- нехватка: заказано минус свободное готовое на кухне (штучное - целыми)
      select coalesce(jsonb_agg(jsonb_build_object('item_code', x.item_code, 'qty', x.bake) order by x.item_code) filter (where x.bake > 0), '[]'::jsonb)
        into v_bake
        from (select e->>'item_code' as item_code,
                     (e->>'qty')::numeric - least((e->>'qty')::numeric,
                       case when i.unit_id in ('шт', 'порц') then floor(tandem.order_stock(v_store, e->>'item_code', null))
                            else trunc(tandem.order_stock(v_store, e->>'item_code', null), 3) end) as bake
                from jsonb_array_elements(v_lines) e join tandem.items i on i.code = e->>'item_code') x;
      v_act := null; v_move := null;
      if jsonb_array_length(v_bake) > 0 then
        v_r := tandem.office_stock('doc_save', jsonb_build_object('doc_type', 'production', 'doc_date', p_for_date, 'store_from', v_store,
                 'comment', format('Заказы клиентов «%s» на %s', pt.name, to_char(p_for_date, 'DD.MM.YYYY')), 'lines', v_bake), p_user);
        if not coalesce((v_r->>'ok')::boolean, false) then
          raise exception using errcode = 'P0001', message = 'Акт по заказам клиентов не создан: ' || coalesce(v_r->>'message', v_r->>'error', 'ошибка'); end if;
        v_act := (v_r->>'id')::uuid;
        -- точка выдачи - сама кухня: перемещения нет, акт держит заказ своим ключом
        update tandem.documents set source_kind = 'orders', source_id = v_key || case when pt.default_store_id = v_store then '' else '/act' end
         where id = v_act;
        v_made := v_made + 1;
      end if;
      if pt.default_store_id <> v_store then
        v_r := tandem.office_stock('doc_save', jsonb_build_object('doc_type', 'transfer', 'doc_date', p_for_date, 'store_from', v_store,
                 'store_to', pt.default_store_id, 'comment', format('Заказы клиентов «%s» на %s', pt.name, to_char(p_for_date, 'DD.MM.YYYY')),
                 'lines', v_lines), p_user);
        if not coalesce((v_r->>'ok')::boolean, false) then
          raise exception using errcode = 'P0001', message = 'Перемещение по заказам клиентов не создано: ' || coalesce(v_r->>'message', v_r->>'error', 'ошибка'); end if;
        v_move := (v_r->>'id')::uuid;
        update tandem.documents set source_kind = 'orders', source_id = v_key where id = v_move;
        v_made := v_made + 1;
      end if;
      -- всё нашлось на кухне, а точка выдачи - сама кухня: документов нет, заказ просто отмечен
      update tandem.client_orders o set production_doc = coalesce(v_move, v_act), act_at = case when coalesce(v_move, v_act) is null then now() end
       where o.id = any(pt.ids) and exists (select 1 from tandem.client_order_lines l
                                             where l.order_id = o.id and tandem.active_chart(l.item_code, p_for_date) is not null);
    end if;
    update tandem.client_orders o set act_at = now()
     where o.id = any(pt.ids) and not exists (select 1 from tandem.client_order_lines l
                                                where l.order_id = o.id and tandem.active_chart(l.item_code, p_for_date) is not null);
  end loop;
  perform set_config('tandem.orders_docs', '', true);
  return jsonb_build_object('ok', true, 'made', v_made, 'skipped', nullif(v_skip, ''));
end $function$
;

CREATE OR REPLACE FUNCTION tandem.corder_month(p_point text, p_month text, p_training boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SET search_path TO 'tandem', 'public'
AS $function$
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
end $function$
;

CREATE OR REPLACE FUNCTION tandem.corder_new(p_point text, payload jsonb, p_kind text, p_by text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'tandem', 'public'
AS $function$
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
  v_q := tandem.corder_check(payload || jsonb_build_object('point_id', p_point, 'shop', true));   /* 0082 */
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
end $function$
;

CREATE OR REPLACE FUNCTION tandem.corder_phone(p text)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'tandem', 'public'
AS $function$
  select case when d ~ '^8[0-9]{10}$' then '7' || substr(d, 2)
              when d ~ '^[0-9]{10}$' then '7' || d
              when d ~ '^[0-9]{11,15}$' then d end
    from (select regexp_replace(coalesce(p, ''), '\D', '', 'g') d) x
$function$
;

CREATE OR REPLACE FUNCTION tandem.corder_point(action text, p_point text, payload jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'tandem', 'public'
AS $function$
declare
  v_by    text := coalesce(left(nullif(btrim(coalesce(payload->>'seller', '')), ''), 100), 'Точка');
  v_today date := tandem.local_now()::date;
  v_id    bigint := tandem.to_num(payload->>'id')::bigint;
  -- 0066 (находка 14): меню заказов бота и стоп-лист - только точкам выдачи (client_pickup_points) и служебным
  -- zz_* (дымовой тест, как в corder_check): касса другой точки не снимает позиции у бота
  v_pickup boolean := coalesce(p_point = any(string_to_array(replace(tandem.setting('client_pickup_points', 'eneshka'), ' ', ''), ','))
                               or left(coalesce(p_point, ''), 3) = 'zz_', false);
begin
  -- 0066 (находки 11, 14): касса узнаёт, точка ли она выдачи (кнопка «Стоп-лист»), и незакрытую смену прошлых дней
  if action = 'corder_list' then
    return tandem.corder_list(p_point, v_today - 1, v_today + 14)
      || jsonb_build_object('pickup', v_pickup, 'open_shift', tandem.report_hints(p_point, v_today)->'open_shift');
  end if;
  if action = 'corder_get' then
    if not exists (select 1 from tandem.client_orders where id = v_id and point_id = p_point) then
      return tandem.err('not_found', 'Заказ не найден'); end if;
    return jsonb_build_object('ok', true, 'order', tandem.corder_json(v_id));
  end if;
  if action = 'corder_status' then return tandem.corder_set_status(v_id, payload->>'to', 'point', v_by, payload, p_point); end if;
  if action = 'corder_edit' then return tandem.corder_edit(v_id, payload - 'pin' - 'point_id' - 'seller' - 'id', 'point', v_by, p_point); end if;
  if action in ('corder_new', 'corder_month', 'corder_day') then   /* 0081 */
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
  if action in ('cmenu_point_list', 'cmenu_stop') and not v_pickup then
    return tandem.err('forbidden', 'Меню заказов и стоп-лист - только у точки выдачи заказов'); end if;
  if action = 'cmenu_point_list' then
    return jsonb_build_object('ok', true, 'rows', coalesce((select jsonb_agg(tandem.cmenu_json(m) - 'kassa_price' order by m.section, m.sort_order, m.title_ru)
                                                             from tandem.order_menu m where m.active and m.price_checked_at is not null), '[]'::jsonb));
  end if;
  if action = 'cmenu_stop' then return tandem.cmenu_stop(payload->>'item_code', payload->>'until', 'точка: ' || v_by); end if;
  return tandem.err('unknown_action', 'Неизвестное действие: ' || action);
end $function$
;

CREATE OR REPLACE FUNCTION tandem.corder_prep(p_point text, p_date date, p_statuses text[], p_training boolean)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO 'tandem', 'public'
AS $function$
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
$function$
;

CREATE OR REPLACE FUNCTION tandem.corder_set_status(p_id bigint, p_to text, p_kind text, p_by text, payload jsonb, p_point text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'tandem', 'public'
AS $function$
declare
  o        tandem.client_orders;
  t        tandem.client_order_moves;
  v_pay    text := nullif(payload->>'pay_kind', '');
  v_reason text := left(nullif(btrim(coalesce(payload->>'reason', '')), ''), 300);
  v_cour   text := left(nullif(btrim(coalesce(payload->>'courier', '')), ''), 100);
  v_by     text := left(nullif(btrim(coalesce(p_by, '')), ''), 100);
  v_chk    jsonb;
  v_check  uuid;
begin
  select * into o from tandem.client_orders where id = p_id for update;
  if o.id is null or (p_point is not null and o.point_id <> p_point) then return tandem.err('not_found', 'Заказ не найден'); end if;
  if v_by is null then return tandem.err('validation', 'Кто меняет статус — имя обязательно'); end if;
  if p_to is null or not exists (select 1 from tandem.client_order_moves where status_to = p_to) then
    return tandem.err('validation', 'Неизвестный статус: ' || coalesce(p_to, '—')); end if;
  select * into t from tandem.client_order_moves where status_from = o.status and status_to = p_to
     and (not only_manual or o.channel = 'manual');   /* 0081 */
  if t.status_to is null then
    return jsonb_build_object('ok', false, 'error', 'conflict',
      'message', format('Заказ №%s уже «%s»%s', o.no, tandem.corder_status_name(o.status),
                        coalesce(' — ' || (select e.by_name from tandem.client_order_events e where e.order_id = o.id order by e.id desc limit 1), '')),
      'order', tandem.corder_json(o.id));
  end if;
  if not (p_kind = any(t.kinds)) then return tandem.err('forbidden', 'Этот шаг здесь не делается'); end if;
  if t.only_kind is not null and t.only_kind <> o.kind then
    return tandem.err('validation', case when o.kind = 'pickup' then 'Это самовывоз — курьера нет' else 'Это доставка — «ждёт клиента» не ставится' end); end if;
  if t.need = 'reason' and v_reason is null then return tandem.err('validation', 'Укажите причину'); end if;
  if t.need = 'courier' and v_cour is null then return tandem.err('validation', 'Укажите курьера'); end if;
  if t.need = 'pay' then
    if v_pay is null or v_pay not in ('cash', 'kaspi_qr', 'transfer', 'card') then return tandem.err('validation', 'Выберите способ оплаты'); end if;
    if (select mode from tandem.points where id = o.point_id) = 'checks' then
      v_chk := tandem.check_save(o.point_id, jsonb_build_object('uid', o.uid, 'date', tandem.local_now()::date, 'seller', v_by,
                 'pay_kind', v_pay, 'lines', (select jsonb_agg(jsonb_build_object('item_code', item_code, 'qty', qty, 'price', price) order by id)
                                               from tandem.client_order_lines where order_id = o.id)));
      if not coalesce((v_chk->>'ok')::boolean, false) then
        return tandem.err('check', 'Чек не пробит: ' || coalesce(v_chk->>'error', v_chk->>'message', 'ошибка')); end if;
      v_check := o.uid;
    end if;
  end if;
  update tandem.client_orders set status = p_to, updated_at = now(),
         reason = coalesce(v_reason, reason), courier = coalesce(v_cour, courier),
         pay_kind = coalesce(v_pay, pay_kind), check_uid = coalesce(v_check, check_uid),
         prepay_required = prepay_required or p_to = 'awaiting_prepay',
         confirmed_by = case when p_to in ('confirmed', 'awaiting_prepay') then v_by else confirmed_by end,
         confirmed_at = case when p_to in ('confirmed', 'awaiting_prepay') then now() else confirmed_at end
   where id = o.id;
  perform tandem.corder_event(o.id, o.status, p_to, p_kind, v_by, jsonb_strip_nulls(jsonb_build_object('reason', v_reason, 'courier', v_cour, 'pay_kind', v_pay)));
  return jsonb_build_object('ok', true, 'order', tandem.corder_json(o.id));
end $function$
;

CREATE OR REPLACE FUNCTION tandem.corder_status_name(p text)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
AS $function$
  select case p when 'new' then 'новый' when 'awaiting_prepay' then 'ждёт предоплаты' when 'paid' then 'оплачен'
    when 'confirmed' then 'подтверждён' when 'cooking' then 'готовится' when 'assembled' then 'собран'
    when 'handed_to_courier' then 'передан курьеру' when 'on_the_way' then 'в пути' when 'delivered' then 'доставлен'
    when 'awaiting_pickup' then 'ждёт клиента' when 'issued' then 'выдан' when 'rejected' then 'отказ'
    when 'cancelled' then 'отменён' when 'not_collected' then 'не забрали' else p end
$function$
;

CREATE OR REPLACE FUNCTION tandem.cost_missing_at(p_items text[], p_dates date[])
 RETURNS TABLE(item_code text, doc_date date, missing text[])
 LANGUAGE sql
 STABLE
 SET search_path TO 'tandem', 'public'
AS $function$
  with recursive
  s as (
    select distinct x.item_code, x.doc_date from unnest(p_items, p_dates) as x(item_code, doc_date)
     where x.item_code is not null and x.doc_date is not null
  ),
  lim as (select min(s.doc_date) as d1, max(s.doc_date) as d2 from s),
  -- Всё, до чего карты позиции дотягиваются любой своей версией, действовавшей в периоде. Глубина — как
  -- у item_cost (дальше 10 уровней он не смотрит, там цикл); union отсекает повторы.
  tree (root, node, depth) as (
    select s.item_code, s.item_code, 0 from s
    union
    select t.root, cl.ingredient_code, t.depth + 1
      from tree t
      cross join lim
      join tandem.charts c on c.item_code = t.node and c.date_from <= lim.d2 and (c.date_to is null or c.date_to >= lim.d1)
      join tandem.chart_lines cl on cl.chart_id = c.id
     where t.depth < 10
  ),
  -- materialized и соединение вместо подзапроса на каждую строку: иначе планировщик пересчитывал дерево
  -- для каждой пары (на 9 тысячах пар — секунды)
  bnd as materialized (
    select distinct t.root, b.d
      from (select distinct tree.root, tree.node from tree) t
      cross join lim
      join tandem.charts c on c.item_code = t.node
      cross join lateral (values (c.date_from), (c.date_to + 1)) as b(d)
     where b.d > lim.d1 and b.d <= lim.d2
  ),
  seg as (
    select s.item_code, s.doc_date, coalesce(max(b.d), lim.d1) as seg_from
      from s cross join lim
      left join bnd b on b.root = s.item_code and b.d <= s.doc_date
     group by s.item_code, s.doc_date, lim.d1
  ),
  rep as (select seg.item_code, seg.seg_from, min(seg.doc_date) as d from seg group by seg.item_code, seg.seg_from),
  rc as (
    select rep.item_code, rep.seg_from, c.missing
      from rep cross join lateral tandem.item_cost(rep.item_code, rep.d) c
  )
  select seg.item_code, seg.doc_date, coalesce(rc.missing, '{}'::text[])
    from seg left join rc on rc.item_code = seg.item_code and rc.seg_from = seg.seg_from
$function$
;

CREATE OR REPLACE FUNCTION tandem.csv_text(p text)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
AS $function$
  select case when v ~ '^[=+@\t\r-]' then '''' || v else v end
    from (select replace(regexp_replace(coalesce(p, ''), '[\r\n]+', ' ', 'g'), ';', ',') as v) x
$function$
;

CREATE OR REPLACE FUNCTION tandem.device_add(p_dev text, p_pin text)
 RETURNS text
 LANGUAGE plpgsql
 SET search_path TO 'tandem', 'public', 'extensions'
AS $function$
declare
  v_dev    text[] := string_to_array(p_dev, '.');
  v_passes text[];
  v_id     text := v_dev[1];
begin
  if coalesce(tandem.device_pass(v_id, p_pin) = any (v_dev[2:]), false) then return null; end if;
  v_passes := tandem.device_passes(p_dev);
  if cardinality(v_passes) = 0 then v_id := encode(gen_random_bytes(8), 'hex'); end if;
  return array_to_string((array[v_id, tandem.device_pass(v_id, p_pin)] || v_passes)[1:7], '.');   -- не больше шести кодов
end $function$
;

CREATE OR REPLACE FUNCTION tandem.device_known(p_dev text, p_pin text, p_right boolean)
 RETURNS boolean
 LANGUAGE plpgsql
 SET search_path TO 'tandem', 'public'
AS $function$
declare
  v_passes text[] := tandem.device_passes(p_dev);
  v_id     text := split_part(p_dev, '.', 1);
  v_key    text := 'dev:' || v_id;
  v_hit    boolean;
begin
  if coalesce(p_pin, '') = '' or cardinality(v_passes) = 0 or tandem.pin_key_full(v_key) then return false; end if;
  v_hit := coalesce(p_right, false) and tandem.device_pass(v_id, p_pin) = any (v_passes);
  perform tandem.pin_turn(v_hit);
  if tandem.pin_key_full(v_key) then return false; end if;
  if not v_hit then
    insert into tandem.pin_failures (key) values (v_key);
  end if;
  return v_hit;
end $function$
;

CREATE OR REPLACE FUNCTION tandem.device_pass(p_id text, p_pin text)
 RETURNS text
 LANGUAGE plpgsql
 SET search_path TO 'tandem', 'public', 'extensions'
AS $function$
declare v_key text;
begin
  select value into v_key from tandem.settings where key = 'device_key';
  if v_key is null then
    insert into tandem.settings (key, value) values ('device_key', encode(gen_random_bytes(32), 'hex')) on conflict (key) do nothing;
    select value into v_key from tandem.settings where key = 'device_key';
  end if;
  return substr(encode(hmac(p_id || ':' || p_pin, v_key, 'sha256'), 'hex'), 1, 32);
end $function$
;

CREATE OR REPLACE FUNCTION tandem.device_passes(p_dev text)
 RETURNS text[]
 LANGUAGE plpgsql
 SET search_path TO 'tandem', 'public'
AS $function$
declare v_dev text[] := string_to_array(p_dev, '.');
begin
  if coalesce(cardinality(v_dev), 0) < 2 then return '{}'; end if;
  return array(
    select t.pass from unnest(v_dev[2:]) with ordinality t(pass, n)
     where t.pass in (
       select tandem.device_pass(v_dev[1], c.code)
         from (select pin from tandem.points where active
               union select value from tandem.settings where key in ('owner_pin', 'driver_pin', 'training_owner_pin')) c(code))
     order by t.n);
end $function$
;

CREATE OR REPLACE FUNCTION tandem.doc_consume_plan(p_doc uuid)
 RETURNS TABLE(line_id uuid, item_code text, qty numeric)
 LANGUAGE sql
 STABLE
 SET search_path TO 'tandem', 'public'
AS $function$
  with recursive d as (
    select id, doc_type, doc_date, store_from from tandem.documents where id = p_doc
  ), made as (
    select distinct l.item_code from d join tandem.document_lines l on l.document_id = d.id and l.line_kind = 'item'
     where d.doc_type = 'production'
  ), t (line_id, item_code, qty, depth, path, open) as (
    select l.id, cl.ingredient_code,
           cl.brutto * (case when d.doc_type = 'inventory' then l.fact_qty else l.qty end) / c.output_amount,
           1, array[l.item_code],
           cl.ingredient_code <> l.item_code
             and not exists (select 1 from made m where m.item_code = cl.ingredient_code)
             and tandem.pf_opens(d.store_from, cl.ingredient_code, d.doc_date)
      from d join tandem.document_lines l on l.document_id = d.id and l.line_kind = 'item'
      join tandem.charts c on c.id = tandem.active_chart(l.item_code, d.doc_date)
      join tandem.chart_lines cl on cl.chart_id = c.id
     where d.doc_type <> 'inventory' or l.fact_qty is not null
    union all
    select t.line_id, cl.ingredient_code, cl.brutto * t.qty / c.output_amount, t.depth + 1, t.path || t.item_code,
           t.depth + 1 < 10
             and not (cl.ingredient_code = any(t.path || t.item_code))
             and not exists (select 1 from made m where m.item_code = cl.ingredient_code)
             and tandem.pf_opens(d.store_from, cl.ingredient_code, d.doc_date)
      from t cross join d
      join tandem.charts c on c.id = tandem.active_chart(t.item_code, d.doc_date)
      join tandem.chart_lines cl on cl.chart_id = c.id
     where t.open
  )
  select t.line_id, t.item_code, sum(t.qty) from t where not t.open group by t.line_id, t.item_code
$function$
;

CREATE OR REPLACE FUNCTION tandem.doc_own_store(p_type text, p_from uuid, p_to uuid)
 RETURNS uuid
 LANGUAGE sql
 IMMUTABLE
AS $function$
  select case when p_type = 'invoice_in' then p_to else p_from end
$function$
;

CREATE OR REPLACE FUNCTION tandem.doc_post(p_doc uuid, p_user tandem.users)
 RETURNS jsonb
 LANGUAGE plpgsql
AS $function$
declare
  d record; l record; c record;
  v_cost numeric; v_sum numeric := 0; v_line_sum numeric; v_calc numeric; v_diff numeric;
  v_chart uuid; v_warn jsonb; v_lines int; v_bad text; v_qty numeric;
  v_prev jsonb; v_upd boolean; v_marked int := 0; v_rstore uuid; v_ready jsonb;
  v_blk jsonb; v_st uuid[]; v_it text[]; v_src text; v_was boolean; v_new jsonb := '[]'::jsonb;
  v_train boolean; v_keep timestamptz; v_now timestamptz; v_later int; v_plan jsonb; /* 0070 */
begin
  select * into d from tandem.documents where id = p_doc for update;
  if d.id is null then return tandem.err('not_found', 'Документ не найден'); end if;
  if d.status <> 'draft' then return tandem.err('validation', 'Документ уже проведён'); end if;
  -- Перемещение по плану заявок — только после проведённого акта производства этого дня: иначе выпечка
  -- уйдёт с кухни по нулевой или старой цене, а кухня — в минус (0040).
  if d.doc_type = 'transfer' and d.source_kind = 'orders' and exists (select 1 from tandem.documents x
       where x.source_kind = 'orders' and x.source_id = split_part(d.source_id, '/', 1) || '/production' and x.status <> 'posted') then
    return tandem.err('validation', 'Сначала проведите акт производства по плану этого дня'); end if;
  if not tandem.office_can(p_user.role, 'doc:' || d.doc_type, 'edit') then
    return tandem.err('forbidden', 'Нет права проводить документы этого типа');
  end if;
  if d.store_from is not null and not exists (select 1 from tandem.stores where id = d.store_from and active) then
    return tandem.err('validation', 'Склад-источник выключен или не найден'); end if;
  if d.store_to is not null and not exists (select 1 from tandem.stores where id = d.store_to and active) then
    return tandem.err('validation', 'Склад-получатель выключен или не найден'); end if;
  -- Замок склада (0041): инвентаризация берёт его исключительно, прочие документы — совместно. Иначе
  -- документ задним числом, прошедший проверку ниже, дописывал бы движения в момент проведения
  -- параллельной инвентаризации, и её расчётный остаток устаревал бы.
  if d.doc_type = 'inventory' then
    perform pg_advisory_xact_lock(hashtext('tandem.store:' || d.store_from::text));
  else
    perform pg_advisory_xact_lock_shared(hashtext('tandem.store:' || x.s::text))
       from (select unnest(array[d.store_from, d.store_to]) as s order by 1) x where x.s is not null;
  end if;
  -- Проведённая инвентаризация склада более поздней датой уже пересчитала остаток на свой день:
  -- документ раньше неё учёл бы тот же товар второй раз (0041, ревью п. 8). Та же дата не мешает:
  -- документ, проведённый после инвентаризации своего дня, в её расчёт не вошёл и идёт после неё
  -- (расчёт — «на конец дня» из уже проведённого, второй круг V1). Правило то же, что у продаж в sale_sync.
  -- Мешает только инвентаризация, пересчитавшая позицию, которую документ двигает на её складе (С):
  -- строки, расход акта по картам, то, что спишет продажа. Прочие позиции её расчёта не касаются.
  select array_agg(t.store_id), array_agg(t.item_code) into v_st, v_it from tandem.doc_touch_items(p_doc) t;
  -- Текст отказа — tandem.inv_block_text (S5.4): одна обычная инвентаризация — прежние слова; ввод
  -- начальных остатков — «день ввода начальных остатков» без совета отменить; мешают несколько — все.
  v_blk := tandem.inv_block(v_st, v_it, d.doc_date, p_doc, null);
  if v_blk is not null then
    return tandem.err('validation', tandem.inv_block_text(v_blk, false));
  end if;
  select count(*) into v_lines from tandem.document_lines where document_id = p_doc and line_kind = 'item';
  if v_lines = 0 then return tandem.err('validation', 'В документе нет строк'); end if;
  -- Отказы ниже называют позиции по названию в порядке строк, до трёх и «и ещё N» (S5.1): код («10»)
  -- кладовщику ничего не говорит.
  -- Продажу выключение позиции не останавливает: её продали, пока позиция была в работе (0041, ревью п. 35).
  if d.doc_type <> 'sale' then
    select tandem.item_names_text(array_agg(dl.item_code order by dl.sort_order)) into v_bad
      from tandem.document_lines dl join tandem.items i on i.code = dl.item_code
     where dl.document_id = p_doc and dl.line_kind = 'item' and not i.active;
    if v_bad is not null then return tandem.err('validation', 'В документе есть выключенные позиции: ' || v_bad); end if;
  end if;
  select tandem.item_names_text(array_agg(x.item_code order by x.o)) into v_bad
    from (select item_code, min(sort_order) as o from tandem.document_lines where document_id = p_doc and line_kind = 'item'
           group by item_code having count(*) > 1) x;
  if v_bad is not null then
    return tandem.err('validation', 'Позиция повторяется в строках документа — объедините строки: ' || v_bad); end if;

  -- Вся построчная проверка — до первой записи: иначе ошибка на второй строке
  -- оставляет движения первой (функция возвращает значение, а не откатывает транзакцию).
  if d.doc_type <> 'inventory' then
    select tandem.item_names_text(array_agg(dl.item_code order by dl.sort_order)) into v_bad from tandem.document_lines dl
      where dl.document_id = p_doc and dl.line_kind = 'item' and dl.qty <= 0;
    if v_bad is not null then return tandem.err('validation', 'Количество должно быть больше нуля: ' || v_bad); end if;
  end if;
  if d.doc_type in ('invoice_in', 'invoice_out') then   /* 0071 */
    select tandem.item_names_text(array_agg(dl.item_code order by dl.sort_order)) into v_bad from tandem.document_lines dl
      where dl.document_id = p_doc and dl.line_kind = 'item' and (dl.price is null or dl.price < 0);
    if v_bad is not null then return tandem.err('validation', 'Укажите цену: ' || v_bad); end if;
  elsif d.doc_type = 'inventory' then
    select tandem.item_names_text(array_agg(dl.item_code order by dl.sort_order)) into v_bad from tandem.document_lines dl
      where dl.document_id = p_doc and dl.line_kind = 'item' and (dl.fact_qty is null or dl.fact_qty < 0);
    if v_bad is not null then return tandem.err('validation', 'Укажите факт: ' || v_bad); end if;
  elsif d.doc_type = 'production' then
    -- проверки акта — тоже до записи (и до строк «готовым» ниже); сначала тип, потом карты — как раньше
    select tandem.item_names_text(array_agg(dl.item_code order by dl.sort_order)) into v_bad
      from tandem.document_lines dl join tandem.items i on i.code = dl.item_code
     where dl.document_id = p_doc and dl.line_kind = 'item' and i.item_type not in ('dish','prepared');
    if v_bad is not null then return tandem.err('validation', 'Выпускать можно только блюда и полуфабрикаты: ' || v_bad); end if;
    select tandem.item_names_text(array_agg(dl.item_code order by dl.sort_order)) into v_bad
      from tandem.document_lines dl
     where dl.document_id = p_doc and dl.line_kind = 'item' and tandem.active_chart(dl.item_code, d.doc_date) is null;
    if v_bad is not null then
      return tandem.err('validation', 'Нет действующей техкарты на дату документа: ' || v_bad);
    end if;
  end if;

  -- 0074: у пересорта в каждой строке - что отдали на самом деле (note): существующая позиция, не та же самая.
  if d.doc_type = 'resort' then   /* 0074 */
    select tandem.item_names_text(array_agg(dl.item_code order by dl.sort_order)) into v_bad from tandem.document_lines dl
     where dl.document_id = p_doc and dl.line_kind = 'item'
       and (dl.note is null or dl.note = dl.item_code or not exists (select 1 from tandem.items i where i.code = dl.note));
    if v_bad is not null then return tandem.err('validation', 'Укажите, что отдали на самом деле: ' || v_bad); end if;
  end if;
  -- Место документа в порядке проведения его дня (S5.3): время первого проведения, отмена его не
  -- сбрасывает — исправленный и перепроведённый приход остаётся там, где был. Исключения встают на время
  -- нового проведения: инвентаризация — её расчёт всё проведённое к этому моменту, иначе её «остаток
  -- после» разошёлся бы с фактом; продажа дня — её пересобирают с каждым чеком, и она итог дня на момент
  -- последней пересборки, а не документ первого чека (как было до сборки); документ, который перепроводят
  -- после инвентаризации того же дня, пересчитавшей его позиции, — в её расчёт он не вошёл.
  v_keep := case when d.doc_type in ('inventory', 'sale') or d.first_posted_at is null then null
                 when tandem.inv_block(v_st, v_it, d.doc_date, p_doc, d.first_posted_at) is not null then null
                 else d.first_posted_at end;

  -- «Готовым со склада» по документам плана заявок (второй круг V4): строку ставит ПРОВЕДЕНИЕ, а не
  -- создание черновика — удалённый или исправленный черновик больше не оставляет склад «готовым».
  -- Перемещение по плану — склад-получатель и его позиции с картой; акт по плану — склад кухни, если он
  -- склад по умолчанию активной точки (Енешка продаёт прямо с кухни). Ручные строки не трогаются.
  -- Стоит до первой записи движений: пересобираемые продажи берут замки отчёт → документ → остатки, как
  -- sale_sync и сохранение отчёта точки; после движений этого документа (замки остатков уже наши) порядок
  -- был бы встречным (второй круг V11). Затронутые продажи помечаются все, пересобираются первые 5.
  -- ВНИМАНИЕ: после этого блока — только записи; новые проверки ставить выше.
  -- Ручные документы (B, сборка 21) — так же, источник 'auto': перемещение блюда/полуфабриката с картой
  -- на склад по умолчанию активной точки и акт на таком складе. Иначе выпечку, перемещённую на точку
  -- вручную, продажа точки не списывала, а списывала её сырьё второй раз. ready_new — позиции, которые
  -- этот документ сделал «готовыми» впервые (строки до него не было).
  if d.doc_type in ('transfer', 'production') then
    v_src := case when d.source_kind = 'orders' then 'orders' else 'auto' end;
    -- 0070: «готовым» - на любом складе, куда пришло перемещение или где проведён акт, а не только на складе
    -- точки: полуфабрикат, полученный готовым, при раскладке до сырья расходуется сам.
    v_rstore := case when d.doc_type = 'transfer' then d.store_to else d.store_from end;
    if v_rstore is not null then
      for l in select distinct dl.item_code, i.name from tandem.document_lines dl join tandem.items i on i.code = dl.item_code
                where dl.document_id = p_doc and dl.line_kind = 'item'
                  and (v_src = 'orders' or i.item_type in ('dish', 'prepared'))
                  and tandem.active_chart(dl.item_code, d.doc_date) is not null order by dl.item_code loop
        v_was := exists (select 1 from tandem.store_ready where store_id = v_rstore and item_code = l.item_code);
        v_marked := v_marked + tandem.store_ready_set(v_rstore, l.item_code, d.doc_date, v_src);
        if not v_was and exists (select 1 from tandem.store_ready where store_id = v_rstore and item_code = l.item_code) then
          v_new := v_new || jsonb_build_object('store_id', v_rstore, 'store_name', (select name from tandem.stores where id = v_rstore),
                                               'item_code', l.item_code, 'item_name', l.name, 'date_from', d.doc_date);
        end if;
      end loop;
      if v_marked > 0 then v_ready := tandem.store_ready_resync_next(v_rstore, null); end if;
    end if;
  end if;

  -- I4: пишущие циклы идут по item_code, а не по sort_order. Порядок строк в документе
  -- задаёт человек, и два документа с одними позициями в разном порядке брали локи
  -- встречно. По item_code порядок блокировок одинаков у всех документов.
  if d.doc_type = 'invoice_in' then
    -- ВНИМАНИЕ: ниже уже идут записи; любая новая проверка должна стоять выше, в блоке предпроверок, иначе return err оставит частично проведённый документ
    -- Приход на учебный склад (T1) учётную цену не меняет и prev_cost не пишет: техкарты настоящих блюд
    -- не дорожают от учебных накладных. Остатки и средняя склада — как у любого склада.
    v_train := coalesce((select s.training from tandem.stores s where s.id = d.store_to), false);
    for l in select * from tandem.document_lines where document_id = p_doc and line_kind = 'item' order by item_code loop
      perform tandem.apply_move(p_doc, l.id, d.store_to, l.item_code, l.qty, l.price, d.doc_date);
      v_line_sum := round(l.qty * l.price, 2);
      -- Учётная цена — последняя известная закупка: накладная задним числом и бонусная строка с нулевой
      -- ценой её не перезаписывают (0041, ревью п. 41, 67). Прежняя цена запоминается в строке, если
      -- накладная её меняет: отмена единственной закупки вернёт её (второй круг V9).
      v_prev := null; v_upd := false;
      if l.price > 0 and not v_train then
        select jsonb_build_object('cost_price', cost_price, 'cost_date', cost_date, 'cost_source', cost_source),
               d.doc_date >= coalesce(cost_date, '-infinity'::date)
               and (cost_price is distinct from l.price or cost_date is distinct from d.doc_date
                    or cost_source is distinct from 'document')
          into v_prev, v_upd
          from tandem.items where code = l.item_code for update;
      end if;
      if v_upd then
        update tandem.items set cost_price = l.price, cost_date = d.doc_date, cost_source = 'document'
         where code = l.item_code;
      else
        v_prev := null;
      end if;
      update tandem.document_lines set sum = v_line_sum, prev_cost = v_prev where id = l.id;
      v_sum := v_sum + v_line_sum;
    end loop;

  elsif d.doc_type = 'transfer' then
    -- ВНИМАНИЕ: ниже уже идут записи; любая новая проверка должна стоять выше, в блоке предпроверок, иначе return err оставит частично проведённый документ
    for l in select * from tandem.document_lines where document_id = p_doc and line_kind = 'item' order by item_code loop
      v_cost := tandem.store_avg(d.store_from, l.item_code);
      -- Склады блокируются по возрастанию store_id: встречные перемещения не встают во взаимную блокировку.
      if d.store_from < d.store_to then
        perform tandem.apply_move(p_doc, l.id, d.store_from, l.item_code, -l.qty, v_cost, d.doc_date);
        perform tandem.apply_move(p_doc, l.id, d.store_to,   l.item_code,  l.qty, v_cost, d.doc_date);
      else
        perform tandem.apply_move(p_doc, l.id, d.store_to,   l.item_code,  l.qty, v_cost, d.doc_date);
        perform tandem.apply_move(p_doc, l.id, d.store_from, l.item_code, -l.qty, v_cost, d.doc_date);
      end if;
      v_line_sum := round(l.qty * v_cost, 2);
      update tandem.document_lines set price = v_cost, sum = v_line_sum where id = l.id;
      v_sum := v_sum + v_line_sum;
    end loop;

  elsif d.doc_type = 'resort' then
    -- 0074: пересорт. Что пробили по ошибке, возвращается на склад (строки back), что отдали на самом деле, - списывается
    -- (строки consume), по правилам продажи (tandem.item_consume). Цена - средняя склада; сумма - разница себестоимостей.
    -- ВНИМАНИЕ: ниже уже идут записи; любая новая проверка должна стоять выше, в блоке предпроверок, иначе return err оставит частично проведённый документ
    delete from tandem.document_lines where document_id = p_doc and line_kind in ('consume', 'back');
    insert into tandem.document_lines (document_id, line_kind, item_code, qty, unit_id, price, sum, note, sort_order)
      select p_doc, 'back', x.item_code, round(x.qty, 4), i.unit_id, pc.cost, round(round(x.qty, 4) * pc.cost, 2), rl.item_code, 1000 + rl.sort_order
        from tandem.document_lines rl
        cross join lateral tandem.item_consume(d.store_from, rl.item_code, rl.qty, d.doc_date) x
        join tandem.items i on i.code = x.item_code
        cross join lateral (select tandem.store_avg(d.store_from, x.item_code) as cost offset 0) pc
       where rl.document_id = p_doc and rl.line_kind = 'item';
    insert into tandem.document_lines (document_id, line_kind, item_code, qty, unit_id, price, sum, note, sort_order)
      select p_doc, 'consume', x.item_code, round(x.qty, 4), i.unit_id, pc.cost, round(round(x.qty, 4) * pc.cost, 2), rl.item_code, 2000 + rl.sort_order
        from tandem.document_lines rl
        cross join lateral tandem.item_consume(d.store_from, rl.note, rl.qty, d.doc_date) x
        join tandem.items i on i.code = x.item_code
        cross join lateral (select tandem.store_avg(d.store_from, x.item_code) as cost offset 0) pc
       where rl.document_id = p_doc and rl.line_kind = 'item';
    for c in select cl.item_code, case when cl.line_kind = 'back' then cl.qty else -cl.qty end as qty, cl.price, il.id as line_id
               from tandem.document_lines cl
               join tandem.document_lines il on il.document_id = p_doc and il.line_kind = 'item' and il.item_code = cl.note
              where cl.document_id = p_doc and cl.line_kind in ('consume', 'back')
              order by cl.item_code, il.item_code, cl.line_kind loop
      perform tandem.apply_move(p_doc, c.line_id, d.store_from, c.item_code, c.qty, c.price, d.doc_date);
    end loop;
    select coalesce(sum(case when line_kind = 'consume' then sum else -sum end), 0) into v_sum
      from tandem.document_lines where document_id = p_doc and line_kind in ('consume', 'back');

  elsif d.doc_type = 'invoice_out' then
    -- 0071: расходная накладная стороннему покупателю. Цена строки - цена продажи, сумма строки и документа - выручка.
    -- Со склада - как продажа (0070): блюдо или полуфабрикат, которого склад не получает готовым, - сырьём по техкарте
    -- до конца, прочее - само; строки расхода хранят себестоимость. Расход считается один раз на документ.
    -- ВНИМАНИЕ: ниже уже идут записи; любая новая проверка должна стоять выше, в блоке предпроверок, иначе return err оставит частично проведённый документ
    delete from tandem.document_lines where document_id = p_doc and line_kind = 'consume';
    insert into tandem.document_lines (document_id, line_kind, item_code, qty, unit_id, price, sum, note, sort_order)
      select p_doc, 'consume', pl.item_code, round(pl.qty, 4), i.unit_id, pc.cost,
             round(round(pl.qty, 4) * pc.cost, 2), il.item_code, 1000 + il.sort_order
        from tandem.doc_consume_plan(p_doc) pl
        join tandem.document_lines il on il.id = pl.line_id
        join tandem.items i on i.code = pl.item_code
        cross join lateral (select tandem.store_avg(d.store_from, pl.item_code) as cost offset 0) pc
       where tandem.pf_opens(d.store_from, il.item_code, d.doc_date);
    for l in select * from tandem.document_lines where document_id = p_doc and line_kind = 'item' order by item_code loop
      if not tandem.pf_opens(d.store_from, l.item_code, d.doc_date) then
        insert into tandem.document_lines (document_id, line_kind, item_code, qty, unit_id, price, sum, note, sort_order)
          select p_doc, 'consume', l.item_code, round(l.qty, 4), i.unit_id, pc.cost,
                 round(round(l.qty, 4) * pc.cost, 2), l.item_code, 1000 + l.sort_order
            from tandem.items i
            cross join lateral (select tandem.store_avg(d.store_from, l.item_code) as cost offset 0) pc
           where i.code = l.item_code;
      end if;
      v_line_sum := round(l.qty * coalesce(l.price, 0), 2);
      update tandem.document_lines set sum = v_line_sum where id = l.id;
      v_sum := v_sum + v_line_sum;
    end loop;
    for c in select cl.item_code, cl.qty, cl.price, il.id as line_id
               from tandem.document_lines cl
               join tandem.document_lines il on il.document_id = p_doc and il.line_kind = 'item' and il.item_code = cl.note
              where cl.document_id = p_doc and cl.line_kind = 'consume'
              order by cl.item_code, il.item_code loop
      perform tandem.apply_move(p_doc, c.line_id, d.store_from, c.item_code, -c.qty, c.price, d.doc_date);
    end loop;

  elsif d.doc_type = 'writeoff' then
    -- ВНИМАНИЕ: ниже уже идут записи; любая новая проверка должна стоять выше, в блоке предпроверок, иначе return err оставит частично проведённый документ
    -- 0070: блюдо или полуфабрикат, которого склад не получает готовым (tandem.pf_opens), списывается сырьём по
    -- техкарте до конца, как продажа: испорченный компот на кухне - это сахар и сухофрукты, а не «компот» в минус.
    -- Прочее - само, по средней склада, как раньше. Расход считается один раз на документ (v_plan).
    delete from tandem.document_lines where document_id = p_doc and line_kind = 'consume';
    v_plan := (select coalesce(jsonb_agg(jsonb_build_object('ln', p.line_id, 'ic', p.item_code, 'qt', p.qty)), '[]'::jsonb)
                 from tandem.doc_consume_plan(p_doc) p);
    for l in select * from tandem.document_lines where document_id = p_doc and line_kind = 'item' order by item_code loop
      if tandem.pf_opens(d.store_from, l.item_code, d.doc_date) then
        insert into tandem.document_lines (document_id, line_kind, item_code, qty, unit_id, price, sum, note, sort_order)
          select p_doc, 'consume', x.ic, round(x.qt, 4), i.unit_id, pc.cost, round(round(x.qt, 4) * pc.cost, 2), l.item_code, 1000 + l.sort_order
            from jsonb_to_recordset(v_plan) x(ln uuid, ic text, qt numeric)
            join tandem.items i on i.code = x.ic
            cross join lateral (select tandem.store_avg(d.store_from, x.ic) as cost offset 0) pc
           where x.ln = l.id;
        select coalesce(sum(cl.sum), 0) into v_line_sum from tandem.document_lines cl
         where cl.document_id = p_doc and cl.line_kind = 'consume' and cl.note = l.item_code;
        update tandem.document_lines set price = case when l.qty > 0 then round(v_line_sum / l.qty, 4) else 0 end,
               sum = v_line_sum where id = l.id;
      else
        v_cost := tandem.store_avg(d.store_from, l.item_code);
        v_line_sum := round(l.qty * v_cost, 2);
        update tandem.document_lines set price = v_cost, sum = v_line_sum where id = l.id;
      end if;
      v_sum := v_sum + v_line_sum;
    end loop;
    -- Движения - одним проходом по коду позиции (замки остатков в одном порядке у всех документов, 0023):
    -- строка, списанная как есть, - своим количеством, разложенная - строками расхода.
    for c in
      select x.item_code, x.qty, x.price, x.line_id from (
        select dl.item_code, dl.qty, dl.price, dl.id as line_id from tandem.document_lines dl
         where dl.document_id = p_doc and dl.line_kind = 'item'
           and not exists (select 1 from tandem.document_lines cl where cl.document_id = p_doc and cl.line_kind = 'consume'
                            and cl.note = dl.item_code)
        union all
        select cl.item_code, cl.qty, cl.price, il.id from tandem.document_lines cl
          join tandem.document_lines il on il.document_id = p_doc and il.line_kind = 'item' and il.item_code = cl.note
         where cl.document_id = p_doc and cl.line_kind = 'consume') x
      order by x.item_code, x.line_id
    loop
      perform tandem.apply_move(p_doc, c.line_id, d.store_from, c.item_code, -c.qty, c.price, d.doc_date);
    end loop;

  elsif d.doc_type = 'production' then
    -- проверки типа и карт — в блоке предпроверок выше
    -- ВНИМАНИЕ: ниже уже идут записи; любая новая проверка должна стоять выше, в блоке предпроверок, иначе return err оставит частично проведённый документ
    delete from tandem.document_lines where document_id = p_doc and line_kind = 'consume';
    -- 0070: расход - до сырья (tandem.doc_consume_plan): полуфабрикат, который склад не получает готовым и который этот
    -- акт не выпускает, раскладывается по своей карте. Расход считается один раз на документ (v_plan).
    v_plan := (select coalesce(jsonb_agg(jsonb_build_object('ln', p.line_id, 'ic', p.item_code, 'qt', p.qty)), '[]'::jsonb)
                 from tandem.doc_consume_plan(p_doc) p);
    -- Пары акта (выпуск и расход) заводятся и берутся под лок заранее, одним запросом в порядке
    -- item_code: строки ниже считаются в порядке зависимостей, а не по коду, и без общего лока два
    -- акта брали бы локи встречно (0041, ревью п. 32). do update блокирует и уже существующие строки.
    insert into tandem.stock_balances (store_id, item_code)
      select d.store_from, x.item_code
        from (select dl.item_code from tandem.document_lines dl where dl.document_id = p_doc and dl.line_kind = 'item'
              union select pl.ic from jsonb_to_recordset(v_plan) pl(ic text)) x
       order by x.item_code
      on conflict (store_id, item_code) do update set updated_at = now();
    -- Полуфабрикат, который расходуют другие строки этого же акта, выпускается раньше них: иначе блюдо
    -- списывало бы его до выпуска, по старой или нулевой цене, и итог зависел от случайного порядка кодов
    -- (ревью п. 32). Глубина строки — самая длинная цепочка «ингредиент → продукт» внутри акта
    -- (ограничена 10 на случай цикла в картах); глубже — раньше.
    for l in
      with recursive acts as (
        select dl.item_code from tandem.document_lines dl where dl.document_id = p_doc and dl.line_kind = 'item'
      ), pl as (
        select x.ln as line_id, x.ic as item_code from jsonb_to_recordset(v_plan) x(ln uuid, ic text)
      ), e as (
        select pl.item_code as ing, dl.item_code as prod
          from pl join tandem.document_lines dl on dl.id = pl.line_id
         where pl.item_code in (select item_code from acts)
      ), w (item_code, depth) as (
        select item_code, 0 from acts
        union all
        select e.ing, w.depth + 1 from w join e on e.prod = w.item_code where w.depth < 10
      )
      select dl.* from tandem.document_lines dl
        join (select item_code, max(depth) as depth from w group by item_code) t on t.item_code = dl.item_code
       where dl.document_id = p_doc and dl.line_kind = 'item'
       order by t.depth desc, dl.item_code
    loop
      v_line_sum := 0;
      for c in select x.ic as item_code, x.qt as qty from jsonb_to_recordset(v_plan) x(ln uuid, ic text, qt numeric)
                where x.ln = l.id order by x.ic loop
        -- Округляем расход один раз: и в строку, и в движение, и в сумму идёт одно и то же число.
        v_qty := round(c.qty, 4);
        v_cost := tandem.store_avg(d.store_from, c.item_code);
        insert into tandem.document_lines (document_id, line_kind, item_code, qty, unit_id, price, sum, note, sort_order)
          select p_doc, 'consume', c.item_code, v_qty, i.unit_id, v_cost, round(v_qty * v_cost, 2), l.item_code, 1000 + l.sort_order
          from tandem.items i where i.code = c.item_code;
        perform tandem.apply_move(p_doc, l.id, d.store_from, c.item_code, -v_qty, v_cost, d.doc_date);
        v_line_sum := v_line_sum + round(v_qty * v_cost, 2);
      end loop;
      v_cost := case when l.qty > 0 then round(v_line_sum / l.qty, 4) else 0 end;
      perform tandem.apply_move(p_doc, l.id, d.store_from, l.item_code, l.qty, v_cost, d.doc_date);
      update tandem.document_lines set price = v_cost, sum = v_line_sum where id = l.id;
      v_sum := v_sum + v_line_sum;
    end loop;

  elsif d.doc_type = 'sale' then
    -- Продажа (подпроект 4): у позиции есть действующая на дату карта — списываются её ингредиенты (0070: до сырья,
    -- tandem.doc_consume_plan; то, что склад получает готовым, — само), карты нет — сама позиция. Строка позиции
    -- хранит цену продажи и выручку; сумма документа — себестоимость проданного.
    -- Сначала строки расхода по всем позициям, затем движения одним проходом по item_code:
    -- блокировки остатков берутся в одном порядке у всех документов (0023, ревью п. 3).
    -- Цена расхода берётся до движений: средняя склада от расхода не меняется. Цена считается
    -- один раз на строку (offset 0 не даёт планировщику повторить вызов): store_avg без средней
    -- обходит техкарту.
    -- ВНИМАНИЕ: ниже уже идут записи; любая новая проверка должна стоять выше, в блоке предпроверок, иначе return err оставит частично проведённый документ
    delete from tandem.document_lines where document_id = p_doc and line_kind = 'consume';
    -- 0070: расход по картам - одной вставкой для всех позиций с картой, которые склад не получает готовыми (расчёт до
    -- сырья один раз на документ, а не на каждую строку: продажа кассы пересобирается с каждым чеком).
    insert into tandem.document_lines (document_id, line_kind, item_code, qty, unit_id, price, sum, note, sort_order)
      select p_doc, 'consume', pl.item_code, round(pl.qty, 4), i.unit_id, pc.cost,
             round(round(pl.qty, 4) * pc.cost, 2), il.item_code, 1000 + il.sort_order
        from tandem.doc_consume_plan(p_doc) pl
        join tandem.document_lines il on il.id = pl.line_id
        join tandem.items i on i.code = pl.item_code
        cross join lateral (select tandem.store_avg(d.store_from, pl.item_code) as cost offset 0) pc
       where tandem.active_chart(il.item_code, d.doc_date) is not null
         and not tandem.ready_at(d.store_from, il.item_code, d.doc_date);
    for l in select * from tandem.document_lines where document_id = p_doc and line_kind = 'item' order by item_code loop
      -- Готовой продаётся позиция, которую этот склад с даты продажи получает готовой (store_ready, 0041,
      -- ревью п. 2 и 38): её сырьё списал акт производства. Решает склад и дата, а не признак позиции.
      if tandem.active_chart(l.item_code, d.doc_date) is null or tandem.ready_at(d.store_from, l.item_code, d.doc_date) then
        insert into tandem.document_lines (document_id, line_kind, item_code, qty, unit_id, price, sum, note, sort_order)
          select p_doc, 'consume', l.item_code, round(l.qty, 4), i.unit_id, pc.cost,
                 round(round(l.qty, 4) * pc.cost, 2), l.item_code, 1000 + l.sort_order
            from tandem.items i
            cross join lateral (select tandem.store_avg(d.store_from, l.item_code) as cost offset 0) pc
           where i.code = l.item_code;
      end if;
      update tandem.document_lines set sum = round(l.qty * coalesce(l.price, 0), 2) where id = l.id;
    end loop;
    for c in select cl.item_code, cl.qty, cl.price, il.id as line_id
               from tandem.document_lines cl
               join tandem.document_lines il on il.document_id = p_doc and il.line_kind = 'item' and il.item_code = cl.note
              where cl.document_id = p_doc and cl.line_kind = 'consume'
              order by cl.item_code, il.item_code loop
      perform tandem.apply_move(p_doc, c.line_id, d.store_from, c.item_code, -c.qty, c.price, d.doc_date);
    end loop;
    select coalesce(sum(sum), 0) into v_sum from tandem.document_lines where document_id = p_doc and line_kind = 'consume';

  elsif d.doc_type = 'inventory' then
    -- ВНИМАНИЕ: ниже уже идут записи; любая новая проверка должна стоять выше, в блоке предпроверок, иначе return err оставит частично проведённый документ
    -- 0070: блюдо или полуфабрикат, которого склад не получает готовым (tandem.pf_opens: компот, тесто, фарш на кухне -
    -- как в iiko Тандема), на складе не хранится: посчитанное раскладывается по техкарте до сырья и прибавляется к факту
    -- своих строк описи. Сырьё, которого в описи нет, не трогается - его не пересчитывали (предпросмотр называет такие
    -- позиции). Разложенное - строки consume (note - что раскладывали), без цены и движений; у самой разложенной строки
    -- движений нет.
    delete from tandem.document_lines where document_id = p_doc and line_kind = 'consume';
    insert into tandem.document_lines (document_id, line_kind, item_code, qty, unit_id, note, sort_order)
      select p_doc, 'consume', pl.item_code, round(pl.qty, 4), i.unit_id, il.item_code, 1000 + il.sort_order
        from tandem.doc_consume_plan(p_doc) pl
        join tandem.document_lines il on il.id = pl.line_id
        join tandem.items i on i.code = pl.item_code
       where tandem.pf_opens(d.store_from, il.item_code, d.doc_date);
    for l in select * from tandem.document_lines where document_id = p_doc and line_kind = 'item' order by item_code loop
      if tandem.pf_opens(d.store_from, l.item_code, d.doc_date) then
        update tandem.document_lines set calc_qty = tandem.stock_qty_at(d.store_from, l.item_code, d.doc_date),
               qty = l.fact_qty, sum = 0 where id = l.id;
        continue;
      end if;
      -- I4: расчётный остаток читается под локом той же пары, что потом изменит apply_move,
      -- иначе параллельное списание успевало пройти между чтением и записью, и недостача
      -- считалась от остатка, которого уже нет. Лок даёт сам do update.
      insert into tandem.stock_balances (store_id, item_code) values (d.store_from, l.item_code)
        on conflict (store_id, item_code) do update set updated_at = now();
      -- Расчётный остаток — на конец дня акта из уже проведённого, а не текущий: акт, внесённый через
      -- день-два после пересчёта или перепроведённый, не стирает документы после своей даты (0041, ревью
      -- п. 7), а приход и продажи этого дня, проведённые до пересчёта, учтены один раз (второй круг V1).
      v_calc := tandem.stock_qty_at(d.store_from, l.item_code, d.doc_date);
      -- 0070: факт - пересчитанное плюс то, что лежит в разложенных полуфабрикатах и блюдах этой описи.
      v_qty := l.fact_qty + coalesce((select sum(cl.qty) from tandem.document_lines cl
                 where cl.document_id = p_doc and cl.line_kind = 'consume' and cl.item_code = l.item_code), 0);
      v_diff := v_qty - v_calc;
      -- Излишек — по цене строки, если её ввели (человек или файл iiko: «Сумма с/н» / кол-во, A1): ввод
      -- остатков дня X встаёт по себестоимости iiko, а не по учётной цене или нулю. Нет цены — и у
      -- недостачи всегда — средняя склада / учётная, как раньше. Цену строки проведение не трогает: это
      -- введённое значение; применённая себестоимость — в движении и в сумме строки.
      v_cost := case when v_diff > 0 and l.price > 0 then l.price else tandem.store_avg(d.store_from, l.item_code) end;
      if v_diff <> 0 then
        perform tandem.apply_move(p_doc, l.id, d.store_from, l.item_code, v_diff, v_cost, d.doc_date);
      end if;
      v_line_sum := round(v_diff * v_cost, 2);
      update tandem.document_lines set calc_qty = v_calc, qty = v_qty, sum = v_line_sum where id = l.id;
      v_sum := v_sum + v_line_sum;
    end loop;
  end if;

  -- Время проведения — настоящее (clock_timestamp), а не начало транзакции: по нему doc_unpost решает,
  -- проведена ли инвентаризация того же дня позже документа (второй круг V1). Инвентаризация ждёт
  -- исключительного замка склада, поэтому её время всегда позже документов, проведённых до неё.
  -- first_posted_at — место документа в дне (S5.3, v_keep выше): первое проведение и исключения — сейчас.
  v_now := clock_timestamp();
  update tandem.documents set status = 'posted', posted_by = p_user.id, posted_at = v_now,
         first_posted_at = coalesce(v_keep, v_now),
         total_sum = round(v_sum, 2), updated_by = p_user.id, updated_at = now() where id = p_doc;

  select coalesce(jsonb_agg(jsonb_build_object('item_code', t.item_code, 'name', i.name, 'item_type', i.item_type,
           'store_id', t.store_id, 'store_name', s.name, 'balance_after', b.qty) order by i.name), '[]'::jsonb)
    into v_warn
    from (select distinct store_id, item_code from tandem.stock_moves where document_id = p_doc) t
    join tandem.stock_balances b on b.store_id = t.store_id and b.item_code = t.item_code
    join tandem.items i on i.code = t.item_code join tandem.stores s on s.id = t.store_id
    where b.qty < 0;
  -- later_moves (S5.3): сколько документов уже списали (qty < 0) пары склад/позиция, которые этот документ
  -- приходует, и стоят после него — позже датой или того же дня с более поздним местом. Их себестоимость
  -- посчитана без этого документа и не пересчитывается; экран об этом предупреждает. Документ без
  -- прихода (списание, расход) средней не меняет — у него 0.
  select count(distinct m.document_id) into v_later
    from (select distinct store_id, item_code from tandem.stock_moves where document_id = p_doc and qty > 0) t
    join tandem.stock_moves m on m.store_id = t.store_id and m.item_code = t.item_code and m.qty < 0 and m.document_id <> p_doc
    join tandem.documents x on x.id = m.document_id
   where m.move_date > d.doc_date
      or (m.move_date = d.doc_date and coalesce(x.first_posted_at, x.posted_at) > coalesce(v_keep, v_now));
  -- ready (и те же resynced, remaining на верхнем уровне — как ответ правки «готовым») — только у
  -- документов, поменявших строки «готовым»: сколько продаж пересобрано сразу и сколько ещё помечено
  -- (их дорабатывает stock_ready_resync или любой пересчёт продаж). ready_new — всегда (пусто — []).
  return jsonb_build_object('ok', true, 'warnings', v_warn, 'total_sum', round(v_sum, 2), 'ready_new', v_new,
                            'later_moves', v_later)
         || case when v_ready is not null then jsonb_build_object('ready', v_ready) || v_ready else '{}'::jsonb end;
end $function$
;

CREATE OR REPLACE FUNCTION tandem.doc_preview(p_doc uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
AS $function$
declare d record; v_consume jsonb := '[]'::jsonb; v_back jsonb := '[]'::jsonb; v_warn jsonb; v_charts jsonb := '[]'::jsonb;
        v_skipped jsonb := '[]'::jsonb;
begin
  select * into d from tandem.documents where id = p_doc;
  if d.id is null then
    return jsonb_build_object('warnings','[]'::jsonb,'consume','[]'::jsonb,'warnings_charts','[]'::jsonb,'skipped','[]'::jsonb,'back','[]'::jsonb);
  end if;
  if d.doc_type in ('production', 'writeoff', 'invoice_out', 'inventory') then
    select coalesce(jsonb_agg(jsonb_build_object('item_code', p.item_code, 'name', i.name, 'unit_id', i.unit_id,
             'qty', round(p.qty, 4),
             'price', case when d.doc_type <> 'inventory' then tandem.store_avg(d.store_from, p.item_code) end,
             'sum', case when d.doc_type <> 'inventory' then round(p.qty * tandem.store_avg(d.store_from, p.item_code), 2) end)
             order by i.name), '[]'::jsonb)
      into v_consume
      from (select pl.item_code, sum(pl.qty) qty from tandem.doc_consume_plan(p_doc) pl
              join tandem.document_lines l on l.id = pl.line_id
             where d.doc_type = 'production' or tandem.pf_opens(d.store_from, l.item_code, d.doc_date)
             group by pl.item_code) p
      join tandem.items i on i.code = p.item_code;
  elsif d.doc_type = 'resort' then
    -- 0074: что спишется (отдали на самом деле) и что вернётся на склад (пробили по ошибке)
    select coalesce(jsonb_agg(jsonb_build_object('item_code', p.item_code, 'name', i.name, 'unit_id', i.unit_id, 'qty', round(p.qty, 4),
             'price', tandem.store_avg(d.store_from, p.item_code), 'sum', round(p.qty * tandem.store_avg(d.store_from, p.item_code), 2))
             order by i.name), '[]'::jsonb) into v_consume
      from (select x.item_code, sum(x.qty) qty from tandem.document_lines l
              cross join lateral tandem.item_consume(d.store_from, l.note, l.qty, d.doc_date) x
             where l.document_id = p_doc and l.line_kind = 'item' and l.note is not null group by x.item_code) p
      join tandem.items i on i.code = p.item_code;
    select coalesce(jsonb_agg(jsonb_build_object('item_code', p.item_code, 'name', i.name, 'unit_id', i.unit_id, 'qty', round(p.qty, 4))
             order by i.name), '[]'::jsonb) into v_back
      from (select x.item_code, sum(x.qty) qty from tandem.document_lines l
              cross join lateral tandem.item_consume(d.store_from, l.item_code, l.qty, d.doc_date) x
             where l.document_id = p_doc and l.line_kind = 'item' group by x.item_code) p
      join tandem.items i on i.code = p.item_code;
  end if;
  if d.doc_type = 'inventory' then
    select coalesce(jsonb_agg(x.e order by x.e->>'name'), '[]'::jsonb) into v_skipped
      from (select e from jsonb_array_elements(v_consume) e
             where not exists (select 1 from tandem.document_lines l where l.document_id = p_doc and l.line_kind = 'item'
                                and l.item_code = e->>'item_code'
                                and not tandem.pf_opens(d.store_from, l.item_code, d.doc_date))) x;
  end if;
  if d.doc_type = 'production' then
    select coalesce(jsonb_agg(jsonb_build_object('item_code', x.item_code, 'item_name', x.name) order by x.o, x.item_code), '[]'::jsonb)
      into v_charts
      from (select dl.item_code, i.name, min(dl.sort_order) as o
              from tandem.document_lines dl join tandem.items i on i.code = dl.item_code
             where dl.document_id = p_doc and dl.line_kind = 'item' and i.item_type in ('dish', 'prepared')
               and tandem.active_chart(dl.item_code, d.doc_date) is null
             group by dl.item_code, i.name) x;
  end if;
  -- Исходящие количества по паре (склад, позиция). Инвентаризации здесь нет: её строки задают факт, а не расход.
  with outgoing as (
    select d.store_from as store_id, l.item_code, sum(l.qty) as q
      from tandem.document_lines l where l.document_id = p_doc and l.line_kind = 'item'
       and (d.doc_type = 'transfer'
            or (d.doc_type in ('writeoff', 'invoice_out') and not tandem.pf_opens(d.store_from, l.item_code, d.doc_date)))
     group by l.item_code
    union all
    select d.store_from, p.item_code, sum(p.qty) from tandem.doc_consume_plan(p_doc) p
      join tandem.document_lines l on l.id = p.line_id
     where d.doc_type = 'production'
        or (d.doc_type in ('writeoff', 'invoice_out') and tandem.pf_opens(d.store_from, l.item_code, d.doc_date))
     group by p.item_code
    union all
    -- Выпуск того же акта покрывает расход: полуфабрикат, выпускаемый здесь же и сразу идущий в блюдо,
    -- в минус не уходит (проведение выпускает его раньше блюда, 0041, ревью п. 32).
    select d.store_from, l.item_code, -sum(l.qty)
      from tandem.document_lines l where l.document_id = p_doc and l.line_kind = 'item'
       and d.doc_type = 'production' group by l.item_code
    union all
    select d.store_from, (e->>'item_code'), (e->>'qty')::numeric from jsonb_array_elements(case when d.doc_type = 'resort' then v_consume else '[]'::jsonb end) e
    union all
    select d.store_from, (e->>'item_code'), -(e->>'qty')::numeric from jsonb_array_elements(v_back) e
  ),
  agg as (select store_id, item_code, sum(q) q from outgoing group by store_id, item_code having sum(q) > 0)
  select coalesce(jsonb_agg(jsonb_build_object('item_code', a.item_code, 'name', i.name, 'item_type', i.item_type,
           'store_id', a.store_id, 'store_name', s.name, 'balance_after', round(coalesce(b.qty,0) - a.q, 4)) order by i.name), '[]'::jsonb)
    into v_warn
    from agg a join tandem.items i on i.code = a.item_code join tandem.stores s on s.id = a.store_id
    left join tandem.stock_balances b on b.store_id = a.store_id and b.item_code = a.item_code
    where coalesce(b.qty,0) - a.q < 0;
  return jsonb_build_object('warnings', v_warn, 'consume', v_consume, 'warnings_charts', v_charts, 'skipped', v_skipped, 'back', v_back);
end $function$
;

CREATE OR REPLACE FUNCTION tandem.doc_touch_items(p_doc uuid)
 RETURNS TABLE(store_id uuid, item_code text)
 LANGUAGE sql
 STABLE
 SET search_path TO 'tandem', 'public'
AS $function$
  select distinct m.store_id, m.item_code
    from tandem.stock_moves m join tandem.documents d on d.id = m.document_id and d.status = 'posted'
   where m.document_id = p_doc and m.qty <> 0
  union
  select s.store_id, l.item_code
    from tandem.documents d
    join tandem.document_lines l on l.document_id = d.id and l.line_kind = 'item'
    cross join lateral unnest(case d.doc_type when 'invoice_in' then array[d.store_to]
                                              when 'transfer' then array[d.store_from, d.store_to]
                                              else array[d.store_from] end) s(store_id)
   where d.id = p_doc and d.status = 'draft' and d.doc_type not in ('sale', 'resort')
  union
  select d.store_from, pl.item_code
    from tandem.documents d cross join lateral tandem.doc_consume_plan(d.id) pl
    join tandem.document_lines l on l.id = pl.line_id
   where d.id = p_doc and d.status = 'draft'
     and (d.doc_type = 'production'
          or (d.doc_type in ('writeoff', 'invoice_out') and tandem.pf_opens(d.store_from, l.item_code, d.doc_date)))
  union
  select d.store_from, x.item_code
    from tandem.documents d join tandem.document_lines l on l.document_id = d.id and l.line_kind = 'item'
    cross join lateral unnest(array[l.item_code, l.note]) r(code)
    cross join lateral tandem.item_consume(d.store_from, r.code, l.qty, d.doc_date) x
   where d.id = p_doc and d.status = 'draft' and d.doc_type = 'resort' and r.code is not null
  union
  select d.store_from, t.item_code
    from tandem.documents d
    cross join lateral tandem.sale_touch_items(d.store_from, d.doc_date,
      array(select l.item_code from tandem.document_lines l where l.document_id = d.id and l.line_kind = 'item')) t(item_code)
   where d.id = p_doc and d.status = 'draft' and d.doc_type = 'sale'
$function$
;

CREATE OR REPLACE FUNCTION tandem.doc_unpost(p_doc uuid, p_user tandem.users)
 RETURNS jsonb
 LANGUAGE plpgsql
AS $function$
declare d record; v_pairs text[]; p text; v_warn jsonb; l record; v_last record;
        v_marked int := 0; v_rstore uuid; v_ready jsonb; v_blk jsonb; v_st uuid[]; v_it text[];
        v_train boolean;
        v_after_n int; v_after text;   -- S-R3 1: документы после описи по её позициям
begin
  select * into d from tandem.documents where id = p_doc for update;
  if d.id is null then return tandem.err('not_found', 'Документ не найден'); end if;
  if d.status <> 'posted' then return tandem.err('validation', 'Документ не проведён'); end if;
  if not tandem.office_can(p_user.role, 'doc:' || d.doc_type, 'edit') then
    return tandem.err('forbidden', 'Нет права отменять документы этого типа');
  end if;
  -- Замок склада — как в doc_post (0041).
  if d.doc_type = 'inventory' then
    perform pg_advisory_xact_lock(hashtext('tandem.store:' || d.store_from::text));
  else
    perform pg_advisory_xact_lock_shared(hashtext('tandem.store:' || x.s::text))
       from (select unnest(array[d.store_from, d.store_to]) as s order by 1) x where x.s is not null;
  end if;
  -- Мешает инвентаризация, чей расчётный остаток включает этот документ: более поздней даты или того же
  -- дня, проведённая позже него (расчёт — «на конец дня» из уже проведённого, второй круг V1). Отмена
  -- выдернула бы из-под неё учтённое движение, и остаток разошёлся бы с пересчётом.
  -- Продажи — исключение для того же дня: продажа кассы дня D проведена с первого чека и пересобирается
  -- с каждым следующим, в том числе после инвентаризации дня D (ревью п. 12, 23); пересборка снимает
  -- уже учтённую часть и списывает её снова вместе с новыми чеками — после пересчёта уходит только новое.
  -- Мешает только инвентаризация, пересчитавшая позицию, которую этот документ сдвинул на её складе (С):
  -- остальные позиции в её расчёт не входили, и отмена их не трогает.
  select array_agg(t.store_id), array_agg(t.item_code) into v_st, v_it from tandem.doc_touch_items(p_doc) t;
  -- Здесь — настоящее время проведения (posted_at), а не место в дне (first_posted_at): решает, вошёл ли
  -- документ в расчёт инвентаризации. Текст отказа — tandem.inv_block_text (S5.4): одна обычная — прежние
  -- слова; ввод начальных остатков — без совета отменить его; мешают несколько — названы все.
  v_blk := tandem.inv_block(v_st, v_it, d.doc_date, p_doc, case when d.doc_type <> 'sale' then d.posted_at end);
  if v_blk is not null then
    return tandem.err('validation', tandem.inv_block_text(v_blk, true));
  end if;
  -- S-R3 1: опись не отменяется, пока после неё на её складе проведены документы её дня (или раньше) по
  -- пересчитанным ею позициям. Повторное проведение считает расчёт «на конец дня» из уже проведённого и
  -- включило бы их: факт стёр бы их движения - перемещение ушло бы с кухни на точку и осталось на кухне,
  -- а недостача превратилась бы в излишек. Исправление - новой описью с фактом на сейчас или отменой этих
  -- документов (продажу точки руками не отменить - только новой описью).
  if d.doc_type = 'inventory' then
    select count(*), string_agg(t.label, ', ' order by t.posted_at, t.number) filter (where t.rn <= 5)
      into v_after_n, v_after
      from (select x.number, x.posted_at,
                   x.number || ' (' || tandem.item_names_text(array_agg(distinct m.item_code)) || ')' as label,
                   row_number() over (order by x.posted_at, x.number) as rn
              from tandem.stock_moves m
              join tandem.documents x on x.id = m.document_id and x.status = 'posted' and x.posted_at > d.posted_at
             where m.store_id = d.store_from and m.move_date <= d.doc_date and m.document_id <> d.id and m.qty <> 0
               and m.item_code in (select dl.item_code from tandem.document_lines dl
                                    where dl.document_id = d.id and dl.line_kind = 'item' and dl.fact_qty is not null)
             group by x.id, x.number, x.posted_at) t;
    if v_after_n > 0 then
      return tandem.err('validation', 'Инвентаризацию ' || d.number || ' не отменить: после неё на складе «'
        || (select name from tandem.stores where id = d.store_from) || '» проведены документы по пересчитанным позициям: '
        || v_after || case when v_after_n > 5 then ' и ещё ' || (v_after_n - 5) else '' end
        || '. Повторное проведение описи учло бы их в расчёте, и они пропали бы из остатка. Ошибку в описи исправьте новой '
        || 'инвентаризацией с фактом на сейчас или сначала отмените проведение этих документов');
    end if;
  end if;
  -- Перемещение или акт (плана заявок или ручной, B): строки «готовым» склада-получателя (у акта — его
  -- склада) пересчитываются по оставшимся проведённым документам (второй круг V4, сборка 21). Здесь, до
  -- удаления движений, — порядок замков как у sale_sync (отчёт → документ → остатки), см. doc_post.
  -- После этого блока проверок нет — только записи.
  if d.doc_type in ('transfer', 'production') then
    v_rstore := case when d.doc_type = 'transfer' then d.store_to else d.store_from end;
    for l in select distinct dl.item_code from tandem.document_lines dl
              where dl.document_id = p_doc and dl.line_kind = 'item' order by dl.item_code loop
      v_marked := v_marked + tandem.store_ready_recalc(v_rstore, l.item_code, p_doc);
    end loop;
    if v_marked > 0 then v_ready := tandem.store_ready_resync_next(v_rstore, null); end if;
  end if;
  with del as (delete from tandem.stock_moves where document_id = p_doc returning store_id, item_code)
    select array_agg(distinct store_id::text || '|' || item_code) into v_pairs from del;
  foreach p in array coalesce(v_pairs, '{}'::text[]) loop
    perform tandem.rebuild_balance(split_part(p, '|', 1)::uuid, split_part(p, '|', 2));
  end loop;
  delete from tandem.document_lines where document_id = p_doc and line_kind in ('consume', 'back');   /* 0074 */
  -- Цена прихода и продажи — введённая, у инвентаризации — тоже (цена излишка, A1); у прочих — расчётная.
  update tandem.document_lines set calc_qty = null, sum = null,
         price = case when d.doc_type in ('invoice_in','sale','inventory','invoice_out') /* 0071 */ then price else null end
    where document_id = p_doc;
  -- first_posted_at остаётся (S5.3): перепроведённый документ встанет на своё место в дне.
  update tandem.documents set status = 'draft', posted_by = null, posted_at = null, total_sum = null,
         updated_by = p_user.id, updated_at = now() where id = p_doc;
  -- Учётная цена, которую поставила эта накладная, откатывается на последнюю оставшуюся проведённую
  -- закупку (дата, затем время проведения); нет такой — на цену, стоявшую до накладной (prev_cost:
  -- опечатка в единственной накладной больше не остаётся учётной ценой, второй круг V9). Цену, заданную
  -- позже вручную или другим документом, не трогаем (0041, ревью п. 41).
  -- Учебные склады (T1): закупка на учебный склад не бывает ценой отката. Приход на учебный склад цену не
  -- ставил (prev_cost пуст) — его отмена цену не трогает; prev_cost есть только у прихода, проведённого,
  -- пока склад ещё не был учебным, — он цену поставил, и его отмена её откатывает, как у любого прихода.
  -- После отката цена, оставшаяся от учебного прихода (через prev_cost), возвращается training_cost_restore.
  if d.doc_type = 'invoice_in' then
    v_train := coalesce((select s.training from tandem.stores s where s.id = d.store_to), false);
    for l in select dl.item_code, dl.price, dl.prev_cost from tandem.document_lines dl
              where dl.document_id = p_doc and dl.line_kind = 'item' and dl.price > 0
                and (not v_train or dl.prev_cost is not null) order by dl.item_code loop
      select x.doc_date, xl.price into v_last
        from tandem.document_lines xl join tandem.documents x on x.id = xl.document_id
        join tandem.stores xs on xs.id = x.store_to and not xs.training
       where x.doc_type = 'invoice_in' and x.status = 'posted' and xl.line_kind = 'item'
         and xl.item_code = l.item_code and xl.price > 0
       order by x.doc_date desc, x.posted_at desc limit 1;
      if v_last.doc_date is not null then
        update tandem.items set cost_price = v_last.price, cost_date = v_last.doc_date
         where code = l.item_code and cost_source = 'document' and cost_date = d.doc_date and cost_price = l.price;
      elsif l.prev_cost is not null then
        update tandem.items set cost_price = (l.prev_cost->>'cost_price')::numeric,
               cost_date = (l.prev_cost->>'cost_date')::date, cost_source = l.prev_cost->>'cost_source'
         where code = l.item_code and cost_source = 'document' and cost_date = d.doc_date and cost_price = l.price;
      end if;
    end loop;
    update tandem.document_lines set prev_cost = null where document_id = p_doc and prev_cost is not null;
    perform tandem.training_cost_restore(array(select dl.item_code from tandem.document_lines dl
                                                where dl.document_id = p_doc and dl.line_kind = 'item'));
  end if;
  -- Пересборка могла увести пары в минус (например, отменён ранний приход) — формат тот же, что у doc_post.
  select coalesce(jsonb_agg(jsonb_build_object('item_code', b.item_code, 'name', i.name, 'item_type', i.item_type,
           'store_id', b.store_id, 'store_name', s.name, 'balance_after', b.qty) order by i.name), '[]'::jsonb)
    into v_warn
    from unnest(coalesce(v_pairs, '{}'::text[])) x(pair)
    join tandem.stock_balances b on b.store_id = split_part(x.pair, '|', 1)::uuid and b.item_code = split_part(x.pair, '|', 2)
    join tandem.items i on i.code = b.item_code
    join tandem.stores s on s.id = b.store_id
    where b.qty < 0;
  return jsonb_build_object('ok', true, 'warnings', v_warn)
         || case when v_ready is not null then jsonb_build_object('ready', v_ready) || v_ready else '{}'::jsonb end;
end $function$
;

CREATE OR REPLACE FUNCTION tandem.err(p_code text, p_msg text)
 RETURNS jsonb
 LANGUAGE sql
 IMMUTABLE
AS $function$
  select jsonb_build_object('ok', false, 'error', p_code, 'message', p_msg)
$function$
;

CREATE OR REPLACE FUNCTION tandem.feedback_add(p_source text, p_author text, p_role text, payload jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'tandem', 'public'
AS $function$
declare v_msg text := btrim(coalesce(payload->>'message', '')); v_ctx jsonb := payload->'context'; v_id bigint;
begin
  if v_msg = '' then return jsonb_build_object('ok', false, 'error', 'Напишите, что случилось'); end if;
  if jsonb_typeof(v_ctx) is distinct from 'object' then v_ctx := null; end if;
  if length(coalesce(v_ctx::text, '')) > 8000 then v_ctx := jsonb_build_object('note', 'сведения обрезаны', 'head', left(v_ctx::text, 7000)); end if;
  insert into tandem.feedback (source, author, role, page, message, context)
    values (p_source, left(p_author, 200), left(p_role, 40), left(nullif(btrim(coalesce(payload->>'page', '')), ''), 200), left(v_msg, 2000), v_ctx)
    returning id into v_id;
  return jsonb_build_object('ok', true, 'id', v_id);
end $function$
;

CREATE OR REPLACE FUNCTION tandem.feedback_office(action text, payload jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'tandem', 'public'
AS $function$
declare v_user tandem.users; v_src text := coalesce(payload->>'source', 'office');
begin
  v_user := tandem.office_session(coalesce(payload->>'token', ''));
  if v_user.id is null then return tandem.err('unauthorized', 'Войдите заново'); end if;
  if action = 'feedback_save' then
    return tandem.feedback_add(case when v_src = 'stock' then 'stock' else 'office' end,
                               v_user.login || ' (' || v_user.name || ')', v_user.role, payload);
  end if;
  if v_user.role not in ('admin', 'owner') then return tandem.err('forbidden', 'Замечания разбирают администратор и собственник'); end if;
  if action = 'feedback_list' then
    return jsonb_build_object('ok', true,
      'new', (select count(*) from tandem.feedback where status = 'new'),
      'rows', (select coalesce(jsonb_agg(to_jsonb(f) order by f.created_at desc), '[]'::jsonb)
                 from (select id, created_at, source, author, role, page, message, context, status, done_at, done_by, answer
                         from tandem.feedback
                        where (nullif(payload->>'status', '') is null or status = payload->>'status')
                        order by created_at desc limit 300) f));
  end if;
  if action = 'feedback_done' then
    -- 0048: учебная учётка разбирает только замечания учебных учёток (автор — «login (имя)»): настоящие
    -- замечания тестировщиков в обучении не закрываются
    if v_user.training
       and exists (select 1 from tandem.feedback f where f.id = nullif(payload->>'id', '')::bigint)
       and not exists (select 1 from tandem.feedback f join tandem.users u on u.training
                               and left(f.author, length(u.login) + 2) = u.login || ' ('
                        where f.id = nullif(payload->>'id', '')::bigint and f.source in ('office', 'stock')) then
      return tandem.err('forbidden', 'Учебная учётная запись разбирает только замечания учебных учётных записей');
    end if;
    update tandem.feedback set status = case when coalesce((payload->>'done')::boolean, true) then 'done' else 'new' end,
           done_at = case when coalesce((payload->>'done')::boolean, true) then now() end,
           done_by = case when coalesce((payload->>'done')::boolean, true) then v_user.login end,
           answer = coalesce(left(nullif(btrim(coalesce(payload->>'answer', '')), ''), 2000), answer)
     where id = nullif(payload->>'id', '')::bigint;
    if not found then return tandem.err('not_found', 'Замечание не найдено'); end if;
    return jsonb_build_object('ok', true);
  end if;
  return tandem.err('unknown_action', 'Неизвестное действие: ' || action);
exception when invalid_text_representation then
  return tandem.err('validation', 'Неверный номер замечания');
end $function$
;

CREATE OR REPLACE FUNCTION tandem.feedback_point(p_pin text, payload jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'tandem', 'public'
AS $function$
declare v_point record; v_owner text; v_driver text; v_src text := coalesce(payload->>'source', 'point');
  v_train text;   -- 0048: учебный код сводки
begin
  select value into v_owner from tandem.settings where key = 'owner_pin';
  select value into v_driver from tandem.settings where key = 'driver_pin';
  select value into v_train from tandem.settings where key = 'training_owner_pin';
  if v_src not in ('kassa', 'point', 'order', 'owner', 'driver') then v_src := 'point'; end if;
  if p_pin <> '' and p_pin = v_owner then
    return tandem.feedback_add(case when v_src in ('kassa', 'point', 'order') then v_src else 'owner' end, 'собственник', 'owner', payload);
  end if;
  if p_pin <> '' and p_pin = v_driver then return tandem.feedback_add('driver', 'водитель', 'driver', payload); end if;
  -- 0048: замечание из учебной сводки — как от собственника, с пометкой «учебный»
  if p_pin <> '' and p_pin = v_train then
    return tandem.feedback_add(case when v_src in ('kassa', 'point', 'order') then v_src else 'owner' end, 'учебный собственник', 'owner', payload);
  end if;
  select id, name into v_point from tandem.points where id = payload->>'point_id' and pin = p_pin and active;
  if v_point.id is null then return jsonb_build_object('ok', false, 'error', 'Нет доступа'); end if;
  return tandem.feedback_add(case when v_src in ('kassa', 'point', 'order') then v_src else 'point' end,
                             v_point.name, 'point:' || v_point.id, payload);
end $function$
;

CREATE OR REPLACE FUNCTION tandem.fiscal_body(p_chk tandem.checks, p_op text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SET search_path TO 'tandem', 'public'
AS $function$
declare
  v_pt  tandem.points;
  v_pos jsonb;
  v_vat numeric;
begin
  select * into v_pt from tandem.points where id = p_chk.point_id;
  v_vat := nullif(v_pt.fiscal_vat, 0);
  select coalesce(jsonb_agg(x.pos order by x.id), '[]'::jsonb) into v_pos from (
    select l.id, jsonb_strip_nulls(jsonb_build_object(
      'Count', l.qty,
      'Price', case when coalesce(l.price_list, 0) > l.price then l.price_list else l.price end,
      'Discount', case when coalesce(l.price_list, 0) > l.price then round(l.price_list * l.qty, 2) - round(l.price * l.qty, 2) else 0 end,
      'Markup', 0,
      'TaxType', case when v_vat is null then 0 else 100 end,
      'TaxPercent', coalesce(v_vat, 0),
      'Tax', case when v_vat is null then 0 else round(round(l.qty * l.price, 2) * v_vat / (100 + v_vat), 2) end,
      'PositionName', left(l.item_name, 250),
      'PositionCode', l.item_code,
      'SectionCode', '1',
      'UnitCode', case coalesce(i.unit_id, i.unit) when 'кг' then 166 when 'л' then 112 else 796 end,
      'PositionType', coalesce(i.position_type, 0),
      'NTIN', nullif(btrim(coalesce(i.ntin, '')), ''),
      'GTIN', nullif(btrim(coalesce(i.gtin, '')), ''),
      'WarehouseType', 0)) pos
    from tandem.check_lines l left join tandem.items i on i.code = l.item_code
    where l.check_id = p_chk.id and round(l.qty * l.price, 2) > 0) x;
  return jsonb_strip_nulls(jsonb_build_object(
    'CashboxUniqueNumber', v_pt.fiscal_cashbox,
    'OperationType', case when p_op = 'return' then 3 else 2 end,
    'Positions', v_pos,
    'Payments', jsonb_build_array(jsonb_build_object('Sum', p_chk.total,
       'PaymentType', case p_chk.pay_kind when 'cash' then 0 when 'card' then 1 else 4 end)),
    'RoundType', 0,
    'ExternalCheckNumber', p_chk.uid::text || case when p_op = 'return' then ':r' else '' end,
    'ExternalOrderNumber', p_chk.point_id || '-' || to_char(p_chk.check_date, 'YYYYMMDD') || '-' || p_chk.no,
    -- 0065: РНМ обязателен в основании возврата; у чека, найденного в истории Webkassa, его могло не быть -
    -- берём с прошлых пробитых чеков точки (касса точки одна)
    'ReturnBasisDetails', case when p_op = 'return' then jsonb_build_object(
       'CheckNumber', p_chk.fiscal_number, 'DateTime', p_chk.fiscal_dt,
       'RegistrationNumber', coalesce(p_chk.fiscal_rnm, (select c2.fiscal_rnm from tandem.checks c2
                                 where c2.point_id = p_chk.point_id and c2.fiscal_rnm is not null order by c2.fiscal_at desc nulls last limit 1)),
       'Total', p_chk.total, 'IsOffline', coalesce(p_chk.fiscal_offline, false)) end));
end $function$
;

CREATE OR REPLACE FUNCTION tandem.fiscal_config_set(payload jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'tandem', 'public'
AS $function$
declare k text; v text; v_id uuid; v_set text[] := '{}';
  v_pre text := case when payload->>'set' = 'test' then 'webkassa_test_' else 'webkassa_' end;
begin
  foreach k in array array['base', 'api_key', 'login', 'password', 'mode'] loop
    v := nullif(btrim(coalesce(payload->>k, '')), '');
    if v is null then continue; end if;
    select id into v_id from vault.secrets where name = v_pre || k;
    if v_id is null then perform vault.create_secret(v, v_pre || k, 'Webkassa: ' || v_pre || k || ' (0060)');
    else perform vault.update_secret(v_id, v); end if;
    v_set := v_set || k;
  end loop;
  return jsonb_build_object('ok', true, 'set', to_jsonb(v_set), 'target', case when v_pre = 'webkassa_test_' then 'test' else 'main' end,
    'has_test', exists (select 1 from vault.secrets where name in ('webkassa_test_api_key', 'webkassa_test_mode')));
end $function$
;

CREATE OR REPLACE FUNCTION tandem.fiscal_json(c tandem.checks)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO 'tandem', 'public'
AS $function$
  select jsonb_build_object('status', c.fiscal_status, 'number', c.fiscal_number, 'dt', c.fiscal_dt, 'url', c.fiscal_url,
    'shift', c.fiscal_shift, 'offline', c.fiscal_offline, 'error', c.fiscal_error,
    'return_status', c.fiscal_return_status, 'return_number', c.fiscal_return_number,
    'return_url', c.fiscal_return_url, 'return_error', c.fiscal_return_error)
$function$
;

CREATE OR REPLACE FUNCTION tandem.fiscal_prepare(p_point text, payload jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'tandem', 'public'
AS $function$
declare
  v_op  text := coalesce(nullif(payload->>'op', ''), 'sale');
  v_pt  tandem.points;
  v_uid uuid;
  v_chk tandem.checks;
  v_paper int;
  v_kind text; v_sum numeric; v_ext text; v_m tandem.fiscal_money; v_left int;
  v_today date := tandem.local_now()::date;
  v_ret int; v_old int; v_man int; v_warn text; v_date date;   -- 0065: предупреждения Z, журнал дня
begin
  select * into v_pt from tandem.points where id = p_point;
  if not (coalesce(v_pt.fiscal_enabled, false) and v_pt.mode = 'checks' and coalesce(btrim(v_pt.fiscal_cashbox), '') <> '') then
    return jsonb_build_object('ok', true, 'skip', true);
  end if;
  v_paper := case when v_pt.fiscal_paper = 80 then 0 else 3 end;
  if v_op = 'z' then
    v_left := tandem.fiscal_unfiscal(p_point, v_today);
    if v_left > 0 then
      return jsonb_build_object('ok', false, 'unfiscal', v_left, 'error', 'не пробиты в налоговой чеков - ' || v_left
        || '. Пробейте их в кассе (вкладка «Смена», кнопка у чека) и закройте смену ещё раз');
    end if;
    -- 0065: о чём Z предупреждает, но не останавливается: не пробитые возвраты отменённых чеков (продажа в смене
    -- Webkassa уже есть) и не пробитые чеки двух прошлых дней - касса пробивает их сама; чеки с расхождением - офису
    select count(*) filter (where c.status = 'void' and c.fiscal_return_status in ('pending', 'error', 'check')),
           count(*) filter (where c.status = 'active' and c.check_date < v_today and c.total > 0
                              and c.fiscal_status is distinct from 'ok' and c.fiscal_status is distinct from 'mismatch'
                              and (c.fiscal_status is not null or c.created_at >= coalesce(v_pt.fiscal_since, '-infinity'::timestamptz))),
           count(*) filter (where c.fiscal_status = 'mismatch' or c.fiscal_return_status = 'manual')
      into v_ret, v_old, v_man
      from tandem.checks c where c.point_id = p_point and c.check_date >= v_today - 2;
    if v_ret + v_old > 0 then
      v_warn := 'не пробиты в налоговой ' || concat_ws(' и ', case when v_ret > 0 then 'возвраты - ' || v_ret end,
                                                       case when v_old > 0 then 'чеки прошлых дней - ' || v_old end)
                || ': касса пробьёт их сама, проверьте вкладку «Смена» кассы';
    end if;
    if v_man > 0 then
      v_warn := concat_ws('. ', v_warn, 'Чеков с расхождением с налоговой - ' || v_man || ': позвоните в офис');
    end if;
    return jsonb_build_object('ok', true, 'op', v_op, 'cashbox', v_pt.fiscal_cashbox, 'date', v_today,
                              'warn', case when v_warn is not null then 'Внимание: ' || v_warn end);
  end if;
  if v_op = 'x' then
    return jsonb_build_object('ok', true, 'op', v_op, 'cashbox', v_pt.fiscal_cashbox, 'date', v_today);
  end if;
  -- 0065: журнал внесений и изъятий дня - сверка с «Остатком на начало» и «Расходами из кассы» формы закрытия
  if v_op = 'journal' then
    v_date := coalesce(tandem.to_date(payload->>'date'), v_today);
    return jsonb_build_object('ok', true, 'done', true, 'date', v_date,
      'journal', (select coalesce(jsonb_agg(jsonb_build_object('kind', m.kind, 'sum', m.sum, 'reason', m.reason, 'seller', m.seller,
                            'auto', m.auto, 'ok', m.ok, 'error', m.error, 'at', m.created_at) order by m.id), '[]'::jsonb)
                    from tandem.fiscal_money m
                   where m.point_id = p_point and ((m.created_at at time zone 'UTC') + interval '5 hours')::date = v_date),
      'in', (select coalesce(sum(m.sum), 0) from tandem.fiscal_money m where m.point_id = p_point and m.ok and m.kind = 'in'
                and ((m.created_at at time zone 'UTC') + interval '5 hours')::date = v_date),
      'out', (select coalesce(sum(m.sum), 0) from tandem.fiscal_money m where m.point_id = p_point and m.ok and m.kind = 'out'
                and ((m.created_at at time zone 'UTC') + interval '5 hours')::date = v_date));
  end if;
  if v_op = 'money' then
    v_kind := payload->>'kind';
    begin v_sum := round((payload->>'sum')::numeric, 2); exception when others then v_sum := null; end;
    v_ext := left(btrim(coalesce(payload->>'ext', '')), 64);
    if v_kind not in ('in', 'out') then return jsonb_build_object('ok', false, 'error', 'Внесение или изъятие?'); end if;
    if v_sum is null or v_sum <= 0 or v_sum > 10000000 then return jsonb_build_object('ok', false, 'error', 'Сумма - больше нуля'); end if;
    if v_ext = '' then return jsonb_build_object('ok', false, 'error', 'Нет номера операции'); end if;
    if v_kind = 'out' and coalesce(btrim(payload->>'reason'), '') = '' then
      return jsonb_build_object('ok', false, 'error', 'Напишите, на что изъяли наличные'); end if;
    insert into tandem.fiscal_money (point_id, ext, kind, sum, reason, seller)
      values (p_point, v_ext, v_kind, v_sum, nullif(left(btrim(coalesce(payload->>'reason', '')), 300), ''),
              nullif(left(btrim(coalesce(payload->>'seller', '')), 120), ''))
      on conflict (ext) do nothing;
    select * into v_m from tandem.fiscal_money where ext = v_ext;
    if v_m.point_id <> p_point then return jsonb_build_object('ok', false, 'error', 'Нет доступа'); end if;
    if v_m.ok then return jsonb_build_object('ok', true, 'done', true, 'money', to_jsonb(v_m) - 'data'); end if;
    return jsonb_build_object('ok', true, 'op', v_op, 'cashbox', v_pt.fiscal_cashbox, 'kind', v_m.kind, 'sum', v_m.sum, 'ext', v_m.ext);
  end if;
  if v_op not in ('sale', 'return', 'print') then return jsonb_build_object('ok', false, 'error', 'Неизвестная операция кассы'); end if;
  begin v_uid := (payload->>'uid')::uuid; exception when others then v_uid := null; end;
  -- 0065: строка чека под замком до конца запроса: два одновременных запроса не уходят в Webkassa оба
  select * into v_chk from tandem.checks where uid = v_uid and point_id = p_point for update;
  if v_chk.id is null then return jsonb_build_object('ok', false, 'error', 'Чек не найден'); end if;
  if v_op = 'print' then
    if v_chk.fiscal_status is distinct from 'ok' then return jsonb_build_object('ok', false, 'error', 'Чек ещё не пробит в налоговой'); end if;
    return jsonb_build_object('ok', true, 'op', v_op, 'cashbox', v_pt.fiscal_cashbox, 'paper', v_paper,
      'ext', v_chk.uid::text || case when v_chk.fiscal_return_status = 'ok' and payload->>'which' = 'return' then ':r' else '' end);
  end if;
  if v_op = 'sale' then
    if v_chk.fiscal_status = 'ok' then
      return jsonb_build_object('ok', true, 'done', true, 'fiscal', tandem.fiscal_json(v_chk));
    end if;
    if v_chk.status <> 'active' then return jsonb_build_object('ok', true, 'skip', true, 'reason', 'Чек отменён'); end if;
    if v_chk.total <= 0 then return jsonb_build_object('ok', true, 'skip', true, 'reason', 'Сумма чека 0'); end if;
    -- 0065: чек записан до включения фискального чека у точки (0058) - в налоговую не идёт и после правки
    if v_chk.fiscal_status is null and v_chk.created_at < v_pt.fiscal_since then
      return jsonb_build_object('ok', true, 'skip', true, 'reason', 'Чек записан до включения фискального чека'); end if;
    -- 0065: в налоговой этот чек пробит на другую сумму - повтор не поможет
    if v_chk.fiscal_status = 'mismatch' then
      return jsonb_build_object('ok', false, 'mismatch', true,
        'error', coalesce(v_chk.fiscal_error, 'В налоговой этот чек пробит на другую сумму - отмените чек и позвоните в офис')); end if;
    -- 0065: чек уже пробивается (повтор, вторая вкладка, двойное касание) - второй запрос в Webkassa не шлём
    if v_chk.fiscal_status = 'pending' and v_chk.fiscal_at > now() - interval '2 minutes' then
      return jsonb_build_object('ok', false, 'busy', true, 'error', 'Чек пробивается в налоговой - подождите минуту'); end if;
    -- 0056: чек пробивается - правка и отмена ждут ответа Webkassa (check_save, check_void)
    update tandem.checks set fiscal_status = 'pending', fiscal_at = now() where id = v_chk.id returning * into v_chk;
  else
    if v_chk.fiscal_return_status = 'ok' then
      return jsonb_build_object('ok', true, 'done', true, 'fiscal', tandem.fiscal_json(v_chk));
    end if;
    -- 0065: продажа отменённого чека «неизвестно, пробита ли» - сначала узнать у Webkassa: сервер ищет её в
    -- истории смены и при необходимости повторяет тот же запрос продажи (sale_body), затем пробивает возврат.
    -- Тело продажи - не в body: сервер до 0065 пробил бы его как возврат.
    if v_chk.fiscal_return_status = 'check' and v_chk.status = 'void' then
      if v_chk.fiscal_status = 'pending' and v_chk.fiscal_at > now() - interval '2 minutes' then
        return jsonb_build_object('ok', false, 'busy', true, 'error', 'Чек проверяется в налоговой - подождите минуту'); end if;
      update tandem.checks set fiscal_status = 'pending', fiscal_at = now() where id = v_chk.id returning * into v_chk;
      return jsonb_build_object('ok', true, 'op', v_op, 'probe', true, 'cashbox', v_pt.fiscal_cashbox, 'paper', v_paper,
        'shift_hint', v_chk.fiscal_shift, 'sale_body', tandem.fiscal_body(v_chk, 'sale'));
    end if;
    if v_chk.fiscal_return_status = 'manual' then
      return jsonb_build_object('ok', false, 'mismatch', true,
        'error', 'В налоговой этот чек пробит на другую сумму: возврат оформит офис в кабинете Webkassa'); end if;
    if v_chk.fiscal_status is distinct from 'ok' then return jsonb_build_object('ok', true, 'skip', true, 'reason', 'Чек не был пробит'); end if;
    if v_chk.status <> 'void' then return jsonb_build_object('ok', false, 'error', 'Возврат пробивается для отменённого чека'); end if;
    -- 0065: возврат уже пробивается - второй запрос в Webkassa не шлём
    if v_chk.fiscal_return_try_at > now() - interval '2 minutes' then
      return jsonb_build_object('ok', false, 'busy', true, 'error', 'Возврат пробивается в налоговой - подождите минуту'); end if;
    update tandem.checks set fiscal_return_try_at = now() where id = v_chk.id returning * into v_chk;
  end if;
  return jsonb_build_object('ok', true, 'op', v_op, 'cashbox', v_pt.fiscal_cashbox, 'paper', v_paper,
    'shift_hint', v_chk.fiscal_shift, 'body', tandem.fiscal_body(v_chk, v_op));
end $function$
;

CREATE OR REPLACE FUNCTION tandem.fiscal_unfiscal(p_point text, p_date date)
 RETURNS integer
 LANGUAGE sql
 STABLE
 SET search_path TO 'tandem', 'public'
AS $function$
  select count(*)::int
    from tandem.checks c join tandem.points p on p.id = c.point_id
   where c.point_id = p_point and c.check_date = p_date and c.status = 'active' and c.total > 0
     and p.fiscal_enabled and p.mode = 'checks' and coalesce(btrim(p.fiscal_cashbox), '') <> ''
     and c.fiscal_status is distinct from 'ok'
     and (c.fiscal_status is not null or c.created_at >= coalesce(p.fiscal_since, '-infinity'::timestamptz))
$function$
;

CREATE OR REPLACE FUNCTION tandem.group_label(p_group uuid)
 RETURNS text
 LANGUAGE sql
 STABLE
 SET search_path TO 'tandem', 'public'
AS $function$
  select case when p.id is not null and p.parent_id is not null then p.name || ' · ' || g.name else g.name end
    from tandem.item_groups g left join tandem.item_groups p on p.id = g.parent_id
   where g.id = p_group
$function$
;

CREATE OR REPLACE FUNCTION tandem.group_name_taken(p_group uuid, p_name text)
 RETURNS boolean
 LANGUAGE sql
 STABLE
AS $function$
  select exists (select 1 from tandem.items i where i.category = p_name and i.group_id is distinct from p_group)
$function$
;

CREATE OR REPLACE FUNCTION tandem.group_rename_sync(p_group uuid, p_old text, p_new text)
 RETURNS void
 LANGUAGE plpgsql
AS $function$
declare v_old text[]; v_gone text[];
begin
  select coalesce(array_agg(distinct category), '{}') into v_old
    from tandem.items where group_id = p_group and category is not null and category <> p_new;
  if p_old is not null and p_old <> p_new and not (p_old = any(v_old)) then v_old := v_old || p_old; end if;
  update tandem.items set category = p_new where group_id = p_group and category is distinct from p_new;
  select coalesce(array_agg(c), '{}') into v_gone from unnest(v_old) c
    where not exists (select 1 from tandem.items i where i.category = c);
  update tandem.points p set item_categories = array(
      select x from unnest(p.item_categories || p_new) with ordinality t(x, o)
      where not (x = any(v_gone)) group by x order by min(o))
    where p.item_categories && v_old;
end $function$
;

CREATE OR REPLACE FUNCTION tandem.inv_block_text(p_blk jsonb, p_unpost boolean)
 RETURNS text
 LANGUAGE plpgsql
 STABLE
 SET search_path TO 'tandem', 'public'
AS $function$
declare r jsonb; v_parts text[] := '{}'; v_n int := 0; v_open boolean := false; v_more int; v_d text; v_txt text;
        v_inv text;   -- номера обычных описей (не ввод остатков), мешающих документу
begin
  if p_blk is null then return null; end if;
  for r in select x from jsonb_array_elements(coalesce(p_blk->'list', jsonb_build_array(p_blk))) x loop
    v_d := to_char((r->>'doc_date')::date, 'DD.MM.YYYY');
    if coalesce((r->>'opening')::boolean, false) then
      v_open := true;
      v_txt := v_d || ' — день ввода начальных остатков на складе «' || (r->>'store_name') || '» (' || (r->>'number') || '): '
        || case when p_unpost then 'остатки по позициям ' || (r->>'items') || ' введены с учётом этого документа'
                else 'документы раньше этой даты по позициям ' || (r->>'items') || ' не проводятся' end;
    else
      v_n := v_n + 1;
      v_txt := case
        when not p_unpost then 'На складе «' || (r->>'store_name') || '» в инвентаризации ' || (r->>'number')
             || ' от ' || v_d || ' пересчитаны: ' || (r->>'items') || ' — документ датой раньше неё учёл бы их второй раз'
        when not coalesce((r->>'same_day')::boolean, false) then 'После даты этого документа проведена инвентаризация '
             || (r->>'number') || ' от ' || v_d || ' (склад «' || (r->>'store_name') || '»), в ней пересчитаны: '
             || (r->>'items') || ' — её расчётный остаток уже включает этот документ'
        else 'После этого документа проведена инвентаризация ' || (r->>'number') || ' того же дня ('
             || v_d || ', склад «' || (r->>'store_name') || '»), в ней пересчитаны: ' || (r->>'items')
             || ' — её расчётный остаток уже включает этот документ' end;
    end if;
    v_parts := v_parts || v_txt;
  end loop;
  v_more := coalesce((p_blk->>'total')::int, cardinality(v_parts)) - cardinality(v_parts);
  v_txt := array_to_string(v_parts, '. ')
    || case when v_more > 0 then '. И ещё ' || v_more || ' '
              || case when v_more % 10 = 1 and v_more % 100 <> 11 then 'инвентаризация'
                      when v_more % 10 between 2 and 4 and v_more % 100 not between 12 and 14 then 'инвентаризации'
                      else 'инвентаризаций' end
            else '' end;
  v_d := to_char(coalesce((p_blk->>'max_date')::date,
                          (select max((x->>'doc_date')::date) from jsonb_array_elements(coalesce(p_blk->'list', jsonb_build_array(p_blk))) x)),
                 'DD.MM.YYYY');
  -- S-R3 12: два случая. Движение было ПОСЛЕ пересчёта - документ датой не раньше описи. Движение было ДО
  -- пересчёта, а документ внесли позже (накладная за вчера после утренней описи) - опись его уже учла:
  -- провести документ датой описи значит учесть товар второй раз; нужно отменить опись, провести документ
  -- его датой и провести опись снова. Ввод начальных остатков не отменяют: то, что в него вошло, документом
  -- не вносят.
  if not p_unpost then
    v_inv := (select string_agg(x->>'number', ', ') from jsonb_array_elements(coalesce(p_blk->'list', jsonb_build_array(p_blk))) x
               where not coalesce((x->>'opening')::boolean, false));
    return v_txt || '. Если товар пришёл или ушёл после пересчёта - проведите документ датой не раньше ' || v_d || '.'
      || case when v_n > 0 then ' Если до пересчёта, а документ просто внесли позже - сначала отмените проведение '
                || v_inv || ', проведите этот документ и снова проведите опись: иначе товар учтётся дважды.' else '' end
      || case when v_open then ' Если движение уже вошло в начальные остатки - этот документ не нужен.' else '' end
      || ' Или уберите эти позиции';
  end if;
  if v_open then
    return v_txt || '. Проведение этого документа не отменить — исправление внесите документом датой не раньше ' || v_d;
  end if;
  return v_txt || case when cardinality(v_parts) = 1 and v_more = 0 then '. Сначала отмените её проведение'
                       else '. Сначала отмените их проведение' end;
end $function$
;

CREATE OR REPLACE FUNCTION tandem.inv_block(p_stores uuid[], p_items text[], p_date date, p_except uuid, p_after timestamp with time zone)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO 'tandem', 'public'
AS $function$
  with t as (
    select distinct u.s as store_id, u.i as item_code from unnest(p_stores, p_items) u(s, i)
     where u.s is not null and u.i is not null
  ), hit as (
    select inv.id, inv.number, inv.doc_date, inv.posted_at, inv.store_from,
           coalesce(inv.reason = 'opening', false) as opening, il.item_code
      from tandem.documents inv
      join tandem.document_lines il on il.document_id = inv.id and il.line_kind = 'item' and il.fact_qty is not null
      join t on t.store_id = inv.store_from and t.item_code = il.item_code
     where inv.doc_type = 'inventory' and inv.status = 'posted' and inv.id is distinct from p_except
       and (inv.doc_date > p_date or (p_after is not null and inv.doc_date = p_date and inv.posted_at > p_after))
  ), f as (
    select v.*, row_number() over (order by v.doc_date, v.posted_at, v.number) as rn,
           count(*) over () as total, max(v.doc_date) over () as max_date
      from (select distinct h.id, h.number, h.doc_date, h.posted_at, h.store_from, h.opening from hit h) v
  ), l as (
    select f.rn, f.total, f.max_date,
           jsonb_build_object('id', f.id, 'number', f.number, 'doc_date', f.doc_date, 'same_day', f.doc_date = p_date,
             'store_name', s.name, 'opening', f.opening, 'count', c.n,
             'items', c.names || case when c.n > 3 then ' и ещё ' || (c.n - 3) else '' end) as j
      from f
      join tandem.stores s on s.id = f.store_from
      cross join lateral (
        select count(*) as n, string_agg(z.name, ', ' order by z.name, z.code) filter (where z.rn <= 3) as names
          from (select i.name, i.code, row_number() over (order by i.name, i.code) as rn
                  from (select distinct h.item_code from hit h where h.id = f.id) h
                  join tandem.items i on i.code = h.item_code) z) c
     where f.rn <= 3
  )
  select (select l1.j from l l1 where l1.rn = 1)
         || jsonb_build_object('total', max(l.total), 'max_date', max(l.max_date), 'list', jsonb_agg(l.j order by l.rn))
    from l
  having count(*) > 0
$function$
;

CREATE OR REPLACE FUNCTION tandem.item_consume(p_store uuid, p_item text, p_qty numeric, p_date date)
 RETURNS TABLE(item_code text, qty numeric)
 LANGUAGE sql
 STABLE
 SET search_path TO 'tandem', 'public'
AS $function$
  with recursive r as (
    select tandem.active_chart(p_item, p_date) is not null and not tandem.ready_at(p_store, p_item, p_date) as open
  ), t (item_code, qty, depth, path, open) as (
    select p_item, p_qty, 0, array[]::text[], r.open from r
    union all
    select cl.ingredient_code, cl.brutto * t.qty / c.output_amount, t.depth + 1, t.path || t.item_code,
           t.depth + 1 < 10 and not (cl.ingredient_code = any(t.path || t.item_code))
             and tandem.pf_opens(p_store, cl.ingredient_code, p_date)
      from t join tandem.charts c on c.id = tandem.active_chart(t.item_code, p_date)
      join tandem.chart_lines cl on cl.chart_id = c.id
     where t.open
  )
  select t.item_code, sum(t.qty) from t where not t.open group by t.item_code
$function$
;

CREATE OR REPLACE FUNCTION tandem.item_cost(p_code text, p_date date DEFAULT CURRENT_DATE, p_depth integer DEFAULT 0)
 RETURNS TABLE(cost numeric, partial numeric, missing text[], missing_names text[])
 LANGUAGE plpgsql
 STABLE ROWS 1
AS $function$
declare
  v_type text; v_price numeric; v_chart uuid; v_out numeric;
  v_sum numeric := 0; v_missing text[] := '{}'; v_all boolean := true;
  r record; s record;
begin
  if p_depth > 10 then
    return query select null::numeric, null::numeric, array['cycle:' || p_code],
      case when p_depth = 0 then tandem.missing_names(array['cycle:' || p_code]) end; return;
  end if;
  select item_type, cost_price into v_type, v_price from tandem.items where code = p_code;
  if not found then
    return query select null::numeric, null::numeric, array[p_code],
      case when p_depth = 0 then array[p_code] end; return;
  end if;
  if v_type in ('goods','service') then
    if v_price is null then
      return query select null::numeric, null::numeric, array[p_code],
        case when p_depth = 0 then tandem.missing_names(array[p_code]) end;
    else
      return query select v_price, v_price, '{}'::text[], case when p_depth = 0 then '{}'::text[] end;
    end if;
    return;
  end if;
  v_chart := tandem.active_chart(p_code, p_date);
  if v_chart is null then
    return query select null::numeric, null::numeric, array[p_code],
      case when p_depth = 0 then tandem.missing_names(array[p_code]) end; return;
  end if;
  select output_amount into v_out from tandem.charts where id = v_chart;
  for r in select ingredient_code, brutto from tandem.chart_lines where chart_id = v_chart loop
    select * into s from tandem.item_cost(r.ingredient_code, p_date, p_depth + 1);
    if s.cost is null then
      v_all := false;
      v_missing := v_missing || s.missing;
    else
      v_sum := v_sum + r.brutto * s.cost;
    end if;
  end loop;
  v_missing := (select coalesce(array_agg(distinct m), '{}'::text[]) from unnest(v_missing) m);
  return query select
    case when v_all then round(v_sum / v_out, 4) end,
    round(v_sum / v_out, 4),
    v_missing,
    case when p_depth = 0 then tandem.missing_names(v_missing) end;
end $function$
;

CREATE OR REPLACE FUNCTION tandem.item_names_text(p_codes text[])
 RETURNS text
 LANGUAGE sql
 STABLE
 SET search_path TO 'tandem', 'public'
AS $function$
  with u as (
    select c.code, min(c.ord) as ord from unnest(p_codes) with ordinality c(code, ord)
     where c.code is not null group by c.code
  ), n as (
    select coalesce(i.name, u.code) as name, row_number() over (order by u.ord) as rn, count(*) over () as cnt
      from u left join tandem.items i on i.code = u.code
  )
  select string_agg(n.name, ', ' order by n.rn) filter (where n.rn <= 3)
         || case when max(n.cnt) > 3 then ' и ещё ' || (max(n.cnt) - 3) else '' end
    from n
$function$
;

CREATE OR REPLACE FUNCTION tandem.item_price_origin(p_code text)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO 'tandem', 'public'
AS $function$
  select jsonb_build_object(
    'source_doc', (
      select jsonb_build_object('id', d.id, 'number', d.number, 'doc_date', d.doc_date, 'counteragent_name', ca.name)
        from tandem.items i
        join tandem.document_lines dl on dl.item_code = i.code and dl.line_kind = 'item' and dl.price = i.cost_price
        join tandem.documents d on d.id = dl.document_id and d.doc_type = 'invoice_in' and d.status = 'posted'
                               and d.doc_date = i.cost_date
        left join tandem.counteragents ca on ca.id = d.counteragent_id
        left join tandem.stores st on st.id = d.store_to
       where i.code = p_code and i.cost_source = 'document' and st.training is not true
       order by d.posted_at desc nulls last limit 1),
    'price_history', (
      select coalesce(jsonb_agg(h.j order by h.rn), '[]'::jsonb) from (
        select jsonb_build_object('doc_id', d.id, 'number', d.number, 'doc_date', d.doc_date,
                 'counteragent_name', ca.name, 'price', dl.price, 'qty', dl.qty) as j,
               row_number() over (order by d.doc_date desc, d.posted_at desc nulls last, d.number desc) as rn
          from tandem.document_lines dl
          join tandem.documents d on d.id = dl.document_id and d.doc_type = 'invoice_in' and d.status = 'posted'
          left join tandem.counteragents ca on ca.id = d.counteragent_id
          left join tandem.stores st on st.id = d.store_to
         where dl.item_code = p_code and dl.line_kind = 'item' and dl.price > 0 and st.training is not true
         order by d.doc_date desc, d.posted_at desc nulls last, d.number desc limit 5) h))
$function$
;

CREATE OR REPLACE FUNCTION tandem.jlist(p jsonb)
 RETURNS jsonb
 LANGUAGE sql
 IMMUTABLE
AS $function$
  select case when p is null or jsonb_typeof(p) = 'null' then '[]'::jsonb
              when jsonb_typeof(p) = 'array' then p end
$function$
;

CREATE OR REPLACE FUNCTION tandem.late_totals(p_point text, p_date date, p_closed timestamp with time zone)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
AS $function$
begin
  return (select jsonb_build_object('late_checks', count(*)::int, 'late_sum', coalesce(sum(c.total), 0),
                   'late_cash',     coalesce(sum(c.total) filter (where c.pay_kind = 'cash'), 0),
                   'late_kaspi',    coalesce(sum(c.total) filter (where c.pay_kind = 'kaspi_qr'), 0),
                   'late_card',     coalesce(sum(c.total) filter (where c.pay_kind = 'card'), 0),
                   'late_transfer', coalesce(sum(c.total) filter (where c.pay_kind = 'transfer'), 0))
            from tandem.checks c
           where p_closed is not null and c.point_id = p_point and c.check_date = p_date
             and c.status = 'active' and c.created_at > p_closed);
end $function$
;

CREATE OR REPLACE FUNCTION tandem.lead_upsert(payload jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'tandem', 'public'
AS $function$
declare
  v_dialog text := btrim(coalesce(payload->>'dialog_id', ''));
  v_start  timestamptz;
  v_last   timestamptz;
  v_phone  text := nullif(regexp_replace(coalesce(payload->>'phone', ''), '\D', '', 'g'), '');
  v_lang   text := case when payload->>'lang' = 'kz' then 'kz' else 'ru' end;
  a        jsonb := payload->'analysis';
  v_id     bigint;
begin
  if v_dialog = '' or length(v_dialog) > 200 then return tandem.err('validation', 'Нет диалога'); end if;
  begin
    v_start := (payload->>'episode_start')::timestamptz;
    v_last  := coalesce((payload->>'last_msg_at')::timestamptz, v_start);
  exception when others then return tandem.err('validation', 'Неверное время обращения'); end;
  if v_start is null then return tandem.err('validation', 'Нет времени обращения'); end if;
  if v_phone is not null and v_phone !~ '^[0-9]{10,15}$' then v_phone := null; end if;
  if a is not null and (coalesce(a->>'outcome', '') not in ('order', 'no_order', 'unclear', 'internal', 'followup')
                        or coalesce(a->>'stage', '') not in ('in_work', 'ignored', 'done')) then
    return tandem.err('validation', 'Итог разбора не из списка');
  end if;

  insert into tandem.wa_leads as l (dialog_id, episode_start, client_phone, client_name, lang, first_text, last_msg_at,
                                    msgs_in, msgs_out, first_reply_at, source)
  values (v_dialog, v_start, v_phone, left(nullif(btrim(payload->>'name'), ''), 200), v_lang,
          left(payload->>'first_text', 1000), v_last,
          greatest(coalesce(tandem.to_num(payload->>'msgs_in'), 0)::int, 0), greatest(coalesce(tandem.to_num(payload->>'msgs_out'), 0)::int, 0),
          nullif(payload->>'first_reply_at', '')::timestamptz, left(nullif(btrim(payload->>'source'), ''), 200))
  on conflict (dialog_id, episode_start) do update set
    client_phone   = coalesce(excluded.client_phone, l.client_phone),
    client_name    = coalesce(excluded.client_name, l.client_name),
    lang           = excluded.lang,
    first_text     = coalesce(l.first_text, excluded.first_text),
    last_msg_at    = greatest(l.last_msg_at, excluded.last_msg_at),
    msgs_in        = greatest(l.msgs_in, excluded.msgs_in),
    msgs_out       = greatest(l.msgs_out, excluded.msgs_out),
    first_reply_at = coalesce(l.first_reply_at, excluded.first_reply_at),
    source         = coalesce(excluded.source, l.source),
    updated_at     = now()
  returning id into v_id;

  if a is not null then
    update tandem.wa_leads set
      outcome     = a->>'outcome',
      stage       = a->>'stage',
      city        = left(nullif(btrim(a->>'city'), ''), 100),
      other_city  = coalesce((a->>'other_city')::boolean, false),
      items       = case when jsonb_typeof(a->'items') = 'array' then a->'items' else '[]'::jsonb end,
      total       = tandem.to_num(a->>'total'),
      total_menu  = tandem.to_num(a->>'total_menu'),
      kind        = case when a->>'kind' in ('delivery', 'pickup') then a->>'kind' end,
      for_date    = case when a->>'for_date' ~ '^\d{4}-\d{2}-\d{2}$' then (a->>'for_date')::date end,
      reason      = left(nullif(btrim(a->>'reason'), ''), 500),
      summary     = left(nullif(btrim(a->>'summary'), ''), 1000),
      model       = left(a->>'model', 100),
      analyzed_at = now(),
      updated_at  = now()
     where id = v_id;
  end if;
  return jsonb_build_object('ok', true, 'id', v_id);
end $function$
;

CREATE OR REPLACE FUNCTION tandem.like_escape(p text)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
AS $function$
  select replace(replace(replace(p, '\', '\\'), '%', '\%'), '_', '\_')
$function$
;

CREATE OR REPLACE FUNCTION tandem.local_now()
 RETURNS timestamp without time zone
 LANGUAGE sql
 STABLE
AS $function$ select (now() at time zone 'UTC') + interval '5 hours' $function$
;

CREATE OR REPLACE FUNCTION tandem.login_points(payload jsonb)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO 'tandem', 'public'
AS $function$
  -- Служебные zz_* - никогда: дымовые тесты входят по коду через API, а продавец по ошибке выбрал бы
  -- «ZZ_TEST_касса». Учебные точки - только экрану в режиме обучения (training: true - в браузере есть учётки
  -- обучения или это тестовая база) и точке, в которую этот телефон уже входил (keep). Экран без признака
  -- training (касса до своей правки) получает учебные точки, как раньше: иначе встали бы уроки кассы.
  select coalesce(jsonb_agg(jsonb_build_object('id', p.id, 'name', p.name, 'mode', p.mode, 'legal_entity', p.legal_entity)
                            order by p.sort_order), '[]'::jsonb)
    from tandem.points p
   where p.active and p.id not like 'zz\_%'
     and (not p.training
          or not (coalesce(payload, '{}'::jsonb) ? 'training')
          or coalesce(payload->>'training', '') = 'true'
          or p.id = coalesce(payload->>'keep', ''))
$function$
;

CREATE OR REPLACE FUNCTION tandem.menu_foodcost(p_point text DEFAULT NULL::text, p_date date DEFAULT CURRENT_DATE, p_group uuid DEFAULT NULL::uuid)
 RETURNS TABLE(code text, name text, group_name text, unit_id text, cost numeric, price numeric, markup_pct numeric, foodcost_pct numeric, over_limit boolean, missing text[], missing_names text[])
 LANGUAGE sql
 STABLE
AS $function$
  with recursive
  lim as (select coalesce((select value::numeric from tandem.settings where key = 'foodcost_alert'), 35) as v),
  dishes as (
    -- K2 (интегратор): у точки со своими ценами позиция без своей цены — без цены, как в её меню; цена по
    -- умолчанию там часто себестоимость из iiko и давала бы ложный фудкост.
    select i.code, i.name, g.name as group_name, i.unit_id,
           case when p_point is not null and exists (select 1 from tandem.item_prices x where x.point_id = p_point)
                then pp.price else coalesce(pp.price, i.price) end as price
    from tandem.items i
    left join tandem.item_groups g on g.id = i.group_id
    left join tandem.item_prices pp on p_point is not null and pp.point_id = p_point and pp.item_code = i.code
    where i.active and i.for_sale and i.item_type in ('dish','prepared')
      and (p_group is null or i.group_id = p_group)
  ),
  -- 46: ребро, ведущее обратно в путь (цикл), не отбрасывается — иначе блюдо получало «полную»
  -- себестоимость без доли зацикленного ПФ. Узел цикла помечается cyc, дальше не раскрывается
  -- и становится листом без цены: complete = false, в missing — 'cycle:<код>', как в item_cost.
  walk as (
    select d.code as root, d.code as node, 1::numeric as factor, 0 as depth, array[d.code] as path, false as cyc
    from dishes d
    union all
    select w.root, cl.ingredient_code, w.factor * cl.brutto / c.output_amount, w.depth + 1, w.path || cl.ingredient_code,
           cl.ingredient_code = any(w.path)
    from walk w
    join tandem.items i on i.code = w.node and i.item_type in ('dish','prepared')
    join tandem.charts c on c.id = tandem.active_chart(w.node, p_date)
    join tandem.chart_lines cl on cl.chart_id = c.id
    where w.depth < 10 and not w.cyc
  ),
  leaves as (
    select w.root, w.node, w.factor, i.item_type, i.cost_price, w.cyc
    from walk w join tandem.items i on i.code = w.node
    where w.cyc or i.item_type in ('goods','service') or tandem.active_chart(w.node, p_date) is null
       -- M6: обход обрывается на глубине 10 (walk выше), и без этого условия узел на границе
       -- просто исчезал бы из расчёта, а блюдо получало бы «полную» себестоимость по обрубку.
       -- Такой узел — лист без цены: complete становится false, а его код попадает в missing.
       or w.depth >= 10
  ),
  agg as (
    select root,
      sum(case when not cyc and item_type in ('goods','service') and cost_price is not null then factor * cost_price else 0 end) as partial,
      bool_and(not cyc and item_type in ('goods','service') and cost_price is not null) as complete,
      array_remove(array_agg(distinct case when cyc then 'cycle:' || node
                                           when not (item_type in ('goods','service') and cost_price is not null) then node end), null) as missing
    from leaves group by root
  )
  select d.code, d.name, d.group_name, d.unit_id,
    case when a.complete then round(a.partial, 2) end as cost,
    d.price,
    case when a.complete and a.partial > 0 and d.price is not null then round((d.price - a.partial) / a.partial * 100, 1) end as markup_pct,
    case when a.complete and d.price > 0 then round(a.partial / d.price * 100, 1) end as foodcost_pct,
    case when a.complete and d.price > 0 then a.partial / d.price * 100 > (select v from lim) else false end as over_limit,
    coalesce(a.missing, array[d.code]) as missing,
    tandem.missing_names(coalesce(a.missing, array[d.code])) as missing_names
  from dishes d left join agg a on a.root = d.code
  order by d.name
$function$
;

CREATE OR REPLACE FUNCTION tandem.missing_names(p_codes text[])
 RETURNS text[]
 LANGUAGE plpgsql
 STABLE
AS $function$
begin
  if p_codes is null or cardinality(p_codes) = 0 then return '{}'::text[]; end if;
  return (select coalesce(array_agg(case when u.m like 'cycle:%' then 'цикл: ' || coalesce(c.name, substr(u.m, 7))
                                         else coalesce(i.name, u.m) end order by u.o), '{}'::text[])
            from unnest(p_codes) with ordinality u(m, o)
            left join tandem.items i on i.code = u.m
            left join tandem.items c on u.m like 'cycle:%' and c.code = substr(u.m, 7));
end $function$
;

CREATE OR REPLACE FUNCTION tandem.missing_text(p_codes text[])
 RETURNS text
 LANGUAGE sql
 STABLE
 SET search_path TO 'tandem', 'public'
AS $function$
  with m as (
    select u.m, u.o, i.name, i.item_type, c.name as cyc_name
      from unnest(coalesce(p_codes, '{}'::text[])) with ordinality u(m, o)
      left join tandem.items i on i.code = u.m
      left join tandem.items c on u.m like 'cycle:%' and c.code = substr(u.m, 7)
  ), g as (
    select case when m like 'cycle:%' then 3 when item_type in ('dish','prepared') then 2
                when item_type is not null then 1 else 4 end as grp,
           case when m like 'cycle:%' then '«' || coalesce(cyc_name, substr(m, 7)) || '»'
                when item_type in ('dish','prepared') then '«' || name || '»'
                when item_type is not null then name else m end as label, o
      from m
  ), n as (select g.*, row_number() over (partition by grp order by o) rn from g)
  select nullif(string_agg(t, '; ' order by grp), '') from (
    select grp, case grp when 1 then 'нет цены у: ' when 2 then 'нет техкарты у ' when 3 then 'цикл через '
                         else 'нет в справочнике: ' end
           || string_agg(label, ', ' order by o) filter (where rn <= 5)
           || case when count(*) > 5 then ' и ещё ' || (count(*) - 5) else '' end as t
      from n group by grp) x
$function$
;

CREATE OR REPLACE FUNCTION tandem.move_step(p_qty0 numeric, p_val0 numeric, p_avg0 numeric, p_qty numeric, p_cost numeric, OUT o_adj numeric, OUT o_qty numeric, OUT o_val numeric, OUT o_avg numeric)
 RETURNS record
 LANGUAGE plpgsql
 IMMUTABLE
AS $function$
begin
  o_adj := 0;
  o_qty := p_qty0 + p_qty;
  if p_qty > 0 then
    if p_qty0 <= 0 then
      o_adj := round(p_qty0 * p_cost - p_val0, 2);
      o_val := p_val0 + o_adj + p_qty * p_cost;
      o_avg := p_cost;
    else
      o_val := p_val0 + p_qty * p_cost;
      if o_val / o_qty > 0 then
        o_avg := round(o_val / o_qty, 4);
      else
        o_adj := round(p_qty0 * p_cost - p_val0, 2);
        o_val := o_val + o_adj;
        o_avg := p_cost;
      end if;
    end if;
  else
    o_val := p_val0 + p_qty * p_cost;
    o_avg := p_avg0;
  end if;
end $function$
;

CREATE OR REPLACE FUNCTION tandem.next_doc_number(p_type text, p_date date)
 RETURNS text
 LANGUAGE plpgsql
AS $function$
declare v_no int; v_year int := extract(year from p_date)::int; v_pref text;
begin
  v_pref := case p_type when 'invoice_in' then 'ПН' when 'invoice_out' then 'РН' when 'transfer' then 'ПМ'
                        when 'writeoff' then 'СП' when 'production' then 'АП' when 'inventory' then 'ИН'
                        when 'sale' then 'ПД' when 'resort' then 'ПС' else 'ДК' end;
  insert into tandem.doc_counters (doc_type, year, last_no) values (p_type, v_year, 1)
    on conflict (doc_type, year) do update set last_no = tandem.doc_counters.last_no + 1
    returning last_no into v_no;
  return v_pref || '-' || v_year || '-' || lpad(v_no::text, 6, '0');
end $function$
;

CREATE OR REPLACE FUNCTION tandem.num_clean(p text)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
AS $function$
  select replace(regexp_replace(coalesce(p, ''), '[[:space:]\u00a0\u2007\u2009\u202f]', '', 'g'), ',', '.')
$function$
;

CREATE OR REPLACE FUNCTION tandem.num_ok(p text)
 RETURNS boolean
 LANGUAGE plpgsql
 IMMUTABLE
AS $function$
declare
  v text := tandem.num_clean(p);
begin
  return v = '' or (length(v) <= 24 and v ~ '^[+-]?([0-9]+([.][0-9]*)?|[.][0-9]+)$');
end $function$
;

CREATE OR REPLACE FUNCTION tandem.office_can(p_role text, p_section text, p_action text)
 RETURNS boolean
 LANGUAGE sql
 STABLE
AS $function$
  select exists (select 1 from tandem.role_permissions
                 where role = p_role and section = p_section and action = p_action)
$function$
;

CREATE OR REPLACE FUNCTION tandem.office_charts(action text, payload jsonb, v_user tandem.users)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'tandem', 'public'
AS $function$
declare
  v_code   text := payload->>'code';
  v_id     uuid := nullif(payload->>'id','')::uuid;
  v_date   date;
  v_q      text := btrim(coalesce(payload->>'q',''));
  v_page   int  := greatest(coalesce((payload->>'page')::int, 1), 1);
  v_only   text := nullif(payload->>'only','');
  v_group  uuid := nullif(payload->>'group_id','')::uuid;
  v_total  int; v_rows jsonb; v_type text; v_from date; v_to date; v_out numeric;
  v_prev   uuid; v_line jsonb; v_ing text; v_ing_type text; v_active boolean;
  v_chart  uuid; v_item jsonb; v_versions jsonb; v_lines jsonb; v_cost record;
  v_csv    text; v_limit numeric;
  -- Q: «где используется» — ингредиент по названию (каждое слово), коду или артикулу
  v_ing_q  text := btrim(coalesce(payload->>'ingredient',''));
  v_ing_w  text[];
  v_name   text; v_ing_name text; v_used int; v_left boolean;
begin
  -- 45/49: дата из payload — строго ГГГГ-ММ-ДД (tandem.chart_date). Разбирается здесь, а не в
  -- объявлениях: ошибку из объявлений обработчик функции не ловит, и наружу ушла бы голая 500.
  v_date := coalesce(tandem.chart_date(payload->>'date'), current_date);

  -- ---------- список ----------
  if action = 'charts_list' then
    v_limit := coalesce((select value::numeric from tandem.settings where key = 'foodcost_alert'), 35);
    v_ing_w := array(select w from regexp_split_to_table(lower(v_ing_q), '\s+') w where w <> '');
    with ing as (
      -- Q (tech6): «где используется». Ингредиент — по коду, артикулу (с ведущими нулями и без, как
      -- в отчётах iiko) или по названию: каждое слово запроса — в названии («триммер» найдёт
      -- «Мясо говядина триммер»). Пустой запрос — фильтра нет.
      select ii.code, ii.name from tandem.items ii
       where v_ing_q <> ''
         and (ii.code = v_ing_q or ii.artikul = v_ing_q
              or (v_ing_q ~ '^[0-9]+$' and ltrim(v_ing_q, '0') <> '' and ltrim(ii.artikul, '0') = ltrim(v_ing_q, '0'))
              or not exists (select 1 from unnest(v_ing_w) w where ii.name not ilike '%' || tandem.like_escape(w) || '%'))
    ),
    base as (
      select i.code, i.name, i.item_type, i.unit_id, g.name as group_name, i.price,
             tandem.active_chart(i.code, current_date) as chart_id
      from tandem.items i left join tandem.item_groups g on g.id = i.group_id
      where i.active and i.item_type in ('dish','prepared')
        and (v_q = '' or i.name ilike '%' || v_q || '%' or i.code = v_q)
        and (v_group is null or i.group_id = v_group)
        -- ингредиент ищется в действующей и будущих версиях карты: закрытая версия уже ничего не списывает
        and (v_ing_q = '' or exists (
              select 1 from tandem.charts c2 join tandem.chart_lines cl2 on cl2.chart_id = c2.id
               where c2.item_code = i.code and (c2.date_to is null or c2.date_to >= current_date)
                 and cl2.ingredient_code in (select code from ing)))
    ),
    -- Себестоимость считается рекурсивно, поэтому её берут только для страницы (join ниже).
    -- Исключение — фильтр «с картой, но без себестоимости»: он без расчёта не работает.
    no_cost as (
      select b.*
      from base b
      left join lateral tandem.item_cost(b.code, current_date) k on true
      where v_only = 'no_cost' and b.chart_id is not null and k.cost is null
    ),
    flt as (
      select * from base where v_only is null or (v_only = 'no_chart' and chart_id is null)
      union all
      select * from no_cost
    ),
    page as (
      select f.*, count(*) over () as total_cnt
      from flt f order by f.name limit 200 offset (v_page - 1) * 200
    )
    select coalesce(max(p.total_cnt), 0),
           coalesce(jsonb_agg(jsonb_build_object(
             'code', p.code, 'name', p.name, 'item_type', p.item_type, 'unit_id', p.unit_id,
             'group_name', p.group_name, 'chart_id', p.chart_id, 'date_from', c.date_from,
             'output_amount', c.output_amount, 'cost', k.cost, 'price', p.price,
             'foodcost_pct', case when k.cost is not null and p.price > 0
                               then round(k.cost / p.price * 100, 1) end,
             'over_limit', case when k.cost is not null and p.price > 0
                             then k.cost / p.price * 100 > v_limit else false end,
             'missing_count', coalesce((select count(*) from unnest(k.missing) m where m <> p.code), 0),
             -- Q (tech11): у карты есть версия, которая вступит в силу позже, — «есть версия с ДД.ММ»
             'next_from', (select min(c3.date_from) from tandem.charts c3 where c3.item_code = p.code and c3.date_from > current_date),
             -- при поиске «где используется» — какие из найденных ингредиентов стоят в карте (до 3)
             'ingredient_names', case when v_ing_q <> '' then (
                 select to_jsonb(array_agg(x.name order by x.name)) from (
                   select distinct ii.name from tandem.charts c4 join tandem.chart_lines cl4 on cl4.chart_id = c4.id
                     join tandem.items ii on ii.code = cl4.ingredient_code
                    where c4.item_code = p.code and (c4.date_to is null or c4.date_to >= current_date)
                      and ii.code in (select code from ing) order by ii.name limit 3) x) end)
             order by p.name), '[]'::jsonb)
      into v_total, v_rows
      from page p
      left join tandem.charts c on c.id = p.chart_id
      left join lateral tandem.item_cost(p.code, current_date) k on true;
    return jsonb_build_object('ok', true, 'total', v_total, 'page', v_page,
      'pages', greatest(ceil(v_total / 200.0)::int, 1), 'limit', v_limit, 'rows', v_rows);
  end if;

  -- ---------- карточка ----------
  if action = 'chart_get' then
    select item_type into v_type from tandem.items where code = v_code;
    if v_type is null then return tandem.err('not_found', 'Позиция не найдена'); end if;
    if v_id is not null then
      -- I3: запросили конкретную версию — дальше всё считается на её дату начала. Иначе строки
      -- брали цену ингредиента на сегодня, а итог — на дату версии, и они расходились.
      select id, date_from into v_chart, v_date from tandem.charts where id = v_id and item_code = v_code;
      if v_chart is null then return tandem.err('not_found', 'Версия карты не найдена у этой позиции'); end if;
    else
      v_chart := tandem.active_chart(v_code, v_date);
    end if;
    select jsonb_build_object('code', i.code, 'name', i.name, 'item_type', i.item_type,
             'unit_id', i.unit_id, 'price', i.price)
      into v_item from tandem.items i where i.code = v_code;
    -- Q (tech3): from_iiko — карта пришла из iiko (iiko_id не пуст). source после правки в офисе
    -- становится 'office', а происхождение остаётся: chart_save iiko_id не трогает.
    select coalesce(jsonb_agg(jsonb_build_object('id', id, 'date_from', date_from, 'date_to', date_to,
             'source', source, 'from_iiko', iiko_id is not null) order by date_from desc), '[]'::jsonb)
      into v_versions from tandem.charts where item_code = v_code;
    if v_chart is null then
      return jsonb_build_object('ok', true, 'item', v_item, 'chart', null::jsonb,
        'cost', null::numeric, 'partial', null::numeric,
        'missing', to_jsonb(array[v_code]), 'missing_names', to_jsonb(tandem.missing_names(array[v_code])),
        'missing_text', tandem.missing_text(array[v_code]), 'versions', v_versions);
    end if;
    select coalesce(jsonb_agg(jsonb_build_object(
        'id', cl.id, 'ingredient_code', cl.ingredient_code, 'name', i.name, 'unit', i.unit_id,
        'item_type', i.item_type, 'brutto', cl.brutto, 'netto', cl.netto, 'output', cl.output,
        'note', cl.note, 'ing_cost', k.cost,
        'line_cost', case when k.cost is not null then round(cl.brutto * k.cost, 4) end,
        'cold_loss_pct', case when cl.brutto > 0 then round((cl.brutto - cl.netto) / cl.brutto * 100, 1) end,
        'hot_loss_pct',  case when cl.netto  > 0 then round((cl.netto - cl.output) / cl.netto  * 100, 1) end)
        order by cl.sort_order, i.name), '[]'::jsonb)
      into v_lines
      from tandem.chart_lines cl join tandem.items i on i.code = cl.ingredient_code
      left join lateral tandem.item_cost(cl.ingredient_code, v_date) k on true
      where cl.chart_id = v_chart;
    -- одна дата на всю карточку: v_date выше подменён датой версии, если её спросили по id
    select * into v_cost from tandem.item_cost(v_code, v_date);
    return jsonb_build_object('ok', true, 'item', v_item,
      'chart', (select jsonb_build_object('id', c.id, 'date_from', c.date_from, 'date_to', c.date_to,
                  'output_amount', c.output_amount, 'technology', c.technology, 'note', c.note,
                  'source', c.source, 'from_iiko', c.iiko_id is not null, 'lines', v_lines)
                from tandem.charts c where c.id = v_chart),
      'cost', v_cost.cost, 'partial', v_cost.partial, 'missing', to_jsonb(v_cost.missing),
      'missing_names', to_jsonb(v_cost.missing_names), 'missing_text', tandem.missing_text(v_cost.missing),
      'versions', v_versions);
  end if;

  -- ---------- сохранение ----------
  if action = 'chart_save' then
    select item_type into v_type from tandem.items where code = v_code and active;
    if v_type is null then return tandem.err('not_found', 'Позиция не найдена или выключена'); end if;
    if v_type not in ('dish','prepared') then
      return tandem.err('validation', 'Техкарта бывает только у блюда или полуфабриката');
    end if;
    v_from := tandem.chart_date(payload->>'date_from');
    v_to   := tandem.chart_date(payload->>'date_to');
    v_out  := nullif(payload->>'output_amount','')::numeric;
    if v_from is null then return tandem.err('validation', 'Укажите дату начала действия'); end if;
    if v_to is not null and v_to < v_from then return tandem.err('validation', 'Дата окончания раньше начала'); end if;
    if v_out is null or v_out <= 0 then return tandem.err('validation', 'Выход должен быть больше нуля'); end if;
    if jsonb_typeof(payload->'lines') <> 'array' or jsonb_array_length(payload->'lines') = 0 then
      return tandem.err('validation', 'В карте нет ни одной строки');
    end if;
    -- строки: ингредиент существует, активен, не само блюдо, не ведёт обратно к блюду.
    -- 46: цикл ищется на весь период карты [v_from, v_to], а не только на дату начала: версия ПФ,
    -- вступающая в силу позже, может замкнуть круг уже внутри периода.
    -- Q2 (tech10): в текстах — названия позиций, а не коды: «Нетто больше брутто в строке 56» человеку
    -- ничего не говорит.
    select name into v_name from tandem.items where code = v_code;
    for v_line in select * from jsonb_array_elements(payload->'lines') loop
      v_ing := v_line->>'ingredient_code';
      v_ing_type := null;
      select item_type, active, name into v_ing_type, v_active, v_ing_name from tandem.items where code = v_ing;
      if v_ing_type is null then return tandem.err('validation', 'Ингредиент не найден в справочнике (код ' || coalesce(v_ing,'—') || ') — обновите страницу'); end if;
      if not v_active then return tandem.err('validation', 'Ингредиент «' || v_ing_name || '» выключен — включите его в номенклатуре или уберите из карты'); end if;
      if v_ing = v_code then return tandem.err('validation', 'Блюдо не может входить само в себя'); end if;
      if v_ing_type in ('dish','prepared') and tandem.chart_reaches_during(v_ing, v_code, v_from, v_to) then
        return tandem.err('validation', 'Цикл: «' || v_ing_name || '» уже содержит «' || v_name || '»');
      end if;
      if coalesce((v_line->>'brutto')::numeric, -1) < 0 or coalesce((v_line->>'netto')::numeric, -1) < 0
         or coalesce((v_line->>'output')::numeric, -1) < 0 then
        return tandem.err('validation', 'Брутто, нетто и выход у «' || v_ing_name || '» должны быть числами не меньше нуля');
      end if;
      if (v_line->>'netto')::numeric > (v_line->>'brutto')::numeric then
        return tandem.err('validation', 'Нетто больше брутто у «' || v_ing_name || '»');
      end if;
    end loop;
    -- пересечение дат с другой картой этого блюда
    if exists (select 1 from tandem.charts c where c.item_code = v_code and (v_id is null or c.id <> v_id)
               and daterange(c.date_from, c.date_to, '[]') && daterange(v_from, v_to, '[]')) then
      return tandem.err('validation', 'На эти даты уже действует другая версия — закройте её датой или выберите другую дату начала');
    end if;
    if v_id is null then
      insert into tandem.charts (item_code, date_from, date_to, output_amount, technology, note, source, created_by, updated_by)
        values (v_code, v_from, v_to, v_out, payload->>'technology', payload->>'note', 'office', v_user.id, v_user.id)
        returning id into v_id;
    else
      -- I1: правка карты из iiko делает её офисной — перенос её больше не трогает. iiko_id
      -- сохраняется: по нему повторный перенос узнаёт карту и пропускает как «правлена в офисе».
      -- M4: technology и note меняются только когда ключ пришёл в payload — иначе точечное
      -- сохранение (фронт передаёт не всю карточку) молча стирало бы описание и примечание.
      update tandem.charts set date_from = v_from, date_to = v_to, output_amount = v_out,
        technology = case when payload ? 'technology' then payload->>'technology' else technology end,
        note = case when payload ? 'note' then payload->>'note' else note end,
        source = 'office',
        updated_by = v_user.id, updated_at = now()
        where id = v_id and item_code = v_code;
      if not found then return tandem.err('not_found', 'Карта не найдена'); end if;
      delete from tandem.chart_lines where chart_id = v_id;
    end if;
    insert into tandem.chart_lines (chart_id, ingredient_code, brutto, netto, output, sort_order, note)
      select v_id, x->>'ingredient_code', (x->>'brutto')::numeric, (x->>'netto')::numeric,
             (x->>'output')::numeric, (ord - 1)::int, nullif(x->>'note','')
      from jsonb_array_elements(payload->'lines') with ordinality as t(x, ord);
    return jsonb_build_object('ok', true, 'id', v_id);
  end if;

  -- ---------- новая версия с даты ----------
  if action = 'chart_new_version' then
    v_from := tandem.chart_date(payload->>'date_from');
    if v_from is null then return tandem.err('validation', 'Укажите дату начала новой версии'); end if;
    v_prev := tandem.active_chart(v_code, v_from - 1);
    if v_prev is null then
      return tandem.err('validation', 'Нет действующей карты, которую можно продолжить — создайте карту обычным сохранением');
    end if;
    if exists (select 1 from tandem.charts where item_code = v_code and date_from >= v_from) then
      return tandem.err('validation', 'Уже есть версия с более поздней датой начала');
    end if;
    -- 46: новая версия продлевает состав прежней на [v_from, ∞) — если прежняя была закрыта раньше,
    -- это новый для неё период, и цикл проверяется на нём так же, как при сохранении
    for v_ing in select cl.ingredient_code from tandem.chart_lines cl join tandem.items i on i.code = cl.ingredient_code
                  where cl.chart_id = v_prev and i.item_type in ('dish','prepared') loop
      if tandem.chart_reaches_during(v_ing, v_code, v_from, null) then
        return tandem.err('validation', 'Цикл: «' || (select name from tandem.items where code = v_ing)
                                        || '» уже содержит «' || (select name from tandem.items where code = v_code) || '»');
      end if;
    end loop;
    update tandem.charts set date_to = v_from - 1, updated_by = v_user.id, updated_at = now() where id = v_prev;
    insert into tandem.charts (item_code, date_from, date_to, output_amount, technology, note, source, created_by, updated_by)
      select item_code, v_from, null, output_amount, technology, note, 'office', v_user.id, v_user.id
      from tandem.charts where id = v_prev returning id into v_id;
    insert into tandem.chart_lines (chart_id, ingredient_code, brutto, netto, output, sort_order, note)
      select v_id, ingredient_code, brutto, netto, output, sort_order, note
      from tandem.chart_lines where chart_id = v_prev;
    return jsonb_build_object('ok', true, 'id', v_id);
  end if;

  -- ---------- удаление ----------
  if action = 'chart_delete' then
    select item_code, date_from into v_code, v_from from tandem.charts where id = v_id and source = 'office';
    if v_code is null then
      return tandem.err('validation', 'Удалять можно только карты, созданные в бэк-офисе; карты из iiko закрываются датой');
    end if;
    if exists (select 1 from tandem.charts where item_code = v_code and date_from > v_from) then
      return tandem.err('validation', 'После этой версии есть более поздние — удалите сначала их');
    end if;
    select name into v_name from tandem.items where code = v_code;
    -- Q (tech3): в скольких картах других блюд стоит эта позиция (полуфабрикат) — в действующих и будущих
    -- версиях у включённых блюд, как считает «Готовность» (quality_report, «стоит в N карт.»).
    select count(distinct c.item_code) into v_used
      from tandem.chart_lines cl
      join tandem.charts c on c.id = cl.chart_id and c.item_code <> v_code and (c.date_to is null or c.date_to >= current_date)
      join tandem.items d on d.code = c.item_code and d.active
     where cl.ingredient_code = v_code;
    -- Единственная версия: без неё блюдо остаётся без карты, и продажа молча списывает само блюдо
    -- (так одним подтверждением терялась правленная карта «Манты» из iiko).
    if not exists (select 1 from tandem.charts where item_code = v_code and id <> v_id) then
      return tandem.err('validation', 'Это единственная версия карты: блюдо останется без техкарты, и продажи будут списывать само блюдо. Закройте карту датой или замените новой версией'
        || case when v_used > 0 then '. «' || v_name || '» стоит в картах других блюд (' || v_used || ') — у них тоже перестанет считаться себестоимость' else '' end);
    end if;
    -- Останется ли действующая карта: прежняя версия, закрытая днём раньше этой, снова откроется
    -- (см. ниже); иначе — другая версия, которая действует сегодня или позже.
    v_left := exists (select 1 from tandem.charts where item_code = v_code and id <> v_id
                       and (date_to = v_from - 1 or date_to is null or date_to >= current_date));
    if v_used > 0 and not v_left then
      return tandem.err('validation', 'После удаления у «' || v_name || '» не останется действующей техкарты, а «' || v_name
        || '» стоит в картах других блюд (' || v_used || '): их продажи будут списывать «' || v_name
        || '» как есть, себестоимость перестанет считаться. Закройте карту датой или замените новой версией');
    end if;
    -- 46: предыдущая версия ниже снова открывается — на [v_from, ∞) её состав не должен замыкать круг
    select id into v_prev from tandem.charts where item_code = v_code and date_to = v_from - 1;
    for v_ing in select cl.ingredient_code from tandem.chart_lines cl join tandem.items i on i.code = cl.ingredient_code
                  where cl.chart_id = v_prev and i.item_type in ('dish','prepared') loop
      if tandem.chart_reaches_during(v_ing, v_code, v_from, null) then
        return tandem.err('validation', 'Цикл: после удаления снова действовала бы прежняя версия, а «'
          || (select name from tandem.items where code = v_ing) || '» уже содержит «' || v_name || '»');
      end if;
    end loop;
    delete from tandem.charts where id = v_id;
    -- предыдущая версия, закрытая ради удалённой, снова становится открытой
    update tandem.charts set date_to = null where item_code = v_code and date_to = v_from - 1
      and not exists (select 1 from tandem.charts c2 where c2.item_code = v_code and c2.date_from > v_from - 1);
    return jsonb_build_object('ok', true);
  end if;

  -- ---------- отчёт ----------
  if action = 'foodcost_report' then
    v_limit := coalesce((select value::numeric from tandem.settings where key = 'foodcost_alert'), 35);
    -- Q2 (tech9): заголовки CSV — по-русски, в последней колонке — названия того, без чего себестоимость
    -- не считается (раньше — коды). Строки rows несут и missing, и missing_names (to_jsonb строки).
    select coalesce(jsonb_agg(to_jsonb(m)), '[]'::jsonb),
           'Код;Название;Группа;Ед.;Себестоимость;Цена;Наценка, %;Фудкост, %;Выше порога;Нет цены или техкарты' || E'\n' ||
           -- S-R3: текстовые ячейки - через csv_text: «;» не ломает колонки, = + - @ в начале не формула
           coalesce(string_agg(concat_ws(';', m.code, tandem.csv_text(m.name),
             tandem.csv_text(m.group_name), coalesce(m.unit_id, ''),
             -- 74: десятичная запятая — как в остальных выгрузках; русский Excel с «;» читает
             -- «28.6» как дату или текст
             coalesce(replace(m.cost::text, '.', ','), ''), coalesce(replace(m.price::text, '.', ','), ''),
             coalesce(replace(m.markup_pct::text, '.', ','), ''),
             coalesce(replace(m.foodcost_pct::text, '.', ','), ''), case when m.over_limit then 'да' else '' end,
             -- V26: через « | », как и прежние коды: так ячейка не похожа на число ни при каких названиях
             tandem.csv_text(array_to_string(m.missing_names, ' | '))), E'\n'), '')
      into v_rows, v_csv
      from tandem.menu_foodcost(nullif(payload->>'point_id',''), v_date, v_group) m;
    return jsonb_build_object('ok', true, 'rows', v_rows, 'limit', v_limit, 'csv', v_csv);
  end if;

  return tandem.err('unknown_action', 'Неизвестное действие: ' || action);
exception
  -- charts_no_overlap ловится проверкой выше; сюда доходят только гонки двух правок разом.
  when exclusion_violation then
    return tandem.err('validation', 'На эти даты уже действует другая версия этой карты');
  when invalid_datetime_format or datetime_field_overflow then
    return tandem.err('validation', 'Дата — в формате ГГГГ-ММ-ДД');
end $function$
;

CREATE OR REPLACE FUNCTION tandem.office_clients(action text, payload jsonb, v_user tandem.users)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'tandem', 'public'
AS $function$
declare
  v_code  text := nullif(btrim(coalesce(payload->>'item_code', '')), '');
  v_price numeric;
  v_min   numeric;
  v_step  numeric;
  v_unit  text := coalesce(nullif(payload->>'unit_label', ''), 'шт');
  v_kind  text := coalesce(nullif(payload->>'ready_kind', ''), 'stock');
  k text; v text;
begin
  if action like 'corder%' then return tandem.office_corders(action, payload, v_user); end if;

  if action = 'cmenu_list' then
    return jsonb_build_object('ok', true, 'settings', tandem.client_settings(),
      'rows', coalesce((select jsonb_agg(tandem.cmenu_json(m) order by m.section, m.sort_order, m.title_ru) from tandem.order_menu m), '[]'::jsonb));
  end if;

  if action = 'cmenu_save' then
    if v_code is null or not exists (select 1 from tandem.items where code = v_code and active and for_sale) then
      return tandem.err('validation', 'Позиция не найдена или не в продаже — в меню заказов только то, что продаётся'); end if;
    v_price := tandem.to_num(payload->>'price');
    if v_price is null or v_price <= 0 then return tandem.err('validation', 'Цена для заказов — число больше нуля'); end if;
    if nullif(btrim(coalesce(payload->>'title_ru', '')), '') is null then return tandem.err('validation', 'Название для клиента обязательно'); end if;
    if v_unit not in ('кг', 'шт', 'сет') then return tandem.err('validation', 'Единица — кг, шт или сет'); end if;
    if v_kind not in ('fresh', 'stock') then return tandem.err('validation', 'Готовность — «печём под заказ» или «с витрины»'); end if;
    v_min := coalesce(tandem.to_num(payload->>'min_qty'), 1);
    v_step := coalesce(tandem.to_num(payload->>'step'), 1);
    if v_min <= 0 or v_step <= 0 then return tandem.err('validation', 'Минимум и шаг — больше нуля'); end if;
    if v_unit <> 'кг' and (v_min <> trunc(v_min) or v_step <> trunc(v_step)) then
      return tandem.err('validation', 'У штучного и сетов минимум и шаг — целые'); end if;
    insert into tandem.order_menu as m (item_code, title_ru, title_kz, composition_ru, composition_kz, unit_label, price,
                                        min_qty, step, section, ready_kind, sort_order, active, updated_at, updated_by, shop_only)   /* 0082 */
    values (v_code, btrim(payload->>'title_ru'), nullif(btrim(coalesce(payload->>'title_kz', '')), ''),
            nullif(btrim(coalesce(payload->>'composition_ru', '')), ''), nullif(btrim(coalesce(payload->>'composition_kz', '')), ''),
            v_unit, v_price, v_min, v_step, coalesce(nullif(btrim(coalesce(payload->>'section', '')), ''), 'Выпечка'), v_kind,
            coalesce((payload->>'sort_order')::int, 0), coalesce((payload->>'active')::boolean, true), now(), v_user.login, coalesce(payload->>'shop_only', '') = 'true')
    on conflict (item_code) do update set
      title_ru = excluded.title_ru, title_kz = excluded.title_kz, composition_ru = excluded.composition_ru,
      composition_kz = excluded.composition_kz, unit_label = excluded.unit_label, price = excluded.price,
      min_qty = excluded.min_qty, step = excluded.step, section = excluded.section, ready_kind = excluded.ready_kind,
      sort_order = excluded.sort_order, active = excluded.active, updated_at = now(), updated_by = excluded.updated_by,
      shop_only = case when payload ? 'shop_only' then excluded.shop_only else m.shop_only end,
      -- смена цены снимает отметку «сверена»: новую цену кто-то должен подтвердить заново
      price_checked_at = case when m.price = excluded.price then m.price_checked_at end,
      price_checked_by = case when m.price = excluded.price then m.price_checked_by end;
    return jsonb_build_object('ok', true, 'row', (select tandem.cmenu_json(x) from tandem.order_menu x where x.item_code = v_code));
  end if;

  if action = 'cmenu_check' then
    -- сверяют цену, которую человек видел: если её успели поменять, отметка не ставится
    v_price := tandem.to_num(payload->>'price');
    update tandem.order_menu set price_checked_at = now(), price_checked_by = left(v_user.name, 100)
     where item_code = v_code and price = v_price;
    if not found then
      if exists (select 1 from tandem.order_menu where item_code = v_code) then
        return tandem.err('conflict', 'Цена изменилась или не передана — обновите список и сверьте заново'); end if;
      return tandem.err('not_found', 'Позиции нет в меню заказов'); end if;
    return jsonb_build_object('ok', true, 'row', (select tandem.cmenu_json(x) from tandem.order_menu x where x.item_code = v_code));
  end if;

  if action = 'cmenu_stop' then
    return tandem.cmenu_stop(v_code, payload->>'until', v_user.login);
  end if;

  if action = 'client_settings_save' then
    if v_user.role not in ('owner', 'admin') then return tandem.err('forbidden', 'Настройки заказов меняют собственник и администратор'); end if;
    if jsonb_typeof(payload->'values') is distinct from 'object' then return tandem.err('validation', 'Нет значений'); end if;
    for k, v in select key, btrim(coalesce(value, '')) from jsonb_each_text(payload->'values') loop
      if k in ('client_fresh_cutoff', 'client_fresh_ready', 'client_hours_from', 'client_hours_to') then
        if v !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$' then return tandem.err('validation', 'Время — ЧЧ:ММ: ' || k); end if;
      elsif k in ('stock_ready_minutes', 'client_min_order', 'client_max_days_ahead', 'client_confirm_remind_min', 'client_confirm_client_notice_min') then
        if v !~ '^[0-9]{1,7}$' then return tandem.err('validation', 'Целое число: ' || k); end if;
      elsif k = 'client_prepay_rule' then
        if v not in ('off', 'fresh') and v !~ '^from_sum:[0-9]{1,7}$' then return tandem.err('validation', 'Предоплата — off, fresh или from_sum:N'); end if;
      elsif k = 'client_pickup_points' then
        if v = '' or exists (select 1 from unnest(string_to_array(replace(v, ' ', ''), ',')) p(id)
                              where not exists (select 1 from tandem.points x where x.id = p.id)) then
          return tandem.err('validation', 'Точки выдачи — коды существующих точек через запятую'); end if;
      elsif k in ('client_delivery_text', 'client_payment_methods') then
        if length(v) > 300 then return tandem.err('validation', 'Не длиннее 300 знаков: ' || k); end if;
      elsif k = 'client_faq' then
        if length(v) > 6000 then return tandem.err('validation', 'Частые вопросы - не длиннее 6000 знаков'); end if;
      elsif k in ('kaspi_details_ru', 'kaspi_details_kz', 'couriers') then
        if length(v) > 500 then return tandem.err('validation', 'Не длиннее 500 знаков: ' || k); end if;
      else
        return tandem.err('validation', 'Неизвестная настройка: ' || k);
      end if;
    end loop;
    insert into tandem.settings (key, value)
      select key, btrim(coalesce(value, '')) from jsonb_each_text(payload->'values')
    on conflict (key) do update set value = excluded.value;
    return jsonb_build_object('ok', true, 'settings', tandem.client_settings());
  end if;

  return tandem.err('unknown_action', 'Неизвестное действие: ' || action);
end $function$
;

CREATE OR REPLACE FUNCTION tandem.office_corders(action text, payload jsonb, v_user tandem.users)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'tandem', 'public'
AS $function$
declare v_id bigint := tandem.to_num(payload->>'id')::bigint;
begin
  if action = 'corder_list' then
    return jsonb_build_object('ok', true, 'orders', coalesce((select jsonb_agg(tandem.corder_json(o.id) order by o.for_date desc, o.ready_by, o.no)
      from tandem.client_orders o
     where o.for_date between coalesce(tandem.to_date(payload->>'date_from'), tandem.local_now()::date) and coalesce(tandem.to_date(payload->>'date_to'), tandem.local_now()::date)
       and (nullif(payload->>'point_id', '') is null or o.point_id = payload->>'point_id')
       and (nullif(payload->>'status', '') is null or o.status = payload->>'status')
       -- 0048: учебная учётка видит только заказы учебных точек — телефоны и адреса настоящих клиентов ей закрыты
       and (not v_user.training or o.point_id in (select id from tandem.points where training))), '[]'::jsonb));
  end if;
  if action = 'corder_get' then
    if not exists (select 1 from tandem.client_orders where id = v_id
                    and (not v_user.training or point_id in (select id from tandem.points where training))) then
      return tandem.err('not_found', 'Заказ не найден'); end if;
    return jsonb_build_object('ok', true, 'order', tandem.corder_json(v_id),
      'events', (select coalesce(jsonb_agg(jsonb_build_object('at', e.at, 'status_from', e.status_from, 'status_to', e.status_to,
                   'status_name', tandem.corder_status_name(e.status_to), 'by_kind', e.by_kind, 'by_name', e.by_name, 'payload', e.payload) order by e.id), '[]'::jsonb)
                 from tandem.client_order_events e where e.order_id = v_id));
  end if;
  if action = 'corder_docs_save' then
    if not tandem.office_can(v_user.role, 'doc:production', 'edit') then return tandem.err('forbidden', 'Нет прав на акт производства'); end if;
    begin
      return tandem.corder_make_docs(tandem.to_date(payload->>'for_date'), v_user,   /* 0079 */
               case when coalesce(payload->>'store_id', '') ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
                         and tandem.user_store_ok(v_user.id, (payload->>'store_id')::uuid) then (payload->>'store_id')::uuid end);
    exception when raise_exception then
      return tandem.err('validation', sqlerrm);   -- 0066: «Акт по заказам клиентов не создан: …»
    end;
  end if;
  if action = 'corder_cal_get' then   /* 0081 */
    return tandem.corder_month(nullif(payload->>'point_id', ''), payload->>'month', coalesce(v_user.training, false));
  end if;
  if action = 'corder_day_get' then
    return tandem.corder_day(nullif(payload->>'point_id', ''), tandem.to_date(payload->>'date'), coalesce(v_user.training, false));
  end if;
  if action = 'corder_status' then return tandem.corder_set_status(v_id, payload->>'to', 'office', v_user.name, payload, null); end if;
  return tandem.err('unknown_action', 'Неизвестное действие: ' || action);
end $function$
;

CREATE OR REPLACE FUNCTION tandem.office_counteragents(action text, payload jsonb, v_user tandem.users)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'tandem', 'public'
AS $function$
declare
  v_id uuid; v_name text; v_kind text; v_bin text;
  v_q text := btrim(coalesce(payload->>'q',''));
  v_page int := greatest(coalesce((payload->>'page')::int, 1), 1);
  v_total int; v_rows jsonb;
  v_digits text := regexp_replace(btrim(coalesce(payload->>'q','')), '\D', '', 'g');
begin
  if action = 'counteragents_list' then
    v_kind := nullif(payload->>'kind','');
    select count(*) into v_total from tandem.counteragents c
      where (v_q = '' or c.name ilike '%' || tandem.like_escape(v_q) || '%'
             or c.bin like '%' || tandem.like_escape(v_q) || '%'
             or (length(v_digits) >= 5 and v_q ~ '^[0-9+() -]+$'
                 and regexp_replace(coalesce(c.phone, ''), '\D', '', 'g') like '%' || right(v_digits, 10) || '%'))
        and (v_kind is null or c.kind = v_kind)
        and (payload->>'active' is null or c.active = (payload->>'active')::boolean);
    select coalesce(jsonb_agg(r), '[]'::jsonb) into v_rows from (
      select c.id, c.name, c.kind, c.bin, c.phone, c.note, c.active
      from tandem.counteragents c
      where (v_q = '' or c.name ilike '%' || tandem.like_escape(v_q) || '%'
             or c.bin like '%' || tandem.like_escape(v_q) || '%'
             or (length(v_digits) >= 5 and v_q ~ '^[0-9+() -]+$'
                 and regexp_replace(coalesce(c.phone, ''), '\D', '', 'g') like '%' || right(v_digits, 10) || '%'))
        and (v_kind is null or c.kind = v_kind)
        and (payload->>'active' is null or c.active = (payload->>'active')::boolean)
      order by c.active desc, c.name
      limit 200 offset (v_page - 1) * 200) r;
    return jsonb_build_object('ok', true, 'rows', v_rows, 'total', v_total, 'page', v_page,
                              'pages', greatest(ceil(v_total / 200.0)::int, 1));
  end if;

  if action = 'counteragent_save' then
    v_name := btrim(coalesce(payload->>'name',''));
    if v_name = '' then return tandem.err('validation', 'Название контрагента пустое'); end if;
    v_kind := coalesce(payload->>'kind','');
    if v_kind not in ('supplier','customer','employee','other') then
      return tandem.err('validation', 'Вид: supplier, customer, employee или other');
    end if;
    -- V (buh): БИН/ИИН в Казахстане — ровно 12 цифр; 11 цифр сохранялись молча и всплыли бы в печатной
    -- накладной и выгрузке. Пробелы, набранные для удобства («1234 5678 9012»), убираются; пусто — без БИН.
    v_bin := nullif(regexp_replace(coalesce(payload->>'bin', ''), '[[:space:]' || chr(160) || ']', '', 'g'), '');
    if v_bin is not null and v_bin !~ '^[0-9]{12}$' then
      return tandem.err('validation', 'БИН/ИИН — 12 цифр');
    end if;
    v_id := nullif(payload->>'id','')::uuid;
    if v_id is null then
      insert into tandem.counteragents (name, kind, bin, phone, note, active)
        values (v_name, v_kind, v_bin, nullif(payload->>'phone',''),
                payload->>'note', coalesce((payload->>'active')::boolean, true)) returning id into v_id;
    else
      update tandem.counteragents set name = v_name, kind = v_kind,
        bin = case when payload ? 'bin' then v_bin else bin end,
        phone = case when payload ? 'phone' then nullif(payload->>'phone','') else phone end,
        note = coalesce(payload->>'note', note),
        active = coalesce((payload->>'active')::boolean, active)
        where id = v_id;
      if not found then return tandem.err('not_found', 'Контрагент не найден'); end if;
    end if;
    return jsonb_build_object('ok', true, 'id', v_id);
  end if;

  return tandem.err('unknown_action', 'Неизвестное действие: ' || action);
end $function$
;

CREATE OR REPLACE FUNCTION tandem.office_leads(action text, payload jsonb, v_user tandem.users)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'tandem', 'public'
AS $function$
declare
  v_from date := coalesce(nullif(payload->>'from', '')::date, (now() at time zone 'UTC' + interval '5 hours')::date);
  v_to   date := coalesce(nullif(payload->>'to', '')::date, v_from);
  t0 timestamptz; t1 timestamptz;
begin
  if v_to < v_from then return tandem.err('validation', 'Конец периода раньше начала'); end if;
  if v_to - v_from > 366 then return tandem.err('validation', 'Период не больше года'); end if;
  t0 := (v_from::timestamp - interval '5 hours') at time zone 'UTC';
  t1 := ((v_to + 1)::timestamp - interval '5 hours') at time zone 'UTC';

  if action = 'lead_list' then
    return jsonb_build_object('ok', true, 'leads', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', l.id, 'first_at', l.episode_start, 'last_at', l.last_msg_at, 'phone', l.client_phone, 'name', l.client_name,
        'lang', l.lang, 'first_text', left(l.first_text, 300), 'msgs_in', l.msgs_in, 'msgs_out', l.msgs_out,
        'reply_min', case when l.first_reply_at is not null
                          then greatest(round(extract(epoch from l.first_reply_at - l.episode_start) / 60)::int, 0) end,
        'source', l.source, 'outcome', l.outcome, 'stage', l.stage, 'city', l.city, 'other_city', l.other_city, 'items', l.items, 'total', l.total, 'total_menu', l.total_menu,
        'kind', l.kind, 'for_date', l.for_date, 'reason', l.reason, 'summary', l.summary, 'analyzed_at', l.analyzed_at)
        order by l.episode_start desc)
      from (select * from tandem.wa_leads where episode_start >= t0 and episode_start < t1
             order by episode_start desc limit 3000) l), '[]'::jsonb));
  end if;

  if action = 'lead_report' then
    -- Одна заявка бывает в нескольких строках, как в воронке: обработана и продана, обработана и в игноре.
    -- «В работе» - и то, что модель ещё не разбирала (разговор не затих).
    return (
      with l as (select *, (episode_start at time zone 'UTC' + interval '5 hours')::date as d,
                        (outcome = 'pending' or stage = 'in_work') as is_work
                   from tandem.wa_leads where episode_start >= t0 and episode_start < t1 and outcome not in ('internal', 'followup')),
      days as (select d, count(*) received,
                      count(*) filter (where first_reply_at is not null) processed,
                      count(*) filter (where is_work) in_work,
                      count(*) filter (where stage = 'ignored') ignored,
                      count(*) filter (where other_city) other_city,
                      count(*) filter (where outcome = 'order') sales,
                      coalesce(sum(total) filter (where outcome = 'order'), 0) revenue,
                      count(*) filter (where first_reply_at is null) no_reply
                 from l group by d)
      select jsonb_build_object('ok', true,
        'received',   (select count(*) from l),
        'processed',  (select count(*) from l where first_reply_at is not null),
        'in_work',    (select count(*) from l where is_work),
        'ignored',    (select count(*) from l where stage = 'ignored'),
        'other_city', (select count(*) from l where other_city),
        'sales',      (select count(*) from l where outcome = 'order'),
        'revenue',    (select coalesce(sum(total), 0) from l where outcome = 'order'),
        'no_reply',   (select count(*) from l where first_reply_at is null),
        'no_order',   (select count(*) from l where outcome = 'no_order'),
        'unclear',    (select count(*) from l where outcome = 'unclear'),
        'internal',   (select count(*) from tandem.wa_leads where outcome = 'internal' and episode_start >= t0 and episode_start < t1),
        'followup',   (select count(*) from tandem.wa_leads where outcome = 'followup' and episode_start >= t0 and episode_start < t1),
        'avg_check',  (select round(avg(total)) from l where outcome = 'order' and total is not null),
        'reply_median_min', (select round(percentile_cont(0.5) within group (order by extract(epoch from first_reply_at - episode_start) / 60))
                               from l where first_reply_at is not null),
        'reasons', coalesce((select jsonb_agg(jsonb_build_object('reason', reason, 'n', n) order by n desc)
                               from (select reason, count(*) n from l where outcome = 'no_order' and reason is not null
                                      group by reason order by count(*) desc limit 10) r), '[]'::jsonb),
        'days', coalesce((select jsonb_agg(jsonb_build_object('date', d, 'received', received, 'processed', processed,
                                             'in_work', in_work, 'ignored', ignored, 'other_city', other_city, 'sales', sales,
                                             'revenue', revenue, 'no_reply', no_reply) order by d) from days), '[]'::jsonb)));
  end if;
  return tandem.err('unknown_action', 'Неизвестное действие: ' || action);
end $function$
;

CREATE OR REPLACE FUNCTION tandem.office_nomenclature(action text, payload jsonb, v_user tandem.users)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'tandem', 'public'
AS $function$
declare
  v_id    uuid;
  v_code  text;
  v_q     text := btrim(coalesce(payload->>'q',''));
  v_page  int  := greatest(coalesce((payload->>'page')::int, 1), 1);
  v_total int;
  v_rows  jsonb;
  v_name  text;
  v_old   text;
  v_item  tandem.items;
  k       record;   -- себестоимость позиции: (cost, partial, missing, missing_names)
  v_limit int;      -- items_search: строк на странице
  v_words text[];   -- items_search: слова запроса
  v_types text[];   -- items_search: типы позиций
  v_store uuid;     -- items_search: склад, остаток на котором отдаётся в stock_qty (S6-1)
  v_art   boolean;  -- items_lookup_list: режим файла остатков - сначала артикул (S-R3 4)
  v_same  text;     -- 0077: item_save - кто ещё так называется на тех же точках
begin
  -- Себестоимость отдельным действием: карточка товара обходится без пересчёта дерева,
  -- а экран техкарт спрашивает цену ингредиента точечно.
  if action = 'item_cost_get' then
    v_code := payload->>'code';
    if not exists (select 1 from tandem.items where code = v_code) then
      return tandem.err('not_found', 'Позиция не найдена');
    end if;
    -- 49: дата — строго ГГГГ-ММ-ДД, как в разделе техкарт (неверная ловится в конце функции)
    select * into k from tandem.item_cost(v_code, coalesce(tandem.chart_date(payload->>'date'), current_date));
    -- E2: откуда учётная цена (source_doc) и последние приходы (price_history); Q2: названия вместо кодов
    return jsonb_build_object('ok', true, 'cost', k.cost, 'partial', k.partial, 'missing', to_jsonb(k.missing),
      'missing_names', to_jsonb(k.missing_names), 'missing_text', tandem.missing_text(k.missing))
      || tandem.item_price_origin(v_code);
  end if;

  if action = 'groups_list' then
    return jsonb_build_object('ok', true, 'groups', (
      select coalesce(jsonb_agg(jsonb_build_object(
        'id', g.id, 'parent_id', g.parent_id, 'name', g.name, 'sort_order', g.sort_order,
        'active', g.active, 'items_count', (select count(*) from tandem.items i where i.group_id = g.id and i.active))
        order by g.sort_order, g.name), '[]'::jsonb)
      from tandem.item_groups g));
  end if;

  if action = 'group_save' then
    v_name := btrim(coalesce(payload->>'name',''));
    if v_name = '' then return tandem.err('validation', 'Название группы пустое'); end if;
    v_id := nullif(payload->>'id','')::uuid;
    -- Цикл в дереве групп прятал бы ветку целиком (дерево строится от корня): группа не может
    -- входить сама в себя и в собственную подгруппу.
    if v_id is not null and v_id = nullif(payload->>'parent_id','')::uuid then
      return tandem.err('validation', 'Группа не может входить сама в себя'); end if;
    if v_id is not null and exists (
         with recursive up as (
           select g.id, g.parent_id from tandem.item_groups g where g.id = nullif(payload->>'parent_id','')::uuid
           union
           select g.id, g.parent_id from tandem.item_groups g join up on g.id = up.parent_id)
         select 1 from up where up.id = v_id) then
      return tandem.err('validation', 'Нельзя вложить группу в её же подгруппу'); end if;
    if v_id is null then
      insert into tandem.item_groups (name, parent_id, active)
        values (v_name, nullif(payload->>'parent_id','')::uuid, coalesce((payload->>'active')::boolean, true))
        returning id into v_id;
    else
      select name into v_old from tandem.item_groups where id = v_id;
      -- V13: имя, которым уже помечены позиции другой группы, добавилось бы в фильтры точек этой —
      -- и им открылись бы чужие позиции. Сохранение без смены имени (имена групп повторяются) не держим.
      if found and v_old is distinct from v_name and tandem.group_name_taken(v_id, v_name) then
        return tandem.err('validation', 'Такое имя уже у другой группы — точкам открылись бы её позиции. Выберите другое');
      end if;
      update tandem.item_groups set name = v_name,
        parent_id = nullif(payload->>'parent_id','')::uuid,
        active = coalesce((payload->>'active')::boolean, active)
        where id = v_id;
      if not found then return tandem.err('not_found', 'Группа не найдена'); end if;
      -- 42: в той же транзакции новое имя уходит в category позиций группы и фильтры точек
      if v_old is distinct from v_name then perform tandem.group_rename_sync(v_id, v_old, v_name); end if;
    end if;
    return jsonb_build_object('ok', true, 'id', v_id);
  end if;

  if action = 'items_search' then
    -- E (sklad6, buh): поиск как в iiko. «творог» в приходе показывал 12 блинов по алфавиту, а
    -- «Молочка Творог» не находилась; «мясо гов» не находило «Мясо говядина триммер» одним куском.
    --  * types — массив типов (приход — только товары); пусто — все; прежний item_type тоже работает;
    --  * несколько слов — каждое должно найтись в названии или артикуле (в любом порядке);
    --  * порядок: точное совпадение названия/артикула/кода → название начинается с запроса → каждое
    --    слово запроса — начало какого-то слова названия → остальное; внутри — по алфавиту;
    --  * limit — до 200 (выпадающему поиску хватает 30), по умолчанию 200, как было.
    -- Слова названия режутся по всему, что не буква и не цифра (кириллица, казахские буквы, латиница):
    -- явным списком обоих регистров, а не классом [[:alnum:]] — тот зависит от локали базы.
    v_limit := least(greatest(coalesce(nullif(payload->>'limit','')::int, 200), 1), 200);
    v_words := array(select w from regexp_split_to_table(lower(v_q), '\s+') w where w <> '');
    v_types := case jsonb_typeof(payload->'types')
                 when 'array'  then array(select jsonb_array_elements_text(payload->'types'))
                 when 'string' then array[payload->>'types'] end;
    if cardinality(v_types) = 0 then v_types := null; end if;
    -- S6-1 (sklad 12): store_id — склад-отправитель перемещения или списания. У строк — stock_qty
    -- (остаток на этом складе; null, если строки остатка нет), позиции с остатком > 0 — выше, но после
    -- точного совпадения: «беляш без остатка я выбрал вслепую». Без store_id — как раньше: ключа
    -- stock_qty нет, порядок прежний. Остаток — это раздел «Склад», а поиск — раздел «Номенклатура»:
    -- без права «склад: просмотр» или без доступа к этому складу (user_store_ok) поиск идёт как без
    -- store_id, а не падает — выпадающий поиск в документе должен работать всегда.
    v_store := nullif(payload->>'store_id', '')::uuid;
    if v_store is not null and not (tandem.office_can(v_user.role, 'stock', 'view')
                                    and tandem.user_store_ok(v_user.id, v_store)) then
      v_store := null;
    end if;
    with f as (
      select i.code, i.name, i.sale_name, i.artikul, i.item_type, i.unit_id, i.group_id, i.active, i.for_sale, i.price,
             sb.qty as stock_qty,
             case when v_q = '' then 3
                  when lower(i.name) = lower(v_q) or lower(coalesce(i.artikul, '')) = lower(v_q) or i.code = v_q or lower(i.sale_name) = lower(v_q) then 0
                  when i.name ilike tandem.like_escape(v_q) || '%' or i.sale_name ilike tandem.like_escape(v_q) || '%' then 1
                  when not exists (select 1 from unnest(v_words) w where not exists (
                         select 1 from regexp_split_to_table(lower(concat_ws(' ', i.name, i.sale_name)), '[^0-9a-zA-Zа-яА-ЯёЁәӘғҒқҚңҢөӨұҰүҮһҺіІ]+') nw
                          where nw like tandem.like_escape(w) || '%')) then 2
                  else 3 end as rk
      from tandem.items i
      -- по ключу (store_id, item_code); без склада соединение не выполняется вовсе
      left join tandem.stock_balances sb on v_store is not null and sb.store_id = v_store and sb.item_code = i.code
      where (v_q = '' or i.code = v_q
             or not exists (select 1 from unnest(v_words) w
                             where not (i.name ilike '%' || tandem.like_escape(w) || '%'
                                        or coalesce(i.sale_name, '') ilike '%' || tandem.like_escape(w) || '%'   /* 0077 */
                                        or coalesce(i.artikul, '') ilike '%' || tandem.like_escape(w) || '%')))
        and (nullif(payload->>'group_id','') is null or i.group_id = (payload->>'group_id')::uuid)
        and (nullif(payload->>'item_type','') is null or i.item_type = payload->>'item_type')
        and (v_types is null or i.item_type = any(v_types))
        and (payload->>'active' is null or i.active = (payload->>'active')::boolean)
        and (payload->>'for_sale' is null or i.for_sale = (payload->>'for_sale')::boolean)
    ),
    -- Порядок: точное совпадение → с остатком > 0 (только со складом) → прежний (rk, название, код).
    -- Без склада stock_qty у всех null — второй ключ одинаков, и порядок совпадает с прежним.
    pg as (select * from f order by rk > 0, (stock_qty > 0) is not true, rk, name, code
                           limit v_limit offset (v_page - 1) * v_limit),
    -- Цена последнего проведённого прихода (любой поставщик) — подсказка цены в новой накладной.
    -- Одним проходом по строкам приходов для всей страницы, а не запросом на каждую строку. Нулевая
    -- (бонусная) строка ценой не считается — как и для учётной цены. K3 (tech 1): приходы на учебные
    -- склады — тоже: подсказка цены в настоящей накладной не должна брать учебную. Склад — left join
    -- с «training is not true», а не not exists: на анти-соединении планировщик ждал одну строку и
    -- уходил во вложенный цикл (замер на 60 тыс. строк приходов: 0,55 с вместо 0,02 с).
    lp as (
      select distinct on (dl.item_code) dl.item_code, dl.price, d.doc_date
        from tandem.document_lines dl
        join tandem.documents d on d.id = dl.document_id and d.doc_type = 'invoice_in' and d.status = 'posted'
        left join tandem.stores st on st.id = d.store_to
       where dl.line_kind = 'item' and dl.price > 0 and dl.item_code in (select code from pg)
         and st.training is not true
       order by dl.item_code, d.doc_date desc, d.posted_at desc nulls last
    )
    select (select count(*) from f),
           (select coalesce(jsonb_agg(jsonb_build_object('code', pg.code, 'name', pg.name, 'sale_name', pg.sale_name, 'artikul', pg.artikul,
                     'item_type', pg.item_type, 'unit_id', pg.unit_id, 'group_id', pg.group_id, 'group_name', g.name,
                     'active', pg.active, 'for_sale', pg.for_sale, 'price', pg.price,
                     'last_price', lp.price, 'last_price_date', lp.doc_date)
                     || case when v_store is not null then jsonb_build_object('stock_qty', pg.stock_qty) else '{}'::jsonb end
                     order by pg.rk > 0, (pg.stock_qty > 0) is not true, pg.rk, pg.name, pg.code), '[]'::jsonb)
              from pg left join tandem.item_groups g on g.id = pg.group_id
              left join lp on lp.item_code = pg.code)
      into v_total, v_rows;
    return jsonb_build_object('ok', true, 'rows', v_rows, 'total', v_total, 'page', v_page,
                              'pages', greatest(ceil(v_total / v_limit::numeric)::int, 1));
  end if;

  -- Пачечное сопоставление ключей из файла остатков с номенклатурой.
  -- Ключ — код и/или название; порядок попыток задан весом pr: собственный код, код iiko,
  -- артикул (в отчётах iiko колонка «Код» — это именно артикул, пятизначный с ведущими
  -- нулями), псевдоним, единственное точное совпадение по названию. Название, под которым
  -- ходят две живые позиции, не сопоставляется вовсе: угаданная пара хуже честного «не нашёл».
  -- Несопоставленные ключи в ответе просто отсутствуют — их показывает форма.
  -- CTE с ключами зовётся kv, а не k: k здесь — объявленная запись себестоимости, и plpgsql
  -- подставляет переменную вместо колонки CTE ("record k is not assigned yet" на любом вызове).
  if action = 'items_lookup_list' then
    if jsonb_typeof(payload->'keys') <> 'array' or jsonb_array_length(payload->'keys') > 2000 then
      return tandem.err('validation', 'Передайте массив ключей (до 2000)');
    end if;
    -- S-R3 4: загрузка факта из файла (prefer = 'artikul') ищет сначала по артикулу iiko, затем по артикулу
    -- без ведущих нулей (Excel делает из «02580» число 2580) и только потом по коду учёта: раньше «2580»
    -- находил чужую позицию с кодом учёта 2580, и факт молча ложился на неё. Среди совпадений выше то, чьё
    -- название совпадает с названием из файла. Совпало не точным артикулом (без нулей, по коду учёта или коду
    -- iiko), а название другое - name_differs: экран показывает такую строку на проверку. Точный артикул -
    -- ключ iiko: позиция, переименованная в бэк-офисе, находится по нему без проверки. Без prefer порядок
    -- прежний: код учёта, код iiko, артикул, псевдоним, название.
    v_art := coalesce(payload->>'prefer', '') = 'artikul';
    return jsonb_build_object('ok', true, 'rows', (
      with kv as (
        select (ord - 1)::int as i, nullif(btrim(x->>'code'),'') as code, nullif(btrim(x->>'name'),'') as name,
               nullif(lower(regexp_replace(translate(btrim(coalesce(x->>'name', '')), 'Ёё', 'Ее'), '[[:space:]]+', ' ', 'g')), '') as nk
        from jsonb_array_elements(payload->'keys') with ordinality t(x, ord)
      ),
      m as (
        select kv.i, kv.nk, i.code as item_code, i.name, i.unit_id, 'code' as matched_by, case when v_art then 3 else 1 end as pr, false as strong
          from kv join tandem.items i on i.active and kv.code is not null and i.code = kv.code
        union all
        select kv.i, kv.nk, i.code, i.name, i.unit_id, 'iiko_code', case when v_art then 4 else 2 end, false
          from kv join tandem.items i on i.active and kv.code is not null and i.iiko_code = kv.code
        union all
        select kv.i, kv.nk, i.code, i.name, i.unit_id, 'artikul', case when v_art then 1 else 3 end, true
          from kv join tandem.items i on i.active and kv.code is not null and i.artikul = kv.code
        union all
        select kv.i, kv.nk, i.code, i.name, i.unit_id, 'artikul', 2, false
          from kv join tandem.items i on i.active and v_art and kv.code ~ '^[0-9]+$' and ltrim(kv.code, '0') <> ''
                                       and i.artikul ~ '^[0-9]+$' and ltrim(i.artikul, '0') = ltrim(kv.code, '0')
        union all
        select kv.i, kv.nk, i.code, i.name, i.unit_id, 'alias', 5, true
          from kv join tandem.item_aliases a on kv.name is not null and a.alias = lower(kv.name)   -- 73: псевдонимы хранятся строчными
          join tandem.items i on i.code = a.item_code and i.active
        union all
        select kv.i, kv.nk, i.code, i.name, i.unit_id, 'name', 6, true
          from kv
          join (select lower(name) as ln, min(code) as code from tandem.items
                where active group by lower(name) having count(*) = 1) nm
            on kv.name is not null and nm.ln = lower(kv.name)
          join tandem.items i on i.code = nm.code
      ),
      mk as (
        select m.*, m.nk is not null
                    and m.nk = lower(regexp_replace(translate(btrim(m.name), 'Ёё', 'Ее'), '[[:space:]]+', ' ', 'g')) as same_name
          from m
      ),
      best as (select distinct on (i) i, item_code, name, unit_id, matched_by,
                      (nk is not null and not same_name and not strong) as name_differs
                 from mk order by i, same_name desc, pr, item_code)
      select coalesce(jsonb_agg(jsonb_build_object('i', i, 'item_code', item_code, 'name', name,
                                                   'unit_id', unit_id, 'matched_by', matched_by, 'name_differs', name_differs)
                                order by i), '[]'::jsonb) from best));
  end if;

  if action = 'item_get' then
    v_code := payload->>'code';
    if not exists (select 1 from tandem.items where code = v_code) then
      return tandem.err('not_found', 'Позиция не найдена');
    end if;
    select * into k from tandem.item_cost(v_code, current_date);
    return jsonb_build_object('ok', true,
      'item', (select jsonb_build_object('code', i.code, 'name', i.name, 'sale_name', i.sale_name, 'artikul', i.artikul,
                 'item_type', i.item_type, 'unit_id', i.unit_id, 'group_id', i.group_id,
                 'group_name', g.name, 'active', i.active, 'for_sale', i.for_sale, 'price', i.price,
                 'note', i.note, 'pack_factor', i.pack_factor, 'pack_unit', i.pack_unit,
                 'pack_price', i.pack_price, 'has_chart', i.has_chart, 'iiko_code', i.iiko_code,
                 'cost_price', i.cost_price, 'cost_date', i.cost_date, 'cost_source', i.cost_source,
                 'ntin', i.ntin, 'gtin', i.gtin, 'position_type', i.position_type)
               from tandem.items i left join tandem.item_groups g on g.id = i.group_id where i.code = v_code),
      'points', (select coalesce(jsonb_agg(jsonb_build_object(
                   'point_id', p.id, 'point_name', p.name, 'price', pp.price,
                   'rank', r.rank, 'short', coalesce(r.in_short_list, false)) order by p.sort_order), '[]'::jsonb)
                 from tandem.points p
                 left join tandem.item_prices pp on pp.point_id = p.id and pp.item_code = v_code
                 left join tandem.item_rank r on r.point_id = p.id and r.item_code = v_code
                 where p.active),
      'cost', k.cost, 'partial', k.partial, 'missing', to_jsonb(k.missing),
      'missing_names', to_jsonb(k.missing_names), 'missing_text', tandem.missing_text(k.missing))
      -- E2: карточка открывается через item_get — происхождение цены приходит сразу, без второго запроса
      || tandem.item_price_origin(v_code);
  end if;

  if action = 'item_save' then
    v_name := btrim(coalesce(payload->>'name',''));
    v_code := nullif(payload->>'code','');
    -- Имя обязательно только при создании: правка меняет ровно те поля, что переданы,
    -- иначе точечное «поставить учётную цену» требовало бы тащить с собой всю карточку.
    if v_code is null and v_name = '' then return tandem.err('validation', 'Название позиции пустое'); end if;
    -- 0077: название на кассе и в чеке; пустое снимает - тогда на кассе прежнее
    if length(btrim(coalesce(payload->>'sale_name', ''))) > 120 then
      return tandem.err('validation', 'Название на кассе - не длиннее 120 знаков'); end if;
    -- 0054: НТИН и GTIN - цифры (пустое снимает), вид позиции в чеке: 0 товар, 2 услуга
    if coalesce(btrim(payload->>'ntin'), '') !~ '^([0-9]{8,14})?$' then
      return tandem.err('validation', 'НТИН - только цифры, от 8 до 14'); end if;
    if coalesce(btrim(payload->>'gtin'), '') !~ '^([0-9]{8,14})?$' then
      return tandem.err('validation', 'GTIN (штрихкод) - только цифры, от 8 до 14'); end if;
    if coalesce(nullif(payload->>'position_type', ''), '0') not in ('0', '2') then
      return tandem.err('validation', 'Вид позиции в чеке - товар или услуга'); end if;
    if v_code is null then
      -- создание: тип и единица измерения обязательны
      if coalesce(payload->>'item_type','') not in ('goods','dish','prepared','service') then
        return tandem.err('validation', 'Тип: goods, dish, prepared или service');
      end if;
      if not exists (select 1 from tandem.units where id = payload->>'unit_id') then
        return tandem.err('validation', 'Единица измерения не из справочника');
      end if;
      v_code := nextval('tandem.item_code_seq')::text;
      insert into tandem.items (code, name, artikul, item_type, unit_id, unit, step, group_id, active,
                                for_sale, note, price, pack_factor, pack_unit, pack_price, category, source,
                                cost_price, cost_date, cost_source)
      values (v_code, v_name, nullif(payload->>'artikul',''), payload->>'item_type', payload->>'unit_id',
              payload->>'unit_id', case when payload->>'unit_id' in ('кг','л') then 0.5 else 1 end,
              nullif(payload->>'group_id','')::uuid, coalesce((payload->>'active')::boolean, true),
              coalesce((payload->>'for_sale')::boolean, false), payload->>'note',
              nullif(payload->>'price','')::numeric, nullif(payload->>'pack_factor','')::numeric,
              nullif(payload->>'pack_unit',''), nullif(payload->>'pack_price','')::numeric,
              (select name from tandem.item_groups where id = nullif(payload->>'group_id','')::uuid), 'office',
              nullif(payload->>'cost_price','')::numeric,
              case when nullif(payload->>'cost_price','') is not null then current_date end,
              case when nullif(payload->>'cost_price','') is not null then 'manual' end);
    else
      -- правка: тип и единица измерения необязательны — как остальные поля, меняются только если переданы
      if nullif(payload->>'item_type','') is not null and payload->>'item_type' not in ('goods','dish','prepared','service') then
        return tandem.err('validation', 'Тип: goods, dish, prepared или service');
      end if;
      if nullif(payload->>'unit_id','') is not null and not exists (select 1 from tandem.units where id = payload->>'unit_id') then
        return tandem.err('validation', 'Единица измерения не из справочника');
      end if;
      select * into v_item from tandem.items where code = v_code;
      if not found then return tandem.err('not_found', 'Позиция не найдена'); end if;
      -- 44: единица — мера всех чисел позиции: остатков и средней на складе, строк документов, норм
      -- закладки в чужих техкартах и выхода своей. Смена без пересчёта молча превращала «300 шт по 60 ₸»
      -- в «300 кг по 60 ₸», поэтому единицу меняет только позиция без истории.
      if nullif(payload->>'unit_id','') is not null and payload->>'unit_id' <> v_item.unit_id
         and (exists (select 1 from tandem.stock_moves where item_code = v_code)
              or exists (select 1 from tandem.document_lines where item_code = v_code)
              or exists (select 1 from tandem.chart_lines where ingredient_code = v_code)
              or exists (select 1 from tandem.charts where item_code = v_code)) then
        return tandem.err('validation', 'Единицу нельзя сменить: по позиции есть движения, документы или техкарты');
      end if;
      -- Товар считается и списывается по учётной цене, блюдо и полуфабрикат — по техкарте: при
      -- движениях склада смена между ними переписала бы смысл уже проведённого.
      -- V14: блюдо/полуфабрикат без единой версии карты списывался и так сам, как товар, — смена на
      -- «товар» ничего не переписывает (это и советует отчёт качества «Вода ПФ»). Любая версия карты,
      -- даже закрытая, держит: по ней раскладывалось проведённое.
      if nullif(payload->>'item_type','') is not null
         and payload->>'item_type' in ('goods','dish','prepared') and v_item.item_type in ('goods','dish','prepared')
         and (payload->>'item_type' = 'goods') <> (v_item.item_type = 'goods')
         and exists (select 1 from tandem.stock_moves where item_code = v_code)
         and (payload->>'item_type' <> 'goods' or exists (select 1 from tandem.charts where item_code = v_code)) then
        return tandem.err('validation', case when payload->>'item_type' = 'goods'
          then 'Тип нельзя сменить на товар: у позиции есть техкарта и движения склада'
          else 'Тип нельзя сменить между товаром и блюдом/полуфабрикатом: по позиции есть движения склада' end);
      end if;
      -- I8: source='office' закрывает строку от повторного переноса из iiko (см. tandem_migrate),
      -- category держится в согласии с группой — на неё смотрят старые экраны точек.
      -- cost_price правится только когда ключ пришёл: пустое значение снимает цену вместе с датой
      -- и источником, иначе учётная цена молча воскресала бы при любой правке карточки.
      -- 76: artikul и group_id так же — ключ пришёл, значит применяется (пустое снимает артикул и
      -- группу); раньше пустое молча оставляло прежнее, а карточка показывала «Сохранено».
      update tandem.items set
        name = coalesce(nullif(v_name, ''), name),
        artikul = case when payload ? 'artikul' then nullif(payload->>'artikul','') else artikul end,
        item_type = coalesce(nullif(payload->>'item_type',''), item_type),
        unit_id = coalesce(nullif(payload->>'unit_id',''), unit_id),
        unit = coalesce(nullif(payload->>'unit_id',''), unit),
        -- шаг ввода следует за единицей, как при создании (сменить её можно только у позиции без истории)
        step = case when nullif(payload->>'unit_id','') is not null and payload->>'unit_id' <> unit_id
                    then case when payload->>'unit_id' in ('кг','л') then 0.5 else 1 end else step end,
        group_id = case when payload ? 'group_id' then nullif(payload->>'group_id','')::uuid else group_id end,
        category = case when payload ? 'group_id'
                        then (select g.name from tandem.item_groups g where g.id = nullif(payload->>'group_id','')::uuid)
                        else coalesce((select g.name from tandem.item_groups g where g.id = items.group_id), items.category) end,
        source = 'office',
        active = coalesce((payload->>'active')::boolean, active),
        for_sale = coalesce((payload->>'for_sale')::boolean, for_sale),
        note = coalesce(payload->>'note', note),
        -- Цена по умолчанию правится только когда ключ пришёл: пустое значение её снимает.
        price = case when payload ? 'price' then nullif(payload->>'price','')::numeric else price end,
        pack_factor = case when payload ? 'pack_factor' then nullif(payload->>'pack_factor','')::numeric else pack_factor end,
        pack_unit   = case when payload ? 'pack_unit'   then nullif(payload->>'pack_unit','')            else pack_unit end,
        pack_price  = case when payload ? 'pack_price'  then nullif(payload->>'pack_price','')::numeric  else pack_price end,
        -- 72: карточка шлёт cost_price при любом сохранении; цена, равная текущей, не делает её
        -- «ручной» с сегодняшней датой — иначе терялось, откуда она (накладная, iiko), и перенос
        -- цен из iiko переставал её обновлять
        cost_price  = case when payload ? 'cost_price'  then nullif(payload->>'cost_price','')::numeric  else cost_price end,
        cost_date   = case when payload ? 'cost_price' and nullif(payload->>'cost_price','')::numeric is distinct from cost_price
                           then case when nullif(payload->>'cost_price','') is null then null else current_date end
                           else cost_date end,
        cost_source = case when payload ? 'cost_price' and nullif(payload->>'cost_price','')::numeric is distinct from cost_price
                           then case when nullif(payload->>'cost_price','') is null then null else 'manual' end
                           else cost_source end
      where code = v_code;
      if not found then return tandem.err('not_found', 'Позиция не найдена'); end if;
    end if;
    -- 0054: НТИН, GTIN и вид позиции - и у новой позиции, и при правке; ключ пришёл - применяется
    -- (пустое снимает), не пришёл - не трогается.
    if payload ? 'ntin' or payload ? 'gtin' or payload ? 'position_type' then
      update tandem.items set
        ntin = case when payload ? 'ntin' then nullif(btrim(payload->>'ntin'), '') else ntin end,
        gtin = case when payload ? 'gtin' then nullif(btrim(payload->>'gtin'), '') else gtin end,
        gtin_source = case when payload ? 'gtin' and nullif(btrim(payload->>'gtin'), '') is distinct from gtin
                           then case when nullif(btrim(payload->>'gtin'), '') is null then null else 'office' end else gtin_source end,
        position_type = case when payload ? 'position_type' then coalesce(nullif(payload->>'position_type', '')::smallint, 0) else position_type end
       where code = v_code;
    end if;
    if payload ? 'sale_name' then
      update tandem.items set sale_name = nullif(btrim(payload->>'sale_name'), '') where code = v_code;
    end if;
    -- 0077: две кнопки с одним названием на одной кассе - сохраняем, но говорим
    v_same := case when payload ? 'sale_name' or v_name <> '' then tandem.sale_title_same(v_code) end;
    return jsonb_build_object('ok', true, 'code', v_code)
      || case when v_same is not null then jsonb_build_object('warn', 'На кассе так же называется ' || v_same || ' - кассир увидит две одинаковые кнопки')
              else '{}'::jsonb end;
  end if;

  if action = 'item_prices_save' then
    v_code := payload->>'code';
    if not exists (select 1 from tandem.items where code = v_code) then
      return tandem.err('not_found', 'Позиция не найдена');
    end if;
    delete from tandem.item_prices pp using jsonb_array_elements(coalesce(payload->'prices','[]'::jsonb)) x
      where pp.item_code = v_code and pp.point_id = x->>'point_id' and nullif(x->>'price','') is null;
    insert into tandem.item_prices (point_id, item_code, price, source)
      select x->>'point_id', v_code, (x->>'price')::numeric, 'office'
      from jsonb_array_elements(coalesce(payload->'prices','[]'::jsonb)) x
      where nullif(x->>'price','') is not null
    on conflict (point_id, item_code) do update set price = excluded.price, source = 'office';
    return jsonb_build_object('ok', true);
  end if;

  -- Загрузка цен из «Сводного прейскуранта» iiko кнопкой в бэк-офисе (раньше — скрипт со служебным
  -- ключом). Разбор Excel и выбор точек для каждого подразделения — в браузере; сюда приходят строки
  -- {pt: точка, a: артикул, p: цена}. Пара — по артикулу позиции; цена точки перезаписывается.
  if action = 'item_prices_import' then
    if jsonb_typeof(payload->'rows') is distinct from 'array' then
      return tandem.err('validation', 'Нет строк цен'); end if;
    if exists (select 1 from jsonb_array_elements(payload->'rows') x
                where not exists (select 1 from tandem.points p where p.id = x->>'pt' and p.id not like 'zz\_%')) then
      return tandem.err('validation', 'В строках есть неизвестная точка'); end if;
    declare
      v_loaded int; v_unm int; v_sample jsonb;
    begin
      create temp table if not exists _price_in (point_id text, artikul text, price numeric) on commit drop;
      truncate _price_in;
      insert into _price_in select x->>'pt', btrim(x->>'a'), (x->>'p')::numeric
        from jsonb_array_elements(payload->'rows') x
       where (x->>'p')::numeric > 0 and nullif(btrim(x->>'a'), '') is not null;
      with matched as (
        select distinct on (n.point_id, i.code) n.point_id, i.code, n.price
          from _price_in n join tandem.items i on i.artikul = n.artikul and i.active
         order by n.point_id, i.code
      ), done as (
        insert into tandem.item_prices (point_id, item_code, price, source)
        select point_id, code, price, 'pricelist' from matched
        on conflict (point_id, item_code) do update set price = excluded.price, source = excluded.source
        returning 1
      ) select count(*) into v_loaded from done;
      select count(distinct artikul) into v_unm from _price_in n
       where not exists (select 1 from tandem.items i where i.artikul = n.artikul and i.active);
      select coalesce(jsonb_agg(a), '[]'::jsonb) into v_sample from (select distinct n.artikul a from _price_in n
       where not exists (select 1 from tandem.items i where i.artikul = n.artikul and i.active) order by 1 limit 20) s;
      return jsonb_build_object('ok', true, 'loaded', v_loaded, 'unmatched', v_unm, 'unmatched_sample', v_sample);
    end;
  end if;

  return tandem.err('unknown_action', 'Неизвестное действие: ' || action);
exception
  when invalid_datetime_format then   -- tandem.chart_date в item_cost_get
    return tandem.err('validation', 'Дата — в формате ГГГГ-ММ-ДД');
end $function$
;

CREATE OR REPLACE FUNCTION tandem.office_opt(action text, payload jsonb, v_user tandem.users)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'tandem', 'public'
AS $function$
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
end $function$
;

CREATE OR REPLACE FUNCTION tandem.office_permissions(p_role text)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
AS $function$
  select coalesce(jsonb_agg(section || ':' || action order by section, action), '[]'::jsonb)
  from tandem.role_permissions where role = p_role
$function$
;

CREATE OR REPLACE FUNCTION tandem.office_session(p_token text)
 RETURNS tandem.users
 LANGUAGE sql
 STABLE
AS $function$
  select u.* from tandem.sessions s join tandem.users u on u.id = s.user_id
  where s.token = p_token and s.expires_at > now() and u.active
$function$
;

CREATE OR REPLACE FUNCTION tandem.office_stock_ext(action text, payload jsonb, v_user tandem.users)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'tandem', 'public'
AS $function$
declare
  v_store uuid := nullif(payload->>'store_id','')::uuid;
  v_q     text := btrim(coalesce(payload->>'q',''));
  v_d1    date;
  v_d2    date;
  v_bad   text;
begin
  -- Оборотная ведомость: по каждой позиции остаток на начало, обороты по видам документов
  -- и остаток на конец — как «Расширенная оборотно-сальдовая ведомость» iiko, чтобы
  -- сверять учёт в параллельной работе. Количества расхода — положительные числа.
  -- Суммы — по себестоимости движений (qty × unit_cost), у каждого вида движения своя (R2). Переоценки
  -- остатка (строки adj, второй круг V2) — отдельным полем reval_sum за период; остатки на начало и конец
  -- их включают, поэтому end_sum = start_sum + приход + перемещения (+ к нам − от нас) + производство
  -- (выпуск − расход) − продажи − списания + инвентаризация + ввод остатков + reval_sum, и end_sum
  -- совпадает со стоимостью в «Остатках». Так же сходятся количества.
  -- Инвентаризация (inventory) — нетто, излишки (surplus) и недостачи (shortage) — те же движения
  -- раздельно, положительными числами. Ввод начальных остатков (reason = 'opening', R1) — не результат
  -- пересчёта, а перенос остатков из iiko: своей колонкой opening, в inventory/surplus/shortage не входит;
  -- в «на начало» он, конечно, сидит, если был раньше периода.
  -- totals — итоги всех сумм по строкам ответа (сложены уже округлённые значения — строка «Итого»
  -- совпадает с суммой колонки на экране и в CSV).
  if action = 'stock_turnover_report' then
    v_d1 := coalesce(nullif(payload->>'date_from','')::date, date_trunc('month', current_date)::date);
    v_d2 := coalesce(nullif(payload->>'date_to','')::date, current_date);
    if v_d2 < v_d1 then return tandem.err('validation', 'Дата «по» раньше даты «с»'); end if;
    return (
      with m as (
        -- s — сумма по количеству (у строк-поправок qty = 0, s = 0), adj — поправка (у прочих строк 0)
        select m.item_code, m.qty, m.qty * m.unit_cost as s, m.adj, m.move_date >= v_d1 as cur, d.doc_type,
               d.doc_type = 'inventory' and coalesce(d.reason, '') = 'opening' as op
          from tandem.stock_moves m join tandem.documents d on d.id = m.document_id
         where m.move_date <= v_d2
           -- S-R3 2: склад не выбран - без учебных и складов служебных точек
           and m.store_id in (select tandem.report_store_ids(v_user, v_store))
      ), a as (
        select item_code,
          coalesce(sum(qty)     filter (where not cur), 0)                                                    as start_qty,
          coalesce(sum(s + adj) filter (where not cur), 0)                                                    as start_sum,
          coalesce(sum(qty)  filter (where cur and doc_type = 'invoice_in'), 0)                               as income,
          coalesce(sum(s)    filter (where cur and doc_type = 'invoice_in'), 0)                               as income_sum,
          coalesce(sum(qty)  filter (where cur and doc_type = 'transfer' and qty > 0), 0)                     as transfer_in,
          coalesce(sum(s)    filter (where cur and doc_type = 'transfer' and qty > 0), 0)                     as transfer_in_sum,
          coalesce(-sum(qty) filter (where cur and doc_type = 'transfer' and qty < 0), 0)                     as transfer_out,
          coalesce(-sum(s)   filter (where cur and doc_type = 'transfer' and qty < 0), 0)                     as transfer_out_sum,
          coalesce(sum(qty)  filter (where cur and doc_type = 'production' and qty > 0), 0)                   as production_in,
          coalesce(sum(s)    filter (where cur and doc_type = 'production' and qty > 0), 0)                   as production_in_sum,
          coalesce(-sum(qty) filter (where cur and doc_type = 'production' and qty < 0), 0)                   as production_out,
          coalesce(-sum(s)   filter (where cur and doc_type = 'production' and qty < 0), 0)                   as production_out_sum,
          coalesce(-sum(qty) filter (where cur and doc_type in ('sale', 'invoice_out', 'resort') /* 0071 */ /* 0074 */), 0)                                     as sales,
          coalesce(-sum(s)   filter (where cur and doc_type in ('sale', 'invoice_out', 'resort') /* 0071 */ /* 0074 */), 0)                                     as sales_sum,
          coalesce(-sum(qty) filter (where cur and doc_type = 'writeoff'), 0)                                 as writeoff,
          coalesce(-sum(s)   filter (where cur and doc_type = 'writeoff'), 0)                                 as writeoff_sum,
          coalesce(sum(qty)  filter (where cur and doc_type = 'inventory' and not op and qty > 0), 0)         as surplus,
          coalesce(sum(s)    filter (where cur and doc_type = 'inventory' and not op and qty > 0), 0)         as surplus_sum,
          coalesce(-sum(qty) filter (where cur and doc_type = 'inventory' and not op and qty < 0), 0)         as shortage,
          coalesce(-sum(s)   filter (where cur and doc_type = 'inventory' and not op and qty < 0), 0)         as shortage_sum,
          coalesce(sum(qty)  filter (where cur and op), 0)                                                    as opening,
          coalesce(sum(s)    filter (where cur and op), 0)                                                    as opening_sum,
          coalesce(sum(adj)  filter (where cur), 0)                                                           as reval_sum,
          coalesce(sum(qty), 0)     as end_qty,
          coalesce(sum(s + adj), 0) as end_sum,
          count(*) filter (where cur) as moves
        from m group by item_code
      ), r as (
        -- Округление — здесь, один раз: итоги ниже складывают ровно то, что видно в строках. Нетто
        -- инвентаризации — из округлённых излишков и недостач, чтобы «излишки − недостача» сходилось.
        select a.item_code, i.name, i.unit_id, i.artikul, g.name as group_name,
               round(a.start_qty, 4) as start_qty, round(a.start_sum, 2) as start_sum,
               round(a.income, 4) as income, round(a.income_sum, 2) as income_sum,
               round(a.transfer_in, 4) as transfer_in, round(a.transfer_in_sum, 2) as transfer_in_sum,
               round(a.transfer_out, 4) as transfer_out, round(a.transfer_out_sum, 2) as transfer_out_sum,
               round(a.production_in, 4) as production_in, round(a.production_in_sum, 2) as production_in_sum,
               round(a.production_out, 4) as production_out, round(a.production_out_sum, 2) as production_out_sum,
               round(a.sales, 4) as sales, round(a.sales_sum, 2) as sales_sum,
               round(a.writeoff, 4) as writeoff, round(a.writeoff_sum, 2) as writeoff_sum,
               round(a.surplus, 4) - round(a.shortage, 4) as inventory, round(a.surplus_sum, 2) - round(a.shortage_sum, 2) as inventory_sum,
               round(a.surplus, 4) as surplus, round(a.surplus_sum, 2) as surplus_sum,
               round(a.shortage, 4) as shortage, round(a.shortage_sum, 2) as shortage_sum,
               round(a.opening, 4) as opening, round(a.opening_sum, 2) as opening_sum,
               round(a.reval_sum, 2) as reval_sum,
               round(a.end_qty, 4) as end_qty, round(a.end_sum, 2) as end_sum,
               row_number() over (order by g.name nulls last, i.name, a.item_code) as rn
          from a join tandem.items i on i.code = a.item_code
          left join tandem.item_groups g on g.id = i.group_id
         -- позиция без движений и без количества, но со стоимостью (копейки после продажи «в ноль») тоже
         -- показывается: иначе итог ведомости не сошёлся бы со стоимостью в «Остатках»
         where (a.moves > 0 or round(a.start_qty, 4) <> 0 or round(a.end_qty, 4) <> 0
                or round(a.start_sum, 2) <> 0 or round(a.end_sum, 2) <> 0)
           and (v_q = '' or i.name ilike '%' || v_q || '%' or i.code = v_q or i.artikul = v_q)
           and (nullif(payload->>'group_id','') is null or i.group_id = (payload->>'group_id')::uuid)
      )
      select jsonb_build_object('ok', true, 'date_from', v_d1, 'date_to', v_d2,
        'rows', (select coalesce(jsonb_agg(jsonb_build_object(
            'item_code', r.item_code, 'name', r.name, 'unit_id', r.unit_id, 'group_name', r.group_name, 'artikul', r.artikul,
            'start_qty', r.start_qty, 'start_sum', r.start_sum,
            'income', r.income, 'income_sum', r.income_sum,
            'transfer_in', r.transfer_in, 'transfer_in_sum', r.transfer_in_sum,
            'transfer_out', r.transfer_out, 'transfer_out_sum', r.transfer_out_sum,
            'production_in', r.production_in, 'production_in_sum', r.production_in_sum,
            'production_out', r.production_out, 'production_out_sum', r.production_out_sum,
            'sales', r.sales, 'sales_sum', r.sales_sum,
            'writeoff', r.writeoff, 'writeoff_sum', r.writeoff_sum,
            'inventory', r.inventory, 'inventory_sum', r.inventory_sum,
            'surplus', r.surplus, 'surplus_sum', r.surplus_sum,
            'shortage', r.shortage, 'shortage_sum', r.shortage_sum,
            'opening', r.opening, 'opening_sum', r.opening_sum,
            'reval_sum', r.reval_sum,
            'end_qty', r.end_qty, 'end_sum', r.end_sum) order by r.rn), '[]'::jsonb) from r),
        'totals', (select jsonb_build_object('items', count(*),
            'start_sum', coalesce(sum(r.start_sum), 0), 'income_sum', coalesce(sum(r.income_sum), 0),
            'transfer_in_sum', coalesce(sum(r.transfer_in_sum), 0), 'transfer_out_sum', coalesce(sum(r.transfer_out_sum), 0),
            'production_in_sum', coalesce(sum(r.production_in_sum), 0), 'production_out_sum', coalesce(sum(r.production_out_sum), 0),
            'sales_sum', coalesce(sum(r.sales_sum), 0), 'writeoff_sum', coalesce(sum(r.writeoff_sum), 0),
            'inventory_sum', coalesce(sum(r.inventory_sum), 0), 'surplus_sum', coalesce(sum(r.surplus_sum), 0),
            'shortage_sum', coalesce(sum(r.shortage_sum), 0), 'opening_sum', coalesce(sum(r.opening_sum), 0),
            'reval_sum', coalesce(sum(r.reval_sum), 0), 'end_sum', coalesce(sum(r.end_sum), 0)) from r)));
  end if;

  -- Продажи и себестоимость за период: по точкам и по позициям, только проведённые продажи.
  -- Выручка — строки проданного (кол-во × цена продажи из отчёта), себестоимость — строки
  -- расхода (списано по техкартам и как есть по средней склада). Фудкост = себестоимость / выручка.
  -- Себестоимость неполная (R4): на дату продажи в техкарте есть сырьё без цены или полуфабрикат без
  -- карты — расход по нему шёл по нулю, и фудкост занижен («Самса» 19,82 % зелёным при «нет цены у: 10»).
  -- У позиции — cost_incomplete и до трёх названий того, чему не хватает цены (missing_names), у точки —
  -- incomplete: сколько таких позиций она продала.
  if action = 'doc_sales_report' then
    if not tandem.office_can(v_user.role, 'doc:sale', 'view') then
      return tandem.err('forbidden', 'Нет права смотреть продажи'); end if;
    v_d1 := coalesce(nullif(payload->>'date_from','')::date, date_trunc('month', current_date)::date);
    v_d2 := coalesce(nullif(payload->>'date_to','')::date, current_date);
    if v_d2 < v_d1 then return tandem.err('validation', 'Дата «по» раньше даты «с»'); end if;
    return (
      with d as (
        select doc.id, doc.store_from, doc.doc_date, r.point_id
          from tandem.documents doc
          join tandem.daily_reports r on doc.source_kind = 'daily_report' and doc.source_id = r.id::text
         where doc.doc_type = 'sale' and doc.status = 'posted'
           and doc.doc_date between v_d1 and v_d2
           and (nullif(payload->>'point_id','') is null or r.point_id = payload->>'point_id')
           and tandem.user_store_ok(v_user.id, doc.store_from)
           -- S-R3 2: точку не выбрали - без учебных складов и служебных точек, как в «Прибыли»
           and (nullif(payload->>'point_id','') is not null or doc.store_from in (select tandem.report_store_ids(v_user, null)))
      ), li as (
        select d.point_id, d.doc_date, l.item_code, l.qty, coalesce(l.sum, 0) as revenue
          from d join tandem.document_lines l on l.document_id = d.id and l.line_kind = 'item'
      ), lc as (
        select d.point_id, l.note as item_code, coalesce(l.sum, 0) as cost
          from d join tandem.document_lines l on l.document_id = d.id and l.line_kind = 'consume'
      ), mi as (
        -- пары (позиция, дата продажи) с неполной себестоимостью; оба массива собраны одним проходом —
        -- порядок элементов у них общий
        select cm.item_code, cm.doc_date, cm.missing
          from (select array_agg(z.item_code) as ic, array_agg(z.doc_date) as dd
                  from (select distinct li.item_code, li.doc_date from li) z) a
          cross join lateral tandem.cost_missing_at(a.ic, a.dd) cm
         where cardinality(cm.missing) > 0
      ), mn as (
        -- названия вместо кодов: полуфабрикат или блюдо в списке — это «нет техкарты», а не «нет цены»
        select y.item_code, array_agg(y.nm order by y.nm) as names
          from (select distinct mi.item_code,
                       case when x.code <> x.mc then 'цикл: ' || coalesce(i.name, x.code)
                            when i.item_type in ('dish', 'prepared') then coalesce(i.name, x.code) || ' (нет техкарты)'
                            else coalesce(i.name, x.code) end as nm
                  from mi cross join lateral unnest(mi.missing) as u(mc)
                  cross join lateral (select u.mc, case when u.mc like 'cycle:%' then substr(u.mc, 7) else u.mc end as code) x
                  left join tandem.items i on i.code = x.code) y
         group by y.item_code
      ), pt as (
        select p.id as point_id, p.name, p.sort_order,
               (select count(*) from d where d.point_id = p.id) as docs,
               coalesce((select sum(revenue) from li where li.point_id = p.id), 0) as revenue,
               coalesce((select sum(cost) from lc where lc.point_id = p.id), 0) as cost,
               (select count(distinct li.item_code) from li join mi on mi.item_code = li.item_code and mi.doc_date = li.doc_date
                 where li.point_id = p.id) as incomplete
          from tandem.points p where exists (select 1 from d where d.point_id = p.id)
      ), it as (
        select x.item_code, sum(x.qty) as qty, sum(x.revenue) as revenue, sum(x.cost) as cost from (
          select item_code, qty, revenue, 0::numeric as cost from li
          union all
          select item_code, 0, 0, cost from lc) x
         group by x.item_code
      )
      select jsonb_build_object('ok', true, 'date_from', v_d1, 'date_to', v_d2,
        'points', (select coalesce(jsonb_agg(jsonb_build_object('point_id', point_id, 'point_name', name, 'docs', docs,
                     'revenue', round(revenue, 2), 'cost', round(cost, 2), 'margin', round(revenue - cost, 2),
                     'foodcost_pct', case when revenue > 0 then round(cost / revenue * 100, 2) end,
                     'incomplete', incomplete)
                     order by sort_order), '[]'::jsonb) from pt),
        'items', (select coalesce(jsonb_agg(jsonb_build_object('item_code', it.item_code, 'name', i.name, 'unit_id', i.unit_id,
                     'qty', round(it.qty, 4), 'revenue', round(it.revenue, 2), 'cost', round(it.cost, 2),
                     'margin', round(it.revenue - it.cost, 2),
                     'foodcost_pct', case when it.revenue > 0 then round(it.cost / it.revenue * 100, 2) end,
                     'cost_incomplete', mn.item_code is not null,
                     'missing_names', coalesce(to_jsonb(mn.names[1:3]), '[]'::jsonb))
                     order by it.revenue desc, i.name), '[]'::jsonb)
                    from it join tandem.items i on i.code = it.item_code
                    left join mn on mn.item_code = it.item_code)));
  end if;

  if action = 'stock_quality_report' then return tandem.quality_report(v_user); end if;

  -- Заявки точек и сводный план выпечки (миграция 0038).
  if action = 'stock_orders_report' then
    if not tandem.office_can(v_user.role, 'doc:transfer', 'view') then
      return tandem.err('forbidden', 'Нет права смотреть заявки'); end if;
    return tandem.orders_report(coalesce(nullif(payload->>'for_date','')::date, tandem.local_now()::date + 1),   /* 0076 */
                                case when tandem.user_store_ok(v_user.id, v_store) then v_store end);
  end if;
  if action = 'stock_orders_fact_save' then
    if not tandem.office_can(v_user.role, 'doc:production', 'edit') then
      return tandem.err('forbidden', 'Нет права отмечать выпуск'); end if;
    v_d1 := nullif(payload->>'for_date','')::date;
    if v_d1 is null then return tandem.err('validation', 'Не указан день'); end if;
    if tandem.order_locked(v_d1) then
      return tandem.err('validation', 'Документы по плану уже созданы — выпуск правьте в акте производства'); end if;
    if exists (select 1 from jsonb_array_elements(coalesce(payload->'rows', '[]'::jsonb)) x
                where coalesce(x->>'fact', '') <> '' and x->>'fact' !~ '^[0-9]+([.][0-9]+)?$') then
      return tandem.err('validation', 'Выпуск — число не меньше нуля'); end if;
    if (select count(*) <> count(distinct x->>'item_code') from jsonb_array_elements(coalesce(payload->'rows', '[]'::jsonb)) x) then
      return tandem.err('validation', 'Позиция в выпуске повторяется'); end if;
    if exists (select 1 from jsonb_array_elements(coalesce(payload->'rows', '[]'::jsonb)) x
                where not exists (select 1 from tandem.items i where i.code = x->>'item_code')) then
      return tandem.err('validation', 'Неизвестная позиция в выпуске'); end if;
    -- Штучное — только целым, как в заявке: полпирожка не уйдёт ни в акт, ни в перемещение, и выпуск
    -- в плане разошёлся бы с документами (контракт п. 12, ревью п. 69).
    select string_agg(i.name, ', ' order by i.name) into v_bad
      from jsonb_array_elements(coalesce(payload->'rows', '[]'::jsonb)) x join tandem.items i on i.code = x->>'item_code'
     where i.unit_id in ('шт', 'порц')
       and case when nullif(x->>'fact', '') is null then false
                else (x->>'fact')::numeric <> trunc((x->>'fact')::numeric) end;
    if v_bad is not null then
      return tandem.err('validation', 'Штучные позиции — выпуск только целым числом: ' || v_bad); end if;
    -- 0076: «со склада» - сколько заявленного закрыть готовым с кухни. Пусто - программа считает сама. Нет ключа take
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
    return tandem.orders_report(v_d1, v_store);
  end if;
  if action = 'stock_orders_docs_save' then
    if not (tandem.office_can(v_user.role, 'doc:production', 'edit') and tandem.office_can(v_user.role, 'doc:transfer', 'edit')) then
      return tandem.err('forbidden', 'Нет права создавать производство и перемещения'); end if;
    v_d1 := nullif(payload->>'for_date','')::date;
    if v_d1 is null then return tandem.err('validation', 'Не указан день'); end if;
    begin
      -- store_id — склад кухни только для этого вызова, общая настройка не меняется (ревью п. 39).
      return tandem.orders_make_docs(v_d1, v_user, coalesce((payload->>'force')::boolean, false), v_store);
    exception when raise_exception then
      return tandem.err('validation', sqlerrm);
    end;
  end if;
  if action = 'stock_orders_settings_save' then
    if not tandem.office_can(v_user.role, 'stores', 'edit') then
      return tandem.err('forbidden', 'Нет права менять настройки заявок'); end if;
    if nullif(payload->>'store_id', '') is not null
       and not exists (select 1 from tandem.stores where id = (payload->>'store_id')::uuid and active) then
      return tandem.err('validation', 'Склад не найден'); end if;
    if coalesce(payload->>'cutoff', '') !~ '^([01]?[0-9]|2[0-3]):[0-5][0-9]$' then
      return tandem.err('validation', 'Время отсечки — в виде 20:00'); end if;
    insert into tandem.settings (key, value) values ('orders_store_id', coalesce(payload->>'store_id', '')), ('orders_cutoff', payload->>'cutoff')
      on conflict (key) do update set value = excluded.value;
    return jsonb_build_object('ok', true);
  end if;

  -- «Готовым со склада» (0041, контракт п. 11): на складе с даты позиция продаётся готовой — продажа
  -- списывает саму позицию, а не сырьё по карте. Строки ставят проведённые документы плана заявок
  -- (doc_post, второй круг V4), правит человек.
  -- Права раздела проверяет tandem_office (_list — просмотр склада, остальное — правка); кладовщик
  -- с закреплёнными складами видит и правит только их.
  if action = 'stock_ready_list' then
    -- S-R3 8: список - во вкладке «Заявки» (право смотреть перемещения), правка - у того, кто их ведёт
    if not tandem.office_can(v_user.role, 'doc:transfer', 'view') then
      return tandem.err('forbidden', 'Нет права смотреть, что склады получают готовым'); end if;
    return jsonb_build_object('ok', true, 'rows', (
      select coalesce(jsonb_agg(jsonb_build_object('store_id', r.store_id, 'store_name', s.name, 'item_code', r.item_code,
               'item_name', i.name, 'unit_id', i.unit_id, 'date_from', r.date_from, 'source', r.source)
               order by s.name, i.name), '[]'::jsonb)
        from tandem.store_ready r join tandem.stores s on s.id = r.store_id join tandem.items i on i.code = r.item_code
       where (v_store is null or r.store_id = v_store) and tandem.user_store_ok(v_user.id, r.store_id)));
  end if;
  -- Изменение помечает все затронутые продажи и пересобирает первые 5; ответ {ok, resynced, remaining}.
  -- Пока remaining > 0, фронт зовёт stock_ready_resync {store_id?} — следующие 5 помеченных продаж
  -- складов, доступных пользователю (второй круг V7). Чужой лок ждём не дольше 5 секунд, как пакетный
  -- пересчёт; не дождались — весь вызов откатывается, tandem_office отвечает «Пересчёт уже идёт».
  if action = 'stock_ready_resync' then
    if v_store is not null and not tandem.user_store_ok(v_user.id, v_store) then
      return tandem.err('forbidden', 'Этот склад не закреплён за вами'); end if;
    perform set_config('lock_timeout', '5s', true);
    return jsonb_build_object('ok', true) || tandem.store_ready_resync_next(v_store, v_user.id);
  end if;
  if action in ('stock_ready_save', 'stock_ready_delete') then
    if not tandem.office_can(v_user.role, 'doc:transfer', 'edit') then
      return tandem.err('forbidden', 'Нет права менять, что склады получают готовым'); end if;
    if v_store is null then return tandem.err('validation', 'Укажите склад'); end if;
    if not tandem.user_store_ok(v_user.id, v_store) then
      return tandem.err('forbidden', 'Этот склад не закреплён за вами'); end if;
    perform set_config('lock_timeout', '5s', true);
    if action = 'stock_ready_delete' then
      delete from tandem.store_ready where store_id = v_store and item_code = payload->>'item_code'
        returning date_from into v_d1;
      if v_d1 is null then return tandem.err('not_found', 'Такой строки нет'); end if;
      -- с даты строки продажи снова раскладываются по карте
      perform tandem.store_ready_mark(v_store, payload->>'item_code', v_d1, null);
      return jsonb_build_object('ok', true) || tandem.store_ready_resync_next(v_store, v_user.id);
    end if;
    if not exists (select 1 from tandem.stores where id = v_store and active) then
      return tandem.err('validation', 'Склад не найден или выключен'); end if;
    if not exists (select 1 from tandem.items where code = payload->>'item_code') then
      return tandem.err('validation', 'Позиция не найдена'); end if;
    begin
      -- формат строгий: «01.10.2026» Postgres молча понял бы как 10 января
      if coalesce(payload->>'date_from', '') !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' then raise exception 'date'; end if;
      v_d1 := (payload->>'date_from')::date;
    exception when others then
      return tandem.err('validation', 'Дата — в формате ГГГГ-ММ-ДД');
    end;
    if v_d1 is null or v_d1 < date '2024-01-01' then
      return tandem.err('validation', 'Укажите дату, с которой склад получает позицию готовой (не раньше 01.01.2024)'); end if;
    perform tandem.store_ready_set(v_store, payload->>'item_code', v_d1, 'manual');
    return jsonb_build_object('ok', true) || tandem.store_ready_resync_next(v_store, v_user.id);
  end if;

  -- Закупки за период: по поставщикам и по товарам (проведённые приходы). Цена — средняя за период,
  -- мин/макс показывают разброс цен у поставщиков. У поставщика — средняя накладная (avg = сумма /
  -- накладных), в totals — итог отчёта, как «Итого: 133 накладных, 13,9 млн» в iiko (R5). Суммы строк
  -- приходов уже округлены до копеек при проведении, поэтому итог сходится с суммой колонки.
  if action = 'stock_purchases_report' then
    if not tandem.office_can(v_user.role, 'doc:invoice_in', 'view') then
      return tandem.err('forbidden', 'Нет права смотреть приходы'); end if;
    v_d1 := coalesce(nullif(payload->>'date_from','')::date, date_trunc('month', current_date)::date);
    v_d2 := coalesce(nullif(payload->>'date_to','')::date, current_date);
    if v_d2 < v_d1 then return tandem.err('validation', 'Дата «по» раньше даты «с»'); end if;
    return (with l as (
        select d.id as doc_id, d.counteragent_id, l.item_code, l.qty, coalesce(l.sum, l.qty * coalesce(l.price, 0)) as s
          from tandem.documents d join tandem.document_lines l on l.document_id = d.id and l.line_kind = 'item'
         where d.doc_type = 'invoice_in' and d.status = 'posted' and d.doc_date between v_d1 and v_d2
           -- S-R3 2: склад не выбран - без учебных и складов служебных точек
           and d.store_to in (select tandem.report_store_ids(v_user, v_store))
      )
      select jsonb_build_object('ok', true, 'date_from', v_d1, 'date_to', v_d2,
        'suppliers', (select coalesce(jsonb_agg(jsonb_build_object('counteragent_id', x.counteragent_id,
            'name', coalesce(c.name, 'без поставщика'), 'docs', x.docs, 'items', x.items, 'sum', round(x.s, 2),
            'avg', round(x.s / x.docs, 2)) order by x.s desc), '[]'::jsonb)
          from (select counteragent_id, count(distinct doc_id) docs, count(distinct item_code) items, sum(s) s from l group by counteragent_id) x
          left join tandem.counteragents c on c.id = x.counteragent_id),
        'items', (select coalesce(jsonb_agg(jsonb_build_object('item_code', x.item_code, 'artikul', i.artikul, 'name', i.name, 'unit_id', i.unit_id,
            'qty', round(x.q, 4), 'sum', round(x.s, 2), 'avg_price', case when x.q <> 0 then round(x.s / x.q, 2) end,
            'min_price', round(x.pmin, 2), 'max_price', round(x.pmax, 2), 'suppliers', x.sup) order by x.s desc), '[]'::jsonb)
          from (select l.item_code, sum(l.qty) q, sum(l.s) s, min(l.s / nullif(l.qty, 0)) pmin, max(l.s / nullif(l.qty, 0)) pmax,
                       count(distinct l.counteragent_id) sup from l group by l.item_code) x
          join tandem.items i on i.code = x.item_code),
        'totals', (select jsonb_build_object('docs', count(distinct l.doc_id), 'sum', round(coalesce(sum(l.s), 0), 2),
            'items', count(distinct l.item_code), 'suppliers', count(distinct coalesce(l.counteragent_id::text, '')),
            'avg', case when count(distinct l.doc_id) > 0 then round(sum(l.s) / count(distinct l.doc_id), 2) end)
          from l)));
  end if;

  -- Прибыль по точкам за период, как «Отчёт о прибылях и убытках» iiko в части продуктов: выручка и
  -- себестоимость проданного, списания (порча, проработка, питание персонала), излишки и недостачи
  -- инвентаризаций (surplus, shortage — положительными; inventory — их нетто, как раньше) по складам точки.
  -- Склады без точки (цех, общий склад) — отдельной строкой.
  -- Точка склада (R3) — привязка склада к точке, а если её нет — точка, у которой этот склад по умолчанию:
  -- продажи точки списываются с её склада по умолчанию, и без этого выручка Столовой Актау («Кухня Актау»
  -- ни к какой точке не привязана) уходила в «Склады без точки». Несколько таких точек — первая по имени
  -- (действующие раньше выключенных).
  -- Ввод начальных остатков (R1) — не доход и не убыток: ни его движения, ни переоценка ушедшего в минус,
  -- которую он сделал, в отчёт не идут (это поправка к оценке того, что было до дня X, — не прибыль периода).
  -- Переоценка остатка (строки adj, второй круг V2) — поле reval = −Σ adj по складам точки за период;
  -- она входит в cost: продажа в минус шла по старой средней, а приход оценил проданное по своей цене.
  -- discounts — скидки кассы: Σ (прейскурант − цена) × кол-во по активным чекам точки, где цена ниже
  -- прейскуранта (у точек без кассы 0); выручка в отчёте уже за вычетом скидок. incomplete — сколько
  -- проданных позиций с неполной себестоимостью на дату продажи (как в doc_sales_report).
  if action = 'stock_pnl_report' then
    if not tandem.office_can(v_user.role, 'doc:sale', 'view') then
      return tandem.err('forbidden', 'Нет права смотреть продажи'); end if;
    v_d1 := coalesce(nullif(payload->>'date_from','')::date, date_trunc('month', current_date)::date);
    v_d2 := coalesce(nullif(payload->>'date_to','')::date, current_date);
    if v_d2 < v_d1 then return tandem.err('validation', 'Дата «по» раньше даты «с»'); end if;
    return (with sp as (
        -- S-R3 2: по умолчанию без учебных складов и складов учебных и служебных точек; точку выбрали явно
        -- (point_id) - её склады, какие бы они ни были (так дымовой тест смотрит служебную кассу)
        select x.store_id, x.point_id from (
          select s.id as store_id,
                 coalesce(s.point_id, (select p.id from tandem.points p where p.default_store_id = s.id
                                        order by p.active desc, p.name, p.id limit 1)) as point_id
            from tandem.stores s) x
         where tandem.user_store_ok(v_user.id, x.store_id)
           and case when nullif(payload->>'point_id', '') is not null then x.point_id is not distinct from nullif(payload->>'point_id', '')
                    else x.store_id in (select tandem.report_store_ids(v_user, null)) end
      ), rev as (
        select sp.point_id, sum(l.sum) v
          from tandem.documents d join tandem.document_lines l on l.document_id = d.id and l.line_kind = 'item'
          join sp on sp.store_id = d.store_from
         where d.doc_type = 'sale' and d.status = 'posted' and d.doc_date between v_d1 and v_d2
           and tandem.user_store_ok(v_user.id, d.store_from)
         group by sp.point_id
      ), mv as (
        -- суммы по количеству (строки-поправки с qty = 0 дают в них 0) и поправки adj любых документов — в reval
        select sp.point_id,
               coalesce(sum(m.qty * m.unit_cost) filter (where d.doc_type = 'writeoff'), 0) as writeoff,
               coalesce(sum(m.qty * m.unit_cost) filter (where d.doc_type = 'inventory' and m.qty > 0), 0) as surplus,
               coalesce(sum(m.qty * m.unit_cost) filter (where d.doc_type = 'inventory' and m.qty < 0), 0) as shortage,
               coalesce(sum(m.adj), 0) as adj
          from tandem.stock_moves m join tandem.documents d on d.id = m.document_id
          join sp on sp.store_id = m.store_id
         where (d.doc_type in ('sale', 'writeoff', 'inventory') or m.adj <> 0)
           and not (d.doc_type = 'inventory' and coalesce(d.reason, '') = 'opening')
           and m.move_date between v_d1 and v_d2
           and tandem.user_store_ok(v_user.id, m.store_id)
         group by sp.point_id
      ), sc as (
        -- S-R3 11: себестоимость проданного - по строкам расхода проведённых продаж (суммы строк округлены до
        -- тиына), как во вкладке «Продажи» и в «Продажах по блюдам»: обе цифры совпадают
        select sp.point_id, sum(coalesce(l.sum, 0)) v
          from tandem.documents d join tandem.document_lines l on l.document_id = d.id and l.line_kind = 'consume'
          join sp on sp.store_id = d.store_from
         where d.doc_type = 'sale' and d.status = 'posted' and d.doc_date between v_d1 and v_d2
           and tandem.user_store_ok(v_user.id, d.store_from)
         group by sp.point_id
      ), disc as (
        -- скидки видны тому, кому виден склад точки (кладовщик с закреплёнными складами — только своих)
        select c.point_id, sum((l.price_list - l.price) * l.qty) v
          from tandem.checks c join tandem.check_lines l on l.check_id = c.id
          join tandem.points p on p.id = c.point_id
         where c.status = 'active' and c.check_date between v_d1 and v_d2 and l.price_list > l.price
           and case when nullif(payload->>'point_id', '') is not null then c.point_id = nullif(payload->>'point_id', '')
                    else tandem.report_point_ok(v_user, c.point_id) end
           and (not exists (select 1 from tandem.user_stores us where us.user_id = v_user.id)
                or (p.default_store_id is not null and tandem.user_store_ok(v_user.id, p.default_store_id)))
         group by c.point_id
      ), sold as (
        select distinct sp.point_id, l.item_code, d.doc_date
          from tandem.documents d join tandem.document_lines l on l.document_id = d.id and l.line_kind = 'item'
          join sp on sp.store_id = d.store_from
         where d.doc_type = 'sale' and d.status = 'posted' and d.doc_date between v_d1 and v_d2
           and tandem.user_store_ok(v_user.id, d.store_from)
      ), mi as (
        select cm.item_code, cm.doc_date
          from (select array_agg(z.item_code) as ic, array_agg(z.doc_date) as dd
                  from (select distinct sold.item_code, sold.doc_date from sold) z) a
          cross join lateral tandem.cost_missing_at(a.ic, a.dd) cm
         where cardinality(cm.missing) > 0
      ), inc as (
        select sold.point_id, count(distinct sold.item_code) as n
          from sold join mi on mi.item_code = sold.item_code and mi.doc_date = sold.doc_date
         group by sold.point_id
      ), k as (
        select point_id from rev union select point_id from mv union select point_id from disc
      ), x as (
        select k.point_id, p.name, p.sort_order,
               round(coalesce(r.v, 0), 2) as revenue,
               round(coalesce(sc.v, 0) - coalesce(mv.adj, 0), 2) as cost,
               round(-coalesce(mv.adj, 0), 2) as reval,
               round(-coalesce(mv.writeoff, 0), 2) as writeoff,
               round(coalesce(mv.surplus, 0), 2) as surplus,
               round(-coalesce(mv.shortage, 0), 2) as shortage,
               round(coalesce(dc.v, 0), 2) as discounts,
               coalesce(inc.n, 0) as incomplete
          from k left join tandem.points p on p.id = k.point_id
          left join rev r on r.point_id is not distinct from k.point_id
          left join mv on mv.point_id is not distinct from k.point_id
          left join sc on sc.point_id is not distinct from k.point_id
          left join disc dc on dc.point_id is not distinct from k.point_id
          left join inc on inc.point_id is not distinct from k.point_id
      )
      select jsonb_build_object('ok', true, 'date_from', v_d1, 'date_to', v_d2, 'rows', (select coalesce(jsonb_agg(jsonb_build_object(
          'point_id', x.point_id, 'point_name', coalesce(x.name, 'Склады без точки'),
          'revenue', x.revenue, 'cost', x.cost, 'reval', x.reval, 'writeoff', x.writeoff,
          'inventory', x.surplus - x.shortage, 'surplus', x.surplus, 'shortage', x.shortage,
          'discounts', x.discounts, 'incomplete', x.incomplete)
          order by x.sort_order nulls last, x.name), '[]'::jsonb) from x)));
  end if;

  -- Расход для 1С: сколько продуктов ушло на проданное за период, в позициях и единицах 1С —
  -- основа акта списания «на основании продаж». Берётся расход проведённых продаж и актов
  -- производства, кроме полуфабрикатов (их в 1С нет: 1С видит сырьё, из которого они сделаны)
  -- и кроме проданного готовым — позиции с действующей на дату продажи техкартой, списанной
  -- самой: её сырьё уже в акте производства (0041, вместо признака sell_from_stock).
  -- Сумма — по себестоимости движений нашего склада; переоценки остатка (строки adj, qty = 0) сюда не
  -- попадают — отбор только по расходу (qty < 0).
  if action = 'stock_1c_report' then
    if not tandem.office_can(v_user.role, 'doc:sale', 'view') then
      return tandem.err('forbidden', 'Нет права смотреть продажи'); end if;
    v_d1 := coalesce(nullif(payload->>'date_from','')::date, date_trunc('month', current_date)::date);
    v_d2 := coalesce(nullif(payload->>'date_to','')::date, current_date);
    if v_d2 < v_d1 then return tandem.err('validation', 'Дата «по» раньше даты «с»'); end if;
    return jsonb_build_object('ok', true, 'date_from', v_d1, 'date_to', v_d2, 'rows', (
      with u as (
        select m.item_code, -sum(m.qty) as qty, -sum(m.qty * m.unit_cost) as s
          from tandem.stock_moves m
          join tandem.documents d on d.id = m.document_id
          join tandem.items i on i.code = m.item_code
         where d.doc_type in ('sale', 'production') and d.status = 'posted' and m.qty < 0
           and i.item_type <> 'prepared'
           and not (d.doc_type = 'sale' and tandem.active_chart(m.item_code, d.doc_date) is not null)
           and m.move_date between v_d1 and v_d2
           -- S-R3 2: склад не выбран - без учебных и складов служебных точек: учебное производство и учебные
           -- продажи не должны попасть в акт списания 1С
           and m.store_id in (select tandem.report_store_ids(v_user, v_store))
         group by m.item_code
      )
      select coalesce(jsonb_agg(jsonb_build_object(
          'item_code', u.item_code, 'name', i.name, 'unit_id', i.unit_id,
          'qty', round(u.qty, 4), 'sum', round(u.s, 2),
          'code_1c', i.code_1c, 'name_1c', c.name, 'unit_1c', c.unit, 'account_1c', c.account, 'k_1c', i.k_1c,
          'qty_1c', case when i.code_1c is not null and i.k_1c is not null then round(u.qty * i.k_1c, 3) end)
          order by c.name nulls last, i.name), '[]'::jsonb)
        from u join tandem.items i on i.code = u.item_code
        left join tandem.catalog_1c c on c.code = i.code_1c
       where round(u.qty, 4) <> 0));
  end if;

  -- Справочник позиций 1С — для выбора соответствия.
  if action = 'stock_1c_catalog_list' then
    return jsonb_build_object('ok', true, 'rows', (
      select coalesce(jsonb_agg(jsonb_build_object('code', code, 'name', name, 'unit', unit, 'account', account) order by name), '[]'::jsonb)
        from tandem.catalog_1c));
  end if;

  -- Загрузка справочника 1С (строки материальной ведомости) и, по желанию, соответствий по названию
  -- позиции учёта. Существующие соответствия не перезаписываются — их правят по одной.
  if action = 'stock_1c_catalog_save' then
    if not tandem.office_can(v_user.role, 'doc:sale', 'edit') then
      return tandem.err('forbidden', 'Нет права менять справочник 1С'); end if;
    insert into tandem.catalog_1c (code, name, unit, account)
      select btrim(x->>'code'), btrim(x->>'name'), nullif(btrim(x->>'unit'), ''), nullif(btrim(x->>'account'), '')
        from jsonb_array_elements(coalesce(payload->'rows', '[]'::jsonb)) x
       where nullif(btrim(x->>'code'), '') is not null and nullif(btrim(x->>'name'), '') is not null
      on conflict (code) do update set name = excluded.name, unit = excluded.unit, account = excluded.account;
    with l as (select lower(regexp_replace(btrim(x->>'name'), '[[:space:]]+', ' ', 'g')) as n, x->>'code' as code, (x->>'k')::numeric as k
                 from jsonb_array_elements(coalesce(payload->'links', '[]'::jsonb)) x
                where (x->>'k')::numeric > 0 and exists (select 1 from tandem.catalog_1c c where c.code = x->>'code'))
    update tandem.items i set code_1c = l.code, k_1c = l.k
      from l where lower(regexp_replace(btrim(i.name), '[[:space:]]+', ' ', 'g')) = l.n and i.active and i.code_1c is null;
    return jsonb_build_object('ok', true, 'catalog', (select count(*) from tandem.catalog_1c),
      'linked', (select count(*) from tandem.items where code_1c is not null));
  end if;

  -- Соответствие позиции учёта и позиции 1С: код 1С и сколько единиц 1С в одной нашей единице.
  -- Пустой код снимает соответствие.
  if action = 'stock_1c_link_save' then
    if not tandem.office_can(v_user.role, 'doc:sale', 'edit') then
      return tandem.err('forbidden', 'Нет права менять соответствия 1С'); end if;
    if not exists (select 1 from tandem.items where code = payload->>'item_code') then
      return tandem.err('not_found', 'Позиция не найдена'); end if;
    if nullif(payload->>'code_1c', '') is not null then
      if not exists (select 1 from tandem.catalog_1c where code = payload->>'code_1c') then
        return tandem.err('validation', 'Такой позиции в справочнике 1С нет'); end if;
      if coalesce(nullif(payload->>'k_1c', '')::numeric, 0) <= 0 then
        return tandem.err('validation', 'Коэффициент — число больше нуля: сколько единиц 1С в одной нашей'); end if;
    end if;
    update tandem.items set code_1c = nullif(payload->>'code_1c', ''),
           k_1c = case when nullif(payload->>'code_1c', '') is null then null else (payload->>'k_1c')::numeric end
     where code = payload->>'item_code';
    return jsonb_build_object('ok', true);
  end if;

  return tandem.err('unknown_action', 'Неизвестное действие: ' || action);
end $function$
;

CREATE OR REPLACE FUNCTION tandem.office_stock(action text, payload jsonb, v_user tandem.users)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'tandem', 'public'
AS $function$
declare
  v_id    uuid := nullif(payload->>'id','')::uuid;
  v_type  text;
  v_page  int  := greatest(coalesce((payload->>'page')::int, 1), 1);
  v_q     text := btrim(coalesce(payload->>'q',''));
  v_total int;
  v_rows  jsonb;
  v_num   text;
  v_store uuid := nullif(payload->>'store_id','')::uuid;
  v_code  text := nullif(payload->>'code','');
  v_doc   record;   -- строка документа; имя не d, иначе plpgsql перехватывает алиас d в подзапросах
  v_from  uuid; v_to uuid; v_ca uuid; v_date date; v_reason text;
  v_ext_num text; v_ext_date date;
  v_csv   text; v_sum numeric;
  v_d1    date; v_d2 date; v_res jsonb; v_cnt jsonb := '{}'::jsonb; v_rep record;
  v_key   text; v_qkey text; v_bad text;
  v_vtypes text[];   -- S-R3 8: типы документов, которые роль может смотреть (doc:<тип>:view)
begin
  -- ---------- журнал ----------
  if action = 'docs_list' then
    -- S-R3 8: журнал показывает только типы документов, которые роль может смотреть (doc:<тип>:view) -
    -- технолог без права на приходы не видит накладные с ценами и поставщиками.
    v_vtypes := array(select substr(rp.section, 5) from tandem.role_permissions rp
                       where rp.role = v_user.role and rp.action = 'view' and rp.section like 'doc:%');
    -- count(*) over () считается до limit, поэтому общее число берётся из max(cnt),
    -- а сама служебная колонка убирается из строк (to_jsonb(x) - 'cnt').
    select coalesce(jsonb_agg(to_jsonb(x) - 'cnt'), '[]'::jsonb), coalesce(max(x.cnt), 0)
      into v_rows, v_total from (
      -- J: у черновика прихода сумма — Σ кол-во × цена строк (проведённый хранит её сам); кто провёл.
      select d.id, d.number, d.doc_type, d.doc_date, d.status, d.store_from, sf.name as store_from_name,
             d.store_to, st.name as store_to_name, d.counteragent_id, c.name as counteragent_name,
             d.reason, d.comment,
             case when d.status = 'draft' and d.doc_type in ('invoice_in', 'invoice_out')
                  -- S-R3 10: сумма округлённых до тиына строк, как при проведении (а не округлённая сумма)
                  then (select sum(round(l.qty * coalesce(l.price, 0), 2)) from tandem.document_lines l
                         where l.document_id = d.id and l.line_kind = 'item')
                  else d.total_sum end as total_sum,
             d.ext_number, d.ext_date,
             u.name as created_by_name, d.posted_at, pu.name as posted_by_name,
             count(*) over () as cnt
      from tandem.documents d
      left join tandem.stores sf on sf.id = d.store_from
      left join tandem.stores st on st.id = d.store_to
      left join tandem.counteragents c on c.id = d.counteragent_id
      left join tandem.users u on u.id = d.created_by
      left join tandem.users pu on pu.id = d.posted_by
      where (nullif(payload->>'doc_type','') is null or d.doc_type = payload->>'doc_type')
        and (v_store is null or d.store_from = v_store or d.store_to = v_store)
        and (nullif(payload->>'status','') is null or d.status = payload->>'status')
        and (nullif(payload->>'date_from','') is null or d.doc_date >= (payload->>'date_from')::date)
        and (nullif(payload->>'date_to','') is null or d.doc_date <= (payload->>'date_to')::date)
        -- поиск — и по № накладной поставщика (бухгалтер ищет «А-7781» и «7781», J); % и _ — буквально
        and (v_q = '' or d.number ilike '%'||tandem.like_escape(v_q)||'%' or c.name ilike '%'||tandem.like_escape(v_q)||'%'
             or d.comment ilike '%'||tandem.like_escape(v_q)||'%' or d.ext_number ilike '%'||tandem.like_escape(v_q)||'%')
        and tandem.user_doc_ok(v_user.id, d.store_from, d.store_to)
        and d.doc_type = any(v_vtypes)
      order by d.doc_date desc, d.created_at desc limit 200 offset (v_page-1)*200) x;
    return jsonb_build_object('ok', true, 'rows', v_rows, 'total', v_total, 'page', v_page,
                              'pages', greatest(ceil(v_total/200.0)::int, 1));
  end if;

  -- ---------- карточка ----------
  if action = 'doc_get' then
    select * into v_doc from tandem.documents where id = v_id;
    if v_doc.id is null then return tandem.err('not_found', 'Документ не найден'); end if;
    if not tandem.user_doc_ok(v_user.id, v_doc.store_from, v_doc.store_to) then
      return tandem.err('forbidden', 'Документ чужого склада'); end if;
    if not tandem.office_can(v_user.role, 'doc:' || v_doc.doc_type, 'view') then
      return tandem.err('forbidden', 'Нет права смотреть документы этого типа'); end if;
    -- ext_number/ext_date/source_*/posted_at приходят в ответ сами: карточка отдаёт to_jsonb(документа).
    -- Для печати (G): кто создал и провёл, БИН поставщика, у строк — код iiko (артикул) и группа.
    return jsonb_build_object('ok', true, 'doc', (
      select to_jsonb(dd) || jsonb_build_object(
        'store_from_name', (select name from tandem.stores where id = dd.store_from),
        'store_to_name', (select name from tandem.stores where id = dd.store_to),
        'counteragent_name', (select name from tandem.counteragents where id = dd.counteragent_id),
        'counteragent_bin', (select bin from tandem.counteragents where id = dd.counteragent_id),
        'created_by_name', (select name from tandem.users where id = dd.created_by),
        'posted_by_name', (select name from tandem.users where id = dd.posted_by),
        'lines', (select coalesce(jsonb_agg(jsonb_build_object('id', l.id, 'item_code', l.item_code, 'name', i.name,
                    'unit_id', coalesce(l.unit_id, i.unit_id), 'item_type', i.item_type, 'qty', l.qty, 'price', l.price, 'sum', l.sum,
                    'fact_qty', l.fact_qty, 'calc_qty', l.calc_qty, 'note', l.note, 'note_name', (select n.name from tandem.items n where n.code = l.note), 'sort_order', l.sort_order,
                    'artikul', i.artikul,
                    'group_name', coalesce((select g.name from tandem.item_groups g where g.id = i.group_id), i.group_name),
                    -- у проведённой инвентаризации price — введённая цена излишка (A1), а cost — себестоимость,
                    -- по которой разница фактически встала (из движения строки); без разницы — null
                    'cost', case when dd.doc_type = 'inventory' and dd.status = 'posted'
                                 then (select m.unit_cost from tandem.stock_moves m
                                        where m.line_id = l.id and m.item_code = l.item_code and m.qty <> 0
                                        order by m.id limit 1) end,
                    -- у инвентаризации подсказка «расчёт» — уже проведённое по её день включительно: ровно
                    -- то, с чем проведение сравнит факт (0041, ревью п. 7, второй круг V1); у проведённой —
                    -- без её собственных движений; у прочих документов — текущий остаток
                    'current_qty', case when dd.doc_type = 'inventory'
                                        then tandem.stock_qty_at(dd.store_from, l.item_code, dd.doc_date)
                                             - coalesce((select sum(m.qty) from tandem.stock_moves m
                                                          where m.document_id = dd.id and m.store_id = dd.store_from
                                                            and m.item_code = l.item_code), 0)
                                        else (select qty from tandem.stock_balances b
                                              where b.store_id = coalesce(dd.store_from, dd.store_to) and b.item_code = l.item_code) end)
                    order by l.sort_order), '[]'::jsonb)
                  from tandem.document_lines l join tandem.items i on i.code = l.item_code
                  where l.document_id = dd.id and l.line_kind = 'item'),
        'consume', (select coalesce(jsonb_agg(jsonb_build_object('item_code', l.item_code, 'name', i.name, 'unit_id', l.unit_id,
                    'qty', l.qty, 'price', l.price, 'sum', l.sum, 'for_item', l.note, 'back', l.line_kind = 'back', 'artikul', i.artikul,
                    'group_name', coalesce((select g.name from tandem.item_groups g where g.id = i.group_id), i.group_name))
                    order by l.sort_order, i.name), '[]'::jsonb)
                  from tandem.document_lines l join tandem.items i on i.code = l.item_code
                  where l.document_id = dd.id and l.line_kind in ('consume', 'back')))
      from tandem.documents dd where dd.id = v_id));
  end if;

  -- ---------- сохранение черновика ----------
  if action = 'doc_save' then
    v_type := payload->>'doc_type';
    if v_type = 'sale' then
      return tandem.err('validation', 'Продажа создаётся отчётом точки, руками её не заводят'); end if;
    if v_type is null or v_type not in ('invoice_in','invoice_out','transfer','writeoff','production','inventory','resort') then /* 0071 */ /* 0074 */
      return tandem.err('validation', 'Неизвестный тип документа'); end if;
    if not tandem.office_can(v_user.role, 'doc:'||v_type, 'edit') then
      return tandem.err('forbidden', 'Нет права на документы этого типа'); end if;
    -- Дата: мусор и несуществующий день — понятная ошибка, а не сбой; окно — с 01.01.2024 по местное
    -- «завтра» (контракт п. 17, ревью п. 65): опечатка в годе у инвентаризации останавливала проведение
    -- всех продаж склада. Окно проверяется ниже, только у нового документа или при смене даты (второй
    -- круг V3): черновик плана на послезавтра правится и проводится («Провести» сначала сохраняет).
    -- Новые документы плана заявок датируются днём плана, он бывает и позже завтрашнего — им
    -- orders_make_docs открывает окно на время своего вызова. Формат строгий: «01.10.2026» Postgres
    -- молча понял бы как 10 января.
    if coalesce(payload->>'doc_date', '') !~ '^([0-9]{4}-[0-9]{2}-[0-9]{2})?$'
       or coalesce(payload->>'ext_date', '') !~ '^([0-9]{4}-[0-9]{2}-[0-9]{2})?$' then
      return tandem.err('validation', 'Дата — в формате ГГГГ-ММ-ДД'); end if;
    -- S-R3 14: пустая дата - у нового документа сегодняшняя (местная), у существующего прежняя (ниже):
    -- раньше очищенное поле даты молча переносило черновик задним числом на сегодня.
    begin
      v_date := nullif(payload->>'doc_date','')::date;
    exception when others then
      return tandem.err('validation', 'Неверная дата документа');
    end;
    v_from   := nullif(payload->>'store_from','')::uuid;
    v_to     := nullif(payload->>'store_to','')::uuid;
    v_ca     := nullif(payload->>'counteragent_id','')::uuid;
    v_reason := nullif(payload->>'reason','');
    -- Ключ формы (контракт п. 8): повтор сохранения с тем же ключом правит тот же документ.
    v_key    := nullif(btrim(coalesce(payload->>'client_key', '')), '');
    if length(v_key) > 64 then
      return tandem.err('validation', 'Ключ документа (client_key) — не длиннее 64 символов'); end if;
    -- Накладная поставщика — только у прихода; у прочих типов поля молча обнуляются. Пробелы по краям
    -- номера — опечатка, а не часть номера (по нему ищут и узнают дубль, K).
    v_ext_num  := case when v_type = 'invoice_in' then nullif(btrim(coalesce(payload->>'ext_number','')),'') end;
    begin
      v_ext_date := case when v_type = 'invoice_in' then nullif(payload->>'ext_date','')::date end;
    exception when others then
      return tandem.err('validation', 'Неверная дата накладной поставщика');
    end;
    if v_type = 'invoice_in' and (v_to is null or v_ca is null) then
      return tandem.err('validation', 'Приходу нужны склад и поставщик'); end if;
    if v_type = 'invoice_out' and (v_from is null or v_ca is null) then
      return tandem.err('validation', 'Расходной накладной нужны склад и покупатель'); end if;
    if v_type = 'transfer' and (v_from is null or v_to is null or v_from = v_to) then
      return tandem.err('validation', 'Перемещению нужны два разных склада'); end if;
    if v_type in ('writeoff','production','inventory','invoice_out','resort') and v_from is null then
      return tandem.err('validation', 'Укажите склад'); end if;
    if v_type = 'writeoff' and v_reason is null then
      return tandem.err('validation', 'Укажите причину списания'); end if;
    -- A2: 'opening' — пометка «ввод начальных остатков (день X)», только у инвентаризации; у неё другой
    -- причины не бывает. У прочих типов — как было: причины списания (A3: + брак, представительские,
    -- хозяйственные нужды).
    if v_reason = 'opening' and v_type <> 'inventory' then
      return tandem.err('validation', 'Пометка «ввод остатков» бывает только у инвентаризации'); end if;
    if v_type = 'inventory' and v_reason is not null and v_reason <> 'opening' then
      return tandem.err('validation', 'У инвентаризации бывает только пометка «ввод остатков»'); end if;
    if v_reason is not null and v_reason <> 'opening'
       and v_reason not in ('spoilage', 'tasting', 'staff_meals', 'other', 'defect', 'hospitality', 'internal') then
      return tandem.err('validation', 'Неизвестная причина списания'); end if;
    if v_type = 'invoice_in' then v_from := null; end if;
    if v_type in ('writeoff','production','inventory','invoice_out','resort') then v_to := null; end if;
    -- Кладовщик с привязкой к складам создаёт документы только от своего склада.
    if not tandem.user_store_ok(v_user.id, tandem.doc_own_store(v_type, v_from, v_to)) then
      return tandem.err('forbidden', 'Этот склад не закреплён за вами'); end if;
    if jsonb_typeof(payload->'lines') <> 'array' then
      return tandem.err('validation', 'Строки не переданы'); end if;
    if exists (select 1 from jsonb_array_elements(payload->'lines') x
               where not exists (select 1 from tandem.items where code = x->>'item_code')) then
      return tandem.err('validation', 'В строках есть неизвестная позиция'); end if;
    -- Числа строк — до записи, с названием позиции (ревью п. 66, контракт п. 17): прежде минус в
    -- количестве или факте ронял сохранение на ограничении таблицы, и форма молча не сохранялась.
    -- Сначала вид числа, потом знак: приведение не должно встретить текст.
    -- S5.1: названия всех таких строк в их порядке — до трёх, дальше «и ещё N».
    v_qkey := case when v_type = 'inventory' then 'fact_qty' else 'qty' end;
    select tandem.item_names_text(array_agg(x->>'item_code' order by t.ord)) into v_bad
      from jsonb_array_elements(payload->'lines') with ordinality t(x, ord)
     where coalesce(nullif(x->>v_qkey, ''), '0') !~ '^-?([0-9]+([.][0-9]*)?|[.][0-9]+)([eE][-+]?[0-9]+)?$'
        or coalesce(nullif(x->>'price', ''), '0') !~ '^-?([0-9]+([.][0-9]*)?|[.][0-9]+)([eE][-+]?[0-9]+)?$';
    if v_bad is not null then
      return tandem.err('validation', 'Количество и цена — числа: ' || v_bad); end if;
    select tandem.item_names_text(array_agg(x->>'item_code' order by t.ord)) into v_bad
      from jsonb_array_elements(payload->'lines') with ordinality t(x, ord)
     where coalesce(nullif(x->>v_qkey, ''), '0')::numeric < 0;
    if v_bad is not null then
      return tandem.err('validation', case when v_type = 'inventory' then 'Факт' else 'Количество' end
                                      || ' не может быть меньше нуля: ' || v_bad); end if;
    select tandem.item_names_text(array_agg(x->>'item_code' order by t.ord)) into v_bad
      from jsonb_array_elements(payload->'lines') with ordinality t(x, ord)
     where coalesce(nullif(x->>'price', ''), '0')::numeric < 0;
    if v_bad is not null then
      return tandem.err('validation', 'Цена не может быть меньше нуля: ' || v_bad); end if;
    if v_id is null and v_key is not null then
      -- Повтор после потерянного ответа (двойное «Провести», обрыв связи на телефоне): тот же ключ
      -- формы — тот же документ, второй не заводится (ревью п. 6, 16, 20). Сохранения с одним ключом
      -- идут по очереди, иначе оба успевали бы не найти документ и завести по своему.
      perform pg_advisory_xact_lock(hashtext('tandem.doc_key:' || v_key));
      select id into v_id from tandem.documents where client_key = v_key;
    end if;
    if v_id is null then
      v_date := coalesce(v_date, tandem.local_now()::date);
      if v_date < date '2024-01-01' or (v_date > tandem.local_now()::date + 1
           and coalesce(current_setting('tandem.orders_docs', true), '') <> '1') then
        return tandem.err('validation', 'Дата документа — не раньше 01.01.2024 и не позже завтрашнего дня');
      end if;
      v_num := tandem.next_doc_number(v_type, v_date);
      insert into tandem.documents (doc_type, number, doc_date, store_from, store_to, counteragent_id, reason,
                                    comment, ext_number, ext_date, created_by, updated_by, client_key)
        values (v_type, v_num, v_date, v_from, v_to, v_ca, v_reason,
                payload->>'comment', v_ext_num, v_ext_date, v_user.id, v_user.id, v_key)
        returning id into v_id;
    else
      -- C1: документ берётся под лок до проверки статуса — иначе параллельное проведение
      -- успевало пройти между чтением статуса и перезаписью строк, и проведённый документ
      -- оставался с чужими строками.
      select * into v_doc from tandem.documents where id = v_id for update;
      if v_doc.id is null then return tandem.err('not_found', 'Документ не найден'); end if;
      if v_doc.status <> 'draft' then
        return tandem.err('validation', 'Проведённый документ не правится — сначала отмените проведение'); end if;
      if v_doc.doc_type <> v_type then return tandem.err('validation', 'Тип документа менять нельзя'); end if;
      -- и чужой черновик не перетащить на свой склад: проверяется и старый склад документа.
      if not tandem.user_store_ok(v_user.id, tandem.doc_own_store(v_doc.doc_type, v_doc.store_from, v_doc.store_to)) then
        return tandem.err('forbidden', 'Документ чужого склада'); end if;
      v_date := coalesce(v_date, v_doc.doc_date);
      -- окно дат — только если дату меняют (второй круг V3)
      if v_date is distinct from v_doc.doc_date
         and (v_date < date '2024-01-01' or (v_date > tandem.local_now()::date + 1
              and coalesce(current_setting('tandem.orders_docs', true), '') <> '1')) then
        return tandem.err('validation', 'Дата документа — не раньше 01.01.2024 и не позже завтрашнего дня');
      end if;
      v_num := v_doc.number;
      -- Пометку «ввод остатков» не стирает сохранение, которое о ней не знает (телефон не шлёт reason):
      -- ключа нет вовсе — пометка остаётся; пришёл null — снята.
      if v_type = 'inventory' and not (payload ? 'reason') then v_reason := v_doc.reason; end if;
      update tandem.documents set doc_date = v_date, store_from = v_from, store_to = v_to, counteragent_id = v_ca,
        reason = v_reason, comment = payload->>'comment', ext_number = v_ext_num, ext_date = v_ext_date,
        updated_by = v_user.id, updated_at = now() where id = v_id;
      delete from tandem.document_lines where document_id = v_id;
    end if;
    insert into tandem.document_lines (document_id, item_code, qty, unit_id, price, fact_qty, note, sort_order)
      select v_id, x->>'item_code',
             case when v_type = 'inventory' then coalesce(nullif(x->>'fact_qty','')::numeric, 0)
                  else coalesce(nullif(x->>'qty','')::numeric, 0) end,
             i.unit_id, nullif(x->>'price','')::numeric,
             case when v_type = 'inventory' then nullif(x->>'fact_qty','')::numeric end,
             nullif(x->>'note',''), (ord-1)::int
      from jsonb_array_elements(payload->'lines') with ordinality t(x, ord)
      join tandem.items i on i.code = x->>'item_code';
    -- K: тот же № накладной у того же поставщика в другом приходе — вероятно, накладную внесли дважды.
    -- Документ сохраняется (бывают совпадения у разных лет и правки), форма предупреждает по dup_of.
    if v_type = 'invoice_in' and v_ext_num is not null then
      select jsonb_build_object('id', x.id, 'number', x.number, 'doc_date', x.doc_date, 'status', x.status) into v_res
        from tandem.documents x
       where x.doc_type = 'invoice_in' and x.counteragent_id = v_ca and x.id <> v_id
         and lower(btrim(x.ext_number)) = lower(v_ext_num)
       order by (x.status = 'posted') desc, x.doc_date, x.number limit 1;
    end if;
    return jsonb_build_object('ok', true, 'id', v_id, 'number', v_num)
           || case when v_res is not null then jsonb_build_object('dup_of', v_res) else '{}'::jsonb end;
  end if;

  -- ---------- пометка «ввод начальных остатков» (A2) ----------
  -- Пометка для отчётов (ввод остатков — не доход и не убыток), а не правка документа: меняется у
  -- черновика и у проведённой, движения не трогает.
  if action = 'doc_set_opening' then
    if coalesce(payload->>'opening', '') not in ('true', 'false') then
      return tandem.err('validation', 'Укажите opening: true или false'); end if;
    select * into v_doc from tandem.documents where id = v_id for update;
    if v_doc.id is null then return tandem.err('not_found', 'Документ не найден'); end if;
    if not tandem.office_can(v_user.role, 'doc:inventory', 'edit') then
      return tandem.err('forbidden', 'Нет права на документы этого типа'); end if;
    if not tandem.user_store_ok(v_user.id, tandem.doc_own_store(v_doc.doc_type, v_doc.store_from, v_doc.store_to)) then
      return tandem.err('forbidden', 'Документ чужого склада'); end if;
    if v_doc.doc_type <> 'inventory' then
      return tandem.err('validation', 'Пометка «ввод остатков» бывает только у инвентаризации'); end if;
    v_reason := case when (payload->>'opening')::boolean then 'opening' end;
    if v_reason is distinct from v_doc.reason then
      update tandem.documents set reason = v_reason, updated_by = v_user.id, updated_at = now() where id = v_id;
    end if;
    return jsonb_build_object('ok', true, 'id', v_id, 'opening', v_reason is not null, 'reason', v_reason);
  end if;

  -- ---------- предпросмотр / проведение / отмена / удаление ----------
  if action in ('doc_preview','doc_post','doc_unpost','doc_delete') then
    select * into v_doc from tandem.documents where id = v_id;
    if v_doc.id is not null and not tandem.user_store_ok(v_user.id,
         tandem.doc_own_store(v_doc.doc_type, v_doc.store_from, v_doc.store_to)) then
      return tandem.err('forbidden', 'Документ чужого склада'); end if;
    if v_doc.source_kind = 'opt' and action <> 'doc_preview' then   /* 0083 */
      return tandem.err('validation', 'Это отгрузка опта: отменяется в разделе «Опт» кнопкой «Отменить отгрузку»'); end if;
    -- Продажа — зеркало отчёта точки: её не проводят, не отменяют и не удаляют руками,
    -- иначе склад разойдётся с отчётом. Пересчёт — действием doc_sales_sync.
    if v_doc.doc_type = 'sale' and action <> 'doc_preview' then
      return tandem.err('validation', 'Продажа ведётся отчётом точки — пересчитайте её во вкладке «Продажи»'); end if;
  end if;
  if action = 'doc_preview' then
    if not exists (select 1 from tandem.documents where id = v_id) then
      return tandem.err('not_found', 'Документ не найден'); end if;
    v_res := jsonb_build_object('ok', true) || tandem.doc_preview(v_id);
    -- S-R3 1: у черновика описи - итог разницы, как его сейчас посчитает проведение: окно «Провести
    -- документ?» показывает его, и перевёрнутый расчёт виден до проведения.
    if v_doc.doc_type = 'inventory' and v_doc.status = 'draft' then
      select round(coalesce(sum(round(x.diff * case when x.diff > 0 and x.price > 0 then x.price
                                                    else tandem.store_avg(v_doc.store_from, x.item_code) end, 2)), 0), 2)
        into v_sum
        from (select l.item_code, l.price, l.fact_qty - tandem.stock_qty_at(v_doc.store_from, l.item_code, v_doc.doc_date) as diff
                from tandem.document_lines l
               where l.document_id = v_id and l.line_kind = 'item' and l.fact_qty is not null) x;
      v_res := v_res || jsonb_build_object('total_sum', v_sum);
    end if;
    return v_res;
  end if;
  if action = 'doc_post'   then return tandem.doc_post(v_id, v_user);   end if;
  if action = 'doc_unpost' then return tandem.doc_unpost(v_id, v_user); end if;
  if action = 'doc_delete' then
    -- C1: тот же лок, что и в doc_save, плюс status = 'draft' в самом delete —
    -- проведённый документ не может быть удалён даже при гонке с doc_post.
    select * into v_doc from tandem.documents where id = v_id for update;
    if v_doc.id is null then return tandem.err('not_found', 'Документ не найден'); end if;
    if v_doc.status <> 'draft' then return tandem.err('validation', 'Удалять можно только черновики'); end if;
    if not tandem.office_can(v_user.role, 'doc:'||v_doc.doc_type, 'edit') then
      return tandem.err('forbidden', 'Нет права на документы этого типа'); end if;
    delete from tandem.documents where id = v_id and status = 'draft';
    return jsonb_build_object('ok', true);
  end if;

  -- ---------- продажи: отчёты точек и их документы ----------
  if action = 'doc_sales_list' then
    if not tandem.office_can(v_user.role, 'doc:sale', 'view') then
      return tandem.err('forbidden', 'Нет права смотреть продажи'); end if;
    v_d1 := coalesce(nullif(payload->>'date_from','')::date, current_date - 7);
    v_d2 := coalesce(nullif(payload->>'date_to','')::date, current_date);
    return jsonb_build_object('ok', true, 'rows', (
      select coalesce(jsonb_agg(jsonb_build_object(
        'report_id', r.id, 'report_date', r.report_date, 'point_id', p.id, 'point_name', p.name,
        -- склад продажи: у созданного документа — его собственный (документ остаётся на складе дня, 0041)
        'point_mode', p.mode, 'store_id', coalesce(d.store_from, p.default_store_id), 'store_name', st.name,
        'money', r.cash + r.kaspi_qr + r.transfer + r.card,
        'lines', (select count(*) from tandem.sale_lines s where s.report_id = r.id)
               + (select count(*) from tandem.takeout_lines t where t.report_id = r.id),
        'doc_id', d.id, 'number', d.number, 'status', d.status, 'cost', d.total_sum, 'sync_note', d.sync_note,
        'sale_sum', (select sum(l.sum) from tandem.document_lines l where l.document_id = d.id and l.line_kind = 'item'),
        -- «Не пересчитана после изменения «готовым»…» — пересборку не пускает инвентаризация (как «изменён»);
        -- «Пересчёт: …» — помечена, ждёт пересборки частями (второй круг V7, V10)
        'state', case when d.id is not null and d.status = 'posted'
                           and (d.sync_note like 'Отчёт изменён%' or d.sync_note like 'Не пересчитана%') then 'locked'
                      when d.id is not null and d.status = 'posted'
                           and (d.sync_note like 'Сбой%' or d.sync_note like 'Пересчёт:%') then 'stale'
                      when d.id is not null and d.status = 'posted' then 'posted'
                      when d.id is not null then 'draft'
                      when p.default_store_id is null then 'no_store'
                      when exists (select 1 from tandem.sale_lines s where s.report_id = r.id and s.item_code is not null)
                        or exists (select 1 from tandem.takeout_lines t where t.report_id = r.id and t.item_code is not null)
                        then 'pending'
                      else 'none' end)
        order by r.report_date desc, p.sort_order), '[]'::jsonb)
      from tandem.daily_reports r
      join tandem.points p on p.id = r.point_id
      left join tandem.documents d on d.source_kind = 'daily_report' and d.source_id = r.id::text
      left join tandem.stores st on st.id = coalesce(d.store_from, p.default_store_id)
      where r.report_date between v_d1 and v_d2
        and (nullif(payload->>'point_id','') is null or r.point_id = payload->>'point_id')
        -- S-R3 2: точку не выбрали - учебные и служебные (zz_*) точки не показываются
        and (nullif(payload->>'point_id','') is not null or tandem.report_point_ok(v_user, p.id))
        and (not exists (select 1 from tandem.user_stores us where us.user_id = v_user.id)
             or exists (select 1 from tandem.user_stores us where us.user_id = v_user.id
                          and us.store_id in (p.default_store_id, d.store_from)))));
  end if;

  if action = 'doc_sales_sync' then
    if not tandem.office_can(v_user.role, 'doc:sale', 'edit') then
      return tandem.err('forbidden', 'Пересчитывать продажи может администратор, собственник или бухгалтер'); end if;
    v_d1 := nullif(payload->>'date_from','')::date;
    v_d2 := nullif(payload->>'date_to','')::date;
    if v_d1 is null or v_d2 is null or v_d2 < v_d1 then
      return tandem.err('validation', 'Укажите период'); end if;
    if v_d2 - v_d1 > 31 then return tandem.err('validation', 'Период не длиннее месяца'); end if;
    -- Пакет — одна транзакция: чужой лок ждём не дольше 5 секунд, а сбой одного отчёта не
    -- валит остальные (своя подтранзакция на каждый отчёт, ревью п. 3).
    perform set_config('lock_timeout', '5s', true);
    for v_rep in select r.id from tandem.daily_reports r join tandem.points p on p.id = r.point_id
                 where r.report_date between v_d1 and v_d2
                   and (nullif(payload->>'point_id','') is null or r.point_id = payload->>'point_id')
                   and (not exists (select 1 from tandem.user_stores us where us.user_id = v_user.id)
                        or exists (select 1 from tandem.user_stores us where us.user_id = v_user.id
                                     and us.store_id = p.default_store_id))
                 order by r.report_date, r.id loop
      begin
        v_res := tandem.sale_sync(v_rep.id);
      exception when others then
        v_res := jsonb_build_object('status', 'error');
        -- замки в порядке sale_sync: отчёт, потом документ (второй круг V11)
        perform 1 from tandem.daily_reports where id = v_rep.id for update;
        update tandem.documents set sync_note = 'Сбой пересчёта: ' || sqlerrm
          where source_kind = 'daily_report' and source_id = v_rep.id::text;
      end;
      v_type := coalesce(v_res->>'status', 'error');
      v_cnt := v_cnt || jsonb_build_object(v_type, coalesce((v_cnt->>v_type)::int, 0) + 1);
    end loop;
    return jsonb_build_object('ok', true, 'counts', v_cnt);
  end if;

  -- ---------- остатки ----------
  if action = 'stock_balances' then
    select coalesce(jsonb_agg(to_jsonb(x) - 'cnt'), '[]'::jsonb), coalesce(max(x.cnt), 0)
      into v_rows, v_total from (
      -- Сумма — стоимость остатка value, а не qty × средняя: она равна сумме движений пары (0041, ревью п. 9).
      -- artikul — код iiko (S5.5): бланк пересчёта, заполненный остатками, печатается с ним.
      select b.store_id, s.name as store_name, b.item_code, i.name, i.artikul, i.unit_id, b.qty, b.avg_cost,
             round(b.value, 2) as sum, count(*) over () as cnt
      from tandem.stock_balances b
      join tandem.stores s on s.id = b.store_id
      join tandem.items i on i.code = b.item_code
      where b.store_id in (select tandem.report_store_ids(v_user, v_store))   -- S-R3 2: склад не выбран - без учебных
        and (v_q = '' or i.name ilike '%'||v_q||'%' or i.code = v_q)
        and (coalesce((payload->>'only_nonzero')::boolean, true) = false or b.qty <> 0)
      order by s.name, i.name limit 200 offset (v_page-1)*200) x;
    -- Итог считается по всей отобранной выборке, а не по одной странице,
    -- иначе сумма под таблицей меняется при листании.
    select coalesce(sum(round(b.value, 2)), 0) into v_sum
      from tandem.stock_balances b
      join tandem.stores s on s.id = b.store_id
      join tandem.items i on i.code = b.item_code
      where b.store_id in (select tandem.report_store_ids(v_user, v_store))   -- S-R3 2: склад не выбран - без учебных
        and (v_q = '' or i.name ilike '%'||v_q||'%' or i.code = v_q)
        and (coalesce((payload->>'only_nonzero')::boolean, true) = false or b.qty <> 0);
    -- CSV — тяжёлая строка на весь список, строится только по явному запросу экспорта.
    -- Числа — с десятичной запятой: при разделителе «;» русский Excel иначе делает из 1.5 дату
    -- «01.май», а среднюю цену оставляет текстом (контракт п. 16, ревью п. 74).
    if coalesce((payload->>'export')::boolean, false) then
      -- S-R3 15: заголовки по-русски, «Код iiko» - текстом ="00725" (иначе Excel срезает нули), текстовые
      -- ячейки - через csv_text (формулы с = + - @ не выполняются)
      select 'Склад;Код учёта;Код iiko;Позиция;Ед.;Кол-во;Средняя;Сумма' || E'\n' ||
             coalesce(string_agg(concat_ws(';', tandem.csv_text(s.name), b.item_code,
                                           case when i.artikul ~ '^0[0-9]+$' then '="' || i.artikul || '"' else tandem.csv_text(i.artikul) end,
                                           tandem.csv_text(i.name), coalesce(i.unit_id, ''),
                                           replace(b.qty::text, '.', ','), replace(b.avg_cost::text, '.', ','),
                                           replace(round(b.value, 2)::text, '.', ',')),
                                 E'\n' order by s.name, i.name), '')
        into v_csv
        from tandem.stock_balances b
        join tandem.stores s on s.id = b.store_id
        join tandem.items i on i.code = b.item_code
        where b.store_id in (select tandem.report_store_ids(v_user, v_store))   -- S-R3 2: склад не выбран - без учебных
          and (v_q = '' or i.name ilike '%'||v_q||'%' or i.code = v_q)
          and (coalesce((payload->>'only_nonzero')::boolean, true) = false or b.qty <> 0);
    else
      v_csv := null;
    end if;
    return jsonb_build_object('ok', true, 'rows', v_rows, 'total', v_total, 'page', v_page,
      'pages', greatest(ceil(v_total/200.0)::int, 1), 'total_sum', v_sum, 'csv', v_csv);
  end if;

  if action = 'stock_moves' then
    select coalesce(jsonb_agg(to_jsonb(x) - 'cnt'), '[]'::jsonb), coalesce(max(x.cnt), 0)
      into v_rows, v_total from (
      -- строка с qty = 0 — переоценка остатка (второй круг V2): её сумма — поправка adj
      -- M: balance_after — остаток пары после движения, как «остаток» в карточке товара iiko: по дате, затем
      -- по месту документа в порядке проведения дня (first_posted_at, S5.3: перепроведённый документ — на
      -- своём месте), затем по id движения. Считается по всем движениям пары до конца периода — и тем, что
      -- раньше date_from или на других страницах; список идёт в том же порядке (новые сверху).
      select m.id, m.move_date, m.posted_at, s.name as store_name, m.store_id, m.item_code, i.name,
             m.qty, m.unit_cost, m.adj, round(m.qty * m.unit_cost + m.adj, 2) as sum,
             m.balance_after, m.document_id, d.number, d.doc_type, count(*) over () as cnt
      from (select mm.*, coalesce(md.first_posted_at, md.posted_at) as fp,
                   sum(mm.qty) over (partition by mm.store_id, mm.item_code
                                     order by mm.move_date, coalesce(md.first_posted_at, md.posted_at), mm.id) as balance_after
              from tandem.stock_moves mm join tandem.documents md on md.id = mm.document_id
             where (v_store is null or mm.store_id = v_store) and tandem.user_store_ok(v_user.id, mm.store_id)
               and (nullif(payload->>'item_code','') is null or mm.item_code = payload->>'item_code')
               and (nullif(payload->>'date_to','') is null or mm.move_date <= (payload->>'date_to')::date)) m
      join tandem.documents d on d.id = m.document_id
      join tandem.stores s on s.id = m.store_id
      join tandem.items i on i.code = m.item_code
      where (nullif(payload->>'date_from','') is null or m.move_date >= (payload->>'date_from')::date)
      order by m.move_date desc, m.fp desc, m.id desc limit 200 offset (v_page-1)*200) x;
    return jsonb_build_object('ok', true, 'rows', v_rows, 'total', v_total, 'page', v_page,
                              'pages', greatest(ceil(v_total/200.0)::int, 1));
  end if;

  if action = 'item_stock' then
    if not exists (select 1 from tandem.items where code = v_code) then
      return tandem.err('not_found', 'Позиция не найдена'); end if;
    return jsonb_build_object('ok', true,
      'balances', (select coalesce(jsonb_agg(jsonb_build_object('store_id', b.store_id, 'store_name', s.name,
                             'qty', b.qty, 'avg_cost', b.avg_cost) order by s.name), '[]'::jsonb)
                   from tandem.stock_balances b join tandem.stores s on s.id = b.store_id
                   where b.item_code = v_code and b.qty <> 0 and tandem.user_store_ok(v_user.id, b.store_id)),
      'moves', (select coalesce(jsonb_agg(x), '[]'::jsonb) from (
                  select m.move_date, s.name as store_name, m.qty, m.unit_cost, m.adj,
                         round(m.qty * m.unit_cost + m.adj, 2) as sum, d.number, d.doc_type
                  from tandem.stock_moves m
                  join tandem.documents d on d.id = m.document_id
                  join tandem.stores s on s.id = m.store_id
                  -- последние по порядку проведения: по месту документа (S5.3), а не по времени записи
                  -- движения — перепроведённый документ не прыгает наверх
                  where m.item_code = v_code and tandem.user_store_ok(v_user.id, m.store_id)
                  order by coalesce(d.first_posted_at, d.posted_at, m.posted_at) desc, m.id desc limit 20) x));
  end if;

  if action = 'stock_rebuild' then
    if v_user.role <> 'admin' then return tandem.err('forbidden', 'Только администратор'); end if;
    return jsonb_build_object('ok', true, 'mismatches_before', tandem.rebuild_balances());
  end if;

  -- Новые действия склада (отчёты) живут в office_stock_ext: их добавление не требует
  -- пересоздавать эту большую функцию целиком.
  return tandem.office_stock_ext(action, payload, v_user);
end $function$
;

CREATE OR REPLACE FUNCTION tandem.office_stores(action text, payload jsonb, v_user tandem.users)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'tandem', 'public'
AS $function$
declare
  v_id uuid; v_name text; v_point text; v_train boolean; v_was boolean; v_restored jsonb := '[]'::jsonb;
begin
  if action = 'stores_list' then
    return jsonb_build_object('ok', true,
      'stores', (select coalesce(jsonb_agg(jsonb_build_object(
          'id', s.id, 'name', s.name, 'point_id', s.point_id, 'point_name', p.name,
          'is_default', (p.default_store_id = s.id), 'active', s.active, 'training', s.training,
          'organization_id', s.organization_id) order by s.active desc, p.sort_order nulls last, s.name), '[]'::jsonb)
        from tandem.stores s left join tandem.points p on p.id = s.point_id),
      'points', (select coalesce(jsonb_agg(jsonb_build_object('id', id, 'name', name) order by sort_order), '[]'::jsonb)
        from tandem.points where active));
  end if;

  if action = 'store_save' then
    v_name := btrim(coalesce(payload->>'name',''));
    if v_name = '' then return tandem.err('validation', 'Название склада пустое'); end if;
    v_point := nullif(payload->>'point_id','');
    if v_point is not null and not exists (select 1 from tandem.points where id = v_point) then
      return tandem.err('validation', 'Точка не найдена');
    end if;
    v_train := nullif(payload->>'training', '')::boolean;   -- null — ключа нет: признак не меняется
    v_id := nullif(payload->>'id','')::uuid;
    if v_id is null then
      insert into tandem.stores (name, point_id, active, training)
        values (v_name, v_point, coalesce((payload->>'active')::boolean, true), coalesce(v_train, false)) returning id into v_id;
    else
      select training into v_was from tandem.stores where id = v_id for update;
      update tandem.stores set name = v_name, point_id = v_point,
        active = coalesce((payload->>'active')::boolean, active),
        training = coalesce(v_train, training) where id = v_id;
      if not found then return tandem.err('not_found', 'Склад не найден'); end if;
      -- отвязанный или выключенный склад не может быть складом по умолчанию
      update tandem.points set default_store_id = null
        where default_store_id = v_id and (v_point is null or id <> v_point or not coalesce((payload->>'active')::boolean, true));
      -- склад стал учебным: цены, которые успели поставить его приходы, — назад
      if v_train and not v_was then v_restored := tandem.training_cost_restore(null); end if;
    end if;
    if coalesce((payload->>'is_default')::boolean, false) and v_point is not null
       and exists (select 1 from tandem.stores where id = v_id and active) then
      update tandem.points set default_store_id = v_id where id = v_point;
    elsif payload ? 'is_default' and not (payload->>'is_default')::boolean then
      update tandem.points set default_store_id = null where default_store_id = v_id;
    end if;
    return jsonb_build_object('ok', true, 'id', v_id, 'training', (select training from tandem.stores where id = v_id),
                              'costs_restored', v_restored);
  end if;

  -- Точки продаж: режим экрана точки, код входа, юрлицо, группы меню. Служебные точки теста (zz_*)
  -- не показываются и не правятся. Код точки не отдаётся — только признак «задан»; новый код задаётся явно.
  if action = 'store_points_list' then
    return jsonb_build_object('ok', true,
      'points', (select coalesce(jsonb_agg(jsonb_build_object(
          'id', p.id, 'name', p.name, 'mode', p.mode, 'legal_entity', p.legal_entity, 'active', p.active,
          'sort_order', p.sort_order, 'item_categories', coalesce(to_jsonb(p.item_categories), '[]'::jsonb),
          'store_name', s.name, 'has_pin', coalesce(p.pin, '') <> '',
          'fiscal_enabled', p.fiscal_enabled, 'fiscal_cashbox', p.fiscal_cashbox, 'fiscal_vat', p.fiscal_vat,
          'fiscal_paper', p.fiscal_paper) order by p.sort_order, p.name), '[]'::jsonb)
        from tandem.points p left join tandem.stores s on s.id = p.default_store_id
       where p.id not like 'zz\_%'),
      'categories', (select coalesce(jsonb_agg(c order by c), '[]'::jsonb)
        from (select distinct category c from tandem.items where active and for_sale and category is not null) x),
      'legal_entities', (select coalesce(jsonb_agg(distinct legal_entity), '[]'::jsonb) from tandem.points where legal_entity is not null));
  end if;

  if action = 'store_point_save' then
    v_point := btrim(coalesce(payload->>'id', ''));
    v_name := btrim(coalesce(payload->>'name', ''));
    if v_point = '' or v_point like 'zz\_%' then return tandem.err('validation', 'Не указана точка'); end if;
    if v_name = '' then return tandem.err('validation', 'Название точки обязательно'); end if;
    if coalesce(payload->>'mode', '') not in ('position', 'takeout', 'import', 'manual', 'checks') then
      return tandem.err('validation', 'Неизвестный режим точки'); end if;
    if nullif(payload->>'pin', '') is not null then
      if payload->>'pin' !~ '^[0-9]{6,8}$' then   -- 0068: новые коды - от 6 цифр, прежние 4-значные работают
        return tandem.err('validation', 'Код точки — от 6 до 8 цифр'); end if;
      -- 0068: занятость кода - последней проверкой, перед записью (ниже)
    end if;
    -- Перевод в «касса» посреди дня: первый чек пересобрал бы деньги и продажи дня из чеков и стёр
    -- уже сданный отчёт. Если сегодня (по местной дате) отчёт с данными уже есть и он не из чеков —
    -- режим меняют завтра.
    if payload->>'mode' = 'checks'
       and exists (select 1 from tandem.points where id = v_point and mode <> 'checks')
       and exists (select 1 from tandem.daily_reports d
                    where d.point_id = v_point and d.report_date = tandem.local_now()::date
                      and (d.cash <> 0 or d.kaspi_qr <> 0 or d.transfer <> 0 or d.card <> 0
                           or exists (select 1 from tandem.sale_lines s where s.report_id = d.id)
                           or exists (select 1 from tandem.takeout_lines t where t.report_id = d.id)
                           or exists (select 1 from tandem.cash_expenses e where e.report_id = d.id)))
       and not exists (select 1 from tandem.checks c where c.point_id = v_point and c.check_date = tandem.local_now()::date) then
      return tandem.err('validation', 'Сегодня у точки уже есть отчёт — переключите режим завтра');
    end if;
    -- 0054: фискальный чек (Webkassa). Ключи приходят только из формы, которая их знает: старая форма
    -- без них настройки не трогает. Включённый требует режима «касса» и заводского номера кассы.
    if payload ? 'fiscal_paper' and coalesce(payload->>'fiscal_paper', '') not in ('58', '80') then
      return tandem.err('validation', 'Ширина ленты чека - 58 или 80 мм'); end if;
    if nullif(payload->>'fiscal_vat', '') is not null and payload->>'fiscal_vat' not in ('0', '12', '16') then
      return tandem.err('validation', 'Ставка НДС в чеке - 12 или 16 %, или без НДС'); end if;
    if coalesce((payload->>'fiscal_enabled')::boolean, false) then
      if payload->>'mode' <> 'checks' then
        return tandem.err('validation', 'Фискальный чек пробивает только касса: переключите точку в режим «касса»'); end if;
      if coalesce(btrim(case when payload ? 'fiscal_cashbox' then payload->>'fiscal_cashbox'
                             else (select fiscal_cashbox from tandem.points where id = v_point) end), '') = '' then
        return tandem.err('validation', 'Для фискального чека укажите заводской номер кассы Webkassa (SWK…)'); end if;
    end if;
    if not exists (select 1 from tandem.points where id = v_point) then
      if v_point !~ '^[a-z][a-z0-9_]{1,30}$' then
        return tandem.err('validation', 'Код новой точки — латиница, цифры и подчёркивание, например eneshka2'); end if;
      if nullif(payload->>'pin', '') is null then return tandem.err('validation', 'Для новой точки задайте код входа'); end if;
    end if;
    -- 0068: занятость кода - последней проверкой, когда всё остальное в форме верно: иначе форма с ошибкой в другом
    -- поле (ничего не сохраняя) отвечала бы, совпал ли код с кодом собственника, водителя или другой точки.
    -- Вход на экран точки сначала сверяет код собственника, водителя и учебный код сводки: совпадение с ними
    -- открыло бы чужую роль. Совпадение с кодом другой точки путает людей.
    if nullif(payload->>'pin', '') is not null
       and (payload->>'pin' in (select value from tandem.settings where key in ('owner_pin', 'driver_pin', 'training_owner_pin'))
            or exists (select 1 from tandem.points where pin = payload->>'pin' and id <> v_point)) then
      return tandem.err('validation', 'Этот код уже занят - придумайте другой'); end if;
    if not exists (select 1 from tandem.points where id = v_point) then
      insert into tandem.points (id, name, mode, pin, legal_entity, active, sort_order)
        values (v_point, v_name, payload->>'mode', payload->>'pin', nullif(btrim(coalesce(payload->>'legal_entity', '')), ''),
                coalesce((payload->>'active')::boolean, true), coalesce((select max(sort_order) from tandem.points where id not like 'zz\_%'), 0) + 10);
    end if;
    update tandem.points set name = v_name, mode = payload->>'mode',
           legal_entity = nullif(btrim(coalesce(payload->>'legal_entity', '')), ''),
           active = coalesce((payload->>'active')::boolean, active),
           item_categories = case when jsonb_typeof(payload->'item_categories') = 'array'
                                  then array(select jsonb_array_elements_text(payload->'item_categories')) else item_categories end,
           pin = coalesce(nullif(payload->>'pin', ''), pin),
           fiscal_since = case when coalesce((payload->>'fiscal_enabled')::boolean, fiscal_enabled) and not fiscal_enabled
                               then now() else fiscal_since end,
           fiscal_enabled = coalesce((payload->>'fiscal_enabled')::boolean, fiscal_enabled),
           fiscal_cashbox = case when payload ? 'fiscal_cashbox' then nullif(upper(btrim(payload->>'fiscal_cashbox')), '') else fiscal_cashbox end,
           fiscal_vat = case when payload ? 'fiscal_vat' then nullif(nullif(payload->>'fiscal_vat', ''), '0')::numeric else fiscal_vat end,
           fiscal_paper = case when payload ? 'fiscal_paper' then (payload->>'fiscal_paper')::smallint else fiscal_paper end
     where id = v_point;
    return jsonb_build_object('ok', true, 'id', v_point);
  end if;

  return tandem.err('unknown_action', 'Неизвестное действие: ' || action);
end $function$
;

CREATE OR REPLACE FUNCTION tandem.office_user_json(u tandem.users)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
AS $function$
  select jsonb_build_object('id', u.id, 'login', u.login, 'name', u.name, 'role', u.role,
    'store_ids', tandem.user_store_ids(u.id))
$function$
;

CREATE OR REPLACE FUNCTION tandem.office_users(action text, payload jsonb, v_user tandem.users)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'tandem', 'public', 'extensions'
AS $function$
declare
  v_id uuid; v_login text; v_name text; v_role text; v_pin text;
  v_train boolean;   -- 0048: признак учебной учётной записи (null — ключа нет, не меняется)
begin
  if action = 'users_list' then
    -- store_ids — все привязки, в том числе к выключенным складам: форма показывает их и отправляет обратно.
    -- 0048: training — учебная учётная запись (метка «учебная» в списке).
    return jsonb_build_object('ok', true,
      'users', (select coalesce(jsonb_agg(jsonb_build_object('id', id, 'login', login, 'name', name, 'role', role,
                  'active', active, 'must_change_pin', must_change_pin, 'created_at', created_at, 'training', training,
                  'store_ids', tandem.user_store_ids(id))
                  order by active desc, name), '[]'::jsonb) from tandem.users
                where not v_user.training or training),   -- 0068: учебной учётке - только учебные
      'roles', jsonb_build_array('admin','owner','accountant','technologist','storekeeper','smm','techbuh') /* 0072 */,
      -- U: может ли смотрящий заводить и менять администраторов (форма прячет роль «admin» и кнопки)
      'can_manage_admins', v_user.role = 'admin')
      -- 0084: короткие ли коды собственника и водителя (самих кодов нет); учебной учётке - ничего
      || case when v_user.training then '{}'::jsonb else jsonb_build_object('codes', tandem.staff_codes()) end;
  end if;

  if action = 'user_save' then
    v_login := lower(btrim(coalesce(payload->>'login','')));
    v_name  := btrim(coalesce(payload->>'name',''));
    v_role  := coalesce(payload->>'role','');
    v_pin   := nullif(payload->>'pin','');
    if v_login !~ '^[a-z0-9_.-]{2,32}$' then return tandem.err('validation', 'Логин: 2–32 латинских буквы, цифры, _ . -'); end if;
    if v_name = '' then return tandem.err('validation', 'Имя пустое'); end if;
    if v_role not in ('admin','owner','accountant','technologist','storekeeper','smm','techbuh') then
      return tandem.err('validation', 'Роль не из списка');
    end if;
    -- U (owner9): раздел «Пользователи» теперь и у собственника — заводить сотрудников и сбрасывать им PIN.
    -- Администратора он не создаёт (и не делает им никого, в том числе себя), а чужую учётную запись
    -- администратора не меняет и не выключает: иначе право на раздел стало бы правом на всю систему.
    if v_user.role <> 'admin'
       and (v_role = 'admin'
            or exists (select 1 from tandem.users where id = nullif(payload->>'id','')::uuid and role = 'admin')) then
      return tandem.err('forbidden', 'Учётные записи администратора меняет только администратор');
    end if;
    -- 0048: признак учебной учётки ставит и снимает только администратор, и только если ключ пришёл.
    -- У учебной учётки нет временного PIN: сменить его она не может, PIN показан в обучалке.
    if payload ? 'training' then
      if v_user.role <> 'admin' then
        return tandem.err('forbidden', 'Учебную учётную запись отмечает только администратор');
      end if;
      v_train := nullif(payload->>'training', '')::boolean;
    end if;
    -- Склады пользователя меняются, только если ключ пришёл: пустой массив снимает привязку (все склады).
    -- Проверяются до записи: отказ после сохранения оставлял пользователя созданным, а повтор упирался
    -- в «Такой логин уже есть».
    if payload ? 'store_ids' then
      if jsonb_typeof(payload->'store_ids') is distinct from 'array' then
        return tandem.err('validation', 'Склады — списком'); end if;
      if exists (select 1 from jsonb_array_elements_text(payload->'store_ids') x
                  where not exists (select 1 from tandem.stores s where s.id::text = lower(btrim(x)))) then
        return tandem.err('validation', 'Склад не найден — обновите страницу'); end if;
    end if;
    v_id := nullif(payload->>'id','')::uuid;
    if exists (select 1 from tandem.users where login = v_login and (v_id is null or id <> v_id)) then
      return tandem.err('validation', 'Такой логин уже есть');
    end if;
    if v_id is null then
      if tandem.pin_bad(v_role, v_pin) is not null then   -- 0084: длина - по роли, у временного PIN тоже
        return tandem.err('validation', tandem.pin_bad(v_role, v_pin));
      end if;
      insert into tandem.users (login, name, role, pin_hash, must_change_pin, active, training)
        values (v_login, v_name, v_role, crypt(v_pin, gen_salt('bf')), not coalesce(v_train, false),
                coalesce((payload->>'active')::boolean, true), coalesce(v_train, false)) returning id into v_id;
    else
      if v_id = v_user.id and coalesce((payload->>'active')::boolean, true) = false then
        return tandem.err('validation', 'Нельзя выключить самого себя');
      end if;
      if exists (select 1 from tandem.users where id = v_id and role = 'admin' and active)
        and (v_role <> 'admin' or coalesce((payload->>'active')::boolean, true) = false)
        and not exists (select 1 from tandem.users where role = 'admin' and active and id <> v_id)
      then
        return tandem.err('validation', 'Нельзя оставить систему без администратора');
      end if;
      update tandem.users set login = v_login, name = v_name, role = v_role,
        active = coalesce((payload->>'active')::boolean, active),
        training = coalesce(v_train, training),
        -- 0084: роль подняли до той, где PIN длиннее. Длину нынешнего PIN по хэшу не узнать, поэтому при первом входе
        -- программа просит новый. У учебной учётки PIN не меняется.
        must_change_pin = case when coalesce(v_train, training) then false
                               when tandem.pin_min(v_role) > tandem.pin_min(role) then true
                               else must_change_pin end where id = v_id;
      if not found then return tandem.err('not_found', 'Пользователь не найден'); end if;
      if not coalesce((payload->>'active')::boolean, true) then
        delete from tandem.sessions where user_id = v_id;
      end if;
    end if;
    if payload ? 'store_ids' then
      delete from tandem.user_stores where user_id = v_id;
      insert into tandem.user_stores (user_id, store_id)
        select v_id, lower(btrim(x))::uuid from jsonb_array_elements_text(payload->'store_ids') x
        on conflict do nothing;
    end if;
    return jsonb_build_object('ok', true, 'id', v_id);
  end if;

  if action = 'user_reset_pin' then
    v_id := nullif(payload->>'id','')::uuid;
    v_pin := coalesce(payload->>'pin','');
    -- 0068: свой PIN - только «Сменить PIN» с текущим. Сброс себе через «Пользователи» текущего не спрашивал: кому
    -- досталась открытая сессия администратора или собственника, тот ставил свой PIN и уводил учётку навсегда.
    if v_id = v_user.id then
      return tandem.err('forbidden', 'Свой PIN меняйте кнопкой «Сменить PIN»: там нужен текущий PIN');
    end if;
    -- U: сбросить PIN администратору — значит войти под ним; это может только администратор
    if v_user.role <> 'admin' and exists (select 1 from tandem.users where id = v_id and role = 'admin') then
      return tandem.err('forbidden', 'Учётные записи администратора меняет только администратор');
    end if;
    select role into v_role from tandem.users where id = v_id;   -- 0084: длина - по роли того, кому сбрасывают
    if tandem.pin_bad(v_role, v_pin) is not null then return tandem.err('validation', tandem.pin_bad(v_role, v_pin)); end if;
    -- 0048: учебной учётке временный PIN не ставится (сменить его она не может), а новый PIN сразу
    -- показывается в обучалке
    update tandem.users set pin_hash = crypt(v_pin, gen_salt('bf')), must_change_pin = not training,
      failed_attempts = 0, locked_until = null where id = v_id
      returning login, training into v_login, v_train;
    if not found then return tandem.err('not_found', 'Пользователь не найден'); end if;
    delete from tandem.sessions where user_id = v_id;
    if v_train then
      update tandem.settings set value = coalesce((
          select jsonb_object_agg(e.k, case when e.v->>'login' = v_login then e.v || jsonb_build_object('pin', v_pin) else e.v end)
            from jsonb_each(value::jsonb) e(k, v)), value::jsonb)::text
       where key = 'training_creds';
    end if;
    return jsonb_build_object('ok', true, 'training', v_train);
  end if;

  -- 0084: код собственника и водителя. Право - как на весь раздел: администратор и собственник, учебным - нет.
  if action = 'user_code_save' then
    return tandem.staff_code_save(payload);
  end if;

  return tandem.err('unknown_action', 'Неизвестное действие: ' || action);
end $function$
;

CREATE OR REPLACE FUNCTION tandem.opt_approve(p_id bigint, p_ok boolean, p_note text, p_who text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'tandem', 'public'
AS $function$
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
end $function$
;

CREATE OR REPLACE FUNCTION tandem.opt_buyer_json(b tandem.opt_buyers)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO 'tandem', 'public'
AS $function$
  select jsonb_build_object('id', b.id, 'name', b.name, 'address', b.address, 'contact', b.contact, 'phone', b.phone, 'bin', b.bin,
    'days', to_jsonb(b.days), 'debt_limit', b.debt_limit, 'debt', tandem.opt_debt(b.realization_client_id),
    'debt_age_days', (select tandem.local_now()::date - min(c.entry_date) from tandem.opt_cover(b.realization_client_id) c
                       where c.covered < c.delivered),
    'esf', b.esf, 'discount', b.discount, 'promo_discount', b.promo_discount, 'promo_until', b.promo_until, 'note', b.note,
    'active', b.active, 'sort_order', b.sort_order, 'today', extract(isodow from tandem.local_now())::int = any(b.days),
    'last_order_date', (select max(o.plan_date) from tandem.opt_orders o where o.buyer_id = b.id and o.status <> 'cancelled'),
    'counteragent_id', b.counteragent_id, 'realization_client_id', b.realization_client_id, 'created_at', b.created_at)
$function$
;

CREATE OR REPLACE FUNCTION tandem.opt_buyer_put(p jsonb, p_who text, p_full boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'tandem', 'public'
AS $function$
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
end $function$
;

CREATE OR REPLACE FUNCTION tandem.opt_cash_day(p_date date)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO 'tandem', 'public'
AS $function$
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
$function$
;

CREATE OR REPLACE FUNCTION tandem.opt_cover(p_client text)
 RETURNS TABLE(ledger_id bigint, opt_order_id bigint, entry_date date, delivered numeric, covered numeric)
 LANGUAGE sql
 STABLE
 SET search_path TO 'tandem', 'public'
AS $function$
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
$function$
;

CREATE OR REPLACE FUNCTION tandem.opt_debt(p_client text)
 RETURNS numeric
 LANGUAGE sql
 STABLE
 SET search_path TO 'tandem', 'public'
AS $function$
  select coalesce(sum(delivered - paid - returned), 0) from tandem.realization_ledger where client_id = p_client and cancelled_at is null
$function$
;

CREATE OR REPLACE FUNCTION tandem.opt_discount(p_buyer bigint, p_date date)
 RETURNS numeric
 LANGUAGE sql
 STABLE
 SET search_path TO 'tandem', 'public'
AS $function$
  select coalesce((select case when b.promo_discount is not null and (b.promo_until is null or p_date <= b.promo_until)
                               then b.promo_discount else b.discount end
                     from tandem.opt_buyers b where b.id = p_buyer),
                  tandem.to_num(tandem.setting('opt_discount')), 25)
$function$
;

CREATE OR REPLACE FUNCTION tandem.opt_driver(p_pin text, p_op text, p_data jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'tandem', 'public'
AS $function$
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
end $function$
;

CREATE OR REPLACE FUNCTION tandem.opt_mark_debt(p_order bigint, p_who text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'tandem', 'public'
AS $function$
declare o tandem.opt_orders;
begin
  select * into o from tandem.opt_orders where id = p_order for update;
  if o.id is null then return tandem.err('not_found', 'Заявка не найдена - обновите список'); end if;
  if o.status <> 'shipped' then return tandem.err('validation', 'В долг можно отметить только отгруженную заявку'); end if;
  if o.debt_marked_at is null then
    update tandem.opt_orders set debt_marked_at = now(), debt_marked_by = p_who, updated_at = now() where id = o.id;
  end if;
  return jsonb_build_object('ok', true, 'order', tandem.opt_order_json(o.id));
end $function$
;

CREATE OR REPLACE FUNCTION tandem.opt_money(p numeric)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
AS $function$
  select regexp_replace(round(coalesce(p, 0))::bigint::text, '(\d)(?=(\d{3})+$)', '\1 ', 'g')
$function$
;

CREATE OR REPLACE FUNCTION tandem.opt_order_json(p_id bigint)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO 'tandem', 'public'
AS $function$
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
$function$
;

CREATE OR REPLACE FUNCTION tandem.opt_order_put(p jsonb, p_who text, p_mode text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'tandem', 'public'
AS $function$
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
end $function$
;

CREATE OR REPLACE FUNCTION tandem.opt_pay(p jsonb, p_who text, p_office boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'tandem', 'public'
AS $function$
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
end $function$
;

CREATE OR REPLACE FUNCTION tandem.opt_price_json(op tandem.opt_prices, p_buyer bigint, p_date date)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO 'tandem', 'public'
AS $function$
  select jsonb_build_object('item_code', op.item_code, 'title', op.title, 'name', i.name, 'grp', op.grp, 'pack_kg', op.pack_kg,
    'retail', tandem.opt_retail(op.item_code), 'own_price', op.own_price, 'price', tandem.opt_price(op.item_code, p_buyer, p_date),
    'active', op.active, 'sort_order', op.sort_order,
    'has_chart', exists (select 1 from tandem.chart_lines cl where cl.chart_id = tandem.active_chart(op.item_code, p_date)),
    'stock', coalesce((select b.qty from tandem.stock_balances b where b.store_id = tandem.opt_store() and b.item_code = op.item_code), 0))
    from tandem.items i where i.code = op.item_code
$function$
;

CREATE OR REPLACE FUNCTION tandem.opt_price(p_item text, p_buyer bigint, p_date date)
 RETURNS numeric
 LANGUAGE sql
 STABLE
 SET search_path TO 'tandem', 'public'
AS $function$
  select coalesce(op.own_price, round(tandem.opt_retail(op.item_code) * (100 - tandem.opt_discount(p_buyer, p_date)) / 100 / 10) * 10)
    from tandem.opt_prices op where op.item_code = p_item
$function$
;

CREATE OR REPLACE FUNCTION tandem.opt_report_lines(p_from date, p_to date)
 RETURNS TABLE(order_id bigint, buyer_id bigint, plan_date date, want_date date, status text, ship_date date, item_code text, title text, grp text, pack_kg numeric, qty numeric, shipped numeric, price numeric, cost numeric, no_cost boolean)
 LANGUAGE sql
 STABLE
 SET search_path TO 'tandem', 'public'
AS $function$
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
$function$
;

CREATE OR REPLACE FUNCTION tandem.opt_retail(p_item text)
 RETURNS numeric
 LANGUAGE sql
 STABLE
 SET search_path TO 'tandem', 'public'
AS $function$
  select coalesce((select pp.price from tandem.item_prices pp
                    where pp.point_id = tandem.setting('opt_retail_point', 'eneshka') and pp.item_code = p_item and pp.price > 0),
                  (select i.price from tandem.items i where i.code = p_item and i.price > 0))
$function$
;

CREATE OR REPLACE FUNCTION tandem.opt_store()
 RETURNS uuid
 LANGUAGE sql
 STABLE
 SET search_path TO 'tandem', 'public'
AS $function$
  select s.id from tandem.stores s
   where s.id::text = coalesce(tandem.setting('opt_store_id'), tandem.setting('orders_store_id'))
$function$
;

CREATE OR REPLACE FUNCTION tandem.order_get(p_point text, p_for_date date)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO 'tandem', 'public'
AS $function$
  select jsonb_build_object('ok', true, 'for_date', p_for_date,
    'open', tandem.order_open(p_for_date) and not tandem.order_locked(p_for_date),
    'cutoff', coalesce((select value from tandem.settings where key = 'orders_cutoff'), '20:00'),
    'tomorrow', tandem.local_now()::date + 1,
    'order', (select jsonb_build_object('sent_by', o.sent_by, 'comment', o.comment, 'updated_at', o.updated_at,
        'lines', (select coalesce(jsonb_agg(jsonb_build_object('item_code', l.item_code, 'name', tandem.sale_title(i), 'unit', i.unit_id, 'qty', l.qty) order by tandem.sale_title(i)), '[]'::jsonb)
                    from tandem.order_lines l join tandem.items i on i.code = l.item_code where l.order_id = o.id))
      from tandem.orders o where o.point_id = p_point and o.for_date = p_for_date))
$function$
;

CREATE OR REPLACE FUNCTION tandem.order_locked(p_for_date date)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO 'tandem', 'public'
AS $function$
  select exists (select 1 from tandem.documents where source_kind = 'orders' and source_id like p_for_date::text || '/%'
                    and source_id not like p_for_date::text || '/clients-%')
$function$
;

CREATE OR REPLACE FUNCTION tandem.order_open(p_for_date date)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO 'tandem', 'public'
AS $function$
  select p_for_date > tandem.local_now()::date + 1
      or (p_for_date = tandem.local_now()::date + 1
          and tandem.local_now()::time < coalesce((select value from tandem.settings where key = 'orders_cutoff'), '20:00')::time)
$function$
;

CREATE OR REPLACE FUNCTION tandem.order_plan_calc(p_for_date date, p_store uuid, p_training boolean)
 RETURNS TABLE(item_code text, qty numeric, stock numeric, take numeric, bake numeric, fact numeric, take_set numeric)
 LANGUAGE sql
 STABLE
 SET search_path TO 'tandem', 'public'
AS $function$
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
$function$
;

CREATE OR REPLACE FUNCTION tandem.order_save(p_point text, payload jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'tandem', 'public'
AS $function$
declare
  v_date date;
  v_id   bigint;
  v_bad  text;
begin
  begin v_date := (payload->>'for_date')::date; exception when others then v_date := null; end;
  if v_date is null then return jsonb_build_object('ok', false, 'error', 'Не указан день заявки'); end if;
  -- Заявки дня и создание документов по ним идут по очереди: иначе правка, сохранённая в момент
  -- создания перемещений, в них бы не попала.
  perform pg_advisory_xact_lock(hashtext('tandem.orders:' || v_date::text));
  if tandem.order_locked(v_date) then
    return jsonb_build_object('ok', false, 'error', 'План на этот день уже передан в производство — заявку не изменить. Позвоните на кухню.'); end if;
  if not tandem.order_open(v_date) then
    return jsonb_build_object('ok', false, 'error', 'Приём заявок на этот день закрыт (отсечка ' ||
      coalesce((select value from tandem.settings where key = 'orders_cutoff'), '20:00') || '). Подайте на следующий день.'); end if;
  if jsonb_typeof(payload->'lines') is distinct from 'array' then
    return jsonb_build_object('ok', false, 'error', 'Нет строк заявки'); end if;
  if exists (select 1 from jsonb_array_elements(payload->'lines') x
              where coalesce(x->>'qty', '') !~ '^[0-9]+([.][0-9]+)?$' or (x->>'qty')::numeric <= 0
                 or nullif(btrim(coalesce(x->>'item_code', '')), '') is null) then
    return jsonb_build_object('ok', false, 'error', 'В каждой строке — позиция и количество больше нуля'); end if;
  select string_agg(coalesce((select tandem.sale_title(o) from tandem.items o where o.code = x->>'item_code'), x->>'item_code'), ', ') into v_bad   /* 0077 */
    from jsonb_array_elements(payload->'lines') x
    left join tandem.items i on i.code = x->>'item_code' and i.active and i.for_sale
   where i.code is null;
  if v_bad is not null then return jsonb_build_object('ok', false, 'error', 'Позиции нет в продаже: ' || v_bad); end if;
  -- 0066 (находка 13): только позиции из меню этой точки - тот же отбор, что у экрана заявки (действие items)
  select string_agg(tandem.sale_title(i), ', ' order by tandem.sale_title(i)) into v_bad
    from jsonb_array_elements(payload->'lines') x join tandem.items i on i.code = x->>'item_code'
   where not tandem.point_menu_ok(p_point, i.code);
  if v_bad is not null then
    return jsonb_build_object('ok', false, 'error', 'Этих позиций нет в меню точки: ' || v_bad || '. Обновите страницу заявки'); end if;
  -- Штучное — только целыми: полтора беляша не испечь.
  select string_agg(tandem.sale_title(i), ', ') into v_bad
    from jsonb_array_elements(payload->'lines') x join tandem.items i on i.code = x->>'item_code'
   where i.unit_id in ('шт', 'порц') and (x->>'qty')::numeric <> trunc((x->>'qty')::numeric);
  if v_bad is not null then return jsonb_build_object('ok', false, 'error', 'Штучные позиции — только целым числом: ' || v_bad); end if;

  if jsonb_array_length(payload->'lines') = 0 then
    delete from tandem.orders where point_id = p_point and for_date = v_date;
    return tandem.order_get(p_point, v_date);
  end if;
  insert into tandem.orders (point_id, for_date, sent_by, comment)
    values (p_point, v_date, nullif(btrim(coalesce(payload->>'sent_by', '')), ''), nullif(btrim(coalesce(payload->>'comment', '')), ''))
    on conflict (point_id, for_date) do update set sent_by = excluded.sent_by, comment = excluded.comment, updated_at = now()
    returning id into v_id;
  delete from tandem.order_lines where order_id = v_id;
  insert into tandem.order_lines (order_id, item_code, qty)
    select v_id, x->>'item_code', sum((x->>'qty')::numeric) from jsonb_array_elements(payload->'lines') x group by x->>'item_code';
  return tandem.order_get(p_point, v_date);
end $function$
;

CREATE OR REPLACE FUNCTION tandem.order_stock(p_store uuid, p_item text, p_for_date date)
 RETURNS numeric
 LANGUAGE sql
 STABLE
 SET search_path TO 'tandem', 'public'
AS $function$
  select greatest(0,
    coalesce((select sb.qty from tandem.stock_balances sb where sb.store_id = p_store and sb.item_code = p_item), 0)
    - coalesce((select sum(greatest(0, x.net)) from (
        select sum(case when d.doc_type = 'transfer' then l.qty else -l.qty end) as net
          from tandem.documents d join tandem.document_lines l on l.document_id = d.id and l.line_kind = 'item'
         where d.source_kind = 'orders' and d.status = 'draft' and d.doc_type in ('transfer', 'production')
           and d.store_from = p_store and l.item_code = p_item
           -- 0079: заказы клиентов - каждый набор отдельно (перемещение минус свой акт), план заявок - по дню, кроме считаемого
           and (d.source_id like '%/clients-%' or split_part(d.source_id, '/', 1) is distinct from p_for_date::text)
         group by case when d.source_id like '%/clients-%' then regexp_replace(d.source_id, '/act$', '')
                       else split_part(d.source_id, '/', 1) end) x), 0))
$function$
;

CREATE OR REPLACE FUNCTION tandem.orders_make_docs(p_for_date date, p_user tandem.users, p_force boolean DEFAULT false, p_store uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'tandem', 'public'
AS $function$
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
end $function$
;

CREATE OR REPLACE FUNCTION tandem.orders_report(p_for_date date, p_store uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO 'tandem', 'public'
AS $function$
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
    'clients_prep', tandem.corder_prep(null, p_for_date, tandem.corder_kitchen(), me.tr),   /* 0081 */
    'client_orders', (select coalesce(jsonb_agg(jsonb_build_object('id', o.id, 'no', o.no, 'point_id', o.point_id, 'point_name', p.name,
        'kind', o.kind, 'ready_by', to_char(o.ready_by, 'HH24:MI'), 'status', o.status, 'status_name', tandem.corder_status_name(o.status),
        'in_act', (o.production_doc is not null or o.act_at is not null), 'client_name', o.client_name,
        'lines', (select jsonb_agg(jsonb_build_object('title', l.title, 'qty', l.qty, 'unit', l.unit) order by l.id)
                    from tandem.client_order_lines l where l.order_id = o.id)) order by o.ready_by, o.no), '[]'::jsonb)
      from tandem.client_orders o join tandem.points p on p.id = o.point_id
     where o.for_date = p_for_date and o.status = any(tandem.corder_kitchen()) and p.training = me.tr))
  from me
$function$
;

CREATE OR REPLACE FUNCTION tandem.owner_dashboard(p_from date, p_to date, p_pts text[], p_train boolean, p_today date)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO 'tandem', 'public'
 SET jit TO 'off'
AS $function$
  select jsonb_build_object('ok', true,
      -- P3/P4, K1: у строки дня - late_checks/late_sum и late_cash/late_kaspi/late_card/late_transfer (чеки
      -- после закрытия смены), first_saved_at и edited_at (отчёт пересохранён с изменениями после первой сдачи)
      'rows', (select coalesce(jsonb_agg(to_jsonb(v) || coalesce(tandem.report_marks(v.id), '{}'::jsonb)
                                         order by v.report_date desc, v.point_name), '[]'::jsonb)
               from tandem.v_daily v
               where v.report_date between p_from and p_to and (p_pts is null or v.point_id = any(p_pts))),
      -- P5 (owner15): first_report - дата первого отчёта точки; дни до неё - не «не сдано», а «ещё не работала»
      'points', (select coalesce(jsonb_agg(jsonb_build_object('id',p.id,'name',p.name,'mode',p.mode,
                   'first_report', (select min(d.report_date) from tandem.daily_reports d where d.point_id = p.id))
                   order by p.sort_order),'[]'::jsonb)
                 from tandem.points p where p.active and (p_pts is null or p.id = any(p_pts))),
      -- P1 (owner4): чеки кассы по точкам за период - число активных чеков, сумма, средний чек
      'checks', (select coalesce(jsonb_agg(jsonb_build_object('point_id', t.point_id, 'point_name', t.name,
                   'checks', t.n, 'total', t.s, 'avg', round(t.s / t.n, 2)) order by t.sort_order, t.name), '[]'::jsonb)
                 from (select c.point_id, p.name, p.sort_order, count(*) as n, sum(c.total) as s
                         from tandem.checks c join tandem.points p on p.id = c.point_id
                        where c.check_date between p_from and p_to and c.status = 'active'
                          and (p_pts is null or c.point_id = any(p_pts))
                        group by c.point_id, p.name, p.sort_order) t),
      -- Выручка по каналам и юрлицам за период
      'channels', (select jsonb_build_object(
          'cash', coalesce(sum(d.cash),0), 'kaspi_qr', coalesce(sum(d.kaspi_qr),0),
          'transfer', coalesce(sum(d.transfer),0), 'card', coalesce(sum(d.card),0))
        from tandem.daily_reports d where d.report_date between p_from and p_to and (p_pts is null or d.point_id = any(p_pts))),
      'by_legal', (select coalesce(jsonb_agg(jsonb_build_object(
          'legal', t.legal_entity, 'revenue', t.rev) order by t.rev desc), '[]'::jsonb)
        from (select p.legal_entity, sum(d.cash + d.kaspi_qr + d.transfer + d.card) rev
              from tandem.daily_reports d join tandem.points p on p.id = d.point_id
              where d.report_date between p_from and p_to and (p_pts is null or d.point_id = any(p_pts))
              group by p.legal_entity) t),
      -- Что продано: топ-20 позиций по сумме (продажи + заборный лист)
      'top_items', (select coalesce(jsonb_agg(jsonb_build_object(
          'name', t.item_name, 'qty', t.q, 'amount', t.amt,
          'discount', t.disc) order by t.amt desc), '[]'::jsonb)
        from (
          select item_name, sum(q) q, sum(amt) amt, sum(disc) disc from (
            select s.item_name, s.qty q, s.qty * coalesce(s.price,0) amt,
                   s.qty * greatest(coalesce(s.price_list, s.price, 0) - coalesce(s.price,0), 0) disc
            from tandem.sale_lines s
            join tandem.daily_reports d on d.id = s.report_id
            where d.report_date between p_from and p_to and (p_pts is null or d.point_id = any(p_pts))
            union all
            select t.item_name, (t.issued - t.returned) q,
                   (t.issued - t.returned) * coalesce(t.price,0) amt, 0
            from tandem.takeout_lines t
            join tandem.daily_reports d on d.id = t.report_id
            where d.report_date between p_from and p_to and (p_pts is null or d.point_id = any(p_pts))
          ) u group by item_name order by amt desc limit 20
        ) t),
      -- Кто не сдал отчёт за вчера - по местной дате. P5 (owner15): точка без единого отчёта до вчерашнего дня
      -- включительно ещё не работает в программе и в «не сдали» не попадает.
      'missing', (select coalesce(jsonb_agg(jsonb_build_object('id', p.id, 'name', p.name) order by p.sort_order), '[]'::jsonb)
        from tandem.points p
        where p.active and (p_pts is null or p.id = any(p_pts))
          and exists (select 1 from tandem.daily_reports d0 where d0.point_id = p.id and d0.report_date <= p_today - 1)
          and not exists (
          select 1 from tandem.daily_reports d
          where d.point_id = p.id and d.report_date = p_today - 1
            -- у кассы строка отчёта появляется с первым чеком; сданным он считается после закрытия смены
            and (p.mode <> 'checks' or d.closed_at is not null))),
      -- Отмены и исправления чеков кассы за период
      'voids', (select coalesce(jsonb_agg(x.j order by x.t_at desc), '[]'::jsonb)
        from (select jsonb_build_object('kind', case when c.status = 'void' then 'void' else 'edited' end,
                  'point_id', c.point_id, 'point_name', p.name, 'date', c.check_date, 'no', c.no, 'total', c.total,
                  'pay_kind', c.pay_kind, 'first_total', coalesce(c.first_total, c.total),
                  'first_pay_kind', coalesce(c.first_pay_kind, c.pay_kind), 'edited', c.edited,
                  'reason', c.void_reason, 'seller', c.seller, 'at', c.updated_at) as j,
                  c.updated_at as t_at
                from tandem.checks c join tandem.points p on p.id = c.point_id
               where c.check_date between p_from and p_to and (c.status = 'void' or c.edited)
                 and (p_pts is null or c.point_id = any(p_pts))
               order by c.updated_at desc limit 300) x),
      -- Расход сырья по техкартам за период: топ-15, карта - на дату отчёта; группировка по коду ингредиента
      'raw_usage', (select coalesce(jsonb_agg(jsonb_build_object(
          'name', t.ingredient_name, 'amount', t.total, 'unit_id', t.unit_id) order by t.total desc), '[]'::jsonb)
        from (
          select ing.name as ingredient_name, ing.unit_id, sum(rw.k * u.q) total from (select v.item_code, sum(v.q) q, max(v.rd) rd from ( /* 0070 */
            select s.item_code, s.qty q, d.report_date rd
            from tandem.sale_lines s join tandem.daily_reports d on d.id = s.report_id
            where d.report_date between p_from and p_to and s.item_code is not null and (p_pts is null or d.point_id = any(p_pts))
            union all
            select t.item_code, (t.issued - t.returned), d.report_date
            from tandem.takeout_lines t join tandem.daily_reports d on d.id = t.report_id
            where d.report_date between p_from and p_to and t.item_code is not null and (p_pts is null or d.point_id = any(p_pts))
          ) v group by v.item_code, tandem.active_chart(v.item_code, v.rd)) u
          cross join lateral tandem.chart_raw(u.item_code, u.rd) rw
          join tandem.items ing on ing.code = rw.item_code
          group by ing.code, ing.name, ing.unit_id order by total desc limit 15
        ) t),
      -- Неверные коды за сутки. Учебной сводке - только учебное; экрану собственника - без служебных zz_* и
      -- учебных точек (их ошибки - уроки и дымовые тесты, не подбор кода).
      'pin_failures', (select coalesce(jsonb_agg(jsonb_build_object('key', f.key, 'count', f.n, 'last', f.last,
          'name', coalesce(p.name, case
            when f.key = 'service' then 'служебный ключ'
            when f.key = '-' then 'вход без точки (собственник, водитель)'
            when f.key = 'master' then 'все неверные коды точек, собственника и водителя вместе: после 10 ошибок за 5 минут вход собственника и водителя с новых устройств закрывается на 5 минут'
            when f.key like 'dev:%' then 'попытки во время замка с устройства, где раньше входили верным кодом'
            when f.key like 'office:%' then 'бэк-офис, логин «' || substr(f.key, 8) || '»'
            when f.key = 'training' then 'код обучения (страница обучения)'
            else f.key end))
          order by f.n desc), '[]'::jsonb)
        from (select key, count(*) n, max(at) last from tandem.pin_failures where at > now() - interval '24 hours'
                 and case when p_train then key = any(p_pts) or key = 'training'
                          when p_pts is not null then key not like 'zz\_%' and key not like 'office:zz\_test\_%'
                                                      and key not in (select id from tandem.points where training)
                          else true end
               group by key order by count(*) desc limit 30) f
        left join tandem.points p on p.id = f.key),
      -- Долги по реализации: отменённая собственником запись (0066) в долг не входит; учебной сводке развоза нет
      'realization', (select coalesce(jsonb_agg(jsonb_build_object(
          'name', c.name, 'debt', t.debt) order by t.debt desc), '[]'::jsonb)
        from (select client_id, sum(delivered - paid - returned) debt
              from tandem.realization_ledger where cancelled_at is null group by client_id) t
        join tandem.realization_clients c on c.id = t.client_id
        where t.debt <> 0 and not p_train))
$function$
;

CREATE OR REPLACE FUNCTION tandem.pf_opens(p_store uuid, p_item text, p_date date)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO 'tandem', 'public'
AS $function$
  select exists (select 1 from tandem.items i where i.code = p_item and i.item_type in ('dish', 'prepared'))
     and exists (select 1 from tandem.chart_lines cl where cl.chart_id = tandem.active_chart(p_item, p_date))
     and not tandem.ready_at(p_store, p_item, p_date)
$function$
;

CREATE OR REPLACE FUNCTION tandem.pin_bad(p_role text, p_pin text)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'tandem', 'public'
AS $function$
  select case
    when coalesce(p_pin, '') ~ '^[0-9]+$' and length(p_pin) >= tandem.pin_min(p_role) then null
    when tandem.pin_min(p_role) = 6 then 'PIN администратора, собственника и бухгалтера - не меньше 6 цифр'
    else 'PIN - не меньше 4 цифр' end
$function$
;

CREATE OR REPLACE FUNCTION tandem.pin_ip_blocked(p_ip text)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO 'tandem', 'public'
AS $function$
  select p_ip is not null
     and (select count(*) from tandem.pin_failures
           where ip = p_ip and key <> 'master' and at > now() - interval '10 minutes') >= 30
$function$
;

CREATE OR REPLACE FUNCTION tandem.pin_key_full(p_key text)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO 'tandem', 'public'
AS $function$
  select count(*) >= 10 from tandem.pin_failures where key = p_key and at > now() - interval '5 minutes'
$function$
;

CREATE OR REPLACE FUNCTION tandem.pin_min(p_role text)
 RETURNS integer
 LANGUAGE sql
 IMMUTABLE
AS $function$
  select case when p_role in ('admin', 'owner', 'accountant', 'techbuh') then 6 else 4 end
$function$
;

CREATE OR REPLACE FUNCTION tandem.pin_turn(p_known boolean)
 RETURNS void
 LANGUAGE plpgsql
AS $function$
begin
  if not coalesce(p_known, false) then
    perform pg_advisory_xact_lock(hashtext('tandem.pin_failures'));
    return;
  end if;
  begin
    perform pg_advisory_xact_lock_shared(hashtext('tandem.pin_failures'));
    raise exception 'очередь пройдена' using errcode = 'TT084';
  exception when sqlstate 'TT084' then null;
  end;
end $function$
;

CREATE OR REPLACE FUNCTION tandem.point_menu_ok(p_point text, p_code text)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO 'tandem', 'public'
AS $function$
  select exists (
    select 1 from tandem.items i join tandem.points p on p.id = p_point
     where i.code = p_code and i.active and i.for_sale
       and (not i.training or p.training)
       and case when p.item_categories is not null and cardinality(p.item_categories) > 0 then i.category = any(p.item_categories)
                when p.item_scopes is null or cardinality(p.item_scopes) = 0 then true
                else i.point_hint = any(p.item_scopes) end)
$function$
;

CREATE OR REPLACE FUNCTION tandem.quality_report(p_user tandem.users)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SET search_path TO 'tandem', 'public'
AS $function$
declare
  v_checks jsonb := '[]'::jsonb;
  v_rows   jsonb;
  v_count  int;
begin
  -- 1. Сырьё без учётной цены, стоящее в действующих картах: от него зависит себестоимость блюд.
  with ing as (
    select cl.ingredient_code as code, count(distinct c.item_code) as dishes
      from tandem.chart_lines cl
      join tandem.charts c on c.id = cl.chart_id and (c.date_to is null or c.date_to >= current_date) and c.date_from <= current_date
      join tandem.items d on d.code = c.item_code and d.active
     group by cl.ingredient_code
  ), bad as (
    -- Полуфабрикат-ингредиент без своей карты («Вода ПФ») так же обрывает расчёт: его учётную
    -- цену расчёт не читает, поэтому лечится картой либо сменой типа на «товар» с ценой.
    select i.code, i.name, ing.dishes,
           case when i.item_type = 'goods' then ''
                when exists (select 1 from tandem.charts x where x.item_code = i.code)
                  then ' — у полуфабриката нет действующей техкарты: продлите или заведите карту на сегодня'
                else ' — полуфабрикат без техкарты: заведите карту или смените тип на «товар» и задайте цену' end as how
      from ing join tandem.items i on i.code = ing.code
     where (i.item_type = 'goods' and i.cost_price is null)
        or (i.item_type in ('dish','prepared') and tandem.active_chart(i.code, current_date) is null)
  )
  select count(*), coalesce(jsonb_agg(jsonb_build_object('code', code, 'name', name,
           'detail', 'стоит в ' || dishes || ' карт.' || how) order by dishes desc, name) filter (where rn <= 300), '[]'::jsonb)
    into v_count, v_rows from (select *, row_number() over (order by dishes desc, name) rn from bad) x;
  v_checks := v_checks || jsonb_build_object('id', 'raw_no_cost', 'severity', 'bad', 'target', 'item', 'count', v_count, 'rows', v_rows,
    'title', 'Сырьё без цены, из-за которого не считается себестоимость',
    'hint', 'Пока цены нет, себестоимость блюд с этим сырьём не считается. Цена появится сама после первого прихода, либо задайте её в карточке.');

  -- 2. Блюда на продаже без действующей техкарты: при продаже спишутся «как есть», а не сырьём.
  select count(*), coalesce(jsonb_agg(jsonb_build_object('code', code, 'name', name, 'detail', category) order by name) filter (where rn <= 300), '[]'::jsonb)
    into v_count, v_rows from (
      select i.code, i.name, coalesce(g.name, '') as category, row_number() over (order by i.name) rn
        from tandem.items i left join tandem.item_groups g on g.id = i.group_id
       where i.active and i.for_sale and i.item_type in ('dish','prepared')
         and tandem.active_chart(i.code, current_date) is null) x;
  v_checks := v_checks || jsonb_build_object('id', 'dish_no_chart', 'severity', 'bad', 'target', 'chart', 'count', v_count, 'rows', v_rows,
    'title', 'Блюда на продаже без техкарты',
    'hint', 'Продажа такого блюда спишет со склада само блюдо, а не продукты. Заведите техкарту или снимите блюдо с продажи.');

  -- 3. Позиции на продаже без цены — ни общей, ни по точкам.
  select count(*), coalesce(jsonb_agg(jsonb_build_object('code', code, 'name', name, 'detail', category) order by name) filter (where rn <= 300), '[]'::jsonb)
    into v_count, v_rows from (
      select i.code, i.name, coalesce(g.name, '') as category, row_number() over (order by i.name) rn
        from tandem.items i left join tandem.item_groups g on g.id = i.group_id
       where i.active and i.for_sale and i.price is null
         and not exists (select 1 from tandem.item_prices p where p.item_code = i.code)) x;
  v_checks := v_checks || jsonb_build_object('id', 'sale_no_price', 'severity', 'warn', 'target', 'item', 'count', v_count, 'rows', v_rows,
    'title', 'На продаже без цены',
    'hint', 'Точка увидит позицию без цены, выручка по ней посчитается нулём. Задайте цену в карточке или снимите с продажи.');

  -- 4. Одинаковые названия у действующих позиций: путаница при приёмке и загрузке остатков по названию.
  -- Тип позиции в строке — по-русски, как в карточке (T2: было «код 1763, dish»).
  select count(*), coalesce(jsonb_agg(jsonb_build_object('code', code, 'name', name, 'detail', 'код ' || code || ', ' || kind) order by name, code) filter (where rn <= 300), '[]'::jsonb)
    into v_count, v_rows from (
      select i.code, i.name,
             case i.item_type when 'goods' then 'товар' when 'dish' then 'блюдо' when 'prepared' then 'полуфабрикат'
                              when 'service' then 'услуга' else coalesce(i.item_type, 'тип не задан') end as kind,
             row_number() over (order by i.name, i.code) rn
        from tandem.items i
       where i.active and lower(btrim(i.name)) in (select lower(btrim(name)) from tandem.items where active group by 1 having count(*) > 1)) x;
  v_checks := v_checks || jsonb_build_object('id', 'dup_names', 'severity', 'warn', 'target', 'item', 'count', v_count, 'rows', v_rows,
    'title', 'Одинаковые названия',
    'hint', 'Две действующие позиции с одним названием. Лишнюю выключите или переименуйте — иначе загрузка остатков по названию их пропустит.');

  -- 5. Позиции без группы (тип — по-русски, T2: было «морс — dish»).
  select count(*), coalesce(jsonb_agg(jsonb_build_object('code', code, 'name', name, 'detail', kind) order by name) filter (where rn <= 300), '[]'::jsonb)
    into v_count, v_rows from (
      select i.code, i.name,
             case i.item_type when 'goods' then 'товар' when 'dish' then 'блюдо' when 'prepared' then 'полуфабрикат'
                              when 'service' then 'услуга' else coalesce(i.item_type, 'тип не задан') end as kind,
             row_number() over (order by i.name) rn
        from tandem.items i where i.active and i.group_id is null) x;
  v_checks := v_checks || jsonb_build_object('id', 'no_group', 'severity', 'warn', 'target', 'item', 'count', v_count, 'rows', v_rows,
    'title', 'Позиции без группы', 'hint', 'Их не видно в дереве групп и в отчётах по группам.');

  -- 6. Точки без склада: продажи этих точек склад не списывают.
  select count(*), coalesce(jsonb_agg(jsonb_build_object('code', id, 'name', name, 'detail', 'продажи не списывают склад') order by sort_order), '[]'::jsonb)
    into v_count, v_rows from tandem.points p
   where p.active and p.id not like 'zz\_%'   -- S-R3 13: служебные точки дымового теста не в счёт
     and (p.default_store_id is null
      or not exists (select 1 from tandem.stores s where s.id = p.default_store_id and s.active));
  v_checks := v_checks || jsonb_build_object('id', 'point_no_store', 'severity', 'bad', 'target', 'store', 'count', v_count, 'rows', v_rows,
    'title', 'Точки без склада',
    'hint', 'В разделе «Склады» откройте склад точки, выберите точку и отметьте «склад точки по умолчанию».');

  -- 6а. Склад по умолчанию точки не привязан к ней (R6, находка собственника 2): продажи точки списываются
  -- с её склада по умолчанию, а отчёты группируют склады по привязке склада к точке. У Столовой Актау склад
  -- «Кухня Актау», а сама кухня — «без точки». Склад, привязанный к другой точке, — то же расхождение.
  -- Выключенный склад ловит проверка 6.
  select count(*), coalesce(jsonb_agg(jsonb_build_object('code', id, 'name', name || ' → ' || store_name, 'detail', detail,
           'point_id', id, 'store_id', store_id) order by rn) filter (where rn <= 300), '[]'::jsonb)
    into v_count, v_rows from (
      select p.id, p.name, s.id as store_id, s.name as store_name,
             case when s.point_id is null then 'склад ни к какой точке не привязан'
                  else 'склад привязан к другой точке: ' || coalesce(o.name, s.point_id) end as detail,
             row_number() over (order by p.sort_order, p.name) rn
        from tandem.points p
        join tandem.stores s on s.id = p.default_store_id and s.active
        left join tandem.points o on o.id = s.point_id
       where p.active and p.id not like 'zz\_%' and s.point_id is distinct from p.id) x;
  v_checks := v_checks || jsonb_build_object('id', 'point_store_unlinked', 'severity', 'warn', 'target', 'store', 'count', v_count, 'rows', v_rows,
    'title', 'Склад по умолчанию точки не привязан к ней',
    'hint', 'Склады → Точки продаж: «Привязать склад к точке». Пока привязки нет, склад в разделе «Склады» числится без точки, и в отчётах его легко принять за общий склад.');

  -- 6б. Учебные склады (T1, сборка 21: признак stores.training ставит 0045). Приходы на них не меняют учётные
  -- цены — напоминание выключить склады после тестирования и способ заметить настоящий склад, отмеченный
  -- учебным по ошибке: его приходы молча перестали бы обновлять цены техкарт. Проверка — справочная (info,
  -- в счётчики bad/warn не входит) и появляется, только пока включённые учебные склады есть.
  select count(*), coalesce(jsonb_agg(jsonb_build_object('code', id, 'name', name, 'detail', detail, 'store_id', id)
           order by rn) filter (where rn <= 300), '[]'::jsonb)
    into v_count, v_rows from (
      select s.id, s.name,
             case when p.name is not null then 'точка «' || p.name || '»' else 'без точки' end
             || ' · ' || case when n.cnt = 0 then 'приходов нет' else 'проведено приходов: ' || n.cnt end as detail,
             row_number() over (order by s.name) rn
        from tandem.stores s
        left join tandem.points p on p.id = s.point_id
        cross join lateral (select count(*) as cnt from tandem.documents d
                             where d.doc_type = 'invoice_in' and d.status = 'posted' and d.store_to = s.id) n
       where s.active and s.training and tandem.user_store_ok(p_user.id, s.id)) x;
  if v_count > 0 then
    v_checks := v_checks || jsonb_build_object('id', 'training_stores', 'severity', 'info', 'target', 'store', 'count', v_count, 'rows', v_rows,
      'title', 'Учебные склады',
      'hint', 'Приходы на них не меняют учётные цены; после тестирования выключите склад. Если в списке настоящий склад — снимите в его карточке флажок «Учебный склад»: иначе его приходы не обновляют цены техкарт.');
  end if;

  -- 7. Продажи, которые не проведены или устарели, за последние 45 дней — и отчёты точек с действующим
  -- складом, по которым документ продажи так и не создан: склад привязали позже, или первое создание
  -- сорвалось и пометку ставить было некуда (0041, ревью п. 70). Отчёт без проданного (только услуги,
  -- вынос вернули) документа и не должен иметь — его не показываем.
  select count(*), coalesce(jsonb_agg(jsonb_build_object('code', number, 'name', point_name || ' · ' || doc_date, 'detail', detail) order by doc_date desc) filter (where rn <= 300), '[]'::jsonb)
    into v_count, v_rows from (
      select y.*, row_number() over (order by y.doc_date desc, y.point_name) rn from (
        select d.number, d.doc_date, coalesce(d.sync_note, 'не проведена') as detail, p.name as point_name
          from tandem.documents d
          join tandem.daily_reports r on d.source_kind = 'daily_report' and d.source_id = r.id::text
          join tandem.points p on p.id = r.point_id
         where d.doc_type = 'sale' and d.doc_date >= current_date - 45
           -- и помеченные пересчётом «готовым» или не пересчитанные после него (второй круг V7, V10)
           and (d.status <> 'posted' or d.sync_note like 'Сбой%' or d.sync_note like 'Отчёт изменён%'
                or d.sync_note like 'Пересчёт:%' or d.sync_note like 'Не пересчитана%')
           and tandem.user_store_ok(p_user.id, d.store_from)
           -- S-R3 2: учебные и служебные склады - не учёт (закреплённые за пользователем видны)
           and d.store_from in (select tandem.report_store_ids(p_user, null))
        union all
        select null, r.report_date, 'продажа не создана — нажмите «Провести продажи за период»', p.name
          from tandem.daily_reports r
          join tandem.points p on p.id = r.point_id
          join tandem.stores s on s.id = p.default_store_id and s.active
         where r.report_date >= current_date - 45
           and tandem.user_store_ok(p_user.id, p.default_store_id)
           and p.default_store_id in (select tandem.report_store_ids(p_user, null))
           and not exists (select 1 from tandem.documents d where d.source_kind = 'daily_report' and d.source_id = r.id::text)
           and exists (select 1 from (select sl.item_code, sl.qty as q from tandem.sale_lines sl
                                       where sl.report_id = r.id and sl.item_code is not null
                                      union all
                                      select t.item_code, t.issued - t.returned from tandem.takeout_lines t
                                       where t.report_id = r.id and t.item_code is not null) u
                         join tandem.items i on i.code = u.item_code
                        where i.item_type <> 'service' group by u.item_code having sum(u.q) > 0)) y) x;
  v_checks := v_checks || jsonb_build_object('id', 'sales_not_posted', 'severity', 'bad', 'target', 'sale', 'count', v_count, 'rows', v_rows,
    'title', 'Продажи не проведены', 'hint', 'Откройте вкладку «Продажи» и нажмите «Провести продажи за период». Если мешает инвентаризация — причина написана в строке.');

  -- 8. Отрицательные остатки.
  select count(*), coalesce(jsonb_agg(jsonb_build_object('code', code, 'name', name, 'detail', store_name || ': ' || qty) order by store_name, name) filter (where rn <= 300), '[]'::jsonb)
    into v_count, v_rows from (
      select b.item_code as code, i.name, s.name as store_name, round(b.qty, 3) as qty, row_number() over (order by s.name, i.name) rn
        from tandem.stock_balances b join tandem.items i on i.code = b.item_code join tandem.stores s on s.id = b.store_id
       where b.qty < 0 and b.store_id in (select tandem.report_store_ids(p_user, null))) x;
  v_checks := v_checks || jsonb_build_object('id', 'negative_stock', 'severity', 'warn', 'target', 'item', 'count', v_count, 'rows', v_rows,
    'title', 'Остаток в минусе',
    'hint', 'Продано или списано больше, чем числилось: не внесён приход, не проведено производство или нет стартовой инвентаризации.');

  -- 8а. Подозрительный фудкост проданного за 30 дней (R6, находка собственника 3): выше 100 % — продано
  -- дешевле продуктов («Сырник 0,7» — 392,78 %), ниже 5 % — обычно в техкарте сырьё без цены или нет
  -- ингредиента («Кексы №1» — 1,12 %). Цифры — по проведённым продажам, как во вкладке «Продажи»; если
  -- себестоимость неполная, в строке — у чего нет цены (до трёх названий).
  with d as (
    select doc.id, doc.doc_date from tandem.documents doc
     where doc.doc_type = 'sale' and doc.status = 'posted'
       and doc.doc_date > current_date - 30 and doc.doc_date <= current_date
       and doc.store_from in (select tandem.report_store_ids(p_user, null))
  ), li as (
    select l.item_code, d.doc_date, coalesce(l.sum, 0) as revenue
      from d join tandem.document_lines l on l.document_id = d.id and l.line_kind = 'item'
  ), lc as (
    select l.note as item_code, coalesce(l.sum, 0) as cost
      from d join tandem.document_lines l on l.document_id = d.id and l.line_kind = 'consume'
  ), it as (
    select x.item_code, sum(x.revenue) as revenue, sum(x.cost) as cost from (
      select item_code, revenue, 0::numeric as cost from li
      union all
      select item_code, 0, cost from lc) x
     group by x.item_code
  ), odd as (
    select it.item_code, it.revenue, it.cost, it.cost / it.revenue * 100 as fc
      from it where it.revenue > 0 and (it.cost / it.revenue * 100 > 100 or it.cost / it.revenue * 100 < 5)
  ), mi as (
    select cm.item_code, cm.missing
      from (select array_agg(z.item_code) as ic, array_agg(z.doc_date) as dd
              from (select distinct li.item_code, li.doc_date from li where li.item_code in (select item_code from odd)) z) a
      cross join lateral tandem.cost_missing_at(a.ic, a.dd) cm
     where cardinality(cm.missing) > 0
  ), mn as (
    select y.item_code, array_to_string((array_agg(y.nm order by y.nm))[1:3], ', ')
             || case when count(*) > 3 then ' и ещё ' || (count(*) - 3) else '' end as names
      from (select distinct mi.item_code,
                   case when x.code <> x.mc then 'цикл: ' || coalesce(i.name, x.code)
                        when i.item_type in ('dish', 'prepared') then coalesce(i.name, x.code) || ' (нет техкарты)'
                        else coalesce(i.name, x.code) end as nm
              from mi cross join lateral unnest(mi.missing) as u(mc)
              cross join lateral (select u.mc, case when u.mc like 'cycle:%' then substr(u.mc, 7) else u.mc end as code) x
              left join tandem.items i on i.code = x.code) y
     group by y.item_code
  )
  -- деньги и проценты — по-русски: пробел между тысячами, запятая перед копейками
  select count(*), coalesce(jsonb_agg(jsonb_build_object('code', item_code, 'name', name, 'detail', detail) order by rn)
           filter (where rn <= 300), '[]'::jsonb)
    into v_count, v_rows from (
      select odd.item_code, i.name,
             'фудкост ' || translate(to_char(round(odd.fc, 1), 'FM999,999,990.0'), ',.', ' ,') || ' %: выручка '
             || translate(to_char(round(odd.revenue, 2), 'FM999,999,999,990.00'), ',.', ' ,') || ' ₸, себестоимость '
             || translate(to_char(round(odd.cost, 2), 'FM999,999,999,990.00'), ',.', ' ,') || ' ₸'
             || coalesce(' — себестоимость неполная, нет цены у: ' || mn.names, '') as detail,
             row_number() over (order by odd.fc > 100 desc, case when odd.fc > 100 then -odd.fc else odd.fc end, i.name) rn
        from odd join tandem.items i on i.code = odd.item_code
        left join mn on mn.item_code = odd.item_code) x;
  v_checks := v_checks || jsonb_build_object('id', 'foodcost_odd', 'severity', 'warn', 'target', 'item', 'count', v_count, 'rows', v_rows,
    'title', 'Подозрительный фудкост проданного за 30 дней',
    'hint', 'Фудкост выше 100 % — продано дешевле продуктов: проверьте цену продажи, выход и брутто в техкарте. Ниже 5 % — обычно в техкарте нет ингредиента или у сырья нет цены, и себестоимость занижена.');

  -- 8б. Участок точки (ревизия 22.11): склад кухни плана заявок (settings.orders_store_id) - учебный: акт производства
  -- и перемещения по плану выпечки уходят на учебный склад, мимо настоящих остатков и отчётов.
  select count(*), coalesce(jsonb_agg(jsonb_build_object('code', s.id, 'name', s.name, 'store_id', s.id,
           'detail', 'склад кухни для плана выпечки отмечен учебным')), '[]'::jsonb)
    into v_count, v_rows
    from tandem.stores s
   where s.training and s.id::text = (select nullif(value, '') from tandem.settings where key = 'orders_store_id');
  if v_count > 0 then
    v_checks := v_checks || jsonb_build_object('id', 'orders_store_training', 'severity', 'bad', 'target', 'orders', 'count', v_count, 'rows', v_rows,
      'title', 'Склад кухни для заявок - учебный',
      'hint', 'Склад → Заявки → «Настройки»: выберите настоящий склад кухни. Пока там учебный склад, акт производства и перемещения по плану выпечки уходят на него, мимо настоящих остатков и отчётов.');
  end if;

  -- 9. Пользователи: временный PIN и кладовщики без закреплённых складов. Видит только администратор.
  if p_user.role = 'admin' then
    select count(*), coalesce(jsonb_agg(jsonb_build_object('code', login, 'name', name, 'detail', what) order by name), '[]'::jsonb)
      into v_count, v_rows from (
        select u.login, u.name, 'временный PIN — ещё ни разу не входил' as what from tandem.users u where u.active and u.must_change_pin
        union all
        select u.login, u.name, 'кладовщик без закреплённых складов — видит все склады' from tandem.users u
         where u.active and u.role = 'storekeeper' and not exists (select 1 from tandem.user_stores us where us.user_id = u.id)) x;
    v_checks := v_checks || jsonb_build_object('id', 'users', 'severity', 'warn', 'target', 'user', 'count', v_count, 'rows', v_rows,
      'title', 'Пользователи', 'hint', 'Раздел «Пользователи»: закрепите склады за кладовщиками, напомните про первый вход.');
  end if;

  -- 10. 0054: НТИН товаров на точках с фискальным чеком
  -- S-R3 13: служебная касса дымового теста (zz_kassa, фискальный чек включён, меню «всё») не в счёт
  if exists (select 1 from tandem.points where active and fiscal_enabled and not coalesce(training, false) and id not like 'zz\_%') then
    select count(*), coalesce(jsonb_agg(jsonb_build_object('code', code, 'name', name, 'detail', detail) order by rn)
             filter (where rn <= 300), '[]'::jsonb)
      into v_count, v_rows from (
        select i.code, i.name, 'код ' || i.code || coalesce(' · ' || i.category, '') as detail,
               row_number() over (order by i.name) rn
          from tandem.items i
         where i.active and i.for_sale and i.item_type = 'goods' and coalesce(btrim(i.ntin), '') = '' and coalesce(btrim(i.gtin), '') = ''
           and exists (select 1 from tandem.points p where p.active and p.fiscal_enabled and not coalesce(p.training, false)
                        and p.id not like 'zz\_%'
                        and (coalesce(cardinality(p.item_categories), 0) = 0 or i.category = any(p.item_categories)))) x;
    v_checks := v_checks || jsonb_build_object('id', 'fiscal_ntin', 'severity', 'warn', 'target', 'item', 'count', v_count, 'rows', v_rows,
      'title', 'Товары без НТИН и штрихкода на точках с фискальным чеком',
      'hint', 'Товар на перепродажу уходит в фискальный чек с НТИН из Национального каталога товаров. Откройте позицию и впишите НТИН (его дают поставщик или карточка товара в каталоге) или штрихкод с упаковки в поле GTIN - по штрихкоду Webkassa найдёт НТИН сама. Блюда и полуфабрикаты своего производства здесь не проверяются.');
  end if;

  return jsonb_build_object('ok', true, 'checks', v_checks,
    'bad', (select count(*) from jsonb_array_elements(v_checks) c where c->>'severity' = 'bad' and (c->>'count')::int > 0),
    'warn', (select count(*) from jsonb_array_elements(v_checks) c where c->>'severity' = 'warn' and (c->>'count')::int > 0));
end $function$
;

CREATE OR REPLACE FUNCTION tandem.ready_at(p_store uuid, p_item text, p_date date)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO 'tandem', 'public'
AS $function$
  select exists (select 1 from tandem.store_ready sr
                  where sr.store_id = p_store and sr.item_code = p_item and sr.date_from <= p_date)
$function$
;

CREATE OR REPLACE FUNCTION tandem.rebuild_balance(p_store uuid, p_item text)
 RETURNS void
 LANGUAGE plpgsql
AS $function$
declare r record; s record; v_qty numeric := 0; v_val numeric := 0; v_avg numeric := 0;
begin
  -- I3: пара захватывается первым же оператором, до чтения движений. on conflict do update
  -- блокирует строку всегда (do nothing — не блокирует), поэтому параллельная отмена
  -- проведения не может пересобрать ту же пару по половине движений.
  insert into tandem.stock_balances (store_id, item_code) values (p_store, p_item)
    on conflict (store_id, item_code) do update set updated_at = now();
  -- Строки-поправки (qty = 0) пары зависят от порядка и состава движений — они пересчитываются заново
  -- (второй круг V2): старые удаляются, новые пишутся на документ, строку и дату вызвавшего их прихода.
  delete from tandem.stock_moves where store_id = p_store and item_code = p_item and qty = 0;
  -- Порядок — по id: posted_at внутри одной транзакции одинаков у всех её движений
  -- (now() не меняется), и сортировка по нему неустойчива — средняя зависела бы от плана.
  -- Арифметика стоимости — ровно как в apply_move (tandem.move_step).
  for r in select document_id, line_id, qty, unit_cost, move_date, posted_at from tandem.stock_moves
            where store_id = p_store and item_code = p_item and qty <> 0
            order by id loop
    select * into s from tandem.move_step(v_qty, v_val, v_avg, r.qty, r.unit_cost);
    if s.o_adj <> 0 then
      insert into tandem.stock_moves (document_id, line_id, store_id, item_code, qty, unit_cost, adj, move_date, posted_at)
        values (r.document_id, r.line_id, p_store, p_item, 0, 0, s.o_adj, r.move_date, r.posted_at);
    end if;
    v_qty := s.o_qty; v_val := s.o_val; v_avg := s.o_avg;
  end loop;
  insert into tandem.stock_balances (store_id, item_code, qty, value, avg_cost, updated_at)
    values (p_store, p_item, v_qty, v_val, v_avg, now())
    on conflict (store_id, item_code) do update set qty = excluded.qty, value = excluded.value,
       avg_cost = excluded.avg_cost, updated_at = now();
end $function$
;

CREATE OR REPLACE FUNCTION tandem.rebuild_balances()
 RETURNS integer
 LANGUAGE plpgsql
AS $function$
declare r record; v_bad int := 0; v_qty numeric; v_avg numeric; v_val numeric; v_diff boolean;
begin
  for r in select store_id, item_code from tandem.stock_balances
           union select store_id, item_code from tandem.stock_moves loop
    select qty, avg_cost, value into v_qty, v_avg, v_val from tandem.stock_balances where store_id = r.store_id and item_code = r.item_code;
    perform tandem.rebuild_balance(r.store_id, r.item_code);
    -- Сверяется и стоимость остатка (0041): расхождение в ней — тоже повод пересобрать.
    select b.qty is distinct from v_qty or b.avg_cost is distinct from v_avg or b.value is distinct from v_val into v_diff
      from tandem.stock_balances b where b.store_id = r.store_id and b.item_code = r.item_code;
    if v_diff then
      v_bad := v_bad + 1;
    end if;
  end loop;
  return v_bad;
end $function$
;

CREATE OR REPLACE FUNCTION tandem.report_content(p_id bigint)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO 'tandem', 'public'
AS $function$
  select jsonb_build_array(r.shift_by, r.cash, r.kaspi_qr, r.transfer, r.card, r.qr_statement, r.tr_statement,
           r.cash_open, r.cash_handed, r.cash_counted, r.comment,
           (select jsonb_agg(jsonb_build_array(e.purpose, e.amount, e.receipt_no) order by e.purpose, e.amount, e.receipt_no)
              from tandem.cash_expenses e where e.report_id = r.id),
           (select jsonb_agg(jsonb_build_array(t.item_code, case when t.item_code is null then t.item_name end, t.unit, t.issued, t.returned, t.price) order by t.item_code, t.item_name)
              from tandem.takeout_lines t where t.report_id = r.id),
           (select jsonb_agg(jsonb_build_array(s.item_code, case when s.item_code is null then s.item_name end, s.qty, s.price, s.price_list) order by s.item_code, s.item_name)
              from tandem.sale_lines s where s.report_id = r.id))
    from tandem.daily_reports r where r.id = p_id
$function$
;

CREATE OR REPLACE FUNCTION tandem.report_hints(p_point text, p_date date)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO 'tandem', 'public'
AS $function$
  select jsonb_build_object(
    'unfiscal', tandem.fiscal_unfiscal(p_point, p_date),
    'open_shift', (select max(d.report_date) from tandem.daily_reports d join tandem.points p on p.id = d.point_id
                    where d.point_id = p_point and p.mode = 'checks' and d.closed_at is null
                      and d.report_date < p_date and d.report_date >= p_date - 7
                      and exists (select 1 from tandem.checks c where c.point_id = d.point_id and c.check_date = d.report_date)),
    'prev_missing', (select p_date - 1 from tandem.points p
                      where p.id = p_point and p.mode <> 'checks'
                        and not exists (select 1 from tandem.daily_reports d where d.point_id = p_point and d.report_date = p_date - 1)
                        and exists (select 1 from tandem.daily_reports d where d.point_id = p_point and d.report_date < p_date - 1)))
$function$
;

CREATE OR REPLACE FUNCTION tandem.report_marks(p_id bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
AS $function$
begin
  return (select tandem.late_totals(r.point_id, r.report_date, r.closed_at)
                 || jsonb_build_object('first_saved_at', r.first_saved_at,
                                       'edited_at', case when r.saved_at > r.first_saved_at then r.saved_at end)
            from tandem.daily_reports r
           where r.id = p_id);
end $function$
;

CREATE OR REPLACE FUNCTION tandem.report_point_ok(p_user tandem.users, p_point text)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO 'tandem', 'public'
AS $function$
  select coalesce(p_user.training, false)
      or exists (select 1 from tandem.points p join tandem.user_stores us on us.store_id = p.default_store_id
                  where p.id = p_point and us.user_id = p_user.id)
      or not exists (select 1 from tandem.points p where p.id = p_point and (coalesce(p.training, false) or p.id like 'zz\_%'))
$function$
;

CREATE OR REPLACE FUNCTION tandem.report_store_ids(p_user tandem.users, p_store uuid)
 RETURNS SETOF uuid
 LANGUAGE sql
 STABLE
 SET search_path TO 'tandem', 'public'
AS $function$
  select s.id from tandem.stores s
   where p_store is not null and s.id = p_store and tandem.user_store_ok(p_user.id, s.id)
  union all
  select s.id from tandem.stores s
   where p_store is null and tandem.user_store_ok(p_user.id, s.id)
     and (coalesce(p_user.training, false)
          or exists (select 1 from tandem.user_stores us where us.user_id = p_user.id and us.store_id = s.id)
          or not (s.training
                  or exists (select 1 from tandem.points p
                              where (p.id = s.point_id or p.default_store_id = s.id)
                                and (coalesce(p.training, false) or p.id like 'zz\_%'))))
$function$
;

CREATE OR REPLACE FUNCTION tandem.sale_sync(p_report bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'tandem', 'public'
AS $function$
declare
  r       record;
  v_doc   record;
  v_store uuid;
  v_lines jsonb;
  v_sys   tandem.users;   -- системный проводящий: права администратора, автор не указан
  v_res   jsonb;
  v_id    uuid;
  v_num   text;
  v_note  text;
  v_blk   jsonb;     -- инвентаризация, пересчитавшая то, что спишет продажа (С)
  v_items text[];    -- что спишет продажа по новому составу отчёта
  v_st    uuid[];
  v_same  boolean;
  v_ready boolean;   -- продажа помечена пересчётом «готовым со склада» (store_ready_mark)
begin
  v_sys.role := 'admin';
  -- Лок отчёта: сохранение отчёта точкой и пересчёт из бэк-офиса идут по очереди. Без него
  -- оба создавали бы первый документ, и второй падал на уникальном индексе источника.
  perform 1 from tandem.daily_reports where id = p_report for update;
  select dr.id, dr.report_date, dr.point_id, p.name as point_name, p.default_store_id
    into r from tandem.daily_reports dr join tandem.points p on p.id = dr.point_id where dr.id = p_report;
  if r.id is null then return tandem.err('not_found', 'Отчёт не найден'); end if;
  select * into v_doc from tandem.documents
    where source_kind = 'daily_report' and source_id = p_report::text for update;
  -- Пометку пересчёта «готовым» (и неудачу прошлого такого пересчёта) обычный пересчёт не стирает:
  -- продажа помечена — значит, её списание расходится с тем, что склад получает готовым (второй круг V10).
  v_ready := coalesce(v_doc.sync_note like 'Пересчёт: изменилось, что склад получает готовым%'
                      or v_doc.sync_note like 'Не пересчитана после изменения «готовым%', false);

  -- Склад продажи: у существующего документа — его собственный (склад на день продажи), склад точки —
  -- только для нового. Иначе после смены склада точки пересчёт переносил всю историю её продаж на
  -- новый склад (0041, ревью п. 36). Выключенный склад документа — пересчёт невозможен.
  if v_doc.id is not null then
    v_store := v_doc.store_from;
    if not exists (select 1 from tandem.stores where id = v_store and active) then
      update tandem.documents set sync_note = 'Склад продажи выключен — продажа не пересчитана'
        where id = v_doc.id;
      return jsonb_build_object('ok', true, 'status', 'no_store');
    end if;
  else
    v_store := r.default_store_id;
    if v_store is not null and not exists (select 1 from tandem.stores where id = v_store and active) then
      v_store := null;
    end if;
  end if;

  -- Проданное по позиции: продажи + вынос (выдано − возвращено). Без кода, услуги и позиции
  -- с итогом ≤ 0 (возврат перекрыл продажу) в склад не идут. Выключенные позиции — идут: их
  -- продали, пока они были в работе, и выключение не должно снимать списание из проведённых
  -- продаж при пересборке (0041, ревью п. 35).
  with u as (
    select s.item_code, s.qty as q, s.qty * coalesce(s.price, 0) as amt
      from tandem.sale_lines s where s.report_id = p_report and s.item_code is not null
    union all
    select t.item_code, t.issued - t.returned, (t.issued - t.returned) * coalesce(t.price, 0)
      from tandem.takeout_lines t where t.report_id = p_report and t.item_code is not null
  ), g as (
    select u.item_code, sum(u.q) as q, sum(u.amt) as amt
      from u join tandem.items i on i.code = u.item_code
     where i.item_type <> 'service'
     group by u.item_code having sum(u.q) > 0
  )
  select coalesce(jsonb_agg(jsonb_build_object('item_code', item_code, 'qty', q,
           'price', round(amt / q, 2)) order by item_code), '[]'::jsonb)
    into v_lines from g;

  if v_store is null then   -- сюда доходит только новый документ: у точки нет действующего склада
    return jsonb_build_object('ok', true, 'status', 'no_store');
  end if;

  if v_doc.id is not null and v_doc.status = 'posted' then
    v_same := v_doc.doc_date = r.report_date
       and not exists (
         select x.item_code, (x.qty)::numeric, (x.price)::numeric
           from jsonb_to_recordset(v_lines) x(item_code text, qty numeric, price numeric)
         except
         select l.item_code, l.qty, l.price from tandem.document_lines l
          where l.document_id = v_doc.id and l.line_kind = 'item')
       and not exists (
         select l.item_code, l.qty, l.price from tandem.document_lines l
          where l.document_id = v_doc.id and l.line_kind = 'item'
         except
         select x.item_code, (x.qty)::numeric, (x.price)::numeric
           from jsonb_to_recordset(v_lines) x(item_code text, qty numeric, price numeric));
    -- Строки те же и пометки нет (или она про «изменён после инвентаризации», а отчёт
    -- вернули к проведённому) — документ верен. Иная пометка («без техкарты», «сбой»,
    -- пересчёт «готовым») — повод провести заново: например, технолог добавил карту.
    if v_same and (v_doc.sync_note is null or v_doc.sync_note like 'Отчёт изменён%') then
      if v_doc.sync_note is not null then
        update tandem.documents set sync_note = null where id = v_doc.id;
      end if;
      return jsonb_build_object('ok', true, 'status', 'unchanged', 'doc_id', v_doc.id, 'number', v_doc.number);
    end if;
    -- Новый состав продажи задел бы позиции, пересчитанные инвентаризацией позже дня отчёта (С), —
    -- проведённую продажу не трогаем: прежнее списание ближе к правде, чем снятое целиком.
    v_items := array(select tandem.sale_touch_items(v_store, r.report_date,
                 array(select x->>'item_code' from jsonb_array_elements(v_lines) x)));
    v_blk := tandem.inv_block(array_fill(v_store, array[cardinality(v_items)]), v_items, r.report_date, v_doc.id, null);
    if v_blk is not null then
      update tandem.documents set sync_note = case when v_ready
               then 'Не пересчитана после изменения «готовым со склада»: '
               else 'Отчёт изменён после проведения, продажа не пересчитана: ' end
             || 'в инвентаризации ' || (v_blk->>'number') || ' от ' || to_char((v_blk->>'doc_date')::date, 'DD.MM.YYYY')
             || ' пересчитаны: ' || (v_blk->>'items')
             -- ввод начальных остатков не отменяют (S5.4) — совета отменить у него нет
             || case when coalesce((v_blk->>'opening')::boolean, false) then ' — это ввод начальных остатков, продажа раньше него не пересчитывается'
                     else '. Сначала отмените её проведение' end
        where id = v_doc.id;
      return jsonb_build_object('ok', true, 'status', 'locked', 'doc_id', v_doc.id, 'number', v_doc.number,
                                'message', 'инвентаризация ' || (v_blk->>'number'));
    end if;
    v_res := tandem.doc_unpost(v_doc.id, v_sys);
    if not coalesce((v_res->>'ok')::boolean, false) then
      -- Пересчёт «готовым», которому мешает инвентаризация, — своя пометка: правило «Отчёт изменён%»
      -- выше её не сбрасывает, и расхождение видно в продажах и «Готовности» (второй круг V10).
      update tandem.documents set sync_note = case when v_ready
               then 'Не пересчитана после изменения «готовым со склада»: '
               else 'Отчёт изменён после проведения, продажа не пересчитана: ' end
             || coalesce(v_res->>'message', 'отмена проведения не удалась')
        where id = v_doc.id;
      return jsonb_build_object('ok', true, 'status', 'locked', 'doc_id', v_doc.id, 'number', v_doc.number,
                                'message', v_res->>'message');
    end if;
  end if;

  if jsonb_array_length(v_lines) = 0 then
    if v_doc.id is not null then delete from tandem.documents where id = v_doc.id; end if;
    return jsonb_build_object('ok', true, 'status', 'empty');
  end if;

  if v_doc.id is null then
    v_num := tandem.next_doc_number('sale', r.report_date);
    insert into tandem.documents (doc_type, number, doc_date, store_from, comment, source_kind, source_id)
      values ('sale', v_num, r.report_date, v_store, 'Отчёт точки «' || r.point_name || '»',
              'daily_report', p_report::text)
      returning id into v_id;
  else
    v_id := v_doc.id; v_num := v_doc.number;
    update tandem.documents set doc_date = r.report_date, updated_at = now()   -- склад документа остаётся своим
      where id = v_id;
    delete from tandem.document_lines where document_id = v_id;
  end if;
  insert into tandem.document_lines (document_id, item_code, qty, unit_id, price, sort_order)
    select v_id, x->>'item_code', (x->>'qty')::numeric, i.unit_id, (x->>'price')::numeric, (ord - 1)::int
      from jsonb_array_elements(v_lines) with ordinality t(x, ord)
      join tandem.items i on i.code = x->>'item_code';

  -- Инвентаризация этого склада более поздним днём уже учла проданное в своей недостаче:
  -- провести продажу сейчас — списать то же самое второй раз. Документ остаётся черновиком
  -- с пометкой. Инвентаризация того же дня не мешает: расчёт у неё — «на конец дня» из уже проведённого;
  -- проведённая до неё часть продажи в расчёте, пересборка снимает её и списывает снова вместе с новыми
  -- чеками — после пересчёта уходит только проданное после него.
  -- Мешает только инвентаризация, пересчитавшая то, что спишет продажа (сама позиция или ингредиенты
  -- её карты, С); продажа прочего проводится.
  select array_agg(t.store_id), array_agg(t.item_code) into v_st, v_items from tandem.doc_touch_items(v_id) t;
  v_blk := tandem.inv_block(v_st, v_items, r.report_date, v_id, null);
  if v_blk is not null then
    update tandem.documents set sync_note = 'Не проведено: после даты отчёта на складе проведена инвентаризация '
           || (v_blk->>'number') || ' от ' || to_char((v_blk->>'doc_date')::date, 'DD.MM.YYYY')
           || ', в ней пересчитаны: ' || (v_blk->>'items') || ' — проданное уже учтено в её недостаче'
      where id = v_id;
    return jsonb_build_object('ok', true, 'status', 'locked', 'doc_id', v_id, 'number', v_num,
                              'message', 'инвентаризация ' || (v_blk->>'number'));
  end if;

  v_res := tandem.doc_post(v_id, v_sys);
  if not coalesce((v_res->>'ok')::boolean, false) then
    update tandem.documents set sync_note = 'Не проведено: ' || coalesce(v_res->>'message', '?') where id = v_id;
    return jsonb_build_object('ok', true, 'status', 'error', 'doc_id', v_id, 'number', v_num,
                              'message', v_res->>'message');
  end if;

  -- Блюда без действующей карты списаны как есть — это стоит видеть технологу.
  select string_agg(i.name, ', ' order by i.name) into v_note
    from tandem.document_lines l join tandem.items i on i.code = l.item_code
   where l.document_id = v_id and l.line_kind = 'item' and i.item_type in ('dish','prepared')
     and tandem.active_chart(l.item_code, r.report_date) is null;
  update tandem.documents set sync_note = case when v_note is not null then 'Без техкарты списаны как есть: ' || v_note end
    where id = v_id;
  return jsonb_build_object('ok', true, 'status', 'posted', 'doc_id', v_id, 'number', v_num,
                            'warnings', v_res->'warnings');
end $function$
;

CREATE OR REPLACE FUNCTION tandem.sale_title_same(p_code text)
 RETURNS text
 LANGUAGE sql
 STABLE
 SET search_path TO 'tandem', 'public'
AS $function$
  select string_agg('«' || o.name || '» (код ' || o.code || ')', ', ' order by o.code)
    from tandem.items me join tandem.items o
      on o.code <> me.code and o.active and o.for_sale and lower(tandem.sale_title(o)) = lower(tandem.sale_title(me))
   where me.code = p_code and me.active and me.for_sale
     and exists (select 1 from tandem.item_prices a
                   join tandem.item_prices b on b.point_id = a.point_id and b.item_code = o.code
                   join tandem.points p on p.id = a.point_id and (p.active or p.id like 'zz\_%')
                  where a.item_code = me.code)
$function$
;

CREATE OR REPLACE FUNCTION tandem.sale_title(i tandem.items)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'tandem', 'public'
AS $function$
  select coalesce(nullif(btrim((i).sale_name), ''), (i).name)
$function$
;

CREATE OR REPLACE FUNCTION tandem.sale_touch_items(p_store uuid, p_date date, p_items text[])
 RETURNS SETOF text
 LANGUAGE sql
 STABLE
 SET search_path TO 'tandem', 'public'
AS $function$
  with recursive x as (
    select distinct u.item_code from unnest(p_items) u(item_code) where u.item_code is not null
  ), w (node, depth, path, open) as (
    select x.item_code, 0, array[]::text[],
           tandem.active_chart(x.item_code, p_date) is not null and not tandem.ready_at(p_store, x.item_code, p_date)
      from x
    union all
    select cl.ingredient_code, w.depth + 1, w.path || w.node,
           w.depth + 1 < 10 and not (cl.ingredient_code = any(w.path || w.node))
             and tandem.pf_opens(p_store, cl.ingredient_code, p_date)
      from w join tandem.chart_lines cl on cl.chart_id = tandem.active_chart(w.node, p_date)
     where w.open
  )
  select distinct w.node from w where not w.open
$function$
;

CREATE OR REPLACE FUNCTION tandem.schema_snapshot()
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
with seqs as (
  select 10 as ord, 'sequence' kind, c.relname::text nm,
    format('create sequence if not exists tandem.%I as %s increment %s minvalue %s maxvalue %s start %s;', c.relname, format_type(s.seqtypid, null), s.seqincrement, s.seqmin, s.seqmax, s.seqstart) sql
  from pg_class c join pg_sequence s on s.seqrelid = c.oid where c.relnamespace = 'tandem'::regnamespace
    and not exists (select 1 from pg_depend d where d.objid = c.oid and d.deptype = 'i')
), tabs as (
  select 20 as ord, 'table' kind, c.relname::text nm,
    format(E'create table if not exists tandem.%I (\n%s\n);', c.relname,
      (select string_agg(format('  %I %s%s%s%s', a.attname, format_type(a.atttypid, a.atttypmod),
          case when a.attidentity = 'a' then ' generated always as identity' when a.attidentity = 'd' then ' generated by default as identity' else '' end,
          case when a.attgenerated = 's' then ' generated always as (' || pg_get_expr(d.adbin, d.adrelid) || ') stored'
               when d.adbin is not null and a.attidentity = '' then ' default ' || pg_get_expr(d.adbin, d.adrelid) else '' end,
          case when a.attnotnull then ' not null' else '' end), E',\n' order by a.attnum)
       from pg_attribute a left join pg_attrdef d on d.adrelid = a.attrelid and d.adnum = a.attnum
       where a.attrelid = c.oid and a.attnum > 0 and not a.attisdropped)) sql
  from pg_class c where c.relnamespace = 'tandem'::regnamespace and c.relkind = 'r'
), cons as (
  select case when con.contype = 'f' then 40 else 30 end as ord, 'constraint' kind, c.relname || '.' || con.conname nm,
    format('alter table tandem.%I add constraint %I %s;', c.relname, con.conname, pg_get_constraintdef(con.oid)) sql
  from pg_constraint con join pg_class c on c.oid = con.conrelid
  where c.relnamespace = 'tandem'::regnamespace and con.contype in ('p','u','c','f','x')
), idx as (
  select 35 as ord, 'index' kind, i.indexname::text nm, i.indexdef || ';' sql
  from pg_indexes i where i.schemaname = 'tandem'
    and not exists (select 1 from pg_constraint con join pg_class ic on ic.oid = con.conindid where ic.relname = i.indexname and ic.relnamespace = 'tandem'::regnamespace)
), seqown as (
  select 45 as ord, 'seqowner' kind, s.relname::text nm, format('alter sequence tandem.%I owned by tandem.%I.%I;', s.relname, t.relname, a.attname) sql
  from pg_depend d join pg_class s on s.oid = d.objid and s.relkind = 'S' join pg_class t on t.oid = d.refobjid
  join pg_attribute a on a.attrelid = t.oid and a.attnum = d.refobjsubid
  where d.deptype = 'a' and s.relnamespace = 'tandem'::regnamespace
), fns as (
  select 50 as ord, 'function' kind, p.oid::regprocedure::text nm, pg_get_functiondef(p.oid) || ';' sql
  from pg_proc p where p.prokind = 'f' and (p.pronamespace = 'tandem'::regnamespace or (p.pronamespace = 'public'::regnamespace and p.proname like 'tandem%'))
), views as (
  select 60 as ord, 'view' kind, c.relname::text nm, format(E'create or replace view tandem.%I as\n%s', c.relname, pg_get_viewdef(c.oid, true)) sql
  from pg_class c where c.relnamespace = 'tandem'::regnamespace and c.relkind = 'v'
), trg as (
  select 70 as ord, 'trigger' kind, t.tgname::text nm, pg_get_triggerdef(t.oid) || ';' sql
  from pg_trigger t join pg_class c on c.oid = t.tgrelid where c.relnamespace = 'tandem'::regnamespace and not t.tgisinternal
), rls as (
  select 80 as ord, 'rls' kind, c.relname::text nm, format('alter table tandem.%I enable row level security;', c.relname) sql
  from pg_class c where c.relnamespace = 'tandem'::regnamespace and c.relkind = 'r' and c.relrowsecurity
)
select coalesce(jsonb_agg(jsonb_build_object('ord', ord, 'kind', kind, 'nm', nm, 'sql', sql) order by ord, nm), '[]'::jsonb)
from (select * from seqs union all select * from tabs union all select * from cons union all select * from idx
  union all select * from seqown union all select * from fns union all select * from views union all select * from trg union all select * from rls) x
$function$
;

CREATE OR REPLACE FUNCTION tandem.setting(p_key text, p_default text DEFAULT NULL::text)
 RETURNS text
 LANGUAGE sql
 STABLE
 SET search_path TO 'tandem', 'public'
AS $function$
  select coalesce((select nullif(value, '') from tandem.settings where key = p_key), p_default)
$function$
;

CREATE OR REPLACE FUNCTION tandem.settings_code_guard()
 RETURNS trigger
 LANGUAGE plpgsql
AS $function$
begin
  if tg_op = 'UPDATE' and new.key = old.key and new.value is not distinct from old.value then return new; end if;
  if length(new.value) < 6 then
    raise exception 'Код собственника и водителя - не короче 6 знаков' using errcode = 'check_violation';
  end if;
  return new;
end $function$
;

CREATE OR REPLACE FUNCTION tandem.staff_code_save(payload jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'tandem', 'public'
AS $function$
declare
  v_key  text := case payload->>'kind' when 'owner' then 'owner_pin' when 'driver' then 'driver_pin' end;
  v_code text := btrim(coalesce(payload->>'code', ''));
begin
  if v_key is null then return tandem.err('validation', 'Выберите, чей код меняете'); end if;
  if v_code !~ '^[0-9]{6,8}$' then return tandem.err('validation', 'Код - от 6 до 8 цифр'); end if;
  if replace(v_code, left(v_code, 1), '') = '' or position(v_code in '01234567890') > 0 or position(v_code in '09876543210') > 0 then
    return tandem.err('validation', 'Слишком простой код: не берите цифры подряд или одну и ту же цифру');
  end if;
  -- Занятость - последней, как у кода точки (store_point_save): вход на экран точки сначала сверяет код собственника
  -- и водителя, и совпадение открыло бы чужую роль.
  if exists (select 1 from tandem.settings where key in ('owner_pin', 'driver_pin', 'training_owner_pin') and key <> v_key and value = v_code)
     or exists (select 1 from tandem.points where pin = v_code) then
    return tandem.err('validation', 'Этот код уже занят - придумайте другой');
  end if;
  insert into tandem.settings (key, value) values (v_key, v_code) on conflict (key) do update set value = excluded.value;
  return jsonb_build_object('ok', true);
end $function$
;

CREATE OR REPLACE FUNCTION tandem.staff_codes()
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO 'tandem', 'public'
AS $function$
  select jsonb_object_agg(k.kind, jsonb_build_object('short', coalesce(length(s.value), 0) < 6))
    from (values ('owner', 'owner_pin'), ('driver', 'driver_pin')) k(kind, key)
    left join tandem.settings s on s.key = k.key
$function$
;

CREATE OR REPLACE FUNCTION tandem.stock_qty_at(p_store uuid, p_item text, p_date date)
 RETURNS numeric
 LANGUAGE sql
 STABLE
AS $function$
  select coalesce(sum(m.qty), 0) from tandem.stock_moves m
   where m.store_id = p_store and m.item_code = p_item and m.move_date <= p_date
$function$
;

CREATE OR REPLACE FUNCTION tandem.store_avg(p_store uuid, p_item text)
 RETURNS numeric
 LANGUAGE sql
 STABLE
AS $function$
  -- Цена расхода: средняя склада; нет её — учётная цена позиции; нет и её — себестоимость по действующей
  -- сегодня техкарте, если она посчитана целиком (полуфабрикаты и блюда без остатка на складе: у них почти
  -- никогда нет учётной цены, и расход шёл по нулю — 0041, ревью п. 10); иначе 0.
  select coalesce((select avg_cost from tandem.stock_balances where store_id = p_store and item_code = p_item and avg_cost > 0),
                  (select cost_price from tandem.items where code = p_item and cost_price > 0),
                  (select c.cost from tandem.item_cost(p_item, tandem.local_now()::date) c where c.cost > 0),
                  0)
$function$
;

CREATE OR REPLACE FUNCTION tandem.store_ready_mark(p_store uuid, p_item text, p_from date, p_to date)
 RETURNS integer
 LANGUAGE plpgsql
 SET search_path TO 'tandem', 'public'
AS $function$
declare v_n int;
begin
  perform 1 from tandem.daily_reports r
    where r.id in (select d.source_id::bigint from tandem.documents d
                    where d.doc_type = 'sale' and d.status = 'posted' and d.source_kind = 'daily_report'
                      and d.store_from = p_store and d.doc_date >= p_from and (p_to is null or d.doc_date < p_to)
                      and exists (select 1 from tandem.document_lines l
                                   where l.document_id = d.id and l.line_kind = 'item' and (l.item_code = p_item or tandem.chart_reaches(l.item_code, p_item, d.doc_date)) /* 0070 */))
    order by r.id for update of r;
  update tandem.documents d set sync_note = 'Пересчёт: изменилось, что склад получает готовым'
   where d.doc_type = 'sale' and d.status = 'posted' and d.source_kind = 'daily_report'
     and d.store_from = p_store and d.doc_date >= p_from and (p_to is null or d.doc_date < p_to)
     and exists (select 1 from tandem.document_lines l
                  where l.document_id = d.id and l.line_kind = 'item' and (l.item_code = p_item or tandem.chart_reaches(l.item_code, p_item, d.doc_date)) /* 0070 */);
  get diagnostics v_n = row_count;
  return v_n;
end $function$
;

CREATE OR REPLACE FUNCTION tandem.store_ready_orders_recalc(p_store uuid, p_item text, p_except uuid)
 RETURNS integer
 LANGUAGE sql
 SET search_path TO 'tandem', 'public'
AS $function$
  select tandem.store_ready_recalc(p_store, p_item, p_except)
$function$
;

CREATE OR REPLACE FUNCTION tandem.store_ready_recalc(p_store uuid, p_item text, p_except uuid)
 RETURNS integer
 LANGUAGE plpgsql
 SET search_path TO 'tandem', 'public'
AS $function$
declare v_old date; v_src text; v_new date; v_nsrc text; v_point boolean; v_kind boolean;
begin
  select date_from, source into v_old, v_src from tandem.store_ready where store_id = p_store and item_code = p_item for update;
  if v_old is null or v_src not in ('orders', 'auto') then return 0; end if;
  v_point := exists (select 1 from tandem.points p where p.default_store_id = p_store and p.active);
  v_kind  := exists (select 1 from tandem.items i where i.code = p_item and i.item_type in ('dish', 'prepared'));
  select x.doc_date, case when x.source_kind = 'orders' then 'orders' else 'auto' end into v_new, v_nsrc
    from tandem.documents x join tandem.document_lines l on l.document_id = x.id and l.line_kind = 'item'
   where x.status = 'posted' and x.id is distinct from p_except and l.item_code = p_item
     and x.doc_type in ('transfer', 'production')
     and ((x.doc_type = 'transfer' and x.store_to = p_store and (x.source_kind = 'orders' or v_kind)) /* 0070 */
          or (x.doc_type = 'production' and x.store_from = p_store))
     and tandem.active_chart(p_item, x.doc_date) is not null
   order by x.doc_date, (x.source_kind is not distinct from 'orders') desc, x.number
   limit 1;
  if v_new is null then
    delete from tandem.store_ready where store_id = p_store and item_code = p_item;
    return tandem.store_ready_mark(p_store, p_item, v_old, null);
  end if;
  -- Отмена не делает позицию готовой раньше прежнего: более ранний документ, который строку не ставил
  -- (проведён до сборки 21, или тогда склад не был складом точки, или у позиции ещё не было карты),
  -- не должен задним числом перекраивать продажи.
  if v_new < v_old then v_new := v_old; v_nsrc := v_src; end if;
  if v_new = v_old then
    if v_nsrc is distinct from v_src then
      update tandem.store_ready set source = v_nsrc where store_id = p_store and item_code = p_item;
    end if;
    return 0;
  end if;
  update tandem.store_ready set date_from = v_new, source = v_nsrc where store_id = p_store and item_code = p_item;
  return tandem.store_ready_mark(p_store, p_item, v_old, v_new);
end $function$
;

CREATE OR REPLACE FUNCTION tandem.store_ready_resync_next(p_store uuid, p_user uuid, p_limit integer DEFAULT 5)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'tandem', 'public'
AS $function$
declare r record; v_res jsonb; v_n int := 0; v_ids uuid[]; v_left int;
begin
  select array_agg(x.id order by x.doc_date, x.id) into v_ids from (
    select d.id, d.doc_date from tandem.documents d
     where d.doc_type = 'sale' and d.source_kind = 'daily_report'
       and d.sync_note = 'Пересчёт: изменилось, что склад получает готовым'
       and (p_store is null or d.store_from = p_store)
       and (p_user is null or tandem.user_store_ok(p_user, d.store_from))
     order by d.doc_date, d.id limit greatest(coalesce(p_limit, 5), 0)) x;
  perform 1 from tandem.daily_reports dr
    where dr.id in (select d.source_id::bigint from tandem.documents d where d.id = any(coalesce(v_ids, '{}')))
    order by dr.id for update of dr;
  for r in select d.id, d.source_id from unnest(coalesce(v_ids, '{}')) with ordinality u(id, ord)
             join tandem.documents d on d.id = u.id order by u.ord loop
    begin
      v_res := tandem.sale_sync(r.source_id::bigint);
      if v_res->>'status' = 'posted' then v_n := v_n + 1; end if;
    exception
      when lock_not_available then raise;
      when others then
        perform 1 from tandem.daily_reports where id = r.source_id::bigint for update;
        update tandem.documents set sync_note = 'Сбой пересчёта: ' || sqlerrm where id = r.id;
    end;
  end loop;
  select count(*) into v_left from tandem.documents d
   where d.doc_type = 'sale' and d.source_kind = 'daily_report'
     and d.sync_note = 'Пересчёт: изменилось, что склад получает готовым'
     and (p_store is null or d.store_from = p_store)
     and (p_user is null or tandem.user_store_ok(p_user, d.store_from));
  return jsonb_build_object('resynced', v_n, 'remaining', v_left);
end $function$
;

CREATE OR REPLACE FUNCTION tandem.store_ready_set(p_store uuid, p_item text, p_date date, p_source text)
 RETURNS integer
 LANGUAGE plpgsql
 SET search_path TO 'tandem', 'public'
AS $function$
declare v_old date; v_src text; v_new date;
begin
  select date_from, source into v_old, v_src from tandem.store_ready where store_id = p_store and item_code = p_item for update;
  if p_source in ('orders', 'auto') then
    if v_src is not null and v_src not in ('orders', 'auto') then return 0; end if;
    if v_old is not null and v_old <= p_date then return 0; end if;
    v_new := p_date;
    insert into tandem.store_ready (store_id, item_code, date_from, source) values (p_store, p_item, v_new, p_source)
      on conflict (store_id, item_code) do update set date_from = excluded.date_from, source = excluded.source;
  else
    v_new := p_date;
    insert into tandem.store_ready (store_id, item_code, date_from, source) values (p_store, p_item, v_new, p_source)
      on conflict (store_id, item_code) do update set date_from = excluded.date_from,
         source = case when excluded.source = 'manual' then 'manual' else tandem.store_ready.source end;
  end if;
  if v_old is not distinct from v_new then return 0; end if;
  return tandem.store_ready_mark(p_store, p_item, least(coalesce(v_old, v_new), v_new),
                                 case when v_old is not null then greatest(v_old, v_new) end);
end $function$
;

CREATE OR REPLACE FUNCTION tandem.to_date(p text)
 RETURNS date
 LANGUAGE plpgsql
 IMMUTABLE
AS $function$
begin
  if p is null or p !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' then return null; end if;
  return p::date;
exception when others then
  return null;
end $function$
;

CREATE OR REPLACE FUNCTION tandem.to_num(p text)
 RETURNS numeric
 LANGUAGE plpgsql
 IMMUTABLE
AS $function$
declare
  v text := tandem.num_clean(p);
begin
  if v = '' or not tandem.num_ok(p) then return null; end if;
  return v::numeric;
end $function$
;

CREATE OR REPLACE FUNCTION tandem.training_cost_restore(p_items text[])
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'tandem', 'public'
AS $function$
declare r record; v_a record; v_b jsonb; v_price numeric; v_date date; v_src text; v_out jsonb := '[]'::jsonb;
begin
  for r in
    select i.code, i.name, i.cost_price, i.cost_date
      from tandem.items i
     where i.cost_source = 'document'
       and (p_items is null or i.code = any(p_items))
       and exists (select 1 from tandem.documents d
                     join tandem.stores s on s.id = d.store_to and s.training
                     join tandem.document_lines l on l.document_id = d.id and l.line_kind = 'item'
                    where d.doc_type = 'invoice_in' and d.status = 'posted'
                      and l.item_code = i.code and d.doc_date = i.cost_date and l.price = i.cost_price)
       and not exists (select 1 from tandem.documents d
                         join tandem.stores s on s.id = d.store_to and not s.training
                         join tandem.document_lines l on l.document_id = d.id and l.line_kind = 'item'
                        where d.doc_type = 'invoice_in' and d.status = 'posted'
                          and l.item_code = i.code and d.doc_date = i.cost_date and l.price = i.cost_price)
     order by i.code
       for update of i
  loop
    -- select into без строк обнуляет переменную: прошлый виток цикла сюда не протекает
    select l.price, d.doc_date into v_a
      from tandem.documents d
      join tandem.stores s on s.id = d.store_to and not s.training
      join tandem.document_lines l on l.document_id = d.id and l.line_kind = 'item'
     where d.doc_type = 'invoice_in' and d.status = 'posted' and l.item_code = r.code and l.price > 0
     order by d.doc_date desc, d.posted_at desc limit 1;
    select l.prev_cost into v_b
      from tandem.documents d
      join tandem.stores s on s.id = d.store_to and s.training
      join tandem.document_lines l on l.document_id = d.id and l.line_kind = 'item'
     where d.doc_type = 'invoice_in' and d.status = 'posted' and l.item_code = r.code and l.prev_cost is not null
     order by d.posted_at, d.number limit 1;
    if v_b is not null and v_b->>'cost_source' is distinct from 'document'
       and (v_a.doc_date is null or coalesce((v_b->>'cost_date')::date, '-infinity'::date) > v_a.doc_date) then
      v_price := (v_b->>'cost_price')::numeric; v_date := (v_b->>'cost_date')::date; v_src := v_b->>'cost_source';
    elsif v_a.doc_date is not null then
      v_price := v_a.price; v_date := v_a.doc_date; v_src := 'document';
    else
      v_price := null; v_date := null; v_src := null;
    end if;
    update tandem.items set cost_price = v_price, cost_date = v_date, cost_source = v_src where code = r.code;
    v_out := v_out || jsonb_build_object('code', r.code, 'name', r.name, 'was', r.cost_price, 'now', v_price);
  end loop;
  return v_out;
end $function$
;

CREATE OR REPLACE FUNCTION tandem.training_creds()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SET search_path TO 'tandem', 'public'
AS $function$
declare v_c jsonb; v_out jsonb := '{}'::jsonb; k text;
begin
  begin
    v_c := (select value::jsonb from tandem.settings where key = 'training_creds');
  exception when others then v_c := null;
  end;
  foreach k in array array['sklad', 'buh', 'tech', 'owner'] loop
    v_out := v_out || jsonb_build_object(k, (
      select jsonb_build_object('login', u.login, 'pin', v_c->k->>'pin', 'name', u.name, 'role', u.role)
        from tandem.users u
       where u.login = v_c->k->>'login' and u.training and u.active and coalesce(v_c->k->>'pin', '') <> ''));
  end loop;
  return v_out || jsonb_build_object(
    'kassa', (select jsonb_build_object('point', p.id, 'point_name', p.name, 'pin', p.pin)
                from tandem.points p where p.id = 'ucheb_kassa' and p.training and p.active),
    'point', (select jsonb_build_object('point', p.id, 'point_name', p.name, 'pin', p.pin)
                from tandem.points p where p.id = 'ucheb' and p.training and p.active),
    'owner_code', (select value from tandem.settings where key = 'training_owner_pin'));
end $function$
;

CREATE OR REPLACE FUNCTION tandem.training_guard(p_action text, p_need text, payload jsonb, p_user tandem.users)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SET search_path TO 'tandem', 'public'
AS $function$
declare
  v_stores constant text := 'Учебная учётная запись работает только с учебными складами';
  v_shared constant text := 'Учебная учётная запись: это действие меняет общие справочники — в обучении его только показывают';
  v_from  uuid;
  v_to    uuid;
  v_have  boolean;   -- документ нашёлся
  v_type  text;
  v_key   text;
  v_store uuid;
  v_code  text;
begin
  -- 0068: заявки WhatsApp и заказы клиентов - настоящие имена, телефоны и адреса: учебной учётке не открываются
  -- даже на чтение (раздел leads, раздел clients: меню заказов, заказы, их настройки).
  if p_action like 'opt\_%' then   /* 0083 */
    return tandem.err('forbidden', 'Учебная учётная запись не открывает опт: там настоящие магазины, долги и деньги');
  end if;
  if p_action like 'lead%' or p_action like 'corder%' or p_action like 'cmenu%' or p_action = 'client_settings_save' then
    return tandem.err('forbidden', 'Учебная учётная запись не открывает заявки и заказы клиентов: там настоящие имена и телефоны');
  end if;
  if p_need = 'view' then return null; end if;

  -- документы склада: все склады документа учебные — и присланные (как их запишет doc_save), и у
  -- существующего документа (по id или по ключу формы client_key) — прежние
  if p_action = 'doc_save' then
    v_type := payload->>'doc_type';
    if not tandem.training_stores_ok(array[
         case when v_type is distinct from 'invoice_in' then nullif(payload->>'store_from', '')::uuid end,
         case when v_type is null or v_type not in ('writeoff', 'production', 'inventory') then nullif(payload->>'store_to', '')::uuid end]) then
      return tandem.err('forbidden', v_stores); end if;
    v_key := nullif(btrim(coalesce(payload->>'client_key', '')), '');
    if nullif(payload->>'id', '') is not null then
      select store_from, store_to, true into v_from, v_to, v_have from tandem.documents where id = (payload->>'id')::uuid;
    elsif v_key is not null then
      select store_from, store_to, true into v_from, v_to, v_have from tandem.documents where client_key = v_key;
    end if;
    if coalesce(v_have, false) and not tandem.training_stores_ok(array[v_from, v_to]) then
      return tandem.err('forbidden', v_stores); end if;
    return null;
  end if;
  if p_action in ('doc_post', 'doc_unpost', 'doc_delete', 'doc_set_opening') then
    select store_from, store_to, true into v_from, v_to, v_have from tandem.documents where id = nullif(payload->>'id', '')::uuid;
    if coalesce(v_have, false) and not tandem.training_stores_ok(array[v_from, v_to]) then
      return tandem.err('forbidden', v_stores); end if;
    return null;   -- нет документа — ответит раздел
  end if;

  -- «готовым со склада»: только учебный склад
  if p_action in ('stock_ready_save', 'stock_ready_delete') then
    if not tandem.training_stores_ok(array[nullif(payload->>'store_id', '')::uuid]) then
      return tandem.err('forbidden', v_stores); end if;
    return null;
  end if;
  -- Дозапуск пересчёта продаж после правки «готовым» (фронт зовёт его без склада): только если все склады,
  -- до которых он дотянется, учебные — названный склад или все закреплённые за учёткой.
  if p_action = 'stock_ready_resync' then
    v_store := nullif(payload->>'store_id', '')::uuid;
    if v_store is not null then
      if tandem.training_stores_ok(array[v_store]) then return null; end if;
    elsif exists (select 1 from tandem.user_stores where user_id = p_user.id)
          and not exists (select 1 from tandem.user_stores us join tandem.stores s on s.id = us.store_id
                           where us.user_id = p_user.id and not s.training) then
      return null;
    end if;
    return tandem.err('forbidden', v_stores);
  end if;

  -- выпуск по плану и документы по заявкам: склад кухни заявок учебный (см. training_orders_ok)
  if p_action in ('stock_orders_fact_save', 'stock_orders_docs_save') then
    if tandem.training_orders_ok(nullif(payload->>'for_date', '')::date,
         case when p_action = 'stock_orders_docs_save' then nullif(payload->>'store_id', '')::uuid end) then
      return null; end if;
    return tandem.err('forbidden', v_stores);
  end if;

  -- номенклатура: новая позиция — можно (tandem_office пометит её учебной), правка — только учебной
  if p_action = 'item_save' then
    v_code := nullif(payload->>'code', '');
    if v_code is null or not exists (select 1 from tandem.items where code = v_code and not training) then
      return null; end if;
    return tandem.err('forbidden', v_shared);
  end if;
  -- техкарты — только у учебной позиции
  if p_action in ('chart_save', 'chart_new_version') then
    if not exists (select 1 from tandem.items where code = payload->>'code' and not training) then
      return null; end if;
    return tandem.err('forbidden', v_shared);
  end if;
  if p_action = 'chart_delete' then
    select c.item_code into v_code from tandem.charts c where c.id = nullif(payload->>'id', '')::uuid;
    if v_code is null or not exists (select 1 from tandem.items where code = v_code and not training) then
      return null; end if;
    return tandem.err('forbidden', v_shared);
  end if;

  -- Всё остальное пишущее: group_save, item_prices_save, item_prices_import, counteragent_save, store_save,
  -- store_point_save, user_save, user_reset_pin, doc_sales_sync, stock_rebuild, stock_orders_settings_save,
  -- stock_1c_catalog_save, stock_1c_link_save и любое новое действие правки.
  return tandem.err('forbidden', v_shared);
end $function$
;

CREATE OR REPLACE FUNCTION tandem.training_info(p_code text, p_ip text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'tandem', 'public', 'extensions'
AS $function$
declare v_hash text; v_code text := btrim(coalesce(p_code, ''));
begin
  if tandem.pin_ip_blocked(p_ip) then
    return jsonb_build_object('ok', false, 'error', 'Слишком много неверных кодов с этого адреса. Подождите 10 минут', 'code', 'throttled');
  end if;
  if (select count(*) from tandem.pin_failures where key = 'training' and at > now() - interval '5 minutes') >= 10 then
    return jsonb_build_object('ok', false, 'error', 'Слишком много попыток ввести код обучения. Подождите 5 минут', 'code', 'throttled');
  end if;
  select value into v_hash from tandem.settings where key = 'training_code_hash';
  if v_hash is null then
    return jsonb_build_object('ok', false, 'error', 'Обучение не настроено — попросите администратора');
  end if;
  if v_code = '' then
    return jsonb_build_object('ok', false, 'error', 'Код обучения не подошёл');
  end if;
  if encode(digest(v_code, 'sha256'), 'hex') is distinct from v_hash then
    insert into tandem.pin_failures (key, ip) values ('training', p_ip);
    delete from tandem.pin_failures where at < now() - interval '1 day';
    return jsonb_build_object('ok', false, 'error', 'Код обучения не подошёл');
  end if;
  return jsonb_build_object('ok', true, 'creds', tandem.training_creds());
end $function$
;

CREATE OR REPLACE FUNCTION tandem.training_office(action text, payload jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'tandem', 'public', 'extensions'
AS $function$
declare
  v_user    tandem.users;
  v_code    text := btrim(coalesce(payload->>'code', ''));
  v_kitchen uuid; v_spoint uuid; v_skassa uuid; v_all uuid[];
  v_miss    text[] := '{}';
  v_bad     text;
  v_creds   jsonb := '{}'::jsonb;
  a         record;
  v_id      uuid;
  v_pin     text;
begin
  v_user := tandem.office_session(coalesce(payload->>'token', ''));
  if v_user.id is null then return tandem.err('unauthorized', 'Войдите заново'); end if;
  if v_user.must_change_pin then return tandem.err('forbidden', 'Сначала смените временный PIN'); end if;
  if v_user.role <> 'admin' or v_user.training then
    return tandem.err('forbidden', 'Учебные учётные записи настраивает администратор'); end if;

  if action = 'training_get' then
    if not exists (select 1 from tandem.settings where key = 'training_code_hash') then
      return jsonb_build_object('ok', true, 'configured', false); end if;
    return jsonb_build_object('ok', true, 'configured', true, 'creds', tandem.training_creds());
  end if;
  if action is distinct from 'training_setup' then
    return tandem.err('unknown_action', 'Неизвестное действие: ' || coalesce(action, '')); end if;

  -- код обучения: обязателен при первой настройке, потом — только чтобы сменить
  if v_code = '' and not exists (select 1 from tandem.settings where key = 'training_code_hash') then
    return tandem.err('validation', 'Задайте код обучения: от 6 до 32 символов'); end if;
  if v_code <> '' and length(v_code) not between 6 and 32 then
    return tandem.err('validation', 'Код обучения — от 6 до 32 символов'); end if;

  -- учебные склады — по признаку и названию; включённый важнее выключенного
  select id into v_kitchen from tandem.stores
   where training and lower(btrim(name)) = lower('Учебный склад кухни') order by active desc, id limit 1;
  select id into v_spoint from tandem.stores
   where training and lower(btrim(name)) = lower('Учебный склад точки') order by active desc, id limit 1;
  select id into v_skassa from tandem.stores
   where training and lower(btrim(name)) = lower('Учебный склад кассы') order by active desc, id limit 1;
  if v_kitchen is null then v_miss := v_miss || 'Учебный склад кухни'::text; end if;
  if v_spoint is null then v_miss := v_miss || 'Учебный склад точки'::text; end if;
  if v_skassa is null then v_miss := v_miss || 'Учебный склад кассы'::text; end if;
  if cardinality(v_miss) > 0 then
    return tandem.err('validation', 'Нет учебного склада «' || array_to_string(v_miss, '», «')
      || '». Заведите его в разделе «Склады» с отметкой «Учебный склад» и повторите'); end if;
  v_all := array(select id from tandem.stores where training order by name, id);

  -- логин, занятый обычной учётной записью, учебным не становится
  select string_agg(login, ', ' order by login) into v_bad from tandem.users
   where login in ('uch.sklad', 'uch.buh', 'uch.tech', 'uch.owner') and not training;
  if v_bad is not null then
    return tandem.err('validation', 'Логин занят обычной учётной записью: ' || v_bad || ' — переименуйте её и повторите'); end if;

  for a in select * from (values (1, 'sklad', 'uch.sklad', 'Учебный кладовщик', 'storekeeper'),
                                 (2, 'buh',   'uch.buh',   'Учебный бухгалтер', 'accountant'),
                                 (3, 'tech',  'uch.tech',  'Учебный технолог',  'technologist'),
                                 (4, 'owner', 'uch.owner', 'Учебный собственник', 'owner')) x(ord, k, login, name, role)
            order by ord loop
    v_pin := tandem.training_pin6();
    -- новый PIN закрывает прежние сессии учётки (триггер users_pin_sessions), смена роли — тоже
    insert into tandem.users (login, name, role, pin_hash, must_change_pin, active, training)
      values (a.login, a.name, a.role, crypt(v_pin, gen_salt('bf')), false, true, true)
      on conflict (login) do update set name = excluded.name, role = excluded.role, pin_hash = excluded.pin_hash,
        must_change_pin = false, active = true, training = true, failed_attempts = 0, locked_until = null
      returning id into v_id;
    delete from tandem.user_stores where user_id = v_id;
    insert into tandem.user_stores (user_id, store_id)
      select v_id, s from unnest(case a.k when 'sklad' then array[v_kitchen, v_spoint]
                                          when 'tech'  then array[v_kitchen] else v_all end) s
      on conflict do nothing;
    v_creds := v_creds || jsonb_build_object(a.k, jsonb_build_object('login', a.login, 'pin', v_pin, 'name', a.name));
  end loop;
  insert into tandem.settings (key, value) values ('training_creds', v_creds::text)
    on conflict (key) do update set value = excluded.value;
  if v_code <> '' then
    insert into tandem.settings (key, value) values ('training_code_hash', encode(digest(v_code, 'sha256'), 'hex'))
      on conflict (key) do update set value = excluded.value;
  end if;
  -- Учебный код сводки: создаётся один раз; новый — только если совпал с кодом собственника, водителя или точки
  -- (вход по коду сверяет их раньше точки, совпадение открыло бы чужую роль).
  select value into v_pin from tandem.settings where key = 'training_owner_pin';
  if v_pin is null or v_pin !~ '^[0-9]{6}$'
     or v_pin in (select value from tandem.settings where key in ('owner_pin', 'driver_pin'))
     or exists (select 1 from tandem.points where pin = v_pin) then
    loop
      v_pin := tandem.training_pin6();
      exit when v_pin not in (select value from tandem.settings where key in ('owner_pin', 'driver_pin'))
            and not exists (select 1 from tandem.points where pin = v_pin);
    end loop;
    insert into tandem.settings (key, value) values ('training_owner_pin', v_pin)
      on conflict (key) do update set value = excluded.value;
  end if;
  return jsonb_build_object('ok', true, 'configured', true, 'creds', tandem.training_creds());
end $function$
;

CREATE OR REPLACE FUNCTION tandem.training_orders_ok(p_date date, p_store uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO 'tandem', 'public'
AS $function$
  select coalesce((select s.training from tandem.stores s
                    where s.id::text = coalesce(p_store::text, (select value from tandem.settings where key = 'training_orders_store_id'))), false)
     and not exists (select 1 from tandem.orders o
                       join tandem.points p on p.id = o.point_id
                       left join tandem.stores st on st.id = p.default_store_id
                      where o.for_date = p_date and (not p.training or not coalesce(st.training, true)))
$function$
;

CREATE OR REPLACE FUNCTION tandem.training_pin6()
 RETURNS text
 LANGUAGE sql
 SET search_path TO 'tandem', 'public', 'extensions'
AS $function$
  select lpad((('x' || encode(gen_random_bytes(4), 'hex'))::bit(32)::bigint % 1000000)::text, 6, '0')
$function$
;

CREATE OR REPLACE FUNCTION tandem.training_stores_ok(p_stores uuid[])
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO 'tandem', 'public'
AS $function$
  select not exists (select 1 from unnest(coalesce(p_stores, '{}'::uuid[])) x(id)
                      where x.id is not null
                        and not exists (select 1 from tandem.stores s where s.id = x.id and s.training))
$function$
;

CREATE OR REPLACE FUNCTION tandem.user_doc_ok(p_user uuid, p_from uuid, p_to uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO 'tandem', 'public'
AS $function$
  select not exists (select 1 from tandem.user_stores where user_id = p_user)
      or exists (select 1 from tandem.user_stores where user_id = p_user and store_id in (p_from, p_to))
$function$
;

CREATE OR REPLACE FUNCTION tandem.user_store_ids(p_user uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO 'tandem', 'public'
AS $function$
  select coalesce(jsonb_agg(store_id order by store_id), '[]'::jsonb)
  from tandem.user_stores where user_id = p_user
$function$
;

CREATE OR REPLACE FUNCTION tandem.user_store_ok(p_user uuid, p_store uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO 'tandem', 'public'
AS $function$
  select p_store is null
      or not exists (select 1 from tandem.user_stores where user_id = p_user)
      or exists (select 1 from tandem.user_stores where user_id = p_user and store_id = p_store)
$function$
;

CREATE OR REPLACE FUNCTION tandem.users_pin_sessions()
 RETURNS trigger
 LANGUAGE plpgsql
AS $function$
begin
  if new.pin_hash is distinct from old.pin_hash then
    delete from tandem.sessions
     where user_id = new.id and token <> coalesce(current_setting('tandem.token', true), '');
  end if;
  return new;
end $function$
;

CREATE OR REPLACE FUNCTION tandem.users_role_sessions()
 RETURNS trigger
 LANGUAGE plpgsql
AS $function$
begin
  if new.role is distinct from old.role then
    delete from tandem.sessions where user_id = new.id;
  end if;
  return new;
end $function$
;

CREATE OR REPLACE FUNCTION tandem.zapas_apply(p jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'tandem', 'public'
AS $function$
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
end $function$
;

CREATE OR REPLACE FUNCTION tandem.zapas_chk(c tandem.checks)
 RETURNS text
 LANGUAGE sql
 STABLE
 SET search_path TO 'tandem', 'public'
AS $function$
  select concat_ws(', ', case when c.status = 'void' then 'отменён' else 'действует' end, trim_scale(c.total) || ' ₸',
           case c.pay_kind when 'cash' then 'наличные' when 'kaspi_qr' then 'Kaspi' when 'card' then 'Народный' when 'transfer' then 'перевод' else c.pay_kind end,
           case when c.fiscal_status = 'ok' then 'в налоговой ' || coalesce(c.fiscal_number, '')
                when c.fiscal_status is not null then 'в налоговой: ' || c.fiscal_status end,
           case when c.fiscal_return_status = 'ok' then 'возврат пробит' when c.fiscal_return_status is not null then 'возврат: ' || c.fiscal_return_status end)
$function$
;

CREATE OR REPLACE FUNCTION tandem.zapas_import(p jsonb, p_apply boolean DEFAULT false)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'tandem', 'public'
AS $function$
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
end $function$
;

CREATE OR REPLACE FUNCTION tandem.zapas_inc(n jsonb, k text)
 RETURNS jsonb
 LANGUAGE sql
 IMMUTABLE
AS $function$ select n || jsonb_build_object(k, coalesce((n->>k)::int, 0) + 1) $function$
;

CREATE OR REPLACE FUNCTION tandem.zapas_post(x jsonb, p_sys tandem.users)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'tandem', 'public'
AS $function$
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
end $function$
;

CREATE OR REPLACE FUNCTION tandem.zapas_text(r jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SET search_path TO 'tandem', 'public'
AS $function$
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
end $function$
;


-- ---------------------------------------------------------------- представления
create or replace view tandem.v_daily as
 SELECT r.id,
    r.report_date,
    r.point_id,
    p.name AS point_name,
    p.mode,
    r.shift_by,
    r.cash,
    r.kaspi_qr,
    r.transfer,
    r.cash + r.kaspi_qr + r.transfer + r.card AS revenue_total,
    r.qr_statement,
    r.tr_statement,
        CASE
            WHEN r.qr_statement IS NULL THEN NULL::numeric
            ELSE r.kaspi_qr + r.transfer - r.qr_statement
        END AS diff_qr,
        CASE
            WHEN r.tr_statement IS NULL THEN NULL::numeric
            ELSE r.card - r.tr_statement
        END AS diff_transfer,
    r.cash_open,
    r.cash_handed,
    COALESCE(( SELECT sum(e.amount) AS sum
           FROM tandem.cash_expenses e
          WHERE e.report_id = r.id), 0::numeric) AS podotchet,
    r.cash_open + r.cash - r.cash_handed - COALESCE(( SELECT sum(e.amount) AS sum
           FROM tandem.cash_expenses e
          WHERE e.report_id = r.id), 0::numeric) AS cash_expected,
    r.cash_counted,
        CASE
            WHEN r.cash_counted IS NULL THEN NULL::numeric
            ELSE r.cash_open + r.cash - r.cash_handed - COALESCE(( SELECT sum(e.amount) AS sum
               FROM tandem.cash_expenses e
              WHERE e.report_id = r.id), 0::numeric) - r.cash_counted
        END AS diff_cash,
    COALESCE(( SELECT count(*) AS count
           FROM tandem.cash_expenses e
          WHERE e.report_id = r.id AND (e.receipt_no IS NULL OR btrim(e.receipt_no) = ''::text)), 0::bigint) AS expenses_no_receipt,
    COALESCE(( SELECT sum((t.issued - t.returned) * COALESCE(t.price, 0::numeric)) AS sum
           FROM tandem.takeout_lines t
          WHERE t.report_id = r.id), 0::numeric) AS takeout_amount,
    COALESCE(( SELECT sum(s.qty * COALESCE(s.price, 0::numeric)) AS sum
           FROM tandem.sale_lines s
          WHERE s.report_id = r.id), 0::numeric) AS sales_amount,
    r.comment,
    r.created_at,
    r.card,
    r.closed_at,
    ( SELECT count(*) AS count
           FROM tandem.checks c
          WHERE c.point_id = r.point_id AND c.check_date = r.report_date AND c.status = 'active'::text) AS checks_count,
    ( SELECT count(*)::integer AS count
           FROM tandem.checks c
          WHERE c.point_id = r.point_id AND c.check_date = r.report_date AND c.status = 'void'::text) AS void_count,
    ( SELECT COALESCE(sum(COALESCE(c.first_total, c.total)), 0::numeric) AS "coalesce"
           FROM tandem.checks c
          WHERE c.point_id = r.point_id AND c.check_date = r.report_date AND c.status = 'void'::text) AS void_sum,
    ( SELECT count(*)::integer AS count
           FROM tandem.checks c
          WHERE c.point_id = r.point_id AND c.check_date = r.report_date AND c.status = 'active'::text AND c.edited) AS edited_count,
    ( SELECT COALESCE(sum(COALESCE(c.first_total, c.total) - c.total), 0::numeric) AS "coalesce"
           FROM tandem.checks c
          WHERE c.point_id = r.point_id AND c.check_date = r.report_date AND c.status = 'active'::text AND c.edited) AS edited_diff
   FROM tandem.daily_reports r
     JOIN tandem.points p ON p.id = r.point_id;


-- ---------------------------------------------------------------- триггеры
CREATE TRIGGER settings_code_guard BEFORE INSERT OR UPDATE ON tandem.settings FOR EACH ROW WHEN ((new.key = ANY (ARRAY['owner_pin'::text, 'driver_pin'::text]))) EXECUTE FUNCTION tandem.settings_code_guard();
CREATE TRIGGER users_pin_sessions AFTER UPDATE OF pin_hash ON tandem.users FOR EACH ROW EXECUTE FUNCTION tandem.users_pin_sessions();
CREATE TRIGGER users_role_sessions AFTER UPDATE OF role ON tandem.users FOR EACH ROW EXECUTE FUNCTION tandem.users_role_sessions();

-- ---------------------------------------------------------------- RLS: запрет всего, доступ только через функции
alter table tandem.assets enable row level security;
alter table tandem.cash_expenses enable row level security;
alter table tandem.catalog_1c enable row level security;
alter table tandem.chart_lines enable row level security;
alter table tandem.charts enable row level security;
alter table tandem.check_lines enable row level security;
alter table tandem.checks enable row level security;
alter table tandem.client_order_events enable row level security;
alter table tandem.client_order_lines enable row level security;
alter table tandem.client_order_moves enable row level security;
alter table tandem.client_orders enable row level security;
alter table tandem.counteragents enable row level security;
alter table tandem.daily_reports enable row level security;
alter table tandem.doc_counters enable row level security;
alter table tandem.document_lines enable row level security;
alter table tandem.documents enable row level security;
alter table tandem.feedback enable row level security;
alter table tandem.fiscal_money enable row level security;
alter table tandem.item_aliases enable row level security;
alter table tandem.item_groups enable row level security;
alter table tandem.item_prices enable row level security;
alter table tandem.item_rank enable row level security;
alter table tandem.items enable row level security;
alter table tandem.opt_buyers enable row level security;
alter table tandem.opt_cash enable row level security;
alter table tandem.opt_order_lines enable row level security;
alter table tandem.opt_orders enable row level security;
alter table tandem.opt_prices enable row level security;
alter table tandem.order_lines enable row level security;
alter table tandem.order_menu enable row level security;
alter table tandem.order_plan enable row level security;
alter table tandem.orders enable row level security;
alter table tandem.pin_failures enable row level security;
alter table tandem.points enable row level security;
alter table tandem.realization_clients enable row level security;
alter table tandem.realization_ledger enable row level security;
alter table tandem.role_permissions enable row level security;
alter table tandem.sale_lines enable row level security;
alter table tandem.sessions enable row level security;
alter table tandem.settings enable row level security;
alter table tandem.stock_balances enable row level security;
alter table tandem.stock_moves enable row level security;
alter table tandem.store_ready enable row level security;
alter table tandem.stores enable row level security;
alter table tandem.takeout_lines enable row level security;
alter table tandem.units enable row level security;
alter table tandem.user_stores enable row level security;
alter table tandem.users enable row level security;
alter table tandem.wa_leads enable row level security;
