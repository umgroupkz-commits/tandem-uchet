-- 11.12.2026: «Новогодний сет» в меню заказов - «только магазин» (миграция 0082). По решению Андрея 11.12.2026 новогодние
-- заказы принимает продавец: бот этот сет не видит и зовёт продавца, а магазин записывает заказ на странице заказов, и он
-- попадает в календарь и в «Что приготовить». Строку меню завёл чат бота выключенной; здесь она включается с отметкой.
-- Ищется по названию позиции учёта: в тестовой базе (копия на 20.11.2026) её нет - пропуск. Повтор ничего не меняет.
do $load$
declare v_code text; m record;
begin
  select code into v_code from tandem.items where name = 'Сет Новогодний' and not training;
  if v_code is null or not exists (select 1 from tandem.order_menu where item_code = v_code) then
    raise notice '«Новогоднего сета» в меню заказов этой базы нет - загрузка пропущена'; return; end if;
  update tandem.order_menu
     set shop_only = true, active = true, updated_at = now(), updated_by = 'только магазин: решение Андрея 11.12.2026'
   where item_code = v_code and not (shop_only and active);
  select om.*, i.active and i.for_sale as sellable into m
    from tandem.order_menu om join tandem.items i on i.code = om.item_code where om.item_code = v_code;
  if not (m.shop_only and m.active) then raise exception '«Новогодний сет» не стал «только магазин»'; end if;
  if m.price_checked_at is null or not m.sellable then
    raise notice '«Новогодний сет»: цена не сверена или позиция не в продаже - магазин его пока не увидит'; end if;
end $load$;
