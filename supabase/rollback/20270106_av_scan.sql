-- Undo of 20270106_av_scan.sql: the virus scan gate, its queue and the scanner list go; the four access functions are as before.
create or replace function public.lesson_file_may_read(p_path text) returns boolean language sql stable security definer set search_path to '' as $$
  select exists (select 1 from public.lesson_files f where f.path = p_path and (f.teacher_id = (select auth.uid())
    or (f.scan = 'checked'
      and exists (select 1 from public.lesson_file_shares s join public.bookings b on b.class_id = s.class_id where s.file_id = f.id and b.learner_id = (select auth.uid()) and b.status = 'booked')
      and exists (select 1 from public.lesson_file_access a where a.file_id = f.id and a.user_id = (select auth.uid()) and a.at > now() - interval '3 minutes'))));
$$;
create or replace function public.lesson_file_open(p_file uuid) returns jsonb language plpgsql security definer set search_path to '' as $$
declare me uuid := auth.uid(); f public.lesson_files;
begin
  select * into f from public.lesson_files where id = p_file;
  if me is null or f.id is null or not public.market_on(me) then raise exception 'This file is not open to you.'; end if;
  if f.teacher_id <> me and not (f.scan = 'checked' and exists (select 1 from public.lesson_file_shares s join public.bookings b on b.class_id = s.class_id where s.file_id = f.id and b.learner_id = me and b.status = 'booked')) then raise exception 'This file is not open to you.'; end if;
  insert into public.lesson_file_access (file_id, teacher_id, user_id, own) values (f.id, f.teacher_id, me, f.teacher_id = me);
  return jsonb_build_object('path', f.path, 'seconds', (select link_seconds from public.lesson_limits));
end $$;
create or replace function public.lesson_file_share(p_file uuid, p_class uuid, p_on boolean) returns void language plpgsql security definer set search_path to '' as $$
declare me uuid := auth.uid();
begin
  if not public.market_on((select auth.uid())) or not exists (select 1 from public.lesson_files f where f.id = p_file and f.teacher_id = me) or not exists (select 1 from public.classes c where c.id = p_class and c.teacher_id = me) then raise exception 'You can share only your own files with your own classes.'; end if;
  if p_on and not exists (select 1 from public.lesson_files f where f.id = p_file and f.scan = 'checked') then raise exception 'This file has not passed the safety check yet, so it cannot be shared.'; end if;
  if p_on then insert into public.lesson_file_shares (file_id, class_id) values (p_file, p_class) on conflict do nothing;
  else delete from public.lesson_file_shares where file_id = p_file and class_id = p_class; end if;
end $$;
create or replace function public.lesson_files_for_me() returns jsonb language sql stable security definer set search_path to '' as $$
  select case when (select auth.uid()) is null or not public.market_on((select auth.uid())) then '[]'::jsonb else coalesce((select jsonb_agg(x order by x ->> 'class', x ->> 'name') from (
    select distinct jsonb_build_object('id', f.id, 'path', f.path, 'name', f.name, 'mime', f.mime, 'size', f.size, 'class', c.title, 'teacher', t.full_name) x
    from public.lesson_file_shares s join public.lesson_files f on f.id = s.file_id join public.classes c on c.id = s.class_id join public.teachers t on t.id = f.teacher_id
    where f.scan = 'checked' and exists (select 1 from public.bookings b where b.class_id = s.class_id and b.learner_id = (select auth.uid()) and b.status = 'booked')) q), '[]'::jsonb) end;
$$;
drop function public.av_retry(uuid,text); drop function public.av_scanner_save(uuid,text,text,boolean,text); drop function public.av_settings_save(boolean,integer,integer,integer,integer,text); drop function public.av_status(); drop function public.av_result(uuid,uuid,text,text,date,text); drop function public.av_claim(uuid,text,date); drop function public.lesson_file_released(text,text);
drop table public.av_scanners;
alter table public.lesson_limits drop column av_required, drop column av_max_db_age_days, drop column av_timeout_seconds, drop column av_max_tries, drop column av_batch;
alter table public.lesson_files drop column av, drop column av_note, drop column av_engine, drop column av_db_date, drop column av_at, drop column av_tries, drop column av_claimed_at, drop column av_by;
