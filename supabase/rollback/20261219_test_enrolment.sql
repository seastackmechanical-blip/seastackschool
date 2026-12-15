-- Rollback of 20261219_test_enrolment.sql. Test enrolments are test data and are removed; the run archive is kept as evidence
-- (tables test_runs / *_archive stay unless dropped by hand).
delete from public.tutor_enrolments where source = 'test';
do $$ declare d text; begin
  d := pg_get_functiondef('public.country_gate_trg'::regproc);
  d := replace(d, $r$if new.source = 'test' and public.test_enrol_ok(new.user_id) and exists (select 1 from public.test_courses c where c.tutor = new.tutor)
      and exists (select 1 from public.admins a where a.user_id = new.granted_by and a.role = 'boss') then why := null;  -- designated synthetic adult, owner-granted, test course only
    else why := public.country_gate('ai_enrolment', 'school', public.gate_sides(null, new.user_id)); end if;$r$,
    $r$why := public.country_gate('ai_enrolment', 'school', public.gate_sides(null, new.user_id));$r$);
  if position('test_enrol_ok' in d) > 0 then raise exception 'country gate exception still present; review by hand'; end if;
  execute d;
end $$;
create or replace function public.tutor_course_access(p_uid uuid, p_tutor text)
returns json language sql stable security definer set search_path to '' as $$
  select json_build_object(
    'version', (select e.version from public.tutor_enrolments e where e.user_id = p_uid and e.tutor = p_tutor),
    'staff', exists (select 1 from public.admins x where x.user_id = p_uid),
    'used', (select count(*) from public.tutor_messages m join public.tutor_conversations c on c.id = m.conversation_id
              join public.tutor_lessons l on l.n = c.lesson where m.user_id = p_uid and m.role = 'user' and l.tutor = p_tutor),
    'cap', (select course_cap from public.tutors where slug = p_tutor),
    'free', (select free_lessons from public.tutors where slug = p_tutor),
    'complete', not exists (select 1 from public.tutor_lessons l, jsonb_array_elements(l.exercises) e where l.tutor = p_tutor
              and not exists (select 1 from public.tutor_progress p where p.user_id = p_uid and p.lesson = l.n and p.exercise = e->>'id')))
$$;
drop function if exists public.boss_test_fresh(text, text);
drop trigger if exists tutor_enrol_guard on public.tutor_enrolments;
drop function if exists public.tutor_enrol_guard();
drop function if exists public.boss_test_enrol(text, text, boolean);
drop function if exists public.test_enrol_ok(uuid);
alter table public.tutor_enrolments drop constraint if exists tutor_enrolments_source_check;
alter table public.tutor_enrolments add constraint tutor_enrolments_source_check check (source in ('staff','payment'));
drop trigger if exists tutor_cert_test on public.tutor_certificates;
drop function if exists public.tutor_cert_test();
create or replace function public.tutor_certificate_view(p_id uuid)
returns json language sql stable security definer set search_path to '' as $$
  select json_build_object('found', true, 'name', shown_name, 'course', course, 'tutor', tutor_name, 'issued_at', issued_at, 'withdrawn', withdrawn_at is not null,
    'lessons', (select count(*) from public.tutor_lessons l where l.tutor = c.tutor))
  from public.tutor_certificates c where c.id = p_id
$$;
alter table public.tutor_certificates drop column if exists is_test;
drop table if exists public.test_courses;
drop table if exists public.test_designated;
