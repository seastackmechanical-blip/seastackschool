-- Restricted TEST enrolment for designated synthetic adult accounts (owner-approved architecture, 15 Dec).
-- * new enrolment source 'test', allowed only for a synthetic adult test account that is on the tester list
-- * a test enrolment can never become a staff/payment enrolment (and the reverse)
-- * only the admin boss grants or removes it (audited)
-- * certificates of test accounts are marked TEST and are NOT verifiable as genuine
-- Counts and reports already exclude test accounts (is_test_account). AI usage and cost are NOT excluded: tutor_messages is untouched.

alter table public.tutor_enrolments drop constraint if exists tutor_enrolments_source_check;
alter table public.tutor_enrolments add constraint tutor_enrolments_source_check check (source in ('staff','payment','test'));

create or replace function public.test_enrol_ok(p_uid uuid)
returns boolean language sql stable security definer set search_path to '' as $$
  select exists (select 1 from public.test_accounts t where t.user_id = p_uid and t.kind = 'adult')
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
  if new.source = 'test' and not public.test_enrol_ok(new.user_id) then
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
