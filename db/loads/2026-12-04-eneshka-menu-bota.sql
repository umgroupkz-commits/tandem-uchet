-- Меню заказов Енешки после ответа клиента от 03.12.2026 (сами позиции учёта выключены в 2026-12-04-spiski-k-perehodu.sql).
-- 1. Не пекут: восемь строк меню выключаются (не удаляются, чтобы список в бэк-офисе не обещал их снова).
-- 2. «Пирог морковный» (90716) - это «Кекс морковный», 3264; «с курицей и картофелем» на кассе магазина - 1918, а не 3026.
--    Цена та же, 4 500, поэтому отметка о сверке цены переносится.
-- 3. «Пирог шоколадный с вишней» (90719) - это «Пирог шоколадный», 3386: выключен, вернётся после ответа о цене (4 500 или 6 000).
-- 4. Доставка в Караганду бесплатная при заказе от 25 000 ₸ (решение клиента 03.12.2026).
-- Применять к рабочей и тестовой базам одной транзакцией; повторный прогон ничего не меняет.
do $load$
declare who constant text := 'ответ клиента 03.12.2026'; n int;
begin
  insert into tandem.order_menu (item_code, title_ru, title_kz, composition_ru, composition_kz, unit_label, price, min_qty, step,
                                 section, ready_kind, price_checked_by, price_checked_at, sort_order, active, updated_at, updated_by)
  select x.new_code, coalesce(x.ru, m.title_ru), coalesce(x.kz, m.title_kz), m.composition_ru, m.composition_kz, m.unit_label, m.price,
         m.min_qty, m.step, m.section, m.ready_kind, m.price_checked_by, m.price_checked_at, m.sort_order, true, now(), who
    from (values ('3026', '1918', null, null), ('90716', '3264', 'Кекс морковный', 'Сәбіз кексі')) x(old_code, new_code, ru, kz)
    join tandem.order_menu m on m.item_code = x.old_code and m.active
    join tandem.items i on i.code = x.new_code and i.active and i.for_sale
  on conflict (item_code) do nothing;
  select count(*) into n from tandem.order_menu where item_code in ('1918', '3264') and active;
  if n <> 2 then raise exception 'меню: новых строк %, ждали 2', n; end if;

  update tandem.order_menu set active = false, updated_at = now(), updated_by = who
   where active and item_code in ('90707', '90708', '90711', '90713', '90715', '90717', '90718', '90720', '90716', '90719', '3026');

  update tandem.settings
     set value = 'по Темиртау бесплатная; в Караганду бесплатная при заказе от 25 000 ₸, меньше - платная, сумму назовёт продавец; '
              || 'в старый город, на правый берег и в отдалённые районы - платная, сумму назовёт продавец'
   where key = 'client_delivery_text'
     and value = 'по Темиртау бесплатная; в Караганду, старый город, на правый берег и в отдалённые районы - платная, сумму назовёт продавец';
end $load$;
