-- Undoes 20261228. First publish the older db-backup function, or no backup can be made.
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
end $function$;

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
    'goals', (select coalesce(json_agg(json_build_object('id', id, 'name', name, 'state', state) order by created_at), '[]') from public.room_goals where teacher_id = p_teacher and learner_id = p_learner and child_id is not distinct from p_child),
    'notes', (select coalesce(json_agg(json_build_object('id', id, 'body', body, 'shared', shared, 'at', created_at) order by created_at desc), '[]') from public.room_notes where teacher_id = p_teacher and learner_id = p_learner and child_id is not distinct from p_child and (shared or r = 'teacher')),
    -- a family sees the marking points of homework at once, and of a test only after it is marked
    'work', (select coalesce(json_agg(json_build_object('id', id, 'kind', kind, 'title', title, 'task', task, 'points', case when r <> 'family' or kind = 'homework' or status = 'marked' then points else '{}' end, 'pass_points', pass_points, 'tries', tries, 'due', due,
        'status', status, 'answer', case when status <> 'sent' or r = 'family' then answer else '' end, 'marks', case when status = 'marked' or r <> 'family' then marks end, 'comment', case when status = 'marked' or try_no > 1 or r <> 'family' then comment else '' end, 'try_no', try_no, 'handed_at', handed_at, 'marked_at', marked_at) order by created_at desc), '[]')
      from public.room_work where teacher_id = p_teacher and learner_id = p_learner and child_id is not distinct from p_child and (r = 'teacher' or status <> 'draft')));
end $function$;
drop function public.school_office(), public.market_schools(), public.school_page_save(jsonb), public.backup_once(text); drop table public.school_pages, public.backup_used;
