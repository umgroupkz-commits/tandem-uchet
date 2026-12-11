-- Опт 11.12.2026 (миграция 0083): оптовый прайс по умолчанию. Берём готовые пачки из групп «Блюда на продажу» и
-- «Выпечка Пф» - в названии 0,7 / 0,6 / 0,4 или 1 кг - у которых есть цена кассы Енешки (без неё оптовую цену не
-- посчитать). В опт сразу включено то, что продаётся в меню заказов магазина (название оттуда, у килограммовых - «, 1 кг»);
-- остальное лежит в прайсе выключенным: заведующая включит нужное во вкладке «Прайс». Группы - по словам в названии,
-- кг в пачке - из названия. Цена не записывается: касса минус скидка покупателя (0083), своя цена - в бэк-офисе.
-- Применять к рабочей и тестовой базам после 0083; повторный прогон ничего не меняет (уже внесённые позиции не трогает).
do $load$
declare who constant text := 'загрузка опта 11.12.2026'; n int; n_on int; n_all int;
begin
  if to_regclass('tandem.opt_prices') is null then raise exception 'сначала миграция 0083'; end if;
  insert into tandem.opt_prices (item_code, title, grp, pack_kg, active, sort_order, updated_by, updated_at)
  select x.code, left(x.title, 200),
         case when x.t ~ '(теф|фрикад|шарик)' then 'Тефтели и фрикадельки'
              when x.t ~ '(голубц|перец)' then 'Фаршированное'
              when x.t ~ 'блин' then 'Блины'
              when x.t ~ 'вареник' then 'Вареники'
              when x.t ~ '(курник|самс|самбус|трубоч|орешк|пасха)' then 'Выпечка'
              when x.t ~ 'котл' then 'Котлеты'
              when x.t ~ 'мант' then 'Манты'
              when x.t ~ 'пельмен' then 'Пельмени'
              when x.t ~ 'сырн' then 'Сырники'
              when x.t ~ '(хинкал|чебурек|равиол)' then 'Хинкали, чебуреки, равиоли'
              else 'Прочее' end,
         case when x.menu_kg or x.t ~ '(^|[^0-9,.])1 ?кг' then 1
              when x.t ~ '0[,.]7' then 0.7
              when x.t ~ '0[,.]6' then 0.6
              when x.t ~ '0[,.]4' then 0.4 end,
         x.on_menu, case when x.on_menu then 100 else 500 end, who, now()
    from (select i.code,
                 case when m.item_code is not null
                      then m.title_ru || case when m.unit_label = 'кг' and m.title_ru !~* 'кг' then ', 1 кг' else '' end
                      else btrim(regexp_replace(i.name, '\s+', ' ', 'g')) end as title,
                 lower(coalesce(m.title_ru, '') || ' ' || i.name) as t,
                 coalesce(m.unit_label = 'кг', false) as menu_kg,
                 coalesce(m.active, false) as on_menu
            from tandem.items i
            join tandem.item_groups g on g.id = i.group_id and g.name in ('Блюда на продажу', 'Выпечка Пф')
            left join tandem.order_menu m on m.item_code = i.code
           where i.active and not coalesce(i.training, false)
             and i.name ~* '(0[,.]7|0[,.]6|0[,.]4|1 ?кг)'
             and tandem.opt_retail(i.code) is not null) x
  on conflict (item_code) do nothing;
  get diagnostics n = row_count;
  select count(*), count(*) filter (where active) into n_all, n_on from tandem.opt_prices;
  raise notice 'оптовый прайс: добавлено %, всего %, в опте (включено) %', n, n_all, n_on;
end $load$;
