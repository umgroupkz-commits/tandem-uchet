-- 11.12.2026: позиции учёта под сеты Енешки по ответу магазина от 11.12.2026 (Андрей переслал его в чат бота). Меню
-- заказов (бот и страница заказов) принимает только позиции в продаже: «Сет Неделька 2» (3868) включается в продажу,
-- «Сет №1», «Сет №2», «Новогодний сет» и «Мини-чебурек, 1 шт» заводятся новыми - как «Сет Чайный дастархан» (90680) по
-- анкете 23.10.2026: в группе сетов (мини-чебурек - в группе чебуреков), без техкарты: состав для кухни заводит
-- технолог, до этого «Что приготовить» показывает сет одной строкой с пометкой. Строки меню заказов (цена, состав, срок)
-- заводит чат бота. Цена позиции - цена из ответа магазина. В тестовой базе (копия на 20.11.2026) сетов нет - пропуск;
-- повторный прогон ничего не меняет.
do $load$
declare n int; g record; c record;
begin
  select group_id, category into g from tandem.items where code = '3846';
  if g.group_id is null then raise notice 'сета 3846 в этой базе нет - загрузка пропущена'; return; end if;
  select group_id, category, point_hint into c from tandem.items where code = '3449';
  update tandem.items set for_sale = true where code = '3868' and active and not for_sale;
  insert into tandem.items (code, name, sale_name, item_type, unit_id, unit, step, group_id, category, point_hint, active, for_sale,
                            price, source, note)
  select nextval('tandem.item_code_seq')::text, x.name, x.sale, 'dish', 'шт', 'шт', 1, x.grp, x.cat, x.hint, true, true, x.price,
         'office', 'заведено по ответу магазина 11.12.2026 (предзаказы)'
    from (values ('Сет №1', 'Сет №1', 7990, g.group_id, g.category, null::text),
                 ('Сет №2', 'Сет №2', 7900, g.group_id, g.category, null),
                 ('Сет Новогодний', 'Новогодний сет', 43700, g.group_id, g.category, null),
                 ('Чебурек мини 1шт', 'Мини-чебурек, 1 шт', 250, c.group_id, c.category, c.point_hint)) x(name, sale, price, grp, cat, hint)
   where not exists (select 1 from tandem.items i where i.name = x.name and not i.training);
  select count(*) into n from tandem.items
   where name in ('Сет №1', 'Сет №2', 'Сет Новогодний', 'Чебурек мини 1шт') and active and for_sale and not training;
  if n <> 4 then raise exception 'новых позиций в продаже %, ждали 4', n; end if;
  if not exists (select 1 from tandem.items where code = '3868' and for_sale) then raise exception '3868 не в продаже'; end if;
end $load$;
