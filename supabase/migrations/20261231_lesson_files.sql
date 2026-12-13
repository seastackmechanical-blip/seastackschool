-- Lesson files for independent teachers (hidden marketplace tools, 13 Dec 2026).
-- A teacher keeps PDF and picture files in a private library and chooses which classes may open each file.
-- A family can open a file only while it has a booked lesson in a class the file is shared with. Nobody else can, staff included.
-- Protection: private storage, PDF and pictures only, 10 MB a file, 200 files and 500 MB a teacher. Size and type come from storage, not from the browser.
-- There is no virus scanner: the type list is the protection. Undo: supabase/rollback/20261231_lesson_files.sql
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('lesson-files', 'lesson-files', false, 10485760, array['application/pdf','image/jpeg','image/png','image/webp']) on conflict (id) do nothing;

create table public.lesson_files (
  id uuid primary key default gen_random_uuid(),
  teacher_id uuid not null references public.teachers(id) on delete cascade,
  path text not null unique,
  name text not null check (char_length(name) between 1 and 120),
  folder text not null default '' check (char_length(folder) <= 60),
  mime text not null check (mime in ('application/pdf','image/jpeg','image/png','image/webp')),
  size integer not null check (size between 1 and 10485760),
  made_by text not null default 'teacher' check (made_by in ('teacher','assistant')),
  created_at timestamptz not null default now());
create index lesson_files_teacher on public.lesson_files (teacher_id);
create table public.lesson_file_shares (
  file_id uuid not null references public.lesson_files(id) on delete cascade,
  class_id uuid not null references public.classes(id) on delete cascade,
  shared_at timestamptz not null default now(),
  primary key (file_id, class_id));
create index lesson_file_shares_class on public.lesson_file_shares (class_id);
alter table public.lesson_files enable row level security; alter table public.lesson_file_shares enable row level security;
revoke all on public.lesson_files, public.lesson_file_shares from public, anon, authenticated;

-- may the signed-in person open this stored file? Its owner, or a family with a booked lesson in a class it is shared with.
create function public.lesson_file_may_read(p_path text) returns boolean language sql stable security definer set search_path to '' as $$
  select exists (select 1 from public.lesson_files f where f.path = p_path and (f.teacher_id = (select auth.uid())
    or exists (select 1 from public.lesson_file_shares s join public.bookings b on b.class_id = s.class_id
               where s.file_id = f.id and b.learner_id = (select auth.uid()) and b.status = 'booked')));
$$;
create function public.lesson_file_may_upload() returns boolean language sql stable security definer set search_path to '' as $$
  select public.market_on((select auth.uid())) and exists (select 1 from public.teachers t where t.id = (select auth.uid()) and t.status = 'approved');
$$;
create function public.lesson_files_mine() returns jsonb language plpgsql stable security definer set search_path to '' as $$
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
-- record a file that was just uploaded. The size and the type are read from storage.
create function public.lesson_file_add(p_path text, p_name text, p_folder text default '') returns uuid language plpgsql security definer set search_path to '' as $$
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
create function public.lesson_file_set(p_file uuid, p_name text, p_folder text) returns void language plpgsql security definer set search_path to '' as $$
begin
  update public.lesson_files set name = left(btrim(p_name), 120), folder = left(btrim(coalesce(p_folder, '')), 60) where id = p_file and teacher_id = auth.uid() and btrim(coalesce(p_name, '')) <> '';
  if not found then raise exception 'This is not your file, or the name is empty.'; end if;
end $$;
create function public.lesson_file_share(p_file uuid, p_class uuid, p_on boolean) returns void language plpgsql security definer set search_path to '' as $$
declare me uuid := auth.uid();
begin
  if not public.market_on((select auth.uid())) or not exists (select 1 from public.lesson_files f where f.id = p_file and f.teacher_id = me) or not exists (select 1 from public.classes c where c.id = p_class and c.teacher_id = me) then raise exception 'You can share only your own files with your own classes.'; end if;
  if p_on then insert into public.lesson_file_shares (file_id, class_id) values (p_file, p_class) on conflict do nothing;
  else delete from public.lesson_file_shares where file_id = p_file and class_id = p_class; end if;
end $$;
-- returns the stored path, so the browser can remove the stored file too
create function public.lesson_file_remove(p_file uuid) returns text language plpgsql security definer set search_path to '' as $$
declare v_path text;
begin
  delete from public.lesson_files where id = p_file and teacher_id = auth.uid() returning path into v_path;
  if v_path is null then raise exception 'This is not your file.'; end if;
  return v_path;
end $$;
-- for a family: the files its teachers shared with the classes it has booked
create function public.lesson_files_for_me() returns jsonb language sql stable security definer set search_path to '' as $$
  select case when (select auth.uid()) is null or not public.market_on((select auth.uid())) then '[]'::jsonb else coalesce((select jsonb_agg(x order by x ->> 'class', x ->> 'name') from (
    select distinct jsonb_build_object('id', f.id, 'path', f.path, 'name', f.name, 'mime', f.mime, 'size', f.size, 'class', c.title, 'teacher', t.full_name) x
    from public.lesson_file_shares s join public.lesson_files f on f.id = s.file_id join public.classes c on c.id = s.class_id join public.teachers t on t.id = f.teacher_id
    where exists (select 1 from public.bookings b where b.class_id = s.class_id and b.learner_id = (select auth.uid()) and b.status = 'booked')) q), '[]'::jsonb) end;
$$;
revoke all on function public.lesson_file_may_upload() from public, anon; grant execute on function public.lesson_file_may_upload() to authenticated, service_role;
revoke all on function public.lesson_file_may_read(text), public.lesson_files_mine(), public.lesson_file_add(text,text,text), public.lesson_file_set(uuid,text,text), public.lesson_file_share(uuid,uuid,boolean), public.lesson_file_remove(uuid), public.lesson_files_for_me() from public, anon;
grant execute on function public.lesson_file_may_read(text), public.lesson_files_mine(), public.lesson_file_add(text,text,text), public.lesson_file_set(uuid,text,text), public.lesson_file_share(uuid,uuid,boolean), public.lesson_file_remove(uuid), public.lesson_files_for_me() to authenticated, service_role;

create policy lesson_files_upload on storage.objects for insert to authenticated with check (bucket_id = 'lesson-files' and (storage.foldername(name))[1] = ((select auth.uid()))::text and (select public.lesson_file_may_upload()));
create policy lesson_files_read on storage.objects for select to authenticated using (bucket_id = 'lesson-files' and ((storage.foldername(name))[1] = ((select auth.uid()))::text or (select public.lesson_file_may_read(name))));
create policy lesson_files_delete on storage.objects for delete to authenticated using (bucket_id = 'lesson-files' and (storage.foldername(name))[1] = ((select auth.uid()))::text);
