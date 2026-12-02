-- Магазин Енешки, 02.12.2026. Повторный прогон ничего не меняет.
-- Применять к рабочей и тестовой базам; данные - только коды позиций.
--
-- 1. Техкарты самсы татарской в пачках 0,7 кг. Позиции 90702 и 90703 заведены по прайсу Instagram без карт; 01.12
--    клиент прислал карты iiko № 03748 «Мини самса с гов тат 0,7сырой» и № 03747 «Самса мини с курицей 07кг песочная
--    сырая» (в учёте - 3858 и 3857, карты с 19.11.2026). Карта пачки ссылается на блюдо iiko, а не копирует состав:
--    поправят карту в iiko или в учёте - расход пачки изменится сам (раскладка до сырья, 0070).
-- 2. «Частые» на кассе и в отчёте магазина - как быстрая панель iikoFront на фото от 30.11.2026 (24 кнопки, по столбцам).
--    Было: 40 позиций по продажам июля, из них 15 - реализация, которой на кассе магазина с 27.11 нет. Видимые прежние
--    остаются следом, невидимые уходят.
begin;

insert into tandem.charts (item_code, date_from, output_amount, note, source)
select v.code, date '2026-11-19', 1, v.note, 'office'
  from (values ('90702', '3858', 'По техкарте iiko № 03748 (прислана 01.12.2026)'), ('90703', '3857', 'По техкарте iiko № 03747 (прислана 01.12.2026)')) v(code, src, note)
 where exists (select 1 from tandem.items i where i.code = v.code) and tandem.active_chart(v.src, date '2026-12-01') is not null
   and not exists (select 1 from tandem.charts c where c.item_code = v.code);

insert into tandem.chart_lines (chart_id, ingredient_code, brutto, netto, output, sort_order)
select c.id, v.src, 1, 1, 1, 0
  from (values ('90702', '3858'), ('90703', '3857')) v(code, src)
  join tandem.charts c on c.item_code = v.code and c.source = 'office' and c.date_from = date '2026-11-19'
 where not exists (select 1 from tandem.chart_lines l where l.chart_id = c.id);

create temp table _quick (item_code text primary key, rk int) on commit drop;
insert into _quick values
 ('1552', 1), ('2892', 2), ('1189', 3), ('1191', 4), ('1193', 5), ('451', 6), ('635', 7), ('636', 8),
 ('1205', 9), ('673', 10), ('857', 11), ('654', 12), ('1218', 13), ('858', 14), ('860', 15), ('646', 16),
 ('645', 17), ('647', 18), ('653', 19), ('1227', 20), ('1230', 21), ('1271', 22), ('649', 23), ('658', 24);

do $chk$
declare n int;
begin
  select count(*) into n from _quick q join tandem.items i on i.code = q.item_code and i.active and i.for_sale
    join tandem.points p on p.id = 'eneshka' and i.category = any(p.item_categories);
  if n <> 24 then raise exception 'быстрая панель: на кассе Енешки видно % позиций из 24', n; end if;
end $chk$;

create temp table _rank on commit drop as
  select q.item_code, q.rk as rank, 'iikofront_panel_2026_11_30'::text as source, false as in_short_list from _quick q
  union all
  select r.item_code, (24 + row_number() over (order by r.rank, r.item_code))::int, r.source, r.in_short_list
    from tandem.item_rank r join tandem.items i on i.code = r.item_code and i.active and i.for_sale
    join tandem.points p on p.id = r.point_id and (coalesce(cardinality(p.item_categories), 0) = 0 or i.category = any(p.item_categories))
   where r.point_id = 'eneshka' and not exists (select 1 from _quick q where q.item_code = r.item_code);

delete from tandem.item_rank where point_id = 'eneshka';
insert into tandem.item_rank (point_id, item_code, rank, source, in_short_list) select 'eneshka', item_code, rank, source, in_short_list from _rank;

commit;
