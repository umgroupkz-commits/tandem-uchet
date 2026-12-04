-- 0078: склад, выключенный в бэк-офисе, обновление справочников из iiko больше не включает (04.12.2026).
-- Перенос писал active = not deleted, и склады, которыми никто не пользуется («Кухня Университет», «Буфет Универ»,
-- «БуфетАян отдел»), вернулись бы в списки накануне старта, рядом с настоящими. Теперь перенос только выключает:
-- удалённый в iiko склад гаснет, а включить обратно можно в бэк-офисе («Склады»). Имя и организация обновляются, как раньше.
do $mig$
declare
  v text; n int;
  a constant text := $r$update tandem.stores s set name = inc.name, organization_id = inc.org, active = not inc.deleted$r$;
  b constant text := $r$update tandem.stores s set name = inc.name, organization_id = inc.org, active = s.active and not inc.deleted   /* 0078 */$r$;
begin
  v := pg_get_functiondef('public.tandem_migrate(text,text,jsonb)'::regprocedure);
  if position('/* 0078 */' in v) = 0 then
    n := (length(v) - length(replace(v, a, ''))) / length(a);
    if n <> 1 then raise exception '0078: в tandem_migrate перенос складов найден % раз', n; end if;
    execute replace(v, a, b);
  end if;
end $mig$;
