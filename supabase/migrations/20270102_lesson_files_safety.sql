-- Lesson files, safety round (hidden marketplace tools, 13 Dec 2026).
-- 1. Quarantine: a new file is "waiting". It can be shared, and a family can open it, only after the check marks it "checked".
--    The check (function file-check) confirms the real type and refuses PDFs with active content. It is NOT a virus scanner.
-- 2. Every opening of a file is recorded first; without that record the storage refuses a family. Links last a short, set time.
-- 3. Anyone who can open a file can report it (copyright, unsafe, other). Staff see the report and can block the file. Staff still cannot open files.
-- 4. Limits (file size, files per teacher, storage per teacher, link time) are settings the admin boss changes, not code.
-- 5. Uploads count stored objects too, so files that were sent but never recorded cannot pass the limits.
-- Undo: supabase/rollback/20270102_lesson_files_safety.sql
create table public.lesson_limits (
  one boolean primary key default true check (one),
  file_bytes bigint not null default 10485760 check (file_bytes between 102400 and 52428800),
  files integer not null default 200 check (files between 1 and 5000),
  teacher_bytes bigint not null default 524288000 check (teacher_bytes between 1048576 and 10737418240),
  link_seconds integer not null default 120 check (link_seconds between 30 and 900));
insert into public.lesson_limits default values;
alter table public.lesson_files drop constraint lesson_files_size_check, add constraint lesson_files_size_check check (size > 0);
alter table public.lesson_files add column scan text not null default 'waiting' check (scan in ('waiting','checked','blocked')), add column scan_note text not null default '', add column scanned_at timestamptz;
create table public.lesson_file_access (
  id bigint generated always as identity primary key,
  file_id uuid not null, teacher_id uuid not null, user_id uuid not null, own boolean not null default false,
  at timestamptz not null default now());
create index lesson_file_access_file on public.lesson_file_access (file_id, at desc);
create index lesson_file_access_user on public.lesson_file_access (user_id, at desc);
create table public.lesson_file_reports (
  id bigint generated always as identity primary key,
  file_id uuid not null, teacher_id uuid not null, file_name text not null, reporter uuid not null,
  reason text not null check (reason in ('copyright','unsafe','other')),
  detail text not null check (char_length(detail) between 10 and 1000),
  status text not null default 'open' check (status in ('open','closed')),
  blocked boolean, decision text, closed_by uuid, closed_at timestamptz,
  at timestamptz not null default now());
create unique index lesson_file_reports_once on public.lesson_file_reports (file_id, reporter) where status = 'open';
alter table public.lesson_limits enable row level security; alter table public.lesson_file_access enable row level security; alter table public.lesson_file_reports enable row level security;
revoke all on public.lesson_limits, public.lesson_file_access, public.lesson_file_reports from public, anon, authenticated;

-- a family may read the stored file only if it is checked, shared with a class it has booked, and the opening was recorded in the last 3 minutes
create or replace function public.lesson_file_may_read(p_path text) returns boolean language sql stable security definer set search_path to '' as $$
  select exists (select 1 from public.lesson_files f where f.path = p_path and (f.teacher_id = (select auth.uid())
    or (f.scan = 'checked'
      and exists (select 1 from public.lesson_file_shares s join public.bookings b on b.class_id = s.class_id where s.file_id = f.id and b.learner_id = (select auth.uid()) and b.status = 'booked')
      and exists (select 1 from public.lesson_file_access a where a.file_id = f.id and a.user_id = (select auth.uid()) and a.at > now() - interval '3 minutes'))));
$$;
create or replace function public.lesson_file_may_upload() returns boolean language sql stable security definer set search_path to '' as $$
  select public.market_on((select auth.uid())) and exists (select 1 from public.teachers t where t.id = (select auth.uid()) and t.status = 'approved')
    and (select count(*) < (select files from public.lesson_limits) and coalesce(sum((o.metadata ->> 'size')::bigint), 0) < (select teacher_bytes from public.lesson_limits)
         from storage.objects o where o.bucket_id = 'lesson-files' and o.name like (select auth.uid())::text || '/%');
$$;
-- record the opening and give back the stored path and how long the link may last
create function public.lesson_file_open(p_file uuid) returns jsonb language plpgsql security definer set search_path to '' as $$
declare me uuid := auth.uid(); f public.lesson_files;
begin
  select * into f from public.lesson_files where id = p_file;
  if me is null or f.id is null or not public.market_on(me) then raise exception 'This file is not open to you.'; end if;
  if f.teacher_id <> me and not (f.scan = 'checked' and exists (select 1 from public.lesson_file_shares s join public.bookings b on b.class_id = s.class_id where s.file_id = f.id and b.learner_id = me and b.status = 'booked')) then raise exception 'This file is not open to you.'; end if;
  insert into public.lesson_file_access (file_id, teacher_id, user_id, own) values (f.id, f.teacher_id, me, f.teacher_id = me);
  return jsonb_build_object('path', f.path, 'seconds', (select link_seconds from public.lesson_limits));
end $$;
create or replace function public.lesson_files_mine() returns jsonb language plpgsql stable security definer set search_path to '' as $$
declare me uuid := auth.uid(); l public.lesson_limits;
begin
  if me is null or not public.market_on((select auth.uid())) or not exists (select 1 from public.teachers t where t.id = me and t.status = 'approved') then raise exception 'Lesson files are for approved teachers.'; end if;
  select * into l from public.lesson_limits;
  return jsonb_build_object('max_files', l.files, 'max_bytes', l.teacher_bytes, 'max_file', l.file_bytes,
    'used', (select coalesce(sum(size), 0) from public.lesson_files where teacher_id = me),
    'classes', (select coalesce(jsonb_agg(jsonb_build_object('id', c.id, 'title', c.title) order by c.title), '[]'::jsonb) from public.classes c where c.teacher_id = me),
    'stray', (select coalesce(jsonb_agg(o.name), '[]'::jsonb) from storage.objects o where o.bucket_id = 'lesson-files' and o.name like me::text || '/%' and o.created_at < now() - interval '10 minutes' and not exists (select 1 from public.lesson_files f where f.path = o.name)),
    'files', (select coalesce(jsonb_agg(jsonb_build_object('id', f.id, 'path', f.path, 'name', f.name, 'folder', f.folder, 'mime', f.mime, 'size', f.size, 'made_by', f.made_by, 'at', f.created_at, 'scan', f.scan, 'scan_note', f.scan_note,
        'opens', (select count(*) from public.lesson_file_access a where a.file_id = f.id and not a.own), 'last_open', (select max(a.at) from public.lesson_file_access a where a.file_id = f.id and not a.own),
        'classes', (select coalesce(jsonb_agg(s.class_id), '[]'::jsonb) from public.lesson_file_shares s where s.file_id = f.id)) order by f.folder, f.name), '[]'::jsonb)
      from public.lesson_files f where f.teacher_id = me));
end $$;
create or replace function public.lesson_file_add(p_path text, p_name text, p_folder text default '') returns uuid language plpgsql security definer set search_path to '' as $$
declare me uuid := auth.uid(); o record; v_id uuid; v_size bigint; v_mime text; l public.lesson_limits;
begin
  if me is null or not public.market_on((select auth.uid())) or not exists (select 1 from public.teachers t where t.id = me and t.status = 'approved') then raise exception 'Lesson files are for approved teachers.'; end if;
  if p_path is null or split_part(p_path, '/', 1) <> me::text then raise exception 'This file is not in your library.'; end if;
  select * into l from public.lesson_limits;
  select metadata into o from storage.objects where bucket_id = 'lesson-files' and name = p_path;
  if not found then raise exception 'The file did not arrive. Upload it again.'; end if;
  v_size := (o.metadata ->> 'size')::bigint; v_mime := o.metadata ->> 'mimetype';
  if v_mime is null or v_mime not in ('application/pdf','image/jpeg','image/png','image/webp') then raise exception 'Only PDF, JPG, PNG and WEBP files are allowed.'; end if;
  if v_size is null or v_size < 1 or v_size > l.file_bytes then raise exception 'A file can be up to % MB.', round(l.file_bytes / 1048576.0, 1); end if;
  perform 1 from public.teachers where id = me for update;      -- one upload at a time for one teacher, so the limits hold
  if (select count(*) from public.lesson_files where teacher_id = me) >= l.files then raise exception 'Your library is full (% files). Remove a file first.', l.files; end if;
  if (select coalesce(sum(size), 0) from public.lesson_files where teacher_id = me) + v_size > l.teacher_bytes then raise exception 'Your library is full (% MB). Remove a file first.', round(l.teacher_bytes / 1048576.0); end if;
  insert into public.lesson_files (teacher_id, path, name, folder, mime, size)
  values (me, p_path, left(btrim(coalesce(nullif(btrim(p_name), ''), 'File')), 120), left(btrim(coalesce(p_folder, '')), 60), v_mime, v_size) returning id into v_id;
  return v_id;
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
-- the checker (server only) reads what it must check, and writes the result. A blocked file loses its shares.
create function public.lesson_file_scan_get(p_file uuid, p_owner uuid) returns jsonb language sql stable security definer set search_path to '' as $$
  select jsonb_build_object('path', f.path, 'mime', f.mime, 'size', f.size, 'scan', f.scan) from public.lesson_files f where f.id = p_file and f.teacher_id = p_owner;
$$;
create function public.lesson_file_scan_set(p_file uuid, p_result text, p_note text) returns void language plpgsql security definer set search_path to '' as $$
begin
  if p_result not in ('checked', 'blocked') then raise exception 'Unknown result'; end if;
  update public.lesson_files set scan = p_result, scan_note = left(coalesce(p_note, ''), 200), scanned_at = now() where id = p_file and scan <> 'blocked';
  if p_result = 'blocked' then delete from public.lesson_file_shares where file_id = p_file; end if;
end $$;
create function public.lesson_file_report(p_file uuid, p_reason text, p_detail text) returns void language plpgsql security definer set search_path to '' as $$
declare me uuid := auth.uid(); f public.lesson_files;
begin
  select * into f from public.lesson_files where id = p_file;
  if me is null or f.id is null or not public.market_on(me) or not (f.teacher_id = me or exists (select 1 from public.lesson_file_shares s join public.bookings b on b.class_id = s.class_id where s.file_id = f.id and b.learner_id = me and b.status = 'booked')) then raise exception 'You can report only a file that was shared with you.'; end if;
  if char_length(btrim(coalesce(p_detail, ''))) < 10 then raise exception 'Describe the problem in a sentence.'; end if;
  insert into public.lesson_file_reports (file_id, teacher_id, file_name, reporter, reason, detail) values (f.id, f.teacher_id, f.name, me, p_reason, left(btrim(p_detail), 1000)) on conflict do nothing;
end $$;
-- staff: storage in use, files waiting, open reports. No file contents and no way to open a file.
create function public.lesson_files_staff() returns jsonb language plpgsql stable security definer set search_path to '' as $$
begin
  if not public.is_admin() then raise exception 'Only staff can open this' using errcode = '42501'; end if;
  return jsonb_build_object('boss', public.is_boss(), 'limits', (select to_jsonb(l) - 'one' from public.lesson_limits l),
    'teachers', (select count(distinct teacher_id) from public.lesson_files), 'files', (select count(*) from public.lesson_files), 'bytes', (select coalesce(sum(size), 0) from public.lesson_files),
    'stored_objects', (select count(*) from storage.objects where bucket_id = 'lesson-files'), 'stored_bytes', (select coalesce(sum((metadata ->> 'size')::bigint), 0) from storage.objects where bucket_id = 'lesson-files'),
    'waiting', (select count(*) from public.lesson_files where scan = 'waiting'), 'blocked', (select count(*) from public.lesson_files where scan = 'blocked'),
    'opens_30d', (select count(*) from public.lesson_file_access where not own and at > now() - interval '30 days'),
    'top', (select coalesce(jsonb_agg(x order by (x ->> 'bytes')::bigint desc), '[]'::jsonb) from (select jsonb_build_object('teacher', t.full_name, 'files', count(*), 'bytes', sum(f.size)) x from public.lesson_files f join public.teachers t on t.id = f.teacher_id group by t.id, t.full_name order by sum(f.size) desc limit 20) q),
    'reports', (select coalesce(jsonb_agg(jsonb_build_object('id', r.id, 'file', r.file_name, 'teacher', (select t.full_name from public.teachers t where t.id = r.teacher_id), 'reason', r.reason, 'detail', r.detail, 'at', r.at, 'status', r.status, 'blocked', r.blocked, 'decision', r.decision) order by r.status desc, r.at desc), '[]'::jsonb) from (select * from public.lesson_file_reports order by at desc limit 100) r));
end $$;
create function public.lesson_file_report_close(p_id bigint, p_block boolean, p_reason text) returns void language plpgsql security definer set search_path to '' as $$
declare r public.lesson_file_reports;
begin
  if not public.is_admin() then raise exception 'Only staff can close a report' using errcode = '42501'; end if;
  if char_length(btrim(coalesce(p_reason, ''))) < 3 then raise exception 'Write the reason for the decision'; end if;
  select * into r from public.lesson_file_reports where id = p_id and status = 'open' for update;
  if r.id is null then raise exception 'This report is already closed'; end if;
  if p_block then update public.lesson_files set scan = 'blocked', scan_note = 'Blocked by staff after a report', scanned_at = now() where id = r.file_id; delete from public.lesson_file_shares where file_id = r.file_id; end if;
  update public.lesson_file_reports set status = 'closed', blocked = coalesce(p_block, false), decision = left(btrim(p_reason), 500), closed_by = (select auth.uid()), closed_at = now() where id = p_id;
  perform public.audit('file_report', 'lesson_file', r.file_id::text, r.file_name, p_reason, jsonb_build_object('report', p_id, 'reason', r.reason, 'blocked', coalesce(p_block, false)));
end $$;
create function public.lesson_limits_save(p_file_mb numeric, p_files integer, p_teacher_mb numeric, p_link_seconds integer, p_reason text) returns void language plpgsql security definer set search_path to '' as $$
declare old jsonb;
begin
  if not public.is_boss() then raise exception 'Only the admin boss changes the limits' using errcode = '42501'; end if;
  if char_length(btrim(coalesce(p_reason, ''))) < 3 then raise exception 'Give a reason for the change'; end if;
  select to_jsonb(l) - 'one' into old from public.lesson_limits l;
  update public.lesson_limits set file_bytes = round(p_file_mb * 1048576), files = p_files, teacher_bytes = round(p_teacher_mb * 1048576), link_seconds = p_link_seconds where one;
  update storage.buckets set file_size_limit = round(p_file_mb * 1048576) where id = 'lesson-files';
  perform public.audit('file_limits', 'lesson_file', 'limits', 'Lesson file limits', p_reason, jsonb_build_object('before', old, 'after', (select to_jsonb(l) - 'one' from public.lesson_limits l)));
end $$;
revoke all on function public.lesson_file_open(uuid), public.lesson_file_scan_get(uuid,uuid), public.lesson_file_scan_set(uuid,text,text), public.lesson_file_report(uuid,text,text), public.lesson_files_staff(), public.lesson_file_report_close(bigint,boolean,text), public.lesson_limits_save(numeric,integer,numeric,integer,text) from public, anon, authenticated;
grant execute on function public.lesson_file_open(uuid), public.lesson_file_report(uuid,text,text), public.lesson_files_staff(), public.lesson_file_report_close(bigint,boolean,text), public.lesson_limits_save(numeric,integer,numeric,integer,text) to authenticated, service_role;
grant execute on function public.lesson_file_scan_get(uuid,uuid), public.lesson_file_scan_set(uuid,text,text) to service_role;
