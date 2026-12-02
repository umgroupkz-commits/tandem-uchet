-- 0075: оплаты делят по банкам, а не по способу (решено с клиентом 30.11.2026). Терминал Народного принимает и QR, и
-- карты, Kaspi - QR, карту и переводы; деньги приходят на счёт банка, и выписка идёт по счёту, а не по способу оплаты.
-- На экранах три канала: «Наличные», «Kaspi», «Народный». Колонки и ключи оплаты прежние (на них отчёты, чеки, бот и
-- фискальный модуль), меняется смысл: kaspi_qr - всё, что пришло на Kaspi, card - терминал Народного; transfer остаётся
-- у старых отчётов и чеков и считается вместе с Kaspi.
-- - v_daily: расхождение «Kaspi» = kaspi_qr + transfer - qr_statement, «Народный» = card - tr_statement (было: QR и
--   переводы отдельно, карта не сверялась совсем).
-- - Отказ save_report называет поля новыми именами.
-- Webkassa не тронута: Kaspi уходит в чек мобильным платежом (4), Народный - картой (1).

do $mig$
declare
  v text; n int;
  q1 constant text := 'r.kaspi_qr - r.qr_statement';
  q2 constant text := 'r.kaspi_qr + r.transfer - r.qr_statement';
  t1 constant text := 'r.transfer - r.tr_statement';
  t2 constant text := 'r.card - r.tr_statement';
  s1 constant text := $r$(1, 'Наличные'::text, payload->>'cash'), (2, 'Kaspi QR', payload->>'kaspi_qr'),
        (3, 'Перевод на счёт', payload->>'transfer'), (4, 'Карта через терминал', payload->>'card'),
        (5, 'QR по выписке', payload->>'qr_statement'), (6, 'Переводы по выписке', payload->>'tr_statement'),$r$;
  s2 constant text := $r$(1, 'Наличные'::text, payload->>'cash'), (2, 'Kaspi', payload->>'kaspi_qr'),   /* 0075 */
        (3, 'Перевод', payload->>'transfer'), (4, 'Народный', payload->>'card'),
        (5, 'Kaspi по выписке', payload->>'qr_statement'), (6, 'Народный по выписке', payload->>'tr_statement'),$r$;
  f regprocedure;
begin
  -- представление
  v := pg_get_viewdef('tandem.v_daily'::regclass, true);
  if position(q2 in v) = 0 then
    n := (length(v) - length(replace(v, q1, ''))) / length(q1);
    if n <> 1 then raise exception '0075: v_daily, расхождение Kaspi: найдено %, ждали 1', n; end if;
    v := replace(v, q1, q2);
    n := (length(v) - length(replace(v, t1, ''))) / length(t1);
    if n <> 1 then raise exception '0075: v_daily, расхождение Народный: найдено %, ждали 1', n; end if;
    v := replace(v, t1, t2);
    execute 'create or replace view tandem.v_daily as ' || v;
  end if;

  -- подписи полей в отказе save_report: функция, где они записаны, находится по самому тексту
  select p.oid::regprocedure into f from pg_proc p join pg_namespace s on s.oid = p.pronamespace
   where s.nspname in ('tandem', 'public') and p.prokind = 'f' and position('''Карта через терминал'', payload->>''card''' in p.prosrc) > 0;
  if f is not null then
    v := pg_get_functiondef(f);
    n := (length(v) - length(replace(v, s1, ''))) / length(s1);
    if n <> 1 then raise exception '0075: подписи полей в %: найдено %, ждали 1', f, n; end if;
    execute replace(v, s1, s2);
  elsif not exists (select 1 from pg_proc p join pg_namespace s on s.oid = p.pronamespace
                     where s.nspname in ('tandem', 'public') and p.prokind = 'f' and position('''Народный по выписке'', payload->>''tr_statement''' in p.prosrc) > 0) then
    raise exception '0075: функция с подписями полей отчёта не найдена';
  end if;
end $mig$;
