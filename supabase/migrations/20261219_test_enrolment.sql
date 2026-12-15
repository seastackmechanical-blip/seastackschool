-- Restricted TEST enrolment for designated synthetic adult accounts (owner-approved architecture, 15 Dec).
-- * new enrolment source 'test', allowed only for a synthetic adult test account that is on the tester list
-- * a test enrolment can never become a staff/payment enrolment (and the reverse)
-- * only the admin boss grants or removes it (audited)
-- * certificates of test accounts are marked TEST and are NOT verifiable as genuine
-- Counts and reports already exclude test accounts (is_test_account). AI usage and cost are NOT excluded: tutor_messages is untouched.

-- the owner names each designated synthetic account and each course open for testing
create table if not exists public.test_designated (user_id uuid primary key references auth.users(id) on delete cascade, added_at timestamptz not null default now());
create table if not exists public.test_courses (tutor text primary key references public.tutors(slug) on delete cascade, added_at timestamptz not null default now());
alter table public.test_designated enable row level security;
alter table public.test_courses enable row level security;
revoke all on public.test_designated, public.test_courses from anon, authenticated;
insert into public.test_designated (user_id) select user_id from public.test_accounts where kind = 'adult' on conflict do nothing;
insert into public.test_courses (tutor) select slug from public.tutors where slug in ('echo','vector-test') on conflict do nothing;

alter table public.tutor_enrolments drop constraint if exists tutor_enrolments_source_check;
alter table public.tutor_enrolments add constraint tutor_enrolments_source_check check (source in ('staff','payment','test'));

create or replace function public.test_enrol_ok(p_uid uuid)
returns boolean language sql stable security definer set search_path to '' as $$
  select exists (select 1 from public.test_designated d where d.user_id = p_uid)
     and exists (select 1 from public.test_accounts t where t.user_id = p_uid and t.kind = 'adult')
     and exists (select 1 from public.tutor_testers x join auth.users u on lower(u.email) = x.email where u.id = p_uid)
     and exists (select 1 from public.learners l where l.id = p_uid and l.birth_year is not null
                 and extract(year from now())::int - l.birth_year >= 18)
     and not exists (select 1 from public.admins a where a.user_id = p_uid);
$$;
revoke all on function public.test_enrol_ok(uuid) from public, anon, authenticated;

create or replace function public.tutor_enrol_guard()
returns trigger language plpgsql security definer set search_path to '' as $$
begin
  if tg_op = 'UPDATE' and (old.source = 'test') <> (new.source = 'test') then
    raise exception 'A test enrolment cannot be turned into a real one, or the reverse' using errcode = '42501';
  end if;
  if new.source = 'test' and (not public.test_enrol_ok(new.user_id)
      or not exists (select 1 from public.test_courses c where c.tutor = new.tutor)
      or not exists (select 1 from public.admins a where a.user_id = new.granted_by and a.role = 'boss')) then
    raise exception 'Test enrolment is only for a synthetic adult test account on the tester list' using errcode = '42501';
  end if;
  return new;
end $$;
drop trigger if exists tutor_enrol_guard on public.tutor_enrolments;
create trigger tutor_enrol_guard before insert or update on public.tutor_enrolments for each row execute function public.tutor_enrol_guard();

create or replace function public.boss_test_enrol(p_email text, p_tutor text, p_on boolean)
returns void language plpgsql security definer set search_path to '' as $$
declare e text := lower(btrim(coalesce(p_email,''))); u uuid;
begin
  if not public.is_boss() then raise exception 'Only the admin boss can give test enrolments' using errcode = '42501'; end if;
  select id into u from auth.users where lower(email) = e;
  if u is null then raise exception 'No account with that email'; end if;
  if not exists (select 1 from public.tutors where slug = p_tutor) then raise exception 'Course not found'; end if;
  if p_on then
    if exists (select 1 from public.tutor_enrolments where user_id = u and tutor = p_tutor and source <> 'test') then
      raise exception 'This account already has a real enrolment in this course'; end if;
    insert into public.tutor_enrolments (user_id, tutor, version, source, granted_by)
      values (u, p_tutor, 'anytime', 'test', (select auth.uid())) on conflict (user_id, tutor) do nothing;
  else
    delete from public.tutor_enrolments where user_id = u and tutor = p_tutor and source = 'test';
  end if;
  perform public.audit(case when p_on then 'tutor_test_enrol' else 'tutor_test_unenrol' end, 'tutor_enrolment', p_tutor, e, null, null);
end $$;
revoke all on function public.boss_test_enrol(text, text, boolean) from public, anon;
grant execute on function public.boss_test_enrol(text, text, boolean) to authenticated;

-- certificates: TEST marker, set by the database, never removable
alter table public.tutor_certificates add column if not exists is_test boolean not null default false;
update public.tutor_certificates set is_test = true where public.is_test_account(user_id) and not is_test;
create or replace function public.tutor_cert_test()
returns trigger language plpgsql security definer set search_path to '' as $$
begin
  if tg_op = 'INSERT' then new.is_test := public.is_test_account(new.user_id);
  elsif old.is_test and not new.is_test then raise exception 'A TEST certificate stays TEST' using errcode = '42501';
  end if;
  return new;
end $$;
drop trigger if exists tutor_cert_test on public.tutor_certificates;
create trigger tutor_cert_test before insert or update on public.tutor_certificates for each row execute function public.tutor_cert_test();

-- public check of a certificate: a TEST one is not shown as genuine
create or replace function public.tutor_certificate_view(p_id uuid)
returns json language sql stable security definer set search_path to '' as $$
  select case when c.is_test then json_build_object('found', false, 'test', true, 'note', 'TEST — NOT VALID')
  else json_build_object('found', true, 'name', shown_name, 'course', course, 'tutor', tutor_name, 'issued_at', issued_at, 'withdrawn', withdrawn_at is not null,
    'lessons', (select count(*) from public.tutor_lessons l where l.tutor = c.tutor)) end
  from public.tutor_certificates c where c.id = p_id
$$;

-- country gate: one narrow exception, only for a test enrolment that passes every check above (re-checked here)
do $$ declare d text; begin
  d := pg_get_functiondef('public.country_gate_trg'::regproc);
  if position('why := public.country_gate(''ai_enrolment''' in d) = 0 then raise exception 'country_gate_trg changed; review by hand'; end if;
  d := replace(d, $r$why := public.country_gate('ai_enrolment', 'school', public.gate_sides(null, new.user_id));$r$,
    $r$if new.source = 'test' and public.test_enrol_ok(new.user_id) and exists (select 1 from public.test_courses c where c.tutor = new.tutor)
      and exists (select 1 from public.admins a where a.user_id = new.granted_by and a.role = 'boss') then why := null;  -- designated synthetic adult, owner-granted, test course only
    else why := public.country_gate('ai_enrolment', 'school', public.gate_sides(null, new.user_id)); end if;$r$);
  execute d;
end $$;

-- a test enrolment counts only while the account is still eligible (removing the tester or the designation closes it at the next request)
create or replace function public.tutor_course_access(p_uid uuid, p_tutor text)
returns json language sql stable security definer set search_path to '' as $$
  select json_build_object(
    'version', (select e.version from public.tutor_enrolments e where e.user_id = p_uid and e.tutor = p_tutor
                 and (e.source <> 'test' or (public.test_enrol_ok(p_uid) and exists (select 1 from public.test_courses c where c.tutor = p_tutor)))),
    'staff', exists (select 1 from public.admins x where x.user_id = p_uid),
    'used', (select count(*) from public.tutor_messages m join public.tutor_conversations c on c.id = m.conversation_id
              join public.tutor_lessons l on l.n = c.lesson where m.user_id = p_uid and m.role = 'user' and l.tutor = p_tutor),
    'cap', (select course_cap from public.tutors where slug = p_tutor),
    'free', (select free_lessons from public.tutors where slug = p_tutor),
    'complete', not exists (select 1 from public.tutor_lessons l, jsonb_array_elements(l.exercises) e where l.tutor = p_tutor
              and not exists (select 1 from public.tutor_progress p where p.user_id = p_uid and p.lesson = l.n and p.exercise = e->>'id')))
$$;

-- fresh attempt: moves the designated account's progress and levels for one course into an archive under a numbered run. Nothing is deleted
-- from the archive; messages, costs and audit stay where they are.
create table if not exists public.test_runs (id bigint generated always as identity primary key, user_id uuid not null, tutor text not null, started_at timestamptz not null default now(), started_by uuid);
create table if not exists public.test_progress_archive (run_id bigint not null references public.test_runs(id), user_id uuid, lesson int, exercise text, passed_at timestamptz);
create table if not exists public.test_levels_archive (run_id bigint not null references public.test_runs(id), row jsonb not null);
alter table public.test_runs enable row level security;
alter table public.test_progress_archive enable row level security;
alter table public.test_levels_archive enable row level security;
revoke all on public.test_runs, public.test_progress_archive, public.test_levels_archive from anon, authenticated;

create or replace function public.boss_test_fresh(p_email text, p_tutor text)
returns bigint language plpgsql security definer set search_path to '' as $$
declare u uuid; rid bigint;
begin
  if not public.is_boss() then raise exception 'Only the admin boss can start a fresh test attempt' using errcode = '42501'; end if;
  select id into u from auth.users where lower(email) = lower(btrim(coalesce(p_email,'')));
  if u is null or not exists (select 1 from public.test_designated d where d.user_id = u) or not public.is_test_account(u) then
    raise exception 'Only a designated synthetic test account can start fresh' using errcode = '42501'; end if;
  insert into public.test_runs (user_id, tutor, started_by) values (u, p_tutor, (select auth.uid())) returning id into rid;
  insert into public.test_progress_archive select rid, p.user_id, p.lesson, p.exercise, p.passed_at from public.tutor_progress p
    join public.tutor_lessons l on l.n = p.lesson where p.user_id = u and l.tutor = p_tutor;
  insert into public.test_levels_archive select rid, to_jsonb(v) from public.tutor_levels v join public.tutor_lessons l on l.n = v.lesson where v.user_id = u and l.tutor = p_tutor;
  delete from public.tutor_progress p using public.tutor_lessons l where l.n = p.lesson and p.user_id = u and l.tutor = p_tutor;
  delete from public.tutor_levels v using public.tutor_lessons l where l.n = v.lesson and v.user_id = u and l.tutor = p_tutor;
  perform public.audit('tutor_test_fresh', 'test_run', rid::text, p_tutor, null, null);
  return rid;
end $$;
revoke all on function public.boss_test_fresh(text, text) from public, anon;
grant execute on function public.boss_test_fresh(text, text) to authenticated;
