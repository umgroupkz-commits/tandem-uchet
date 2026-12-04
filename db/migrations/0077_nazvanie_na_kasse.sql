-- 0077: «Название на кассе и в чеке». Названия позиций пришли из iiko («Пирожки с картофелем жарен№1»), их видит кассир
-- на кнопке и покупатель в фискальном чеке. Переименовать саму позицию нельзя: обновление из iiko вернёт прежнее, а
-- кухня и техкарты привыкли к названиям iiko. Поэтому у позиции появляется второе название, items.sale_name:
--   понятное видят касса, чек (и фискальный), отчёт точки и заявка точки на кухню;
--   прежнее остаётся у кухни, склада, техкарт и документов. Пусто - везде прежнее.
-- Две позиции одной точки могут называться одинаково (у разных точек это обычное дело): карточка предупредит, а отчёт
-- различит их кодом в скобках, как и раньше.
-- Заодно: отказ «Позиции нет в продаже» называет позицию, а не её код; переименование позиции не помечает сданный
-- отчёт исправленным (строки с кодом сравниваются по коду).

alter table tandem.items add column if not exists sale_name text;   -- название на кассе и в чеке; пусто - name

-- Название позиции для точки и покупателя.
create or replace function tandem.sale_title(i tandem.items)
 returns text
 language sql
 immutable
 set search_path to 'tandem', 'public'
as $function$
  select coalesce(nullif(btrim((i).sale_name), ''), (i).name)
$function$;

-- Кто ещё на тех же точках продаётся под таким же названием (через запятую; null - никто).
create or replace function tandem.sale_title_same(p_code text)
 returns text
 language sql
 stable
 set search_path to 'tandem', 'public'
as $function$
  select string_agg('«' || o.name || '» (код ' || o.code || ')', ', ' order by o.code)
    from tandem.items me join tandem.items o
      on o.code <> me.code and o.active and o.for_sale and lower(tandem.sale_title(o)) = lower(tandem.sale_title(me))
   where me.code = p_code and me.active and me.for_sale
     and exists (select 1 from tandem.item_prices a
                   join tandem.item_prices b on b.point_id = a.point_id and b.item_code = o.code
                   join tandem.points p on p.id = a.point_id and (p.active or p.id like 'zz\_%')
                  where a.item_code = me.code)
$function$;

do $mig$
declare
  fn text[] := array[
    'public.tandem_api(text,jsonb)', 'public.tandem_api(text,jsonb)', 'public.tandem_api(text,jsonb)', 'public.tandem_api(text,jsonb)',
    'public.tandem_api(text,jsonb)', 'public.tandem_api(text,jsonb)', 'public.tandem_api(text,jsonb)', 'public.tandem_api(text,jsonb)',
    'tandem.check_save(text,jsonb)', 'tandem.check_save(text,jsonb)',
    'tandem.order_get(text,date)',
    'tandem.order_save(text,jsonb)', 'tandem.order_save(text,jsonb)', 'tandem.order_save(text,jsonb)',
    'tandem.report_content(bigint)', 'tandem.report_content(bigint)',
    'tandem.office_nomenclature(text,jsonb,tandem.users)', 'tandem.office_nomenclature(text,jsonb,tandem.users)',
    'tandem.office_nomenclature(text,jsonb,tandem.users)', 'tandem.office_nomenclature(text,jsonb,tandem.users)',
    'tandem.office_nomenclature(text,jsonb,tandem.users)', 'tandem.office_nomenclature(text,jsonb,tandem.users)',
    'tandem.office_nomenclature(text,jsonb,tandem.users)', 'tandem.office_nomenclature(text,jsonb,tandem.users)',
    'tandem.office_nomenclature(text,jsonb,tandem.users)'];
  old text[] := array[
    -- меню точки (касса, экран точки, заявка)
    $o$        'pack_factor', pack_factor, 'pack_unit', pack_unit, 'pack_price', pack_price)
        order by category, name), '[]'::jsonb)$o$,
    $o$        select i.code, i.name, i.category, tandem.group_label(i.group_id) as folder, i.unit,$o$,
    $o$          and (v_q = '' or i.name ilike '%' || v_q || '%')$o$,
    -- отчёт точки: подписи в отказах и названия строк
    $o$coalesce(i.name, left(btrim(t.x->>'item_name'), 40)) || ': ' || c.label$o$,
    $o$coalesce(i.name, left(btrim(s.x->>'item_name'), 40)) || ': ' || c.label$o$,
    $o$      from (select i.code, coalesce(i.name, left(nullif(btrim(t->>'item_name'), ''), 200)) as name,$o$,
    $o$              from (select i.code, coalesce(i.name, left(nullif(btrim(x->>'item_name'), ''), 200)) as name,$o$,
    $o$    -- Название строки с кодом — из справочника, а не из запроса: текст точки уходит на экран собственника.$o$,
    -- чек
    $o$  select string_agg(coalesce(x->>'item_code', '—'), ', ') into v_bad$o$,
    $o$    select v_id, i.code, i.name, tandem.to_num(x->>'qty'),$o$,
    -- заявка точки
    $o$'name', i.name, 'unit', i.unit_id, 'qty', l.qty) order by i.name)$o$,
    $o$  select string_agg(coalesce(i.name, x->>'item_code'), ', ') into v_bad$o$,
    $o$  select string_agg(i.name, ', ' order by i.name) into v_bad$o$,
    $o$  select string_agg(i.name, ', ') into v_bad$o$,
    -- «отчёт исправлен»: строки с кодом сравниваются по коду
    $o$jsonb_build_array(t.item_code, t.item_name, t.unit, t.issued, t.returned, t.price) order by t.item_name)$o$,
    $o$jsonb_build_array(s.item_code, s.item_name, s.qty, s.price, s.price_list) order by s.item_name)$o$,
    -- бэк-офис: поиск
    $o$      select i.code, i.name, i.artikul, i.item_type, i.unit_id, i.group_id, i.active, i.for_sale, i.price,$o$,
    $o$                  when lower(i.name) = lower(v_q) or lower(coalesce(i.artikul, '')) = lower(v_q) or i.code = v_q then 0
                  when i.name ilike tandem.like_escape(v_q) || '%' then 1$o$,
    $o$regexp_split_to_table(lower(i.name), '[^0-9a-zA-Z$o$,
    $o$                                        or coalesce(i.artikul, '') ilike '%' || tandem.like_escape(w) || '%')))$o$,
    $o$jsonb_build_object('code', pg.code, 'name', pg.name, 'artikul', pg.artikul,$o$,
    -- бэк-офис: карточка
    $o$jsonb_build_object('code', i.code, 'name', i.name, 'artikul', i.artikul,
                 'item_type', i.item_type, 'unit_id', i.unit_id, 'group_id', i.group_id,$o$,
    $o$    -- 0054: НТИН и GTIN - цифры (пустое снимает), вид позиции в чеке: 0 товар, 2 услуга$o$,
    $o$       where code = v_code;
    end if;
    return jsonb_build_object('ok', true, 'code', v_code);$o$,
    $o$  v_art   boolean;  -- items_lookup_list: режим файла остатков - сначала артикул (S-R3 4)$o$];
  new text[] := array[
    $n$        'pack_factor', pack_factor, 'pack_unit', pack_unit, 'pack_price', pack_price)
        || case when name2 <> name then jsonb_build_object('name2', name2) else '{}'::jsonb end   /* 0077: прежнее название */
        order by category, name), '[]'::jsonb)$n$,
    $n$        select i.code, tandem.sale_title(i) as name, i.name as name2, i.category, tandem.group_label(i.group_id) as folder, i.unit,$n$,
    $n$          and (v_q = '' or i.name ilike '%' || v_q || '%' or i.sale_name ilike '%' || v_q || '%')$n$,
    $n$coalesce(tandem.sale_title(i), left(btrim(t.x->>'item_name'), 40)) || ': ' || c.label$n$,
    $n$coalesce(tandem.sale_title(i), left(btrim(s.x->>'item_name'), 40)) || ': ' || c.label$n$,
    $n$      from (select i.code, coalesce(tandem.sale_title(i), left(nullif(btrim(t->>'item_name'), ''), 200)) as name,$n$,
    $n$              from (select i.code, coalesce(tandem.sale_title(i), left(nullif(btrim(x->>'item_name'), ''), 200)) as name,$n$,
    $n$    -- Название строки с кодом — из справочника (0077: понятное, как на кассе), а не из запроса: текст точки
    -- уходит на экран собственника.$n$,
    $n$  select string_agg(coalesce((select tandem.sale_title(o) from tandem.items o where o.code = x->>'item_code'), x->>'item_code', '—'), ', ') into v_bad   /* 0077 */$n$,
    $n$    select v_id, i.code, tandem.sale_title(i), tandem.to_num(x->>'qty'),   /* 0077 */$n$,
    $n$'name', tandem.sale_title(i), 'unit', i.unit_id, 'qty', l.qty) order by tandem.sale_title(i))$n$,
    $n$  select string_agg(coalesce((select tandem.sale_title(o) from tandem.items o where o.code = x->>'item_code'), x->>'item_code'), ', ') into v_bad   /* 0077 */$n$,
    $n$  select string_agg(tandem.sale_title(i), ', ' order by tandem.sale_title(i)) into v_bad$n$,
    $n$  select string_agg(tandem.sale_title(i), ', ') into v_bad$n$,
    $n$jsonb_build_array(t.item_code, case when t.item_code is null then t.item_name end, t.unit, t.issued, t.returned, t.price) order by t.item_code, t.item_name)$n$,
    $n$jsonb_build_array(s.item_code, case when s.item_code is null then s.item_name end, s.qty, s.price, s.price_list) order by s.item_code, s.item_name)$n$,
    $n$      select i.code, i.name, i.sale_name, i.artikul, i.item_type, i.unit_id, i.group_id, i.active, i.for_sale, i.price,$n$,
    $n$                  when lower(i.name) = lower(v_q) or lower(coalesce(i.artikul, '')) = lower(v_q) or i.code = v_q or lower(i.sale_name) = lower(v_q) then 0
                  when i.name ilike tandem.like_escape(v_q) || '%' or i.sale_name ilike tandem.like_escape(v_q) || '%' then 1$n$,
    $n$regexp_split_to_table(lower(concat_ws(' ', i.name, i.sale_name)), '[^0-9a-zA-Z$n$,
    $n$                                        or coalesce(i.sale_name, '') ilike '%' || tandem.like_escape(w) || '%'   /* 0077 */
                                        or coalesce(i.artikul, '') ilike '%' || tandem.like_escape(w) || '%')))$n$,
    $n$jsonb_build_object('code', pg.code, 'name', pg.name, 'sale_name', pg.sale_name, 'artikul', pg.artikul,$n$,
    $n$jsonb_build_object('code', i.code, 'name', i.name, 'sale_name', i.sale_name, 'artikul', i.artikul,
                 'item_type', i.item_type, 'unit_id', i.unit_id, 'group_id', i.group_id,$n$,
    $n$    -- 0077: название на кассе и в чеке; пустое снимает - тогда на кассе прежнее
    if length(btrim(coalesce(payload->>'sale_name', ''))) > 120 then
      return tandem.err('validation', 'Название на кассе - не длиннее 120 знаков'); end if;
    -- 0054: НТИН и GTIN - цифры (пустое снимает), вид позиции в чеке: 0 товар, 2 услуга$n$,
    $n$       where code = v_code;
    end if;
    if payload ? 'sale_name' then
      update tandem.items set sale_name = nullif(btrim(payload->>'sale_name'), '') where code = v_code;
    end if;
    -- 0077: две кнопки с одним названием на одной кассе - сохраняем, но говорим
    v_same := case when payload ? 'sale_name' or v_name <> '' then tandem.sale_title_same(v_code) end;
    return jsonb_build_object('ok', true, 'code', v_code)
      || case when v_same is not null then jsonb_build_object('warn', 'На кассе так же называется ' || v_same || ' - кассир увидит две одинаковые кнопки')
              else '{}'::jsonb end;$n$,
    $n$  v_art   boolean;  -- items_lookup_list: режим файла остатков - сначала артикул (S-R3 4)
  v_same  text;     -- 0077: item_save - кто ещё так называется на тех же точках$n$];
  v text; k int; n int; changed boolean := false;
begin
  if cardinality(fn) <> cardinality(old) or cardinality(old) <> cardinality(new) then
    raise exception '0077: списки правок разной длины: %, %, %', cardinality(fn), cardinality(old), cardinality(new); end if;
  -- правки одной функции собираются вместе: по отдельности она не создалась бы (новая переменная - последней)
  for k in 1 .. cardinality(fn) loop
    if k = 1 or fn[k] <> fn[k - 1] then v := pg_get_functiondef(fn[k]::regprocedure); changed := false; end if;
    if position(new[k] in v) = 0 then   -- иначе правка уже стоит: повторный прогон
      n := (length(v) - length(replace(v, old[k], ''))) / length(old[k]);
      if n <> 1 then raise exception '0077: правка % в %: найдено %, ждали 1', k, fn[k], n; end if;
      v := replace(v, old[k], new[k]); changed := true;
    end if;
    if changed and (k = cardinality(fn) or fn[k + 1] <> fn[k]) then execute v; end if;
  end loop;
end $mig$;
