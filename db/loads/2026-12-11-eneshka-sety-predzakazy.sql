-- Предзаказы 11.12.2026: два сета из iiko с действующими техкартами - в меню заказов клиентов (раздел «Сеты», единица «сет»),
-- чтобы магазин записывал их в заказ, а «Что приготовить» раскладывало по техкарте. Цены назвал Андрей 04.12.2026.
-- Позиции учёта включаются в продажу (иначе меню заказов их не принимает). Состав для бота (composition_*) не заполнен -
-- его даст клиент; до этого бот называет сет по названию и цене. Ещё два сета («Неделька 2», «Помощь маме») - после цен.
-- Применять к рабочей и тестовой базам; повторный прогон ничего не меняет. В тестовой базе (копия на 20.11.2026) этих
-- позиций нет - там загрузка пропускается.
do $load$
declare who constant text := 'предзаказы 11.12.2026'; n int;
begin
  if not exists (select 1 from tandem.items where code in ('3846', '3850')) then
    raise notice 'сетов 3846 и 3850 в этой базе нет - загрузка пропущена'; return; end if;
  update tandem.items set for_sale = true where code in ('3846', '3850') and active and not for_sale;
  insert into tandem.order_menu (item_code, title_ru, title_kz, unit_label, price, min_qty, step, section, ready_kind,
                                 price_checked_by, price_checked_at, sort_order, active, updated_at, updated_by)
  select x.code, x.ru, x.kz, 'сет', x.price, 1, 1, 'Сеты', x.kind, 'Андрей 04.12.2026', now(), x.sort, true, now(), who
    from (values ('3846', 'Сет «Дастархан»', '«Дастархан» сеті', 25500, 'fresh', 5),
                 ('3850', 'Сет «Неделька»', '«Неделька» сеті', 19000, 'stock', 6)) x(code, ru, kz, price, kind, sort)
    join tandem.items i on i.code = x.code and i.active and i.for_sale
  on conflict (item_code) do nothing;
  select count(*) into n from tandem.order_menu m where m.item_code in ('3846', '3850') and m.active and m.price_checked_at is not null
     and tandem.active_chart(m.item_code, tandem.local_now()::date) is not null;
  if n <> 2 then raise exception 'меню: сетов с техкартой и сверенной ценой %, ждали 2', n; end if;
end $load$;
