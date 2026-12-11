-- Опт 11.12.2026 (миграция 0083): магазины, которые водитель уже ведёт на экране развоза, становятся покупателями опта.
-- Каждому - свой контрагент-покупатель (для расходной накладной) и та же строка развоза: долг остаётся в одном журнале,
-- экран развоза и страница опта видят одно и то же. Дни доставки, лимит долга, скидка, ЭСФ, телефон и адрес - пустые:
-- их заполнят в бэк-офисе (вкладка «Покупатели»). Названия не записаны в файле - берутся из базы.
-- Применять к рабочей и тестовой базам после 0083; повторный прогон ничего не меняет.
do $load$
declare who constant text := 'загрузка опта 11.12.2026'; r record; v_ca uuid; n int := 0;
begin
  if to_regclass('tandem.opt_buyers') is null then raise exception 'сначала миграция 0083'; end if;
  for r in select c.id, regexp_replace(btrim(c.name), '\s+', ' ', 'g') as name, c.sort_order
             from tandem.realization_clients c
            where c.active and btrim(coalesce(c.name, '')) <> ''
              and not exists (select 1 from tandem.opt_buyers b where b.realization_client_id = c.id)
              and not exists (select 1 from tandem.opt_buyers b where lower(b.name) = lower(regexp_replace(btrim(c.name), '\s+', ' ', 'g')))
            order by c.sort_order, c.name
  loop
    insert into tandem.counteragents (name, kind, note) values (r.name, 'customer', 'Опт: покупатель (0083)') returning id into v_ca;
    insert into tandem.opt_buyers (name, counteragent_id, realization_client_id, sort_order, created_by)
    values (r.name, v_ca, r.id, coalesce(r.sort_order, 100), who);
    n := n + 1;
  end loop;
  raise notice 'покупатели опта: добавлено %, всего %', n, (select count(*) from tandem.opt_buyers);
end $load$;
