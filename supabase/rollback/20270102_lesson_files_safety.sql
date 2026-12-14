-- Undo of 20270102_lesson_files_safety.sql. Files keep their rows; the quarantine state, access records and reports are removed.
drop function public.lesson_limits_save(numeric,integer,numeric,integer,text); drop function public.lesson_file_report_close(bigint,boolean,text); drop function public.lesson_files_staff(); drop function public.lesson_file_report(uuid,text,text);
drop function public.lesson_file_scan_set(uuid,text,text); drop function public.lesson_file_scan_get(uuid,uuid); drop function public.lesson_file_open(uuid);
create or replace function public.lesson_file_may_read(p_path text) returns boolean language sql stable security definer set search_path to '' as $$
  select exists (select 1 from public.lesson_files f where f.path = p_path and (f.teacher_id = (select auth.uid())
    or exists (select 1 from public.lesson_file_shares s join public.bookings b on b.class_id = s.class_id
               where s.file_id = f.id and b.learner_id = (select auth.uid()) and b.status = 'booked')));
$$;
create or replace function public.lesson_file_may_upload() returns boolean language sql stable security definer set search_path to '' as $$
  select public.market_on((select auth.uid())) and exists (select 1 from public.teachers t where t.id = (select auth.uid()) and t.status = 'approved');
$$;
create or replace function public.lesson_files_mine() returns jsonb language plpgsql stable security definer set search_path to '' as $$
declare me uuid := auth.uid();
begin
  if me is null or not public.market_on((select auth.uid())) or not exists (select 1 from public.teachers t where t.id = me and t.status = 'approved') then raise exception 'Lesson files are for approved teachers.'; end if;
  return jsonb_build_object('max_files', 200, 'max_bytes', 524288000, 'max_file', 10485760,
    'used', (select coalesce(sum(size), 0) from public.lesson_files where teacher_id = me),
    'classes', (select coalesce(jsonb_agg(jsonb_build_object('id', c.id, 'title', c.title) order by c.title), '[]'::jsonb) from public.classes c where c.teacher_id = me),
    'files', (select coalesce(jsonb_agg(jsonb_build_object('id', f.id, 'path', f.path, 'name', f.name, 'folder', f.folder, 'mime', f.mime, 'size', f.size, 'made_by', f.made_by, 'at', f.created_at,
        'classes', (select coalesce(jsonb_agg(s.class_id), '[]'::jsonb) from public.lesson_file_shares s where s.file_id = f.id)) order by f.folder, f.name), '[]'::jsonb)
      from public.lesson_files f where f.teacher_id = me));
end $$;
create or replace function public.lesson_file_add(p_path text, p_name text, p_folder text default '') returns uuid language plpgsql security definer set search_path to '' as $$
declare me uuid := auth.uid(); o record; v_id uuid; v_size bigint; v_mime text;
begin
  if me is null or not public.market_on((select auth.uid())) or not exists (select 1 from public.teachers t where t.id = me and t.status = 'approved') then raise exception 'Lesson files are for approved teachers.'; end if;
  if p_path is null or split_part(p_path, '/', 1) <> me::text then raise exception 'This file is not in your library.'; end if;
  select metadata into o from storage.objects where bucket_id = 'lesson-files' and name = p_path;
  if not found then raise exception 'The file did not arrive. Upload it again.'; end if;
  v_size := (o.metadata ->> 'size')::bigint; v_mime := o.metadata ->> 'mimetype';
  if v_mime is null or v_mime not in ('application/pdf','image/jpeg','image/png','image/webp') then raise exception 'Only PDF, JPG, PNG and WEBP files are allowed.'; end if;
  if v_size is null or v_size < 1 or v_size > 10485760 then raise exception 'A file can be up to 10 MB.'; end if;
  perform 1 from public.teachers where id = me for update;      -- one upload at a time for one teacher, so the limits hold
  if (select count(*) from public.lesson_files where teacher_id = me) >= 200 then raise exception 'Your library is full (200 files). Remove a file first.'; end if;
  if (select coalesce(sum(size), 0) from public.lesson_files where teacher_id = me) + v_size > 524288000 then raise exception 'Your library is full (500 MB). Remove a file first.'; end if;
  insert into public.lesson_files (teacher_id, path, name, folder, mime, size)
  values (me, p_path, left(btrim(coalesce(nullif(btrim(p_name), ''), 'File')), 120), left(btrim(coalesce(p_folder, '')), 60), v_mime, v_size) returning id into v_id;
  return v_id;
end $$;
create or replace function public.lesson_file_share(p_file uuid, p_class uuid, p_on boolean) returns void language plpgsql security definer set search_path to '' as $$
declare me uuid := auth.uid();
begin
  if not public.market_on((select auth.uid())) or not exists (select 1 from public.lesson_files f where f.id = p_file and f.teacher_id = me) or not exists (select 1 from public.classes c where c.id = p_class and c.teacher_id = me) then raise exception 'You can share only your own files with your own classes.'; end if;
  if p_on then insert into public.lesson_file_shares (file_id, class_id) values (p_file, p_class) on conflict do nothing;
  else delete from public.lesson_file_shares where file_id = p_file and class_id = p_class; end if;
end $$;
create or replace function public.lesson_files_for_me() returns jsonb language sql stable security definer set search_path to '' as $$
  select case when (select auth.uid()) is null or not public.market_on((select auth.uid())) then '[]'::jsonb else coalesce((select jsonb_agg(x order by x ->> 'class', x ->> 'name') from (
    select distinct jsonb_build_object('id', f.id, 'path', f.path, 'name', f.name, 'mime', f.mime, 'size', f.size, 'class', c.title, 'teacher', t.full_name) x
    from public.lesson_file_shares s join public.lesson_files f on f.id = s.file_id join public.classes c on c.id = s.class_id join public.teachers t on t.id = f.teacher_id
    where exists (select 1 from public.bookings b where b.class_id = s.class_id and b.learner_id = (select auth.uid()) and b.status = 'booked')) q), '[]'::jsonb) end;
$$;
drop table public.lesson_file_reports; drop table public.lesson_file_access; drop table public.lesson_limits;
alter table public.lesson_files drop column scan, drop column scan_note, drop column scanned_at;
alter table public.lesson_files drop constraint lesson_files_size_check, add constraint lesson_files_size_check check (size between 1 and 10485760);
update storage.buckets set file_size_limit = 10485760 where id = 'lesson-files';
