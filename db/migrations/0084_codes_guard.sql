-- 0084: подбор PIN и кодов (14.12.2026).
--
-- 1. Вход в бэк-офис и «Сменить PIN» (tandem_office). Счётчик ошибок читался без замка и писался готовым числом:
--    пачка одновременных неверных входов засчитывалась как одна-две ошибки, и вместо пяти попыток за 15 минут их
--    было сколько угодно. Теперь строка пользователя заперта, пока считается ошибка. Пауза 0,3 с стоит до замка, а
--    не под ним: раньше 20 неверных входов разом держали соединения сервера 6 секунд, и кассы всё это время ждали.
-- 2. Коды точек, собственника и водителя (tandem_gate). Одновременные запросы не видели ошибок друг друга и
--    проверяли больше десяти кодов за 5 минут. Теперь неизвестный код проверяется по одному.
-- 3. PIN администратора, собственника, бухгалтера и технолога-бухгалтера - от 6 цифр, временный тоже (раньше - только
--    у администратора и собственника и только при собственной смене). Длина проверяется, когда PIN задают.
--    Подняли роль до такой - при первом входе программа просит новый PIN.
-- 4. Коды собственника и водителя меняются в «Пользователях» (раньше - только руками в базе): от 6 до 8 цифр, не
--    цифры подряд и не занятый. Короче 6 знаков база не принимает и при правке руками. Сами коды
--    миграция не меняет.
--
-- Правки - точечные, по тексту функций из базы на момент применения (как в 0068): чужие изменения соседних мест
-- сохраняются, повторный прогон ничего не меняет, а несовпавший образец останавливает миграцию с ошибкой.
-- Применение: docker exec -i tandem-db psql -U tandem -d tandem -1 -v ON_ERROR_STOP=1 < db/migrations/0084_codes_guard.sql

create or replace function pg_temp.patch(p_fn regprocedure, p_from text, p_to text) returns void language plpgsql as $$
declare d text := pg_get_functiondef(p_fn); n int;
begin
  if position(p_to in d) > 0 then return; end if;   -- уже применено (повторный прогон)
  n := (length(d) - length(replace(d, p_from, ''))) / length(p_from);
  if n <> 1 then raise exception '0084: образец в % встретился % раз: %', p_fn, n, left(p_from, 80); end if;
  execute replace(d, p_from, p_to);
end $$;

-- ---------------------------------------------------------------- помощники

-- Сколько цифр нужно PIN роли. Технолог-бухгалтер видит то же, что бухгалтер.
create or replace function tandem.pin_min(p_role text) returns int
 language sql immutable
as $$
  select case when p_role in ('admin', 'owner', 'accountant', 'techbuh') then 6 else 4 end
$$;

-- PIN годится - null, иначе текст отказа.
create or replace function tandem.pin_bad(p_role text, p_pin text) returns text
 language sql immutable
 set search_path to 'tandem', 'public'
as $$
  select case
    when coalesce(p_pin, '') ~ '^[0-9]+$' and length(p_pin) >= tandem.pin_min(p_role) then null
    when tandem.pin_min(p_role) = 6 then 'PIN администратора, собственника и бухгалтера - не меньше 6 цифр'
    else 'PIN - не меньше 4 цифр' end
$$;

-- Ключ счётчика заперт: 10 неверных кодов за 5 минут.
create or replace function tandem.pin_key_full(p_key text) returns boolean
 language sql stable
 set search_path to 'tandem', 'public'
as $$
  select count(*) >= 10 from tandem.pin_failures where key = p_key and at > now() - interval '5 minutes'
$$;

-- Очередь проверки кодов. Неизвестный код держит её до конца своего запроса (он короткий: дальше гейта такой код
-- ничего не открывает), поэтому следующий видит его ошибку в счётчике. Известный код ждёт тех, кто пришёл раньше, и
-- сразу освобождает очередь: кассы друг друга не ждут. Замок известного кода взят в подтранзакции, её откат его
-- снимает: повиснуть на соединении такой замок не может.
create or replace function tandem.pin_turn(p_known boolean) returns void
 language plpgsql
as $$
begin
  if not coalesce(p_known, false) then
    perform pg_advisory_xact_lock(hashtext('tandem.pin_failures'));
    return;
  end if;
  begin
    perform pg_advisory_xact_lock_shared(hashtext('tandem.pin_failures'));
    raise exception 'очередь пройдена' using errcode = 'TT084';
  exception when sqlstate 'TT084' then null;
  end;
end $$;

-- Коды собственника и водителя: короткие ли. Самих кодов в ответе нет.
create or replace function tandem.staff_codes() returns jsonb
 language sql stable
 set search_path to 'tandem', 'public'
as $$
  select jsonb_object_agg(k.kind, jsonb_build_object('short', coalesce(length(s.value), 0) < 6))
    from (values ('owner', 'owner_pin'), ('driver', 'driver_pin')) k(kind, key)
    left join tandem.settings s on s.key = k.key
$$;

create or replace function tandem.staff_code_save(payload jsonb) returns jsonb
 language plpgsql
 set search_path to 'tandem', 'public'
as $$
declare
  v_key  text := case payload->>'kind' when 'owner' then 'owner_pin' when 'driver' then 'driver_pin' end;
  v_code text := btrim(coalesce(payload->>'code', ''));
begin
  if v_key is null then return tandem.err('validation', 'Выберите, чей код меняете'); end if;
  if v_code !~ '^[0-9]{6,8}$' then return tandem.err('validation', 'Код - от 6 до 8 цифр'); end if;
  if replace(v_code, left(v_code, 1), '') = '' or position(v_code in '01234567890') > 0 or position(v_code in '09876543210') > 0 then
    return tandem.err('validation', 'Слишком простой код: не берите цифры подряд или одну и ту же цифру');
  end if;
  -- Занятость - последней, как у кода точки (store_point_save): вход на экран точки сначала сверяет код собственника
  -- и водителя, и совпадение открыло бы чужую роль.
  if exists (select 1 from tandem.settings where key in ('owner_pin', 'driver_pin', 'training_owner_pin') and key <> v_key and value = v_code)
     or exists (select 1 from tandem.points where pin = v_code) then
    return tandem.err('validation', 'Этот код уже занят - придумайте другой');
  end if;
  insert into tandem.settings (key, value) values (v_key, v_code) on conflict (key) do update set value = excluded.value;
  return jsonb_build_object('ok', true);
end $$;

-- Новый код собственника и водителя короче 6 знаков не проходит и при правке руками. Восстановление копии не задето: pg_restore целиком ставит триггеры после данных, а --data-only идёт с
-- --disable-triggers (server/README.md).
create or replace function tandem.settings_code_guard() returns trigger
 language plpgsql
as $$
begin
  if tg_op = 'UPDATE' and new.key = old.key and new.value is not distinct from old.value then return new; end if;
  if length(new.value) < 6 then
    raise exception 'Код собственника и водителя - не короче 6 знаков' using errcode = 'check_violation';
  end if;
  return new;
end $$;
-- or replace, а не drop: повторный прогон не ждёт чужих чтений настроек и не держит за собой кассы
create or replace trigger settings_code_guard before insert or update on tandem.settings
  for each row when (new.key in ('owner_pin', 'driver_pin')) execute function tandem.settings_code_guard();

revoke all on function tandem.pin_min(text) from public;
revoke all on function tandem.pin_bad(text, text) from public;
revoke all on function tandem.pin_key_full(text) from public;
revoke all on function tandem.pin_turn(boolean) from public;
revoke all on function tandem.staff_codes() from public;
revoke all on function tandem.staff_code_save(jsonb) from public;
revoke all on function tandem.settings_code_guard() from public;

-- ---------------------------------------------------------------- 1. вход в бэк-офис
select pg_temp.patch('public.tandem_office(text,jsonb)'::regprocedure,
$a$    select * into v_user from tandem.users
      where login = lower(btrim(coalesce(payload->>'login',''))) and active;
$a$,
$b$    -- 0084: пауза - до замка строки и всем одинаково. Под замком паузы складывались в очередь: пачка неверных входов
    -- держала соединения сервера секундами, и кассы ждали.
    perform pg_sleep(0.3);
    -- 0084: строка заперта до конца запроса, одновременные входы под одним логином считаются по очереди. Раньше каждый
    -- писал «прежнее число + 1», и пачка засчитывалась как одна ошибка. Записи, которые на пользователя только
    -- ссылаются (сессии, движения), такой замок не задерживает.
    select * into v_user from tandem.users
      where login = lower(btrim(coalesce(payload->>'login',''))) and active
      for no key update;
$b$);

select pg_temp.patch('public.tandem_office(text,jsonb)'::regprocedure,
$a$    if v_user.id is not null and v_user.locked_until > now() then
      perform pg_sleep(0.3);
      return tandem.err($a$,
$b$    if v_user.id is not null and v_user.locked_until > now() then
      -- 0084: под замком считается каждая попытка, верный PIN или нет: счётчик показывает размах подбора, а время
      -- ответа ничего не подсказывает. Срок замка при этом не продлевается.
      update tandem.users set failed_attempts = failed_attempts + 1 where id = v_user.id;
      return tandem.err($b$);

select pg_temp.patch('public.tandem_office(text,jsonb)'::regprocedure,
$a$        where id = v_user.id;
      end if;
      perform pg_sleep(0.3);
      return tandem.err($a$,
$b$        where id = v_user.id;
      end if;   -- 0084: пауза была здесь, под замком строки
      return tandem.err($b$);

-- ---------------------------------------------------------------- «Сменить PIN»: тот же счёт и длина по роли
select pg_temp.patch('public.tandem_office(text,jsonb)'::regprocedure,
  replace($a$    if length(v_pin) < 4 or v_pin !~ '^[0-9]+$' then
      return tandem.err('validation', 'PIN <EM> не меньше 4 цифр');
    end if;
    if v_user.role in ('admin', 'owner') and length(v_pin) < 6 then
      return tandem.err('validation', 'PIN администратора и собственника <EM> не меньше 6 цифр');
    end if;
$a$, '<EM>', chr(8212)),
  $b$    if tandem.pin_bad(v_user.role, v_pin) is not null then   -- 0084: длина - по роли
      return tandem.err('validation', tandem.pin_bad(v_user.role, v_pin));
    end if;
$b$);

select pg_temp.patch('public.tandem_office(text,jsonb)'::regprocedure,
$a$      if crypt(payload->>'old_pin', v_user.pin_hash) <> v_user.pin_hash then
$a$,
$b$      -- 0084: как у входа - пауза до замка строки, счёт под замком. Сессия сверяется заново: пятая ошибка её закрыла,
      -- и остальным запросам той же пачки PIN уже не проверяется.
      perform pg_sleep(0.3);
      perform 1 from tandem.users where id = v_user.id for no key update;
      v_user := tandem.office_session(v_token);
      if v_user.id is null then
        return tandem.err('unauthorized', 'Войдите заново');
      end if;
      if crypt(payload->>'old_pin', v_user.pin_hash) <> v_user.pin_hash then
$b$);

select pg_temp.patch('public.tandem_office(text,jsonb)'::regprocedure,
$a$          delete from tandem.sessions where user_id = v_user.id;
        end if;
        perform pg_sleep(0.3);
        return tandem.err($a$,
$b$          delete from tandem.sessions where user_id = v_user.id;
        end if;   -- 0084: пауза была здесь, под замком строки
        return tandem.err($b$);

-- ---------------------------------------------------------------- 2. коды точек, собственника и водителя
select pg_temp.patch('public.tandem_gate(text,jsonb)'::regprocedure,
$a$  if not v_svc_ok and (select count(*) from tandem.pin_failures f where f.key = v_key and f.at > now() - interval '5 minutes') >= 10 then
    return v_busy;
  end if;
$a$,
$b$  if not v_svc_ok and tandem.pin_key_full(v_key) then
    return v_busy;
  end if;
  -- 0084: очередь (см. tandem.pin_turn). Одновременные запросы не видели ошибок друг друга, и пачка проверяла больше
  -- десяти кодов. После очереди ключ сверяется ещё раз, и все счётчики ниже точные. Запертый ключ отвечает выше, без
  -- очереди: поток неверных кодов её не забивает.
  if not v_service and v_pin <> '' then
    perform tandem.pin_turn(v_point_ok or v_staff);
    if tandem.pin_key_full(v_key) then
      return v_busy;
    end if;
  end if;
$b$);

-- ---------------------------------------------------------------- 3. «Пользователи»: длина PIN по роли
select pg_temp.patch('tandem.office_users(text,jsonb,tandem.users)'::regprocedure,
  replace($a$      if v_pin is null or length(v_pin) < 4 or v_pin !~ '^[0-9]+$' then
        return tandem.err('validation', 'PIN <EM> не меньше 4 цифр');
      end if;
$a$, '<EM>', chr(8212)),
  $b$      if tandem.pin_bad(v_role, v_pin) is not null then   -- 0084: длина - по роли, у временного PIN тоже
        return tandem.err('validation', tandem.pin_bad(v_role, v_pin));
      end if;
$b$);

select pg_temp.patch('tandem.office_users(text,jsonb,tandem.users)'::regprocedure,
$a$        must_change_pin = case when v_train then false else must_change_pin end where id = v_id;
$a$,
$b$        -- 0084: роль подняли до той, где PIN длиннее. Длину нынешнего PIN по хэшу не узнать, поэтому при первом входе
        -- программа просит новый. У учебной учётки PIN не меняется.
        must_change_pin = case when coalesce(v_train, training) then false
                               when tandem.pin_min(v_role) > tandem.pin_min(role) then true
                               else must_change_pin end where id = v_id;
$b$);

select pg_temp.patch('tandem.office_users(text,jsonb,tandem.users)'::regprocedure,
  replace($a$    if length(v_pin) < 4 or v_pin !~ '^[0-9]+$' then return tandem.err('validation', 'PIN <EM> не меньше 4 цифр'); end if;
$a$, '<EM>', chr(8212)),
  $b$    select role into v_role from tandem.users where id = v_id;   -- 0084: длина - по роли того, кому сбрасывают
    if tandem.pin_bad(v_role, v_pin) is not null then return tandem.err('validation', tandem.pin_bad(v_role, v_pin)); end if;
$b$);

-- ---------------------------------------------------------------- 4. «Пользователи»: коды собственника и водителя
select pg_temp.patch('tandem.office_users(text,jsonb,tandem.users)'::regprocedure,
$a$      'can_manage_admins', v_user.role = 'admin');
$a$,
$b$      'can_manage_admins', v_user.role = 'admin')
      -- 0084: короткие ли коды собственника и водителя (самих кодов нет); учебной учётке - ничего
      || case when v_user.training then '{}'::jsonb else jsonb_build_object('codes', tandem.staff_codes()) end;
$b$);

select pg_temp.patch('tandem.office_users(text,jsonb,tandem.users)'::regprocedure,
$a$  return tandem.err('unknown_action', 'Неизвестное действие: ' || action);
$a$,
$b$  -- 0084: код собственника и водителя. Право - как на весь раздел: администратор и собственник, учебным - нет.
  if action = 'user_code_save' then
    return tandem.staff_code_save(payload);
  end if;

  return tandem.err('unknown_action', 'Неизвестное действие: ' || action);
$b$);
