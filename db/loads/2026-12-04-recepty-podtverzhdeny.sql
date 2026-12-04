-- Рецепты блюд прайса, заведённые 04.12.2026 предварительно (2026-12-04-spiski-k-perehodu.sql, пункт 6): граммы прислал
-- клиент 04.12.2026. Три подтверждены как есть (90701, 90706, 90709), четыре поправлены. По 90704 (киш с сёмгой, грибами и
-- сыром) ответа ещё нет - остаётся предварительным.
-- Было: 90705 помидоры 0,2; 90710 грибы 0,27 и лук 0,1; 90712 фарш 0,25; 90714 без желе.
-- Применять к рабочей и тестовой базам. Карту, которую уже правили в бэк-офисе, не трогает; повтор ничего не меняет.
begin;

create temp table _ok (code text primary key, note text not null) on commit drop;
insert into _ok values
 ('90701', 'как «Пельмени смешанные, 1 кг», тесто зелёное'),
 ('90705', 'как «Киш с курицей и грибами», вместо грибов помидоры, всего 0,1 кг'),
 ('90706', 'как «Татарский пирог с говядиной и картофелем», плюс грибы 0,15 кг'),
 ('90709', 'как «Татарский пирог с курицей», плюс сыр колбасный 0,15 кг'),
 ('90710', 'как «Татарский пирог с курицей и картофелем» без курицы: грибы 0,2 кг, картофель 0,25 кг, лук 0,08 кг'),
 ('90712', 'как «Татарский пирог с капустой», плюс фарш 0,2 кг'),
 ('90714', 'как «Тарт творожный с ягодами», сверху желе: желатин 0,02 кг, сахар 0,1 кг, вишня без косточек 0,35 кг. Уточнить, остаётся ли малина 0,07 кг');

create temp table _ch on commit drop as
  select c.id, c.item_code from tandem.charts c join _ok o on o.code = c.item_code
   where c.note like 'Предварительно, проверить технологу:%' and c.updated_by is null and c.source = 'office';

-- поправленные граммы; выход - с той же долей потерь, что была у строки
create temp table _l (code text, ing text, qty numeric) on commit drop;
insert into _l values ('90705', '269', 0.1), ('90710', '250', 0.2), ('90710', '445', 0.08), ('90710', '6', 0.25), ('90712', '2716', 0.2);
update tandem.chart_lines l
   set brutto = n.qty, netto = n.qty, output = case when l.brutto > 0 then round(n.qty * l.output / l.brutto, 4) else n.qty end
  from _l n join _ch c on c.item_code = n.code
 where l.chart_id = c.id and l.ingredient_code = n.ing and l.brutto <> n.qty;

insert into tandem.chart_lines (chart_id, ingredient_code, brutto, netto, output, sort_order, note)
  select c.id, v.ing, v.qty, v.qty, v.qty, v.so, 'желе'
    from (values ('215', 0.02, 600), ('66', 0.1, 601), ('3600', 0.35, 602)) v(ing, qty, so)
    join _ch c on c.item_code = '90714' join tandem.items i on i.code = v.ing
   where not exists (select 1 from tandem.chart_lines x where x.chart_id = c.id and x.ingredient_code = v.ing and x.note = 'желе');

update tandem.charts c set note = 'Состав подтвердил технолог 04.12.2026: ' || o.note, updated_at = now()
  from _ch h join _ok o on o.code = h.item_code where c.id = h.id;

commit;
