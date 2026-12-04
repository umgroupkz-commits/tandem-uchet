-- Склады точек - те, на которые кухня отгружает в iiko (клиент подтвердил 04.12.2026, 17:47: «Верно, мы добавили еще КМК профиль»).
-- Столовая Университета: «Кухня ВТУЗ» вместо «Кухня Университет»; буфет в колледже: «Буфет Мичурина 49» вместо «Буфет Универ»;
-- отдел Аян: «Буфеты ВТУЗ» вместо «БуфетАян отдел». Прежние три выключены: по накладным с 1 сентября на них не отгружали ни разу.
-- Склад КМК заведён у нас (в iiko склада нет, есть получатель накладных «КМК профиль») - назван так же, чтобы заведующая узнала.
-- Движений и остатков на этих складах ещё нет, иначе загрузка остановится. Обе базы; повтор ничего не меняет. Нужна миграция 0078:
-- без неё обновление из iiko включит выключенные склады обратно.
begin;

create temp table _s (point text primary key, bylo uuid not null, stalo uuid not null) on commit drop;
insert into _s values
 ('univer_s', '10dfab8b-e048-4b33-8288-be5a37ca6e8d', '713b40a4-a0ff-4f19-9708-1b7f02f3664c'),
 ('univer_b', '33bffa24-2849-489b-bb85-5d4e6715eba6', '917075bd-d3fd-435f-b7aa-4a143b38ff07'),
 ('aian',     'd807c498-6496-4ad2-be05-1caff6794868', '0ff479a6-2557-4040-a4e2-6b93380ea0ea');
-- точку, которой склад уже сменили в бэк-офисе, не трогаем
delete from _s using tandem.points p where p.id = _s.point and p.default_store_id is distinct from _s.bylo;

do $chk$ declare v text; begin
  select string_agg(s.name, ', ') into v from tandem.stores s join _s on s.id in (_s.bylo, _s.stalo)
   where exists (select 1 from tandem.stock_moves m where m.store_id = s.id)
      or exists (select 1 from tandem.documents d where s.id in (d.store_from, d.store_to));
  if v is not null then raise exception 'на складах уже есть документы, перепривязывать вслепую нельзя: %', v; end if;
  select string_agg(s.name || ' - ' || s.point_id, ', ') into v from tandem.stores s join _s on s.id = _s.stalo where s.point_id is not null and s.point_id <> _s.point;
  if v is not null then raise exception 'склад уже привязан к другой точке: %', v; end if;
  if (select count(*) from _s join tandem.stores s on s.id = _s.stalo and s.active) <> (select count(*) from _s) then raise exception 'нового склада нет в базе или он выключен'; end if;
end $chk$;

update tandem.stores s set point_id = _s.point from _s where s.id = _s.stalo;
update tandem.points p set default_store_id = _s.stalo from _s where p.id = _s.point;
update tandem.stores s set point_id = null, active = false from _s where s.id = _s.bylo;
update tandem.stores set name = 'КМК профиль' where point_id = 'kmk' and iiko_id is null and name = 'Буфет КМК';

commit;
