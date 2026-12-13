-- 1. Removed chats stay for the 12 (or 24) months the privacy page promises; before, the nightly clean-up deleted them, with their cost.
-- 2. An enrolled student who reaches a message limit can still finish a lesson started in the last day (up to 40 more messages).
-- 3. A long lesson chat is no longer stopped at 40 messages: the teacher only reads the last 21 anyway, and the day and month limits still count.
-- 4. Staff can see how many messages real lessons use. 5. Students can take a copy of their own learning data.
create or replace function public.tutor_finish_lessons(p_uid uuid) returns int[] language sql stable security definer set search_path to '' as $$
  select coalesce(array_agg(distinct l.n), '{}') from public.tutor_settings s, public.tutor_conversations c
    join public.tutor_lessons l on l.n = c.lesson join public.tutors t on t.slug = l.tutor
    join public.tutor_enrolments e on e.user_id = p_uid and e.tutor = l.tutor
  where s.id = 1 and c.user_id = p_uid and c.kind = 'lesson'
    and exists (select 1 from public.tutor_messages m where m.conversation_id = c.id and m.role = 'user' and m.created_at > now() - interval '1 day')
    and public.tutor_lesson_status(p_uid, l.n) not in ('completed', 'shown')
    and (select count(*) from public.tutor_messages m where m.user_id = p_uid and m.role = 'user' and m.created_at > now() - interval '1 day') < s.daily_cap + 40
    and (select count(*) from public.tutor_messages m where m.user_id = p_uid and m.role = 'user' and m.created_at >= date_trunc('month', now())) < s.monthly_cap + 40
    and (public.tutor_course_access(p_uid, l.tutor)->>'used')::int < t.course_cap + 40 $$;

do $$ declare c record; f text; begin
  for c in select * from (values
    ('tutor_cleanup()', E'\n         or (c.deleted_at is not null and c.flagged is null)', ''),
    ('tutor_begin(uuid,uuid,integer,text,boolean,text,text)', '  if why is not null then return json_build_object(''blocked'', why); end if;',
      E'  -- only the message limits may be passed, and only to finish a started lesson of a course the student is enrolled in\n  if why is not null and not ((g->>''daily_cap'')::int > 0 and (g->>''monthly_cap'')::int > 0 and public.tutor_can_chat((g::jsonb || ''{"used_day":0,"used_month":0}'')::json) is null\n    and coalesce((select x.lesson from public.tutor_conversations x where x.id = p_conv and x.user_id = p_uid and x.kind = ''lesson''), case when p_conv is null and p_kind is distinct from ''question'' then p_lesson end, -1) = any (public.tutor_finish_lessons(p_uid))) then\n    return json_build_object(''blocked'', why);\n  end if;'),
    ('tutor_begin(uuid,uuid,integer,text,boolean,text,text)', 'if (acc->>''used'')::int >= t.course_cap then', 'if (acc->>''used'')::int >= t.course_cap and not (k = ''lesson'' and lid = any (public.tutor_finish_lessons(p_uid))) then'),
    ('tutor_begin(uuid,uuid,integer,text,boolean,text,text)', 'if cnt >= s.lesson_cap then', 'if k <> ''lesson'' and cnt >= s.lesson_cap then')
  ) v(fn, old, new) loop
    f := pg_get_functiondef(('public.' || c.fn)::regprocedure);
    if array_length(string_to_array(f, c.old), 1) <> 2 then raise exception 'text not found once in %: %', c.fn, c.old; end if;
    execute replace(f, c.old, c.new);
  end loop;
end $$;

-- what the page needs to know: how close the student is, and which lessons can still be finished
create or replace function public.tutor_limits() returns json language sql stable security definer set search_path to '' as $$
  select json_build_object('day_left', greatest((g->>'daily_cap')::int - (g->>'used_day')::int, 0), 'month_left', greatest((g->>'monthly_cap')::int - (g->>'used_month')::int, 0),
    'finish', case when (g->>'daily_cap')::int > 0 and (g->>'monthly_cap')::int > 0 and public.tutor_can_chat((g::jsonb || '{"used_day":0,"used_month":0}')::json) is null then public.tutor_finish_lessons((select auth.uid())) else '{}' end)
  from (select public.tutor_gate((select auth.uid())) g) x where (select auth.uid()) is not null $$;

-- one sitting = one person in one lesson with no gap over 30 minutes; sittings under 10 minutes are left out (tests and quick looks)
create or replace function public.staff_lesson_usage(p_days int default 90, p_staff boolean default false) returns json language plpgsql stable security definer set search_path to '' as $$
begin
  if not public.is_admin() then raise exception 'Staff only' using errcode = '42501'; end if;
  return (with m as (select m.user_id, c.lesson, m.created_at at, case when m.created_at - lag(m.created_at) over w > interval '30 minutes' then 1 else 0 end gap
      from public.tutor_messages m join public.tutor_conversations c on c.id = m.conversation_id
      where m.role = 'user' and c.kind = 'lesson' and m.is_staff = p_staff and m.created_at > now() - make_interval(days => least(greatest(p_days, 1), 365))
      window w as (partition by m.user_id, c.lesson order by m.created_at)),
    s as (select *, sum(gap) over (partition by user_id, lesson order by at) part from m),
    z as (select count(*) n, extract(epoch from max(at) - min(at)) / 60 mins from s group by user_id, lesson, part having max(at) - min(at) >= interval '10 minutes')
    select json_build_object('sittings', count(*), 'usual', percentile_cont(0.5) within group (order by n), 'high', percentile_cont(0.9) within group (order by n), 'most', max(n),
      'minutes', round(percentile_cont(0.5) within group (order by mins)), 'per45', round((sum(n) * 45 / nullif(sum(mins), 0))::numeric)) from z);
end $$;

-- the student's own copy. Examination questions and marking notes are left out: they are used again for other students.
create or replace function public.my_learning_data() returns json language plpgsql stable security definer set search_path to '' as $$
declare u uuid := (select auth.uid());
begin
  if u is null then raise exception 'Sign in first' using errcode = '42501'; end if;
  return json_build_object('made_on', now(), 'about', 'Your Seastack AI School learning data. Examination questions and marking notes are not included.',
    'rules_and_consent', (select json_build_object('rules_accepted', accepted_terms_at, 'parent_email', parent_email, 'parent_agreed', parent_consented_at, 'parent_withdrew', consent_withdrawn_at) from public.tutor_access where user_id = u),
    'courses', (select json_agg(json_build_object('teacher', tutor, 'since', created_at)) from public.tutor_enrolments where user_id = u),
    'exercises_passed', (select json_agg(json_build_object('lesson', lesson, 'exercise', exercise, 'on', passed_at) order by passed_at) from public.tutor_progress where user_id = u),
    'marks', (select json_agg(json_build_object('lesson', lesson, 'exercise', exercise, 'passed', passed, 'points', criteria, 'corrected', corrected, 'on', created_at) order by created_at) from public.tutor_attempts where user_id = u),
    'level_kept_for_teaching', (select json_agg(json_build_object('lesson', lesson, 'level', level, 'points_to_work_on', weak, 'updated', updated_at) order by lesson) from public.tutor_levels where user_id = u),
    'saved_work', (select json_agg(json_build_object('lesson', lesson, 'step', step, 'unfinished_answers', drafts, 'note', note, 'updated', updated_at) order by lesson) from public.tutor_work where user_id = u),
    'chats', (select json_agg(json_build_object('lesson', c.lesson, 'kind', c.kind, 'started', c.created_at, 'removed_from_list', c.deleted_at,
        'messages', (select json_agg(json_build_object('from', case m.role when 'user' then 'you' else 'AI teacher' end, 'text', m.body, 'on', m.created_at) order by m.created_at) from public.tutor_messages m where m.conversation_id = c.id and not m.hidden)) order by c.created_at)
      from public.tutor_conversations c where c.user_id = u and c.kind <> 'exam'),
    'examinations', (select json_agg(json_build_object('teacher', z.tutor, 'kind', z.kind, 'practice', z.practice, 'started', z.started_at, 'handed_in', z.submitted_at, 'result', case when z.status = 'decided' then z.result - 'concern' - 'odd' end,
        'answers', (select json_agg(json_build_object('question', a.pos, 'answer', a.answer) order by a.pos) from public.exam_answers a where a.sitting = z.id)) order by z.started_at)
      from public.exam_sittings z where z.user_id = u),
    'checks_you_asked_for', (select json_agg(json_build_object('reason', reason, 'status', status, 'reply', reply, 'on', created_at) order by created_at) from public.grade_appeals where user_id = u),
    'corrected_marks', (select json_agg(json_build_object('reason', reason, 'on', created_at) order by created_at) from public.grade_corrections where user_id = u),
    'certificates', (select json_agg(json_build_object('course', course, 'name_shown', shown_name, 'issued', issued_at, 'withdrawn', withdrawn_at)) from public.tutor_certificates where user_id = u));
end $$;

revoke execute on function public.tutor_finish_lessons(uuid), public.tutor_limits(), public.staff_lesson_usage(int, boolean), public.my_learning_data() from public, anon, authenticated;
grant execute on function public.tutor_limits(), public.staff_lesson_usage(int, boolean), public.my_learning_data() to authenticated;
grant execute on function public.tutor_finish_lessons(uuid) to service_role;
