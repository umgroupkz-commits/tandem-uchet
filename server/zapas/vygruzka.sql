-- Возврат с запасного сервера, шаг 1 (server/README.md, «Возврат на рабочий сервер»): всё, что изменили на запасном, - одним
-- JSON для tandem.zapas_import (миграция 0080). Снимается на базе запасного: живой при zapas.ps1 stop (pogasit.sh) или
-- восстановленной из дампа (vygruzit.sh), не на рабочей.
-- Главный путь - снимок копии (schema zapas, baza.sql при подъёме запасного): изменённое на запасном - то, что отличается от
-- снимка; к каждой записи прикладывается её версия в снимке, по ней перенос узнаёт, менял ли запись рабочий. Без часов.
-- Запасной поднят без снимка (старым razvernut.sh) - по времени: изменённое после пуска запасного (t0: -v t0='ГГГГ-ММ-ДД ЧЧ:ММ'
-- по Алматы из zapas-*.txt или метка zapas_start); рабочий «менял», если запись у него новее копии (copy_at, с запасом 10 мин).
-- Переносится: чеки со строками и налоговой частью, внесения и изъятия, отчёты точек, заявки (и удалённые), складские документы
-- (кроме продаж по отчётам - их пересоберёт рабочий), отзывы, реализация. Справочники, цены, техкарты, пользователи, настройки,
-- план выпечки, заказы клиентов - только списком «что меняли» (other). Учебные точки и склады - мимо.
\set ON_ERROR_STOP on
\if :{?t0}
\else
  \set t0 ''
\endif
create temp table zb0 as select :'t0'::text as s;
do $$
declare
  v_s text := (select s from zb0);
  v_t0 timestamptz;
  v_base boolean := to_regclass('zapas.checks') is not null and to_regclass('zapas.rows_now') is not null;
  v_copy timestamptz;
  v_cp   timestamptz;
begin
  if v_s <> '' and v_s !~ '^\d{4}-\d{2}-\d{2} \d{2}:\d{2}$' then
    raise exception 'Время пуска запасного - в виде ГГГГ-ММ-ДД ЧЧ:ММ (как в zapas-*.txt), а не «%»', v_s; end if;
  v_t0 := coalesce(nullif(v_s, '')::timestamp at time zone 'Asia/Almaty', (select value::timestamptz from tandem.settings where key = 'zapas_start'));
  if v_t0 is null and not v_base then
    raise exception 'Неизвестно, когда запасной начал работу: в его базе нет снимка копии и метки zapas_start. Передайте время из zapas-*.txt: --s "ГГГГ-ММ-ДД ЧЧ:ММ"';
  end if;
  -- Граница копии (часы рабочего): метка zapas_copy - когда копию сняли - или последнее, что в копии изменил рабочий, если
  -- оно позже; минус запас. Без снимка изменённое у рабочего позже неё - «рабочий менял». Оценка по данным одна бывает
  -- сильно раньше: самые свежие записи копии запасной потом сам изменил.
  begin
    v_cp := to_timestamp((select value from tandem.settings where key = 'zapas_copy'), 'DD.MM.YYYY HH24:MI')::timestamp at time zone 'Asia/Almaty';
  exception when others then v_cp := null;
  end;
  v_copy := greatest(v_cp,
                     (select max(greatest(updated_at, fiscal_at)) from tandem.checks where greatest(updated_at, fiscal_at) < coalesce(v_t0, now())),
                     (select max(updated_at) from tandem.daily_reports where updated_at < coalesce(v_t0, now())),
                     (select max(updated_at) from tandem.documents where updated_at < coalesce(v_t0, now())),
                     (select max(updated_at) from tandem.orders where updated_at < coalesce(v_t0, now())),
                     (select max(created_at) from tandem.fiscal_money where created_at < coalesce(v_t0, now()))) - interval '10 minutes';
  if v_t0 > now() + interval '1 hour' or v_t0 < v_copy - interval '1 day' then
    raise exception 'Время пуска запасного % не похоже на правду: копия снята около %', v_t0, v_copy; end if;
  create temp table zb as select v_t0 as t0, v_base as has_base, v_copy as copy_at;
  -- снимок копии - во временные таблицы; без снимка - пустые, отбор тогда по времени
  if v_base then
    create temp table b_checks as select * from zapas.checks;
    create temp table b_reports as select * from zapas.reports;
    create temp table b_orders as select * from zapas.orders;
    create temp table b_documents as select * from zapas.documents;
    create temp table b_money as select * from zapas.money;
    create temp table b_realization as select * from zapas.realization;
    create temp table b_feedback as select * from zapas.feedback;
    create temp table b_rows_diff as
      select coalesce(a.t, b.t) as t, coalesce(a.lbl, b.lbl) as lbl
        from zapas.rows_now a full join zapas.rows b on b.t = a.t and b.k = a.k
       where a.h is distinct from b.h;
  else
    create temp table b_checks (uid uuid, v timestamptz);
    create temp table b_reports (point_id text, report_date date, saved_at timestamptz, closed_at timestamptz, fiscal_z_at timestamptz);
    create temp table b_orders (point_id text, for_date date, v timestamptz);
    create temp table b_documents (id uuid, v timestamptz, status text, number text, doc_date date);
    create temp table b_money (ext text, ok boolean);
    create temp table b_realization (uid uuid, cancelled_at timestamptz);
    create temp table b_feedback (created_at timestamptz, m text, done_at timestamptz);
    create temp table b_rows_diff as
      select 'Техкарты'::text as t, coalesce(i.sale_name, i.name) as lbl from tandem.charts c join tandem.items i on i.code = c.item_code
       where greatest(c.created_at, c.updated_at) >= v_t0
      union all select 'Пользователи', u.login from tandem.users u where u.created_at >= v_t0
      union all select 'Номенклатура', coalesce(i.sale_name, i.name) from tandem.items i where i.off_at >= v_t0
      union all select 'Заказы клиентов', '№' || o.no || ' на ' || to_char(o.for_date, 'DD.MM') from tandem.client_orders o
       where greatest(o.created_at, o.updated_at, o.confirmed_at, o.act_at) >= v_t0;
  end if;
end $$;

select jsonb_build_object(
  'kind', 'tandem-zapas', 'v', 2, 'made', now(), 't0', zb.t0, 'has_base', zb.has_base, 'copy_at', zb.copy_at,
  'copy', (select value from tandem.settings where key = 'zapas_copy'),
  'checks', coalesce((
    select jsonb_agg(to_jsonb(c) - 'id' || jsonb_build_object(
             'base', case when b.uid is not null then jsonb_build_object('v', b.v) end,
             'lines', coalesce((select jsonb_agg(to_jsonb(l) - 'id' - 'check_id' order by l.id) from tandem.check_lines l where l.check_id = c.id), '[]'::jsonb))
           order by c.created_at, c.id)
      from tandem.checks c join tandem.points p on p.id = c.point_id left join b_checks b on b.uid = c.uid
     where not p.training
       and case when zb.has_base then b.uid is null or greatest(c.updated_at, c.fiscal_at, c.fiscal_return_at, c.fiscal_return_try_at) is distinct from b.v
                else greatest(c.created_at, c.updated_at, c.fiscal_at, c.fiscal_return_at, c.fiscal_return_try_at) >= zb.t0 end), '[]'::jsonb),
  'money', coalesce((
    select jsonb_agg(to_jsonb(m) - 'id' || jsonb_build_object('base', case when b.ext is not null then jsonb_build_object('ok', b.ok) end)
           order by m.created_at, m.id)
      from tandem.fiscal_money m join tandem.points p on p.id = m.point_id left join b_money b on b.ext = m.ext
     where not p.training
       and case when zb.has_base then b.ext is null or m.ok is distinct from b.ok else greatest(m.created_at, m.done_at) >= zb.t0 end), '[]'::jsonb),
  'reports', coalesce((
    select jsonb_agg(to_jsonb(r) - 'id' || jsonb_build_object(
             'base', case when b.point_id is not null then jsonb_build_object('saved_at', b.saved_at, 'closed_at', b.closed_at, 'fiscal_z_at', b.fiscal_z_at) end,
             'expenses', coalesce((select jsonb_agg(to_jsonb(e) - 'id' - 'report_id' order by e.id) from tandem.cash_expenses e where e.report_id = r.id), '[]'::jsonb),
             'takeout',  coalesce((select jsonb_agg(to_jsonb(t) - 'id' - 'report_id' order by t.id) from tandem.takeout_lines t where t.report_id = r.id), '[]'::jsonb),
             'sales',    coalesce((select jsonb_agg(to_jsonb(s) - 'id' - 'report_id' order by s.id) from tandem.sale_lines s where s.report_id = r.id), '[]'::jsonb))
           order by r.report_date, r.point_id)
      from tandem.daily_reports r join tandem.points p on p.id = r.point_id
      left join b_reports b on b.point_id = r.point_id and b.report_date = r.report_date
     where not p.training
       and case when zb.has_base then (r.saved_at, r.closed_at, r.fiscal_z_at) is distinct from (b.saved_at, b.closed_at, b.fiscal_z_at)
                else greatest(r.saved_at, r.closed_at, r.fiscal_z_at) >= zb.t0 end), '[]'::jsonb),
  'orders', coalesce((
    select jsonb_agg(to_jsonb(o) - 'id' || jsonb_build_object(
             'base', case when b.point_id is not null then jsonb_build_object('v', b.v) end,
             'lines', coalesce((select jsonb_agg(jsonb_build_object('item_code', l.item_code, 'qty', l.qty) order by l.item_code)
                                  from tandem.order_lines l where l.order_id = o.id), '[]'::jsonb))
           order by o.for_date, o.point_id)
      from tandem.orders o join tandem.points p on p.id = o.point_id left join b_orders b on b.point_id = o.point_id and b.for_date = o.for_date
     where not p.training
       and case when zb.has_base then b.point_id is null or o.updated_at is distinct from b.v else greatest(o.created_at, o.updated_at) >= zb.t0 end), '[]'::jsonb),
  -- заявки, которые точка на запасном убрала совсем (были в копии, на запасном нет)
  'orders_deleted', coalesce((
    select jsonb_agg(jsonb_build_object('point_id', b.point_id, 'for_date', b.for_date, 'v', b.v) order by b.for_date, b.point_id)
      from b_orders b join tandem.points p on p.id = b.point_id
     where not p.training and not exists (select 1 from tandem.orders o where o.point_id = b.point_id and o.for_date = b.for_date)), '[]'::jsonb),
  -- в порядке проведения на запасном: акт производства дня проводится раньше своего перемещения (doc_post)
  'documents', coalesce((
    select jsonb_agg(to_jsonb(d) || jsonb_build_object(
             'base', case when b.id is not null then jsonb_build_object('v', b.v, 'status', b.status) end,
             -- опись проводится на рабочем после всего дня; двигалось после неё - её нельзя проводить автоматически (zapas_apply)
             'after', case when d.doc_type = 'inventory' and d.status = 'posted' then (
               select string_agg(distinct coalesce(i.sale_name, i.name), ', ') from tandem.items i
                where i.code in (select l.item_code from tandem.document_lines l where l.document_id = d.id)
                  and (exists (select 1 from tandem.stock_moves m join tandem.documents d2 on d2.id = m.document_id
                                where m.store_id = d.store_from and m.item_code = i.code and m.move_date = d.doc_date
                                  and m.posted_at > d.posted_at and d2.id <> d.id and d2.doc_type <> 'sale')
                       -- продажи точек этого склада после описи: по проданным позициям; опись сырья - при любой продаже
                       or exists (select 1 from tandem.checks c2 join tandem.points p2 on p2.id = c2.point_id
                                   where p2.default_store_id = d.store_from and c2.check_date = d.doc_date and c2.updated_at > d.posted_at
                                     and (not i.for_sale or exists (select 1 from tandem.check_lines cl where cl.check_id = c2.id and cl.item_code = i.code)))
                       or exists (select 1 from tandem.daily_reports r2 join tandem.points p2 on p2.id = r2.point_id
                                   where p2.mode <> 'checks' and p2.default_store_id = d.store_from and r2.report_date = d.doc_date
                                     and r2.saved_at > d.posted_at
                                     and (not i.for_sale or exists (select 1 from tandem.sale_lines sl where sl.report_id = r2.id and sl.item_code = i.code)
                                          or exists (select 1 from tandem.takeout_lines tl where tl.report_id = r2.id and tl.item_code = i.code))))) end,
             'lines', coalesce((select jsonb_agg(to_jsonb(l) - 'document_id' - 'prev_cost' order by l.sort_order, l.id)
                                  from tandem.document_lines l where l.document_id = d.id), '[]'::jsonb))
           order by coalesce(d.first_posted_at, d.posted_at, d.updated_at), d.created_at)
      from tandem.documents d left join b_documents b on b.id = d.id
     where d.source_kind is distinct from 'daily_report'
       and not exists (select 1 from tandem.stores s where s.id in (d.store_from, d.store_to) and s.training)
       and case when zb.has_base then b.id is null or (d.updated_at, d.status) is distinct from (b.v, b.status)
                else greatest(d.created_at, d.updated_at, d.posted_at) >= zb.t0 end), '[]'::jsonb),
  -- документы, удалённые на запасном (проведённый перед удалением отменяют - в снимке он «проведён»)
  'documents_deleted', coalesce((
    select jsonb_agg(jsonb_build_object('id', b.id, 'v', b.v, 'status', b.status, 'number', b.number, 'doc_date', b.doc_date) order by b.doc_date, b.number)
      from b_documents b where not exists (select 1 from tandem.documents d where d.id = b.id)), '[]'::jsonb),
  'feedback', coalesce((
    select jsonb_agg(to_jsonb(f) - 'id' order by f.created_at, f.id) from tandem.feedback f
      left join b_feedback b on b.created_at = f.created_at and b.m = md5(f.message)
     where case when zb.has_base then b.m is null or f.done_at is distinct from b.done_at else greatest(f.created_at, f.done_at) >= zb.t0 end), '[]'::jsonb),
  'realization', coalesce((
    select jsonb_agg(to_jsonb(x) - 'id' order by x.created_at, x.id) from tandem.realization_ledger x left join b_realization b on b.uid = x.uid
     where (x.uid is not null and case when zb.has_base then b.uid is null or x.cancelled_at is distinct from b.cancelled_at
                                       else greatest(x.created_at, x.cancelled_at) >= zb.t0 end)
        -- старая запись без номера (до 0046): сопоставить не с чем, переносится только весть, что её отменили на запасном
        or (x.uid is null and x.cancelled_at >= coalesce(zb.t0, zb.copy_at))), '[]'::jsonb),
  'other', coalesce((
    select jsonb_agg(jsonb_build_object('t', t, 'n', n, 'labels', labels) order by t)
      from (select t, count(*) as n, (array_agg(distinct lbl) filter (where lbl is not null))[1:8] as labels from b_rows_diff group by t) z), '[]'::jsonb)
  )::text
  from zb;
