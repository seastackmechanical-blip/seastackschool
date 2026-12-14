-- Undo of 20270110_test_sessions_and_stats.sql. First the request check, so the data API never points at a missing function.
do $$ begin
  if exists (select 1 from pg_roles where rolname = 'authenticator') then execute 'alter role authenticator reset pgrst.db_pre_request'; perform pg_notify('pgrst', 'reload config'); end if;
end $$;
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
    n := replace(d, r.b, r.a);
    if d is null or n = d then raise exception 'Not found in %: %', r.f, r.b; end if;
    execute n;
  end loop;
end $$;
drop policy if exists test_session_files on storage.objects;
drop function public.api_request_check(); drop function public.test_session_ok();
