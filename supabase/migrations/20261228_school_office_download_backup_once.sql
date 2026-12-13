-- 1. a signed backup request works once  2. the data download holds reports and human-teacher work  3. the school's own office and public page  4. lessons and attendance in a room
-- Hidden: the school office and rooms follow market_on. Undo: supabase/rollback/20261228_school_office_download_backup_once.sql
-- ---------- 1. a signed backup request works once ----------
create table public.backup_used (request text primary key, at timestamptz not null default now());
alter table public.backup_used enable row level security; revoke all on public.backup_used from public, anon, authenticated; grant all on public.backup_used to service_role;
create function public.backup_once(p_request text) returns boolean language plpgsql security definer set search_path to '' as $$
begin
  delete from public.backup_used where at < now() - interval '1 hour';      -- a request is refused after 5 minutes anyway
  insert into public.backup_used (request) values (p_request) on conflict do nothing; return found;
end $$;
revoke all on function public.backup_once(text) from public, anon, authenticated; grant execute on function public.backup_once(text) to service_role;

-- ---------- 2. the data download ----------
CREATE OR REPLACE FUNCTION public.my_learning_data()
 RETURNS json
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare u uuid := (select auth.uid());
begin
  if u is null then raise exception 'Sign in first' using errcode = '42501'; end if;
  if public.exam_running(u) then raise exception 'Finish the examination you have open first. Then you can take a copy of your data.'; end if;
  return json_build_object('made_on', now(), 'about', 'Your learning data from SeastackSchool and Seastack AI School. Not included: examination questions, marking notes, private notes of teachers and staff, and names or details of other people.',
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
    'certificates', (select json_agg(json_build_object('course', course, 'name_shown', shown_name, 'issued', issued_at, 'withdrawn', withdrawn_at)) from public.tutor_certificates where user_id = u),
    'reports_about_ai_answers', (select json_agg(json_build_object('reason', reason, 'what_you_wrote', details, 'status', status, 'on', created_at) order by created_at) from public.tutor_reports where reporter_id = u),
    'reports_about_teachers', (select json_agg(json_build_object('about', category, 'what_you_wrote', details, 'status', status, 'on', created_at) order by created_at) from public.reports where reporter_id = u),
    'messages_to_support', (select json_agg(json_build_object('topic', topic, 'what_you_wrote', message, 'status', status, 'on', created_at) order by created_at) from public.support_messages where user_id = u),
    'work_with_human_teachers', (select json_agg(json_build_object('kind', kind, 'title', title, 'task', task, 'your_answer', answer, 'status', status, 'points', case when status = 'marked' then to_json(points) end, 'marks', case when status = 'marked' then to_json(marks) end, 'comment', case when status = 'marked' or try_no > 1 then comment end, 'on', created_at) order by created_at) from public.room_work where learner_id = u and status <> 'draft'),
    'goals_with_human_teachers', (select json_agg(json_build_object('goal', name, 'state', case state when 2 then 'reached' when 1 then 'working on it' else 'not started' end, 'on', created_at) order by created_at) from public.room_goals where learner_id = u),
    'notes_shared_with_you', (select json_agg(json_build_object('note', body, 'on', created_at) order by created_at) from public.room_notes where learner_id = u and shared),
    'messages_you_sent_to_teachers', (select json_agg(json_build_object('text', body, 'on', created_at) order by created_at) from public.messages where learner_id = u and not from_teacher),
    'reviews_you_wrote', (select json_agg(json_build_object('stars', stars, 'text', body, 'on', created_at) order by created_at) from public.reviews where learner_id = u));
end $function$;

-- ---------- 3. schools ----------
create table public.school_pages (          -- what a school writes about itself; SeastackSchool sets no teaching rules here
  school_id uuid primary key references public.schools(id) on delete cascade, line text not null default '' check (char_length(line) <= 160), color text not null default 'purple' check (color in ('purple', 'blue', 'green', 'red', 'orange', 'black')),
  courses jsonb not null default '[]' check (jsonb_typeof(courses) = 'array'), rules jsonb not null default '{}' check (jsonb_typeof(rules) = 'object'), updated_at timestamptz not null default now()
);
alter table public.school_pages enable row level security; revoke all on public.school_pages from public, anon, authenticated; grant all on public.school_pages to service_role;
create function public.school_page_save(p jsonb) returns void language plpgsql security definer set search_path to '' as $$
declare me uuid := (select auth.uid()); cs jsonb := '[]'; rs jsonb := '{}'; x jsonb; k text; t text;
begin
  if not public.market_on(me) or not exists (select 1 from public.schools where id = me and status <> 'suspended') then raise exception 'Only a school account can do this' using errcode = '42501'; end if;
  if jsonb_typeof(p) is distinct from 'object' or jsonb_typeof(coalesce(p->'courses', '[]')) <> 'array' or jsonb_array_length(coalesce(p->'courses', '[]')) > 20 then raise exception 'This cannot be saved'; end if;
  for x in select * from jsonb_array_elements(coalesce(p->'courses', '[]')) loop
    t := public.room_check(x->>'name'); if t = '' then raise exception 'Give every course a name'; end if;
    if char_length(t) > 120 or char_length(coalesce(x->>'about', '')) > 800 then raise exception 'A course name or text is too long'; end if;
    cs := cs || jsonb_build_array(jsonb_build_object('name', t, 'about', public.room_check(x->>'about')));
  end loop;
  foreach k in array array['booking', 'work', 'results', 'safety'] loop
    t := public.room_check(p->'rules'->>k); if char_length(t) > 1500 then raise exception 'A rule is too long'; end if;
    if t <> '' then rs := rs || jsonb_build_object(k, t); end if;
  end loop;
  insert into public.school_pages (school_id, line, color, courses, rules) values (me, public.room_check(p->>'line'), coalesce(p->>'color', 'purple'), cs, rs)
    on conflict (school_id) do update set line = excluded.line, color = excluded.color, courses = excluded.courses, rules = excluded.rules, updated_at = now();
end $$;
create function public.market_schools() returns json language sql stable security definer set search_path to '' as $$
  select case when public.market_on((select auth.uid())) then (select coalesce(json_agg(json_build_object('id', p.school_id, 'line', p.line, 'color', p.color, 'courses', p.courses, 'rules', p.rules)), '[]')
    from public.school_pages p join public.schools s on s.id = p.school_id where s.status = 'approved' or s.id = (select auth.uid())) else '[]' end $$;
-- the school sees numbers for each teacher and student. It does not see a teacher's private notes.
create function public.school_office() returns json language sql stable security definer set search_path to '' as $$
  with me as (select s.id from public.schools s where s.id = (select auth.uid()) and s.status <> 'suspended' and public.market_on(s.id)),
  b as (select b.*, c.teacher_id, c.title, c.duration_min from public.bookings b join public.classes c on c.id = b.class_id join public.teachers t on t.id = c.teacher_id join me on me.id = t.school_id)
  select case when exists (select 1 from me) then json_build_object(
    'teachers', (select coalesce(json_agg(json_build_object('id', t.id, 'name', t.full_name, 'status', t.status, 'classes', (select count(*) from public.classes c where c.teacher_id = t.id),
        'open_hours', coalesce((select sum((h->>2)::int - (h->>1)::int) from public.teacher_schedules s, jsonb_array_elements(s.hours) h where s.teacher_id = t.id), 0) / 60.0,
        'given', (select count(distinct (b.class_id, b.starts_at)) from b where b.teacher_id = t.id and b.status = 'booked' and b.starts_at < now()), 'next_14_days', (select count(distinct (b.class_id, b.starts_at)) from b where b.teacher_id = t.id and b.status = 'booked' and b.starts_at between now() and now() + interval '14 days'),
        'dropped', (select count(distinct (b.class_id, b.starts_at)) from b where b.teacher_id = t.id and b.status = 'cancelled' and b.cancelled_by = t.id),
        'to_mark', (select count(*) from public.room_work w where w.teacher_id = t.id and w.status = 'handed_in')) order by t.full_name), '[]') from public.teachers t join me on me.id = t.school_id),
    'students', (select coalesce(json_agg(z order by z.student), '[]') from (select b.teacher_id teacher, b.learner_id learner, b.child_id child, max(b.attendee_name) student, (select full_name from public.teachers where id = b.teacher_id) teacher_name,
        count(*) filter (where b.status = 'booked' and b.starts_at < now()) lessons, count(*) filter (where b.status = 'booked' and b.starts_at < now() and b.attendance = 'no_show') missed, min(b.starts_at) filter (where b.status = 'booked' and b.starts_at > now()) next_at,
        (select count(*) from public.room_work w where w.teacher_id = b.teacher_id and w.learner_id = b.learner_id and w.child_id is not distinct from b.child_id and w.status = 'marked') marked,
        (select count(*) from public.room_goals g where g.teacher_id = b.teacher_id and g.learner_id = b.learner_id and g.child_id is not distinct from b.child_id and g.state = 2) reached,
        (select count(*) from public.room_goals g where g.teacher_id = b.teacher_id and g.learner_id = b.learner_id and g.child_id is not distinct from b.child_id) goals
      from b group by 1, 2, 3 having count(*) filter (where b.status = 'booked') > 0) z),
    'week', (select coalesce(json_agg(z order by z.at), '[]') from (select b.starts_at at, b.class_id class, b.title, b.duration_min mins, (select full_name from public.teachers where id = b.teacher_id) teacher, count(*) students from b where b.status = 'booked' and b.starts_at between now() and now() + interval '14 days' group by b.starts_at, b.class_id, b.title, b.duration_min, b.teacher_id limit 300) z)) end $$;
do $$ declare f text; begin
  for f in select p.oid::regprocedure::text from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('school_page_save', 'market_schools', 'school_office') loop
    execute format('revoke all on function %s from public, anon, authenticated', f); execute format('grant execute on function %s to authenticated, service_role', f); end loop;
end $$;

-- ---------- 4. a room also shows the lessons that were held ----------
CREATE OR REPLACE FUNCTION public.room_get(p_teacher uuid, p_learner uuid, p_child uuid)
 RETURNS json
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare r text := public.room_role(p_teacher, p_learner, p_child);
begin
  if r is null then raise exception 'This room is not open to you' using errcode = '42501'; end if;
  return json_build_object('role', r, 'teacher_name', (select full_name from public.teachers where id = p_teacher),
    'student', coalesce((select first_name from public.children where id = p_child), (select full_name from public.learners where id = p_learner)),
    'lessons', (select coalesce(json_agg(z order by z.at desc), '[]') from (select b.starts_at at, c.title, c.duration_min mins, b.trial, b.status = 'cancelled' cancelled, b.attendance from public.bookings b join public.classes c on c.id = b.class_id
      where c.teacher_id = p_teacher and b.learner_id = p_learner and b.child_id is not distinct from p_child and b.starts_at < now() order by b.starts_at desc limit 100) z),
    'goals', (select coalesce(json_agg(json_build_object('id', id, 'name', name, 'state', state) order by created_at), '[]') from public.room_goals where teacher_id = p_teacher and learner_id = p_learner and child_id is not distinct from p_child),
    'notes', (select coalesce(json_agg(json_build_object('id', id, 'body', body, 'shared', shared, 'at', created_at) order by created_at desc), '[]') from public.room_notes where teacher_id = p_teacher and learner_id = p_learner and child_id is not distinct from p_child and (shared or r = 'teacher')),
    -- a family sees the marking points of homework at once, and of a test only after it is marked
    'work', (select coalesce(json_agg(json_build_object('id', id, 'kind', kind, 'title', title, 'task', task, 'points', case when r <> 'family' or kind = 'homework' or status = 'marked' then points else '{}' end, 'pass_points', pass_points, 'tries', tries, 'due', due,
        'status', status, 'answer', case when status <> 'sent' or r = 'family' then answer else '' end, 'marks', case when status = 'marked' or r <> 'family' then marks end, 'comment', case when status = 'marked' or try_no > 1 or r <> 'family' then comment else '' end, 'try_no', try_no, 'handed_at', handed_at, 'marked_at', marked_at) order by created_at desc), '[]')
      from public.room_work where teacher_id = p_teacher and learner_id = p_learner and child_id is not distinct from p_child and (r = 'teacher' or status <> 'draft')));
end $function$;
