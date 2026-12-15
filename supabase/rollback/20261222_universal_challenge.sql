-- ROLLBACK of 20261222_universal_challenge: challenge only after a hard start; tutor_work_ok for public courses only.
create or replace function public.tutor_challenge_get(p_uid uuid, p_lesson integer) returns json
language sql stable security definer set search_path to '' as $function$
  select json_build_object('id', c.id, 'task', c.task, 'criteria', c.criteria, 'note', c.marker_note) from public.lesson_challenges c
  where c.lesson = p_lesson and c.retired_at is null and public.tutor_proof_due(p_uid, p_lesson) and public.tutor_work_ok(p_uid, p_lesson)
    and public.tutor_lesson_status(p_uid, p_lesson) in ('completed','shown')
  order by (select max(a.created_at) from public.tutor_attempts a where a.user_id = p_uid and a.challenge = c.id) nulls first, c.code limit 1
$function$;
create or replace function public.tutor_work_ok(p_uid uuid, p_lesson integer) returns boolean
language plpgsql stable security definer set search_path to '' as $function$
declare g json; t public.tutors; ps int;
begin
  if p_uid is null then return false; end if;
  select pos into ps from public.tutor_lessons where n = p_lesson;
  select tt.* into t from public.tutors tt join public.tutor_lessons l on l.tutor = tt.slug where l.n = p_lesson;
  if t.slug is null then return false; end if;
  g := public.tutor_gate(p_uid);
  if (g->>'staff')::boolean then return true; end if;
  return coalesce(t.enabled and (g->>'open')::boolean and (g->>'learner')::boolean and (g->>'accepted')::boolean and not (g->>'suspended')::boolean and not (g->>'access_paused')::boolean and (g->>'age')::int >= t.min_age and (not (g->>'minor')::boolean or (g->>'consented')::boolean) and (ps <= t.free_lessons or public.tutor_course_access(p_uid, t.slug)->>'version' is not null), false);
end $function$;
