-- 0082: «только магазин» в меню заказов клиентов. Позицию видит и записывает точка выдачи заказов (страница заказов,
-- вкладка «Заказы» кассы), а бот - нет: её нет в меню бота, расчёт и заказ бота её не принимают («позиции нет в меню
-- заказов» - бот зовёт продавца, как на любую позицию не из меню). Так идут новогодние сеты: по решению Андрея 11.12.2026
-- их принимает продавец. Отметку ставят в бэк-офисе: «Заказы клиентов» → «Меню заказов» → «править».
-- Повторный прогон ничего не меняет: правки функций помечены /* 0082 */ и второй раз не применяются.

alter table tandem.order_menu add column if not exists shop_only boolean not null default false;
comment on column tandem.order_menu.shop_only is '0082: только магазин - позицию записывает продавец, бот её не видит и не принимает';

-- Правка функции по образцам: каждый образец должен встретиться в ней ровно один раз, иначе миграция останавливается
create or replace function pg_temp.mig0082(p_fn text, p_pairs text[]) returns void language plpgsql as $f$
declare v text; n int; i int;
begin
  v := pg_get_functiondef(p_fn::regprocedure);
  if position('/* 0082 */' in v) > 0 then return; end if;
  for i in 1 .. array_length(p_pairs, 1) / 2 loop
    n := (length(v) - length(replace(v, p_pairs[2 * i - 1], ''))) / length(p_pairs[2 * i - 1]);
    if n <> 1 then raise exception '0082: в % образец № % найден % раз', p_fn, i, n; end if;
    v := replace(v, p_pairs[2 * i - 1], p_pairs[2 * i]);
  end loop;
  execute v;
end $f$;

-- Строка меню отдаёт отметку: бэк-офис и точка её видят
select pg_temp.mig0082('tandem.cmenu_json(tandem.order_menu)', array[
$a$'sort_order', m.sort_order, 'active', m.active, 'updated_by', m.updated_by,$a$,
$b$'sort_order', m.sort_order, 'active', m.active, 'updated_by', m.updated_by, 'shop_only', m.shop_only,   /* 0082 */$b$]);

-- Меню бота: позиций «только магазин» в нём нет, и самой отметки бот не получает
select pg_temp.mig0082('tandem.cmenu_bot()', array[
$a$- 'updated_by' - 'item_ok'$a$,
$b$- 'updated_by' - 'item_ok' - 'shop_only'   /* 0082 */$b$,
$a$and i.for_sale and not i.training), '[]'::jsonb))$a$,
$b$and i.for_sale and not i.training and not m.shop_only), '[]'::jsonb))$b$]);

-- Проверка заказа: позицию «только магазин» принимает только запись заказа точкой (corder_new ставит shop = true)
select pg_temp.mig0082('tandem.corder_check(jsonb)', array[
$a$return tandem.err('validation', 'Позиции нет в меню заказов: ' || coalesce(x->>'item_code', '—')); end if;$a$,
$b$return tandem.err('validation', 'Позиции нет в меню заказов: ' || coalesce(x->>'item_code', '—')); end if;
    if m.shop_only and coalesce(payload->>'shop', '') <> 'true' then   /* 0082: только магазин - не для бота */
      return tandem.err('validation', 'Позиции нет в меню заказов: ' || coalesce(x->>'item_code', '-')); end if;$b$]);

-- Бот поле shop передать не может: расчёт и заказ бота его убирают
select pg_temp.mig0082('public.tandem_gate(text,jsonb)', array[
$a$when 'bot_order_quote'  then tandem.corder_check(payload)$a$,
$b$when 'bot_order_quote'  then tandem.corder_check(payload - 'shop')   /* 0082 */$b$]);

select pg_temp.mig0082('tandem.corder_create(jsonb)', array[
$a$v_q := tandem.corder_check(payload);$a$,
$b$v_q := tandem.corder_check(payload - 'shop');   /* 0082 */$b$]);

select pg_temp.mig0082('tandem.corder_new(text,jsonb,text,text)', array[
$a$v_q := tandem.corder_check(payload || jsonb_build_object('point_id', p_point));$a$,
$b$v_q := tandem.corder_check(payload || jsonb_build_object('point_id', p_point, 'shop', true));   /* 0082 */$b$]);

-- Бэк-офис сохраняет отметку; запрос без поля (старый экран) её не трогает
select pg_temp.mig0082('tandem.office_clients(text,jsonb,tandem.users)', array[
$a$min_qty, step, section, ready_kind, sort_order, active, updated_at, updated_by)$a$,
$b$min_qty, step, section, ready_kind, sort_order, active, updated_at, updated_by, shop_only)   /* 0082 */$b$,
$a$coalesce((payload->>'active')::boolean, true), now(), v_user.login)$a$,
$b$coalesce((payload->>'active')::boolean, true), now(), v_user.login, coalesce(payload->>'shop_only', '') = 'true')$b$,
$a$sort_order = excluded.sort_order, active = excluded.active, updated_at = now(), updated_by = excluded.updated_by,$a$,
$b$sort_order = excluded.sort_order, active = excluded.active, updated_at = now(), updated_by = excluded.updated_by,
      shop_only = case when payload ? 'shop_only' then excluded.shop_only else m.shop_only end,$b$]);
