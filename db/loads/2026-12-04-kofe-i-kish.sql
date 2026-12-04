-- Два последних ответа клиента 04.12.2026 по рецептам.
-- 1. Растворимого кофе кладут «3-5 г» на стакан. В iiko записано 15 г (с сахаром, 2109) и 20 г (с молоком, 2111): стакан выходил
--    дороже своей цены. Взята середина, 4 г. Карта правится на месте и становится офисной, как при сохранении в бэк-офисе:
--    iiko_id остаётся, и обновление из iiko прежние граммы не вернёт.
-- 2. Киш с сёмгой, грибами и сыром (90704): грибы 120 г подтверждены, пометка «Предварительно» снята.
-- Применять к обеим базам; карту, которую уже правили в бэк-офисе, не трогает; повтор ничего не меняет. В тестовой базе карта 2111
-- старше, кофе в ней идёт полуфабрикатом 2110, строки 2604 нет - там меняется только 2109.
begin;

create temp table _k (code text primary key, was text not null) on commit drop;
insert into _k values ('2109', '15 г'), ('2111', '20 г');
create temp table _ch on commit drop as
  select c.id, c.item_code from tandem.charts c join _k k on k.code = c.item_code
   where c.id = tandem.active_chart(c.item_code, current_date) and c.source = 'iiko' and c.updated_by is null
     and exists (select 1 from tandem.chart_lines l where l.chart_id = c.id and l.ingredient_code = '2604' and l.brutto > 0.004);
update tandem.chart_lines l set brutto = 0.004, netto = 0.004, output = least(l.output, 0.004)
  from _ch h where l.chart_id = h.id and l.ingredient_code = '2604';
update tandem.charts c set source = 'office', updated_at = now(),
       note = 'Кофе 4 г на стакан: ответ клиента 04.12.2026 «3-5 г», взята середина. В iiko было ' || k.was
  from _ch h join _k k on k.code = h.item_code where c.id = h.id;

update tandem.charts set updated_at = now(),
       note = 'Состав подтвердил технолог 04.12.2026: как «Киш с сёмгой и брокколи», вместо брокколи грибы 0,12 кг'
 where item_code = '90704' and note like 'Предварительно, проверить технологу:%' and updated_by is null;

commit;
