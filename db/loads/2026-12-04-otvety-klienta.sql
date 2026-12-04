-- Ответы клиента 04.12.2026 на вопросы после загрузки списков (2026-12-04-spiski-k-perehodu.sql).
-- 1. Кофе в магазине Енешки: с сахаром 150, с молоком 200. Бутылочный «Кофе Якобс 0,4 л» магазину не нужен (у него свой кофе
--    в напитках) - его цена у магазина снята, у других точек осталась. На «Кофе черное машина» цены нет - на кнопках его не видно.
-- 2. «Тарт восточный» был заведён дважды по 5000: остаётся 3364 (он же в меню WhatsApp), 2413 выключен.
-- 3. Фрикадельки говяжьи: 4600 - это 1 кг, 3220 - пачка 0,7 кг. 1485 «0,7» за 4600 - дубль, выключен; точкам, у которых был
--    он, дана позиция 1 кг (3829) по той же цене.
-- 4. «Подарки» за 2000 не продают: сняты с продажи. Позиция остаётся активной - на складе кухни в iiko лежит 30 штук.
-- Шоколадный пирог остаётся 4500, менять нечего. Применять к обеим базам; повтор ничего не меняет.
begin;

update tandem.items i set sale_name = v.nm
  from (values ('2109', 'Кофе с сахаром'), ('2111', 'Кофе с молоком')) v(code, nm) where i.code = v.code and i.sale_name is null;
insert into tandem.item_prices (point_id, item_code, price, source)
  select 'eneshka', v.code, v.price, 'office' from (values ('2109', 150), ('2111', 200)) v(code, price) join tandem.items i on i.code = v.code
  on conflict (point_id, item_code) do nothing;
delete from tandem.item_prices where point_id = 'eneshka' and item_code = '3756' and price = 500
   and exists (select 1 from tandem.item_prices p where p.point_id = 'eneshka' and p.item_code = '2111');

insert into tandem.item_prices (point_id, item_code, price, source)
  select p.point_id, '3829', p.price, 'office' from tandem.item_prices p join tandem.items i on i.code = '1485' and i.active
   where p.item_code = '1485' and p.price = 4600 and exists (select 1 from tandem.items k where k.code = '3829')
  on conflict (point_id, item_code) do nothing;

-- Стоит в действующей карте активного блюда (в тестовой базе, которую не чистили, - 1485) - только снимается с продажи:
-- выключенное сырьё сломало бы расчёт этого блюда.
update tandem.items i set for_sale = false, active = u.used,
       off_reason = case when u.used then null else 'Ответ клиента 04.12.2026: ' || v.why end, off_at = case when u.used then null else now() end
  from (values ('2413', 'дубль 3364'), ('1485', 'дубль 3632, а 1 кг по 4600 - это 3829')) v(code, why)
  cross join lateral (select exists (select 1 from tandem.chart_lines l join tandem.charts c on c.id = l.chart_id join tandem.items d on d.code = c.item_code and d.active
                                      where l.ingredient_code = v.code and c.id = tandem.active_chart(c.item_code, current_date)) as used) u
 where i.code = v.code and i.active and i.for_sale and i.off_reason is null;

update tandem.items set for_sale = false where code = '3144' and for_sale;

commit;
