-- Test accounts, two corrections (14 Dec 2026).
-- 1. Leaving a test account really ends it. A sign-in credential is normally accepted by the database until it expires (up to 60 minutes), even
--    after sign-out. For the five TEST accounts every request now also needs a session that still exists. Nothing changes for any other account.
-- 2. Records of test accounts are left out of the staff statistics. Real money spent on AI stays in the totals, because the bill is real.
-- Undo: supabase/rollback/20270110_test_sessions_and_stats.sql
create function public.test_session_ok() returns boolean language sql stable security definer set search_path to '' as $$
  select case when not public.is_test_account((select auth.uid())) then true
    else exists (select 1 from auth.sessions s where s.id::text = (select auth.jwt()) ->> 'session_id' and s.user_id = (select auth.uid()) and (s.not_after is null or s.not_after > now())) end;
$$;
create function public.api_request_check() returns void language plpgsql stable security definer set search_path to '' as $$
begin
  if (select auth.uid()) is null then return; end if;
  if not public.test_session_ok() then raise sqlstate 'PT401' using message = 'This test session has ended.'; end if;
end $$;
revoke all on function public.test_session_ok(), public.api_request_check() from public;
grant execute on function public.test_session_ok(), public.api_request_check() to anon, authenticated, service_role;
-- files do not pass through the data API, so the same rule stands on the file store
create policy test_session_files on storage.objects as restrictive for all to authenticated using ((select public.test_session_ok())) with check ((select public.test_session_ok()));
do $$
declare r record; d text; n text;
begin
  for r in select * from (values
    ('assistant_staff', 'count(distinct user_id) from public.assistant_usage where', 'count(distinct user_id) from public.assistant_usage where not public.is_test_account(user_id) and'),
    ('assistant_staff', 'count(*) from public.assistant_usage where', 'count(*) from public.assistant_usage where not public.is_test_account(user_id) and'),
    ('assistant_staff', 'count(*) n from public.assistant_usage where', 'count(*) n from public.assistant_usage where not public.is_test_account(user_id) and'),
    ('assistant_staff', 'count(*) from public.teacher_resources)', 'count(*) from public.teacher_resources where not public.is_test_account(teacher_id))'),
    ('assistant_staff', 'count(distinct resource_id) from public.teacher_resource_shares)', 'count(distinct x.resource_id) from public.teacher_resource_shares x join public.teacher_resources y on y.id = x.resource_id where not public.is_test_account(y.teacher_id))'),
    ('lesson_files_staff', 'count(distinct teacher_id) from public.lesson_files)', 'count(distinct teacher_id) from public.lesson_files where not public.is_test_account(teacher_id))'),
    ('lesson_files_staff', 'count(*) from public.lesson_files)', 'count(*) from public.lesson_files where not public.is_test_account(teacher_id))'),
    ('lesson_files_staff', 'sum(size), 0) from public.lesson_files)', 'sum(size), 0) from public.lesson_files where not public.is_test_account(teacher_id))'),
    ('lesson_files_staff', 'where scan = ''waiting'')', 'where scan = ''waiting'' and not public.is_test_account(teacher_id))'),
    ('lesson_files_staff', 'where scan = ''blocked'')', 'where scan = ''blocked'' and not public.is_test_account(teacher_id))'),
    ('lesson_files_staff', 'where not own and at >', 'where not own and not public.is_test_account(user_id) and not public.is_test_account(teacher_id) and at >'),
    ('lesson_files_staff', 'on t.id = f.teacher_id group by', 'on t.id = f.teacher_id where not public.is_test_account(f.teacher_id) group by'),
    ('attention_counts', 'where t.status = ''pending''', 'where not public.is_test_account(t.id) and t.status = ''pending'''),
    ('attention_counts', 'where s.status = ''pending''', 'where not public.is_test_account(s.id) and s.status = ''pending'''),
    ('attention_counts', 'where b.attendance_disputed)', 'where b.attendance_disputed and not public.is_test_account(b.learner_id))'),
    ('attention_counts', 'where c.review_status = ''pending'')', 'where c.review_status = ''pending'' and not public.is_test_account(c.teacher_id))'),
    ('teacher_levels', 'where t.status = ''approved''', 'where t.status = ''approved'' and not public.is_test_account(t.id)'),
    ('staff_school_office', 'where x.user_id = a.user_id)', 'where x.user_id = a.user_id) and not public.is_test_account(a.user_id)'),
    ('staff_school_office', 'count(*) from public.tutor_enrolments)', 'count(*) from public.tutor_enrolments z where not public.is_test_account(z.user_id))'),
    ('staff_school_office', 'count(*) from public.tutor_certificates)', 'count(*) from public.tutor_certificates z where not public.is_test_account(z.user_id))'),
    ('staff_tutor_overview', 'where role = ''user'' and created_at', 'where role = ''user'' and not public.is_test_account(user_id) and created_at'),
    ('staff_tutor_overview', 'count(distinct user_id) from public.tutor_messages where', 'count(distinct user_id) from public.tutor_messages where not public.is_test_account(user_id) and'),
    ('tutor_messages_tag', 'where a.user_id = new.user_id)', 'where a.user_id = new.user_id) or public.is_test_account(new.user_id)')
  ) v(f, a, b) loop
    select pg_get_functiondef(p.oid) into d from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = r.f;
    n := replace(d, r.a, r.b);
    if d is null or n = d then raise exception 'Not found in %: %', r.f, r.a; end if;
    execute n;
  end loop;
end $$;
-- last step: the data API asks the check before every request
do $$ begin
  if exists (select 1 from pg_roles where rolname = 'authenticator') then
    execute 'alter role authenticator set pgrst.db_pre_request = ''public.api_request_check''';
    perform pg_notify('pgrst', 'reload config');
  end if;
end $$;
