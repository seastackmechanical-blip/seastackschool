-- Virus scanning queue for lesson files (14 Dec 2026). Server side only; the scanner itself (ClamAV) runs elsewhere and can be moved without changes here.
-- Two separate gates: 'scan' is our own file type and structure check (NOT antivirus); 'av' is the result of a real virus scanner.
-- While av_required is off (the start value) nothing changes. Once the boss turns it on, a file opens for students only when BOTH gates pass.
-- Fail closed: no scanner, a scanner that is offline, definitions that are too old, a time-out or an unclear answer all leave the file in quarantine.
-- A clean virus scan never lifts another restriction: a blocked file stays blocked, and sharing, booking and the access record are still needed.
-- A scanner is known by its public key (no shared secret). The scan-queue server function checks its signature, then calls these functions.
-- Undo: supabase/rollback/20270106_av_scan.sql
alter table public.lesson_files add column av text not null default 'waiting' check (av in ('waiting','clean','infected','error')),
  add column av_note text not null default '', add column av_engine text, add column av_db_date date, add column av_at timestamptz, add column av_tries integer not null default 0, add column av_claimed_at timestamptz, add column av_by uuid;
alter table public.lesson_limits add column av_required boolean not null default false,
  add column av_max_db_age_days integer not null default 3 check (av_max_db_age_days between 1 and 30),
  add column av_timeout_seconds integer not null default 120 check (av_timeout_seconds between 30 and 3600),
  add column av_max_tries integer not null default 3 check (av_max_tries between 1 and 20),
  add column av_batch integer not null default 5 check (av_batch between 1 and 50);
create table public.av_scanners (
  id uuid primary key default gen_random_uuid(), name text not null check (char_length(name) between 2 and 80),
  public_key text not null unique check (char_length(public_key) between 40 and 200),      -- Ed25519 public key, base64. Not a secret.
  active boolean not null default true, last_seen timestamptz, last_engine text, last_db_date date, scanned bigint not null default 0, created_at timestamptz not null default now());
alter table public.av_scanners enable row level security; revoke all on public.av_scanners from public, anon, authenticated;
create function public.lesson_file_released(p_scan text, p_av text) returns boolean language sql stable security definer set search_path to '' as $$
  select p_scan = 'checked' and (p_av = 'clean' or not coalesce((select av_required from public.lesson_limits limit 1), false));
$$;
-- the four places that decide whether a student may have a file now ask both gates
create or replace function public.lesson_file_may_read(p_path text) returns boolean language sql stable security definer set search_path to '' as $$
  select exists (select 1 from public.lesson_files f where f.path = p_path and (f.teacher_id = (select auth.uid())
    or (public.lesson_file_released(f.scan, f.av)
      and exists (select 1 from public.lesson_file_shares s join public.bookings b on b.class_id = s.class_id where s.file_id = f.id and b.learner_id = (select auth.uid()) and b.status = 'booked')
      and exists (select 1 from public.lesson_file_access a where a.file_id = f.id and a.user_id = (select auth.uid()) and a.at > now() - interval '3 minutes'))));
$$;
create or replace function public.lesson_file_open(p_file uuid) returns jsonb language plpgsql security definer set search_path to '' as $$
declare me uuid := auth.uid(); f public.lesson_files;
begin
  select * into f from public.lesson_files where id = p_file;
  if me is null or f.id is null or not public.market_on(me) then raise exception 'This file is not open to you.'; end if;
  if f.teacher_id <> me and not (public.lesson_file_released(f.scan, f.av) and exists (select 1 from public.lesson_file_shares s join public.bookings b on b.class_id = s.class_id where s.file_id = f.id and b.learner_id = me and b.status = 'booked')) then raise exception 'This file is not open to you.'; end if;
  insert into public.lesson_file_access (file_id, teacher_id, user_id, own) values (f.id, f.teacher_id, me, f.teacher_id = me);
  return jsonb_build_object('path', f.path, 'seconds', (select link_seconds from public.lesson_limits));
end $$;
create or replace function public.lesson_file_share(p_file uuid, p_class uuid, p_on boolean) returns void language plpgsql security definer set search_path to '' as $$
declare me uuid := auth.uid();
begin
  if not public.market_on((select auth.uid())) or not exists (select 1 from public.lesson_files f where f.id = p_file and f.teacher_id = me) or not exists (select 1 from public.classes c where c.id = p_class and c.teacher_id = me) then raise exception 'You can share only your own files with your own classes.'; end if;
  if p_on and not exists (select 1 from public.lesson_files f where f.id = p_file and public.lesson_file_released(f.scan, f.av)) then raise exception 'This file has not passed the safety check yet, so it cannot be shared.'; end if;
  if p_on then insert into public.lesson_file_shares (file_id, class_id) values (p_file, p_class) on conflict do nothing;
  else delete from public.lesson_file_shares where file_id = p_file and class_id = p_class; end if;
end $$;
create or replace function public.lesson_files_for_me() returns jsonb language sql stable security definer set search_path to '' as $$
  select case when (select auth.uid()) is null or not public.market_on((select auth.uid())) then '[]'::jsonb else coalesce((select jsonb_agg(x order by x ->> 'class', x ->> 'name') from (
    select distinct jsonb_build_object('id', f.id, 'path', f.path, 'name', f.name, 'mime', f.mime, 'size', f.size, 'class', c.title, 'teacher', t.full_name) x
    from public.lesson_file_shares s join public.lesson_files f on f.id = s.file_id join public.classes c on c.id = s.class_id join public.teachers t on t.id = f.teacher_id
    where public.lesson_file_released(f.scan, f.av) and exists (select 1 from public.bookings b where b.class_id = s.class_id and b.learner_id = (select auth.uid()) and b.status = 'booked')) q), '[]'::jsonb) end;
$$;
-- the scanner asks for work. Each file goes to one scanner at a time; a file that timed out is offered again, up to the set number of tries.
create function public.av_claim(p_scanner uuid, p_engine text, p_db_date date) returns jsonb language plpgsql security definer set search_path to '' as $$
declare l public.lesson_limits; out jsonb;
begin
  select * into l from public.lesson_limits limit 1;
  update public.av_scanners set last_seen = now(), last_engine = left(coalesce(p_engine, ''), 80), last_db_date = p_db_date where id = p_scanner and active;
  if not found then raise exception 'Unknown scanner'; end if;
  if p_db_date is null or p_db_date < current_date - l.av_max_db_age_days then return jsonb_build_object('files', '[]'::jsonb, 'refused', 'The virus definitions are too old. Update them first.'); end if;
  update public.lesson_files set av = 'error', av_note = 'The scanner did not answer in time, ' || av_tries || ' times.' where av = 'waiting' and av_tries >= l.av_max_tries and av_claimed_at < now() - make_interval(secs => l.av_timeout_seconds);
  with pick as (select f.id from public.lesson_files f where f.scan = 'checked' and f.av = 'waiting' and f.av_tries < l.av_max_tries and (f.av_claimed_at is null or f.av_claimed_at < now() - make_interval(secs => l.av_timeout_seconds))
      order by f.created_at limit l.av_batch for update skip locked),
    took as (update public.lesson_files f set av_claimed_at = now(), av_tries = f.av_tries + 1, av_by = p_scanner from pick where f.id = pick.id returning f.id, f.path, f.size)
  select coalesce(jsonb_agg(jsonb_build_object('id', id, 'path', path, 'size', size)), '[]'::jsonb) into out from took;
  return jsonb_build_object('files', out, 'timeout', l.av_timeout_seconds);
end $$;
-- the scanner reports. Only the scanner that holds the file may answer, and only 'clean' with fresh definitions releases it.
create function public.av_result(p_scanner uuid, p_file uuid, p_result text, p_engine text, p_db_date date, p_note text) returns text language plpgsql security definer set search_path to '' as $$
declare l public.lesson_limits; f public.lesson_files; v text;
begin
  select * into l from public.lesson_limits limit 1;
  if not exists (select 1 from public.av_scanners where id = p_scanner and active) then raise exception 'Unknown scanner'; end if;
  select * into f from public.lesson_files where id = p_file for update;
  if f.id is null or f.av_by is distinct from p_scanner or f.av <> 'waiting' or f.av_claimed_at is null then raise exception 'This file is not with this scanner'; end if;
  v := case when p_result = 'infected' then 'infected'
            when p_result = 'clean' and p_db_date is not null and p_db_date >= current_date - l.av_max_db_age_days and f.av_claimed_at >= now() - make_interval(secs => l.av_timeout_seconds) then 'clean'
            else 'retry' end;
  if v = 'retry' then
    update public.lesson_files set av_claimed_at = null, av_note = left(case when p_result = 'clean' then 'A clean answer was not accepted: old definitions or too late.' else 'The scanner could not give a clear answer: ' || coalesce(p_note, '') end, 300),
      av = case when av_tries >= l.av_max_tries then 'error' else 'waiting' end where id = p_file;
    return 'quarantined';
  end if;
  update public.lesson_files set av = v, av_note = left(coalesce(p_note, ''), 300), av_engine = left(coalesce(p_engine, ''), 80), av_db_date = p_db_date, av_at = now(), av_claimed_at = null where id = p_file;
  update public.av_scanners set scanned = scanned + 1, last_seen = now() where id = p_scanner;
  if v = 'infected' then
    update public.lesson_files set scan = 'blocked', scan_note = 'The virus scanner found a threat.', scanned_at = now() where id = p_file;
    delete from public.lesson_file_shares where file_id = p_file;
  end if;
  return v;
end $$;
-- staff: the state of the queue and of each scanner. Boss: settings and scanners.
create function public.av_status() returns jsonb language plpgsql stable security definer set search_path to '' as $$
declare l public.lesson_limits;
begin
  if not public.is_admin() then raise exception 'Only staff can open this' using errcode = '42501'; end if;
  select * into l from public.lesson_limits limit 1;
  return jsonb_build_object('boss', public.is_boss(), 'required', l.av_required, 'max_db_age_days', l.av_max_db_age_days, 'timeout_seconds', l.av_timeout_seconds, 'max_tries', l.av_max_tries, 'batch', l.av_batch,
    'waiting', (select count(*) from public.lesson_files where scan = 'checked' and av = 'waiting'), 'oldest_waiting', (select min(created_at) from public.lesson_files where scan = 'checked' and av = 'waiting'),
    'clean', (select count(*) from public.lesson_files where av = 'clean'), 'infected', (select count(*) from public.lesson_files where av = 'infected'), 'error', (select count(*) from public.lesson_files where av = 'error'),
    'scanners', (select coalesce(jsonb_agg(jsonb_build_object('id', s.id, 'name', s.name, 'active', s.active, 'last_seen', s.last_seen, 'engine', s.last_engine, 'db_date', s.last_db_date, 'scanned', s.scanned,
        'alert', case when not s.active then 'switched off' when s.last_seen is null or s.last_seen < now() - interval '15 minutes' then 'not seen for 15 minutes' when s.last_db_date is null or s.last_db_date < current_date - l.av_max_db_age_days then 'definitions too old' else '' end) order by s.name), '[]'::jsonb) from public.av_scanners s),
    'alert', case when l.av_required and not exists (select 1 from public.av_scanners s where s.active and s.last_seen > now() - interval '15 minutes' and s.last_db_date >= current_date - l.av_max_db_age_days) then 'No working scanner: new files stay in quarantine.' else '' end);
end $$;
create function public.av_settings_save(p_required boolean, p_max_db_age_days integer, p_timeout_seconds integer, p_max_tries integer, p_batch integer, p_reason text) returns void language plpgsql security definer set search_path to '' as $$
declare old jsonb;
begin
  if not public.is_boss() then raise exception 'Only the admin boss changes the scanning settings' using errcode = '42501'; end if;
  if char_length(btrim(coalesce(p_reason, ''))) < 3 then raise exception 'Give a reason for the change'; end if;
  select to_jsonb(l) into old from public.lesson_limits l limit 1;
  update public.lesson_limits set av_required = p_required, av_max_db_age_days = p_max_db_age_days, av_timeout_seconds = p_timeout_seconds, av_max_tries = p_max_tries, av_batch = p_batch where one;
  perform public.audit('av_settings', 'lesson_file', 'settings', 'Virus scanning', p_reason, jsonb_build_object('before', old, 'after', (select to_jsonb(l) from public.lesson_limits l limit 1)));
end $$;
create function public.av_scanner_save(p_id uuid, p_name text, p_public_key text, p_active boolean, p_reason text) returns uuid language plpgsql security definer set search_path to '' as $$
declare v uuid;
begin
  if not public.is_boss() then raise exception 'Only the admin boss adds or changes a scanner' using errcode = '42501'; end if;
  if char_length(btrim(coalesce(p_reason, ''))) < 3 then raise exception 'Give a reason for the change'; end if;
  if p_id is null then insert into public.av_scanners (name, public_key, active) values (btrim(p_name), btrim(p_public_key), coalesce(p_active, true)) returning id into v;
  else update public.av_scanners set name = btrim(p_name), active = coalesce(p_active, true) where id = p_id returning id into v; if v is null then raise exception 'Unknown scanner'; end if; end if;
  perform public.audit('av_scanner', 'lesson_file', v::text, btrim(p_name), p_reason, jsonb_build_object('active', coalesce(p_active, true)));
  return v;
end $$;
-- a file that ended in 'error' can be sent to the queue again by staff
create function public.av_retry(p_file uuid, p_reason text) returns void language plpgsql security definer set search_path to '' as $$
begin
  if not public.is_admin() then raise exception 'Only staff can do this' using errcode = '42501'; end if;
  if char_length(btrim(coalesce(p_reason, ''))) < 3 then raise exception 'Give a reason'; end if;
  update public.lesson_files set av = 'waiting', av_tries = 0, av_claimed_at = null, av_note = '' where id = p_file and av = 'error';
  if not found then raise exception 'Only a file whose scan failed can be queued again'; end if;
  perform public.audit('av_retry', 'lesson_file', p_file::text, 'Scan again', p_reason, null);
end $$;
revoke all on function public.lesson_file_released(text,text), public.av_claim(uuid,text,date), public.av_result(uuid,uuid,text,text,date,text), public.av_status(), public.av_settings_save(boolean,integer,integer,integer,integer,text), public.av_scanner_save(uuid,text,text,boolean,text), public.av_retry(uuid,text) from public, anon, authenticated;
grant execute on function public.av_status(), public.av_settings_save(boolean,integer,integer,integer,integer,text), public.av_scanner_save(uuid,text,text,boolean,text), public.av_retry(uuid,text) to authenticated, service_role;
grant execute on function public.lesson_file_released(text,text), public.av_claim(uuid,text,date), public.av_result(uuid,uuid,text,text,date,text) to service_role;
