-- «Пирог шоколадный» (3386) в меню заказов Енешки за 4 500 ₸: цену клиент подтвердил 04.12.2026. В прайсе Instagram он был
-- «Пирог шоколадный с вишней» за 6 000 (90719, выключен в 2026-12-04-eneshka-menu-bota.sql); раздел и порядок - от той строки.
-- Применять к рабочей и тестовой базам; повторный прогон ничего не меняет.
insert into tandem.order_menu (item_code, title_ru, title_kz, unit_label, price, min_qty, step, section, ready_kind,
                               price_checked_by, price_checked_at, sort_order, active, updated_at, updated_by)
select '3386', 'Пирог шоколадный', 'Шоколад бәліші', m.unit_label, 4500, m.min_qty, m.step, m.section, m.ready_kind,
       'ответ клиента 04.12.2026', now(), m.sort_order, true, now(), 'ответ клиента 04.12.2026'
  from tandem.order_menu m join tandem.items i on i.code = '3386' and i.active and i.for_sale
 where m.item_code = '90719'
on conflict (item_code) do nothing;
