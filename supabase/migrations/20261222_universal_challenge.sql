-- APPLIED 15 Dec 2026 (owner-approved controlled validation, AI School closed to genuine students).
-- 1. Every learner gets an independent new-situation challenge once all practice exercises are passed,
--    not only learners who struggled. Each situation is offered once; when all are used without a pass
--    the classroom recommends further practice (no repeats, no endless loop).
-- 2. tutor_work_ok also opens a switched-off course for the TEST-enrolled synthetic adult (drafts, step, challenge),
--    matching tutor_begin (20261220).
create or replace function public.tutor_challenge_get(p_uid uuid, p_lesson integer) returns json
language sql stable security definer set search_path to '' as $function$
  select json_build_object('id', c.id, 'task', c.task, 'criteria', c.criteria, 'note', c.marker_note)
  from public.lesson_challenges c
  where c.lesson = p_lesson and c.retired_at is null
    and public.tutor_work_ok(p_uid, p_lesson)
    and public.tutor_lesson_status(p_uid, p_lesson) in ('completed','shown')
    and not exists (select 1 from public.tutor_attempts a where a.user_id = p_uid and a.lesson = p_lesson and a.challenge is not null and a.passed)
    -- each situation is offered once: a failed one is never shown again, so it can never become a "seen" pass
    and not exists (select 1 from public.tutor_attempts a where a.user_id = p_uid and a.challenge = c.id)
  order by c.code
  limit 1
$function$;

create or replace function public.tutor_work_ok(p_uid uuid, p_lesson integer) returns boolean
language plpgsql stable security definer set search_path to '' as $function$
declare g json; t public.tutors; ps int; testok boolean;
begin
  if p_uid is null then return false; end if;
  select pos into ps from public.tutor_lessons where n = p_lesson;
  select tt.* into t from public.tutors tt join public.tutor_lessons l on l.tutor = tt.slug where l.n = p_lesson;
  if t.slug is null then return false; end if;
  g := public.tutor_gate(p_uid);
  if (g->>'staff')::boolean then return true; end if;
  testok := exists (select 1 from public.test_courses tc where tc.tutor = t.slug)
        and exists (select 1 from public.tutor_enrolments e where e.user_id = p_uid and e.tutor = t.slug and e.source = 'test')
        and public.test_enrol_ok(p_uid);
  return coalesce((t.enabled or testok) and (g->>'open')::boolean and (g->>'learner')::boolean and (g->>'accepted')::boolean
    and not (g->>'suspended')::boolean and not (g->>'access_paused')::boolean and (g->>'age')::int >= t.min_age
    and (not (g->>'minor')::boolean or (g->>'consented')::boolean)
    and (ps <= t.free_lessons or public.tutor_course_access(p_uid, t.slug)->>'version' is not null), false);
end $function$;
