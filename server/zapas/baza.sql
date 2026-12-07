-- Возврат с запасного сервера (server/README.md, «Возврат на рабочий сервер»), шаг 0: снимок копии, из которой поднят запасной.
-- razvernut.sh запускает его сразу после восстановления копии, до того как запасной откроют точкам. При возврате выгрузка
-- (vygruzka.sql) сравнивает с ним запасной, а перенос (tandem.zapas_import) - рабочий: кто менял запись после копии, видно
-- без часов. Ставит и метку начала работы запасного (zapas_start) - её показывает отчёт.
--   psql -v copy='ДД.ММ.ГГГГ ЧЧ:ММ' -f baza.sql        (copy - когда снята копия, файл snyato)
\set ON_ERROR_STOP on
\if :{?copy}
\else
  \set copy ''
\endif
set client_min_messages = warning;
begin;
drop schema if exists zapas cascade;
create schema zapas;

-- Переносимые записи: ключ и отметки изменения
create table zapas.checks as select uid, greatest(updated_at, fiscal_at, fiscal_return_at, fiscal_return_try_at) as v from tandem.checks;
create table zapas.reports as select point_id, report_date, saved_at, closed_at, fiscal_z_at from tandem.daily_reports;
create table zapas.orders as select point_id, for_date, updated_at as v from tandem.orders;
create table zapas.documents as select id, updated_at as v, status, number, doc_date from tandem.documents where source_kind is distinct from 'daily_report';
create table zapas.money as select ext, ok from tandem.fiscal_money;
create table zapas.realization as select uid, cancelled_at from tandem.realization_ledger where uid is not null;
create table zapas.feedback as select created_at, md5(message) as m, done_at from tandem.feedback;

-- Не переносится, но надо знать, что меняли на запасном: отпечаток каждой строки справочников и настроек
create view zapas.rows_now as
  select 'Номенклатура'::text as t, x.code as k, md5(row(x.code, x.name, x.sale_name, x.category, x.unit, x.price, x.active, x.for_sale, x.group_id,
         x.unit_id, x.item_type, x.ntin, x.gtin, x.pack_factor, x.pack_unit, x.pack_price, x.point_hint, x.off_reason)::text) as h,
         coalesce(x.sale_name, x.name) as lbl from tandem.items x
  union all select 'Цены точек', x.point_id || '|' || x.item_code, md5(x::text), coalesce(p.name, x.point_id) || ': ' || coalesce(i.sale_name, i.name, x.item_code)
    from tandem.item_prices x left join tandem.points p on p.id = x.point_id left join tandem.items i on i.code = x.item_code
  union all select 'Техкарты', x.id::text, md5(x::text), coalesce(i.sale_name, i.name, x.item_code)
    from tandem.charts x left join tandem.items i on i.code = x.item_code
  union all select 'Техкарты', 'L' || x.id::text, md5(x::text), coalesce(i.sale_name, i.name, c.item_code)
    from tandem.chart_lines x left join tandem.charts c on c.id = x.chart_id left join tandem.items i on i.code = c.item_code
  union all select 'Пользователи', x.id::text, md5(row(x.id, x.login, x.name, x.role, x.pin_hash, x.must_change_pin, x.active, x.training)::text), x.login
    from tandem.users x
  union all select 'Пользователи', 'S' || x.user_id || '|' || x.store_id, md5(x::text), u.login
    from tandem.user_stores x left join tandem.users u on u.id = x.user_id
  union all select 'Права ролей', x.role || '|' || x.section || '|' || x.action, md5(x::text), x.role || ': ' || x.section from tandem.role_permissions x
  union all select 'Настройки', x.key, md5(x::text), x.key from tandem.settings x where x.key not in ('zapas_start', 'zapas_copy')
  union all select 'Точки', x.id, md5(x::text), x.name from tandem.points x
  union all select 'Склады', x.id::text, md5(x::text), x.name from tandem.stores x
  union all select 'Контрагенты', x.id::text, md5(x::text), x.name from tandem.counteragents x
  union all select 'Группы', x.id::text, md5(x::text), x.name from tandem.item_groups x
  union all select 'Единицы', x.id, md5(x::text), x.name from tandem.units x
  union all select 'Названия у точек', x.alias, md5(x::text), x.alias from tandem.item_aliases x
  union all select 'Меню заказов', x.item_code, md5(x::text), coalesce(x.title_ru, x.item_code) from tandem.order_menu x
  union all select 'План выпечки', x.for_date || '|' || x.item_code, md5(row(x.for_date, x.item_code, x.fact_qty, x.take_qty)::text),   -- used_qty считает проведение
         to_char(x.for_date, 'DD.MM') || ' ' || coalesce(i.sale_name, i.name, x.item_code)
    from tandem.order_plan x left join tandem.items i on i.code = x.item_code
  union all select 'Готовым со склада', x.store_id || '|' || x.item_code || '|' || x.date_from, md5(x::text), coalesce(i.sale_name, i.name, x.item_code)
    from tandem.store_ready x left join tandem.items i on i.code = x.item_code where x.source is distinct from 'auto'   -- auto ставит проведение
  union all select 'Заказы клиентов', x.uid::text, md5(x::text), '№' || x.no || ' на ' || to_char(x.for_date, 'DD.MM') from tandem.client_orders x
  union all select 'Клиенты реализации', x.id, md5(x::text), x.name from tandem.realization_clients x;
create table zapas.rows as select * from zapas.rows_now;

insert into tandem.settings (key, value) values ('zapas_start', now()::text), ('zapas_copy', :'copy')
  on conflict (key) do update set value = excluded.value;
commit;
