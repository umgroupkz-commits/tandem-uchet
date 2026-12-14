-- 0085: чужие неверные коды больше не останавливают кассу, которая уже работала (14.12.2026).
--
-- Было: 10 неверных кодов точки за 5 минут закрывали её для всех, верный код тоже получал «подождите» (0068: иначе
-- ответ подсказывал бы, какой код верный). Список точек открыт, поэтому держать точку закрытой мог кто угодно.
-- Теперь: устройство, где этим самым кодом уже входили, замок пропускает. Доказательство - пропуск: HMAC кода и номера
-- устройства с ключом базы. Прокси своего сервера кладёт его в куку (server/proxy.mjs) и присылает сюда в payload._dev.
-- То же с кодами собственника и водителя: их закрывает общий замок 'master', его запирали ошибки на любой точке.
--
-- Подбору это не помогает:
-- - незнакомое устройство во время замка по-прежнему слышит «подождите» на любой код;
-- - пропуск действует только вместе с тем кодом, за который выдан. Сменили код - старый пропуск ни к чему не подходит;
-- - с самого узнанного устройства верный код во время замка от неверного отличим, поэтому у каждого устройства свой счёт:
--   десять попыток за 5 минут, дальше оно как незнакомое. Остальным устройствам эти ошибки не мешают.
--
-- Правки - точечные, по тексту функции из базы на момент применения (как в 0068 и 0084). Нужна 0084.
-- Применение: docker exec -i tandem-db psql -U tandem -d tandem -1 -v ON_ERROR_STOP=1 < db/migrations/0085_device_pass.sql

create or replace function pg_temp.patch(p_fn regprocedure, p_from text, p_to text) returns void language plpgsql as $$
declare d text := pg_get_functiondef(p_fn); n int;
begin
  if position(p_to in d) > 0 then return; end if;   -- уже применено (повторный прогон)
  n := (length(d) - length(replace(d, p_from, ''))) / length(p_from);
  if n <> 1 then raise exception '0085: образец в % встретился % раз: %', p_fn, n, left(p_from, 80); end if;
  execute replace(d, p_from, p_to);
end $$;

-- Пропуск устройства p_id для кода p_pin. Ключ у каждой базы свой, случайный. Здесь он заводится сразу (последняя строка
-- файла): рабочий и запасной сервер должны иметь один и тот же. В снимок схемы и начальные данные он не попадает - на
-- новом сервере функция заведёт его сама при первом коде.
create or replace function tandem.device_pass(p_id text, p_pin text) returns text
 language plpgsql
 set search_path to 'tandem', 'public', 'extensions'
as $$
declare v_key text;
begin
  select value into v_key from tandem.settings where key = 'device_key';
  if v_key is null then
    insert into tandem.settings (key, value) values ('device_key', encode(gen_random_bytes(32), 'hex')) on conflict (key) do nothing;
    select value into v_key from tandem.settings where key = 'device_key';
  end if;
  return substr(encode(hmac(p_id || ':' || p_pin, v_key, 'sha256'), 'hex'), 1, 32);
end $$;

-- Кука - «номер.пропуск.пропуск…». Отсюда выходят только пропуска, которые подходят к действующим кодам; пусто - устройство
-- незнакомое. Придумать номер или пропуск нельзя: номер выдаёт база, пропуск без её ключа не посчитать.
create or replace function tandem.device_passes(p_dev text) returns text[]
 language plpgsql
 set search_path to 'tandem', 'public'
as $$
declare v_dev text[] := string_to_array(p_dev, '.');
begin
  if coalesce(cardinality(v_dev), 0) < 2 then return '{}'; end if;
  return array(
    select t.pass from unnest(v_dev[2:]) with ordinality t(pass, n)
     where t.pass in (
       select tandem.device_pass(v_dev[1], c.code)
         from (select pin from tandem.points where active
               union select value from tandem.settings where key in ('owner_pin', 'driver_pin', 'training_owner_pin')) c(code))
     order by t.n);
end $$;

-- Вход заперт: пропустить ли это устройство. Спрашивают один раз за запрос и только при замке. Попытка без подходящего
-- пропуска считается устройству, верный в ней код или нет: иначе верный отвечал бы заметно быстрее. Счёт - под той же
-- очередью, что и остальные (0084), поэтому пачка одновременных запросов проверяет не больше десяти кодов.
create or replace function tandem.device_known(p_dev text, p_pin text, p_right boolean) returns boolean
 language plpgsql
 set search_path to 'tandem', 'public'
as $$
declare
  v_passes text[] := tandem.device_passes(p_dev);
  v_id     text := split_part(p_dev, '.', 1);
  v_key    text := 'dev:' || v_id;
  v_hit    boolean;
begin
  if coalesce(p_pin, '') = '' or cardinality(v_passes) = 0 or tandem.pin_key_full(v_key) then return false; end if;
  v_hit := coalesce(p_right, false) and tandem.device_pass(v_id, p_pin) = any (v_passes);
  perform tandem.pin_turn(v_hit);
  if tandem.pin_key_full(v_key) then return false; end if;
  if not v_hit then
    insert into tandem.pin_failures (key) values (v_key);
  end if;
  return v_hit;
end $$;

-- Верный код принят: новое значение куки, либо null - пропуск для этого кода у устройства уже есть. Незнакомому даётся
-- новый номер, присланный не берётся; пропуска сменённых кодов отбрасываются.
create or replace function tandem.device_add(p_dev text, p_pin text) returns text
 language plpgsql
 set search_path to 'tandem', 'public', 'extensions'
as $$
declare
  v_dev    text[] := string_to_array(p_dev, '.');
  v_passes text[];
  v_id     text := v_dev[1];
begin
  if coalesce(tandem.device_pass(v_id, p_pin) = any (v_dev[2:]), false) then return null; end if;
  v_passes := tandem.device_passes(p_dev);
  if cardinality(v_passes) = 0 then v_id := encode(gen_random_bytes(8), 'hex'); end if;
  return array_to_string((array[v_id, tandem.device_pass(v_id, p_pin)] || v_passes)[1:7], '.');   -- не больше шести кодов
end $$;

do $$ declare f regprocedure; begin
  foreach f in array array['tandem.device_pass(text,text)', 'tandem.device_passes(text)', 'tandem.device_known(text,text,boolean)',
                           'tandem.device_add(text,text)']::regprocedure[] loop
    execute format('revoke all on function %s from public', f);
  end loop;
end $$;

-- ---------------------------------------------------------------- гейт
select pg_temp.patch('public.tandem_gate(text,jsonb)'::regprocedure,
$a$  v_train_ok boolean := false;   -- 0048: верный учебный код сводки (training_owner_pin)
begin
$a$,
$b$  v_train_ok boolean := false;   -- 0048: верный учебный код сводки (training_owner_pin)
  v_known    boolean := false;   -- 0085: вход заперт, но с этого устройства этим кодом уже входили
  v_dev      text;               -- 0085: новое значение куки устройства
begin
$b$);

-- Замок 1: ключ запроса, до очереди и после неё
select pg_temp.patch('public.tandem_gate(text,jsonb)'::regprocedure,
$a$  if not v_svc_ok and tandem.pin_key_full(v_key) then
    return v_busy;
  end if;
$a$,
$b$  -- 0085: каждый замок (1-3) сначала спрашивает, узнанное ли это устройство (tandem.device_known): ему чужие ошибки не мешают.
  if not v_svc_ok and tandem.pin_key_full(v_key) then
    v_known := tandem.device_known(payload->>'_dev', v_pin, v_point_ok or v_staff);
    if not v_known then
      return v_busy;
    end if;
  end if;
$b$);

select pg_temp.patch('public.tandem_gate(text,jsonb)'::regprocedure,
$a$  if not v_service and v_pin <> '' then
    perform tandem.pin_turn(v_point_ok or v_staff);
    if tandem.pin_key_full(v_key) then
      return v_busy;
    end if;
  end if;
$a$,
$b$  if not v_service and v_pin <> '' and not v_known then
    perform tandem.pin_turn(v_point_ok or v_staff);
    if tandem.pin_key_full(v_key) then
      v_known := tandem.device_known(payload->>'_dev', v_pin, v_point_ok or v_staff);
      if not v_known then
        return v_busy;
      end if;
    end if;
  end if;
$b$);

-- Замок 2: адрес
select pg_temp.patch('public.tandem_gate(text,jsonb)'::regprocedure,
$a$  if not v_svc_ok and not v_point_ok and tandem.pin_ip_blocked(v_ip) then
    if not v_service and v_pin <> '' and v_key <> '-' and not v_staff then
      insert into tandem.pin_failures (key, ip) values (v_key, v_ip), ('master', v_ip);
    end if;
    return jsonb_build_object('ok', false, 'error', 'Слишком много неверных кодов с этого адреса. Подождите 10 минут', 'code', 'throttled');
  end if;
$a$,
$b$  if not v_svc_ok and not v_point_ok and not v_known and tandem.pin_ip_blocked(v_ip) then
    v_known := tandem.device_known(payload->>'_dev', v_pin, v_staff);
    if not v_known then
      if not v_service and v_pin <> '' and v_key <> '-' and not v_staff then
        insert into tandem.pin_failures (key, ip) values (v_key, v_ip), ('master', v_ip);
      end if;
      return jsonb_build_object('ok', false, 'error', 'Слишком много неверных кодов с этого адреса. Подождите 10 минут', 'code', 'throttled');
    end if;
  end if;
$b$);

-- Замок 3: общий
select pg_temp.patch('public.tandem_gate(text,jsonb)'::regprocedure,
$a$  if not v_service and not v_point_ok
     and (select count(*) from tandem.pin_failures f where f.key = 'master' and f.at > now() - interval '5 minutes') >= 10 then
    if v_pin <> '' and v_key <> '-' and not v_staff then
      insert into tandem.pin_failures (key, ip) values (v_key, v_ip), ('master', v_ip);
    end if;
    return v_busy;
  end if;
$a$,
$b$  if not v_service and not v_point_ok and not v_known
     and (select count(*) from tandem.pin_failures f where f.key = 'master' and f.at > now() - interval '5 minutes') >= 10 then
    v_known := tandem.device_known(payload->>'_dev', v_pin, v_staff);
    if not v_known then
      if v_pin <> '' and v_key <> '-' and not v_staff then
        insert into tandem.pin_failures (key, ip) values (v_key, v_ip), ('master', v_ip);
      end if;
      return v_busy;
    end if;
  end if;
$b$);

select pg_temp.patch('public.tandem_gate(text,jsonb)'::regprocedure,
$a$    delete from tandem.pin_failures where at < now() - interval '1 day';
  end if;
  return v_res;
end $a$,
$b$    delete from tandem.pin_failures where at < now() - interval '1 day';
  end if;
  -- 0085: верный код с нового устройства - отдать пропуск. Просит его только прокси (payload._dev): он кладёт значение в
  -- куку и убирает из ответа.
  if (v_point_ok or v_staff) and payload ? '_dev' and (v_res->>'ok') = 'true' then
    v_dev := tandem.device_add(payload->>'_dev', v_pin);
    if v_dev is not null then
      v_res := v_res || jsonb_build_object('_dev', v_dev);
    end if;
  end if;
  return v_res;
end $b$);

-- ---------------------------------------------------------------- сводка собственника: подписи счётчиков
select pg_temp.patch('tandem.owner_dashboard(date,date,text[],boolean,date)'::regprocedure,
$a$после 10 ошибок за 5 минут вход собственника и водителя закрывается на 5 минут'
$a$,
$b$после 10 ошибок за 5 минут вход собственника и водителя с новых устройств закрывается на 5 минут'
            when f.key like 'dev:%' then 'попытки во время замка с устройства, где раньше входили верным кодом'
$b$);

do $$ begin perform tandem.device_pass('-', '-'); end $$;   -- завести ключ базы
