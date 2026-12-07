-- 0079: заказы клиентов пекутся на кухне, как заявки точек (07.12.2026). «Акт по заказам клиентов» ставил акт производства
-- на склад точки выдачи: у магазина Енешки там нет сырья (склады кухни и магазина разделены 27.11.2026), и замороженное
-- на кухне он не видел. Теперь по каждой точке выдачи:
--   акт производства на складе кухни - только на нехватку: заказано минус свободное готовое на кухне (заморозка);
--   перемещение кухня -> склад точки - на всё заказанное с техкартой; покупное (без техкарты) точка продаёт со своего склада.
-- Номера пары: перемещение «<день>/clients-<точка>-<n>», его акт «…-<n>/act». Заказ «в акте» держит перемещение (у точки,
-- которая сама кухня, - акт). Удалили черновик перемещения - заказ снова ждёт, а его черновик акта удаляется при следующем
-- создании, чтобы не испечь дважды.
-- Свободное готовое (order_stock) - остаток минус обещанное черновиками: перемещения заказов клиентов за вычетом их актов и
-- планы заявок других дней. План заявок дня видит, что морозилку уже обещали клиентам, и наоборот.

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
           -- 0079: заказы клиентов - каждый набор отдельно (перемещение минус свой акт), план заявок - по дню, кроме считаемого
           and (d.source_id like '%/clients-%' or split_part(d.source_id, '/', 1) is distinct from p_for_date::text)
         group by case when d.source_id like '%/clients-%' then regexp_replace(d.source_id, '/act$', '')
                       else split_part(d.source_id, '/', 1) end) x), 0))
$function$;

drop function if exists tandem.corder_make_docs(date, tandem.users);
create or replace function tandem.corder_make_docs(p_for_date date, p_user tandem.users, p_store uuid default null)
returns jsonb language plpgsql set search_path to 'tandem', 'public' as $$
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
end $$;
revoke all on function tandem.corder_make_docs(date, tandem.users, uuid) from public;

-- office_corders: склад кухни из запроса (у кого склады закреплены - только свой), иначе из настроек плана
do $mig$
declare
  v text; n int;
  a constant text := $r$      return tandem.corder_make_docs(tandem.to_date(payload->>'for_date'), v_user);$r$;
  b constant text := $r$      return tandem.corder_make_docs(tandem.to_date(payload->>'for_date'), v_user,   /* 0079 */
               case when coalesce(payload->>'store_id', '') ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
                         and tandem.user_store_ok(v_user.id, (payload->>'store_id')::uuid) then (payload->>'store_id')::uuid end);$r$;
begin
  v := pg_get_functiondef('tandem.office_corders(text,jsonb,tandem.users)'::regprocedure);
  if position('/* 0079 */' in v) > 0 then return; end if;
  n := (length(v) - length(replace(v, a, ''))) / length(a);
  if n <> 1 then raise exception '0079: вызов corder_make_docs в office_corders найден % раз', n; end if;
  execute replace(v, a, b);
end $mig$;
