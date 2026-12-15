-- Rollback of 20261219_test_enrolment.sql. Removes test enrolments first (they are test data only).
delete from public.tutor_enrolments where source = 'test';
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
