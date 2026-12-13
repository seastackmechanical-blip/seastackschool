-- 1. Understanding after confusion is proved on a NEW situation, never by rewording an old answer. 2. Students are told when a mark or record changes.
-- 3. A second, last check of a mark by a different person. 4. A separate sign-in for the academic reviewer, without any student data.
-- Approved by the owner 13 Dec 2026. No question or scenario text is in this file (the repository is public). To undo: supabase/rollback/20261224_*.sql
create schema if not exists undo_20261224;
revoke all on schema undo_20261224 from public, anon, authenticated;
create table if not exists undo_20261224.functions as select p.oid::regprocedure::text signature, pg_get_functiondef(p.oid) definition from pg_proc p where p.pronamespace = 'public'::regnamespace
  and p.proname in ('tutor_levels_update','tutor_lesson_status','tutor_level_redo','tutor_work_get','grade_appeal','staff_appeal_decide','staff_exam_office','exam_paper','tutor_record','course_bank_version');
alter table undo_20261224.functions enable row level security;

-- ---------- 1. new scenarios ----------
create table if not exists public.lesson_challenges (          -- add only: a change is a new version, so an old mark always shows what was asked
  id uuid primary key default gen_random_uuid(),
  lesson int not null references public.tutor_lessons(n) on delete cascade,
  code text not null check (code ~ '^[a-z0-9-]{1,40}$'), version int not null default 1,
  task text not null check (char_length(task) between 10 and 1500),
  criteria jsonb not null check (jsonb_typeof(criteria) = 'array' and jsonb_array_length(criteria) between 1 and 8),
  marker_note text not null default '',
  retired_at timestamptz, created_at timestamptz not null default now(),
  unique (lesson, code, version)
);
create unique index if not exists lesson_challenges_now on public.lesson_challenges (lesson, code) where retired_at is null;
alter table public.lesson_challenges enable row level security;
revoke all on public.lesson_challenges from anon, authenticated;
alter table public.tutor_attempts add column if not exists challenge uuid references public.lesson_challenges(id);
create index if not exists tutor_attempts_challenge on public.tutor_attempts (challenge);
-- since when, and why, this learner has to show the skill on a new situation
alter table public.tutor_levels add column if not exists proof_from timestamptz, add column if not exists proof_why text check (proof_why in ('lost','misses'));

create or replace function public.tutor_proof_due(p_uid uuid, p_lesson int) returns boolean language sql stable security definer set search_path to '' as $$
  select exists (select 1 from public.tutor_levels v where v.user_id = p_uid and v.lesson = p_lesson and v.proof_from is not null
    and not exists (select 1 from public.tutor_attempts a where a.user_id = p_uid and a.lesson = p_lesson and a.challenge is not null and a.passed and a.created_at > v.proof_from))
$$;
-- the next scenario: one this learner has not met, otherwise the one met longest ago
create or replace function public.tutor_challenge_get(p_uid uuid, p_lesson int) returns json language sql stable security definer set search_path to '' as $$
  select json_build_object('id', c.id, 'task', c.task, 'criteria', c.criteria, 'note', c.marker_note) from public.lesson_challenges c
  where c.lesson = p_lesson and c.retired_at is null and public.tutor_proof_due(p_uid, p_lesson) and public.tutor_work_ok(p_uid, p_lesson) and public.tutor_lesson_status(p_uid, p_lesson) in ('completed','shown')
  order by (select max(a.created_at) from public.tutor_attempts a where a.user_id = p_uid and a.challenge = c.id) nulls first, c.code limit 1
$$;
create or replace function public.lesson_challenges_load(p_tutor text, p jsonb) returns int language plpgsql security definer set search_path to '' as $$
declare x jsonb; ln int; old public.lesson_challenges; n int := 0;
begin
  for x in select * from jsonb_array_elements(p) loop
    select l.n into ln from public.tutor_lessons l where l.tutor = p_tutor and l.pos = (x->>'lesson')::int;
    if ln is null then raise exception 'No lesson % in this course', x->>'lesson'; end if;
    select * into old from public.lesson_challenges where lesson = ln and code = x->>'code' order by version desc limit 1;
    if old.id is not null and old.retired_at is null and old.task = x->>'task' and old.criteria = x->'criteria' and old.marker_note = coalesce(x->>'note', '') then continue; end if;
    update public.lesson_challenges set retired_at = now() where id = old.id and retired_at is null;
    insert into public.lesson_challenges (lesson, code, version, task, criteria, marker_note) values (ln, x->>'code', coalesce(old.version, 0) + 1, x->>'task', x->'criteria', coalesce(x->>'note', ''));
    n := n + 1;
  end loop;
  return n;
end $$;

-- ---------- 3. a second, last check ----------
alter table public.grade_appeals add column if not exists round int not null default 1 check (round in (1, 2));
drop index if exists public.grade_appeals_one;
create unique index if not exists grade_appeals_round on public.grade_appeals (kind, target, round);
create or replace function public.appeal_note(p_kind text, p_target uuid) returns json language sql stable security definer set search_path to '' as $$
  select json_build_object('status', g.status, 'reply', g.reply, 'round', g.round, 'again', g.round = 1 and g.status in ('declined','partly') and g.decided_at > now() - interval '14 days')
  from public.grade_appeals g where g.kind = p_kind and g.target = p_target order by g.round desc limit 1
$$;
create or replace function public.grade_appeal(p_kind text, p_target uuid, p_reason text) returns void
language plpgsql security definer set search_path to '' as $$
declare uid uuid := (select auth.uid()); slug text; said text; until timestamptz; note json;
begin
  if uid is null then raise exception 'Sign in first' using errcode = '42501'; end if;
  if char_length(btrim(coalesce(p_reason, ''))) not between 10 and 1000 then raise exception 'Say in a sentence or two what you think is wrong (10 to 1,000 letters).'; end if;
  if p_kind = 'exam' then
    select s.tutor, a.answer, s.decided_at + make_interval(days => (s.rules->>'appeal_days')::int) into slug, said, until
    from public.exam_answers a join public.exam_sittings s on s.id = a.sitting where a.id = p_target and s.user_id = uid and s.status = 'decided';
  elsif p_kind = 'exercise' then
    select l.tutor, (select q.body from public.tutor_messages m join public.tutor_messages q on q.conversation_id = m.conversation_id and q.role = 'user' and q.created_at <= m.created_at where m.id = t.message_id order by q.created_at desc limit 1),
      t.created_at + make_interval(days => coalesce(e.appeal_days, 30)) into slug, said, until
    from public.tutor_attempts t join public.tutor_lessons l on l.n = t.lesson left join public.course_exams e on e.tutor = l.tutor where t.id = p_target and t.user_id = uid;
  end if;
  if slug is null then raise exception 'Not found' using errcode = '42501'; end if;
  note := public.appeal_note(p_kind, p_target);
  if note is not null and not (note->>'again')::boolean then
    raise exception '%', case when note->>'status' = 'open' then 'You have already asked for a check of this mark.' when (note->>'round')::int = 2 then 'This mark has been checked twice. The second answer is final.' else 'The time to ask again has passed.' end;
  end if;
  if note is null and now() > until then raise exception 'The time to ask for a check has passed.'; end if;
  insert into public.grade_appeals (user_id, tutor, kind, target, reason, answer_copy, round) values (uid, slug, p_kind, p_target, btrim(p_reason), said, case when note is null then 1 else 2 end) on conflict do nothing;
  if not found then raise exception 'You have already asked for a check of this mark.'; end if;
end $$;

-- ---------- 2. tell the student ----------
create or replace function public.record_alert() returns trigger language plpgsql security definer set search_path to '' as $$
declare c text; link text;
begin
  select subject into c from public.tutors where slug = new.tutor; link := '#/course/' || new.tutor;
  if tg_table_name = 'grade_corrections' then
    if left(new.reason, 7) <> 'Appeal:' then
      perform public.notify(new.user_id, 'record', 'A mark in your course record was corrected', c || ': a person corrected one of your marks. Reason: ' || new.reason || '. If you disagree, you can ask for a check on your course page.', link, 'record:c:' || new.id);
    end if;
  elsif tg_table_name = 'grade_appeals' then
    perform public.notify(new.user_id, 'record', 'We have checked your mark', c || ': ' || case new.status when 'declined' then 'the mark stays the same. ' when 'partly' then 'part of the mark was changed. ' else 'the mark was changed. ' end
      || case when new.round = 1 and new.status <> 'upheld' then 'You can ask once more within 14 days, and a different person decides. ' else '' end || new.reply, link, 'record:a:' || new.id);
  elsif tg_table_name = 'exam_sittings' then
    perform public.notify(new.user_id, 'record', case when new.status = 'void' then 'An examination paper no longer counts' else 'Your result is ready' end,
      c || ': ' || case when new.status = 'void' then 'staff set this paper aside. It does not use up one of your attempts. Write to us from the Help page if you did not expect this.' else 'a person has finished checking your work. Open your course page to see it.' end, link, 'record:s:' || new.id || new.status);
  else
    perform public.notify(new.user_id, 'record', case when new.withdrawn_at is null then 'Your certificate is valid again' else 'Your certificate was withdrawn' end,
      c || ': ' || case when new.withdrawn_at is null then 'after a corrected mark, your certificate counts again.' else 'after a corrected mark, the conditions for it are no longer met. Open your course page to see what is missing, or write to us from the Help page.' end, link, 'record:w:' || new.id || ':' || clock_timestamp());
  end if;
  return null;
exception when others then raise warning 'student not told: %', sqlerrm; return null;   -- the correction itself still stands
end $$;
create or replace trigger record_alert after insert on public.grade_corrections for each row execute function public.record_alert();
create or replace trigger record_alert after update on public.grade_appeals for each row when (old.status = 'open' and new.status <> 'open') execute function public.record_alert();
create or replace trigger record_alert after update on public.exam_sittings for each row when ((old.status = 'review' and new.status = 'decided') or (old.status <> 'void' and new.status = 'void')) execute function public.record_alert();
create or replace trigger record_alert after update on public.tutor_certificates for each row when (old.withdrawn_at is distinct from new.withdrawn_at) execute function public.record_alert();

-- ---------- 4. the academic reviewer: reads lessons, scenarios, questions and rules, and records a decision. Sees no student. ----------
create table if not exists public.academic_reviewers (
  user_id uuid not null references auth.users(id) on delete cascade,
  tutor text not null references public.tutors(slug) on delete cascade,
  full_name text not null check (char_length(full_name) between 2 and 80),
  qualification text not null check (char_length(qualification) between 2 and 200),
  ends_on date not null,
  added_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  primary key (user_id, tutor)
);
create index if not exists academic_reviewers_tutor on public.academic_reviewers (tutor);
create index if not exists academic_reviewers_by on public.academic_reviewers (added_by);
alter table public.academic_reviewers enable row level security;
revoke all on public.academic_reviewers from anon, authenticated;
create or replace function public.reviewer_ok(p_tutor text) returns boolean language sql stable security definer set search_path to '' as $$
  select public.is_boss() or (coalesce((select auth.jwt())->>'aal', 'aal1') = 'aal2'
    and exists (select 1 from public.academic_reviewers r where r.user_id = (select auth.uid()) and r.tutor = p_tutor and r.ends_on >= current_date))
$$;
create or replace function public.boss_reviewer(p_email text, p_tutor text, p_name text, p_qualification text, p_ends_on date) returns void language plpgsql security definer set search_path to '' as $$
declare u uuid;
begin
  if not public.is_boss() then raise exception 'Only the admin boss can choose a reviewer' using errcode = '42501'; end if;
  select id into u from auth.users where lower(email) = lower(btrim(p_email)) and email_confirmed_at is not null;
  if u is null then raise exception 'This person needs a SeastackSchool account with a confirmed email first'; end if;
  if p_ends_on is null then delete from public.academic_reviewers where user_id = u and tutor = p_tutor;
  else
    if p_ends_on < current_date or p_ends_on > current_date + 366 then raise exception 'Choose an end date within one year'; end if;
    if exists (select 1 from public.tutor_enrolments e where e.user_id = u and e.tutor = p_tutor) then raise exception 'A student of this course cannot review it'; end if;
    insert into public.academic_reviewers (user_id, tutor, full_name, qualification, ends_on, added_by) values (u, p_tutor, btrim(p_name), btrim(p_qualification), p_ends_on, (select auth.uid()))
    on conflict (user_id, tutor) do update set full_name = excluded.full_name, qualification = excluded.qualification, ends_on = excluded.ends_on, added_by = excluded.added_by;
  end if;
  perform public.audit('reviewer_access', 'tutor', p_tutor, case when p_ends_on is null then 'removed' else 'given until ' || p_ends_on end, null, null);
end $$;
create or replace function public.reviewer_home() returns json language plpgsql stable security definer set search_path to '' as $$
begin
  if (select auth.uid()) is null then raise exception 'Sign in first' using errcode = '42501'; end if;
  return json_build_object('boss', public.is_boss(), 'two_step', public.is_boss() or coalesce((select auth.jwt())->>'aal', 'aal1') = 'aal2',
    'courses', (select coalesce(json_agg(json_build_object('slug', t.slug, 'subject', t.subject, 'teacher', t.name,
        'until', (select r.ends_on from public.academic_reviewers r where r.user_id = (select auth.uid()) and r.tutor = t.slug)) order by t.sort), '[]')
      from public.tutors t where exists (select 1 from public.course_exams e where e.tutor = t.slug)
        and (public.is_boss() or exists (select 1 from public.academic_reviewers r where r.user_id = (select auth.uid()) and r.tutor = t.slug and r.ends_on >= current_date))),
    'reviewers', case when public.is_boss() then (select coalesce(json_agg(json_build_object('name', r.full_name, 'qualification', r.qualification, 'course', r.tutor, 'until', r.ends_on, 'email', u.email)), '[]')
      from public.academic_reviewers r join auth.users u on u.id = r.user_id) end);
end $$;
create or replace function public.reviewer_pack(p_tutor text) returns json language plpgsql security definer set search_path to '' as $$
begin
  if not public.reviewer_ok(p_tutor) then raise exception 'This page is for the academic reviewer of this course' using errcode = '42501'; end if;
  perform public.audit('review_pack_read', 'tutor', p_tutor, p_tutor, null, null);
  return json_build_object('subject', (select subject from public.tutors where slug = p_tutor), 'version', public.course_bank_version(p_tutor),
    'review', (select json_build_object('decision', r.decision, 'reviewer', r.reviewer, 'on', r.reviewed_on, 'notes', r.notes, 'current', r.version = public.course_bank_version(p_tutor))
      from public.course_reviews r where r.tutor = p_tutor order by r.created_at desc limit 1),
    'rules', (select to_jsonb(e) - 'open' - 'opened_at' - 'updated_at' - 'tutor' from public.course_exams e where e.tutor = p_tutor),
    'skills', (select coalesce(json_agg(json_build_object('code', s.code, 'name', s.name, 'can_do', s.can_do, 'lessons', s.lessons) order by s.sort), '[]') from public.course_skills s where s.tutor = p_tutor),
    'questions', (select coalesce(json_agg(json_build_object('code', q.code, 'skill', q.skill, 'kind', q.kind, 'task', q.task, 'criteria', q.criteria, 'note', q.marker_note) order by q.kind desc, q.skill, q.code), '[]')
      from public.exam_questions q where q.tutor = p_tutor and q.retired_at is null),
    'lessons', (select coalesce(json_agg(json_build_object('n', l.n, 'pos', l.pos, 'title', l.title, 'teach', l.teach, 'steps', l.steps, 'exercises', l.exercises, 'version', public.tutor_lesson_version(l.n),
        'challenges', (select coalesce(json_agg(json_build_object('task', c.task, 'criteria', c.criteria, 'note', c.marker_note) order by c.code), '[]') from public.lesson_challenges c where c.lesson = l.n and c.retired_at is null),
        'review', (select json_build_object('decision', r.decision, 'reviewer', r.reviewer, 'on', r.reviewed_on, 'notes', r.notes, 'current', r.version = public.tutor_lesson_version(l.n))
          from public.lesson_reviews r where r.lesson = l.n order by r.created_at desc limit 1)) order by l.pos), '[]')
      from public.tutor_lessons l where l.tutor = p_tutor));
end $$;
-- the reviewer's own decision, under the name and qualification the boss recorded
create or replace function public.reviewer_decide(p_tutor text, p_lesson int, p_version text, p jsonb) returns void language plpgsql security definer set search_path to '' as $$
declare r public.academic_reviewers; need text[] := array['accurate','outcome','exercises','age','clear']; c jsonb := coalesce(p->'checks', '[]'); notes text := btrim(coalesce(p->>'notes', ''));
begin
  select * into r from public.academic_reviewers where user_id = (select auth.uid()) and tutor = p_tutor;
  if r.user_id is null or not public.reviewer_ok(p_tutor) then raise exception 'Only the appointed reviewer of this course can decide' using errcode = '42501'; end if;
  if p->>'decision' is null or p->>'decision' not in ('approved','changes') then raise exception 'Choose a decision'; end if;
  if p->>'decision' = 'changes' and char_length(notes) < 5 then raise exception 'Write what needs to change'; end if;
  if p_lesson is null then
    if p_version is distinct from public.course_bank_version(p_tutor) then raise exception 'The examination has changed since the page was opened. Read it again first.'; end if;
    insert into public.course_reviews (tutor, version, reviewer, qualification, decision, notes, reviewed_on, recorded_by) values (p_tutor, p_version, r.full_name, r.qualification, p->>'decision', notes, current_date, r.user_id);
  else
    if not exists (select 1 from public.tutor_lessons l where l.n = p_lesson and l.tutor = p_tutor) then raise exception 'Not found'; end if;
    if p_version is distinct from public.tutor_lesson_version(p_lesson) then raise exception 'This lesson has changed since the page was opened. Read it again first.'; end if;
    if jsonb_typeof(c) <> 'array' or exists (select 1 from jsonb_array_elements_text(c) x where x <> all(need)) then raise exception 'Unknown check'; end if;
    if p->>'decision' = 'approved' and not (c ?& need) then raise exception 'Every check must be ticked before a lesson is approved'; end if;
    insert into public.lesson_reviews (lesson, version, reviewer, qualification, decision, checks, notes, reviewed_on, recorded_by) values (p_lesson, p_version, r.full_name, r.qualification, p->>'decision', c, notes, current_date, r.user_id);
  end if;
  perform public.audit('reviewer_decision', 'tutor', p_tutor, coalesce('lesson ' || p_lesson, 'examination') || ': ' || (p->>'decision'), null, null);
end $$;

-- ---------- small changes to functions that exist ----------
do $$ declare c record; f text; begin
  for c in select * from (values
    (1, 'tutor_levels_update()', 'lesson_version, teacher_version, message_id)', 'lesson_version, teacher_version, message_id, challenge)'),
    (2, 'tutor_levels_update()', 'new.model), new.id);', 'new.model), new.id, (k->>''challenge'')::uuid);'),
    (3, 'tutor_levels_update()', '    if ok and public.tutor_lesson_status(new.user_id, ln) = ''shown'' then', E'    -- lost, two misses in a row, or two misses on one exercise: from now on only a new situation shows understanding\n    if lost or (not ok and (n_miss >= 2 or (select count(*) from public.tutor_attempts t where t.user_id = new.user_id and t.lesson = ln and t.exercise = k->>''exercise'' and not t.passed) = 2)) then\n      update public.tutor_levels set proof_why = case when lost or (proof_why = ''lost'' and public.tutor_proof_due(new.user_id, ln)) then ''lost'' else ''misses'' end, proof_from = clock_timestamp() where user_id = new.user_id and lesson = ln;\n    end if;\n    if ok and public.tutor_lesson_status(new.user_id, ln) = ''shown'' then'),
    (4, 'tutor_lesson_status(uuid,integer)', 'good = 0 or (good < 2 and before > 1)', 'good = 0'),
    (5, 'tutor_lesson_status(uuid,integer)', 'v.misses > 0) then ''completed''', 'v.misses > 0) or public.tutor_proof_due(p_uid, p_lesson) then ''completed'''),
    (6, 'tutor_level_redo(uuid,integer)', '  if public.tutor_lesson_status(p_uid, p_lesson) = ''shown'' then', E'  -- a miss that was our mistake no longer asks for proof\n  update public.tutor_levels v set proof_from = null, proof_why = null where v.user_id = p_uid and v.lesson = p_lesson and v.proof_why = ''misses'' and not exists (\n    select 1 from (select t.passed, lag(t.passed) over (order by t.created_at) prev, count(*) filter (where not t.passed) over (partition by t.exercise) bad from public.tutor_attempts t where t.user_id = p_uid and t.lesson = p_lesson and not t.extra) z where not z.passed and (z.prev = false or z.bad >= 2));\n  if public.tutor_lesson_status(p_uid, p_lesson) = ''shown'' then'),
    (7, 'tutor_work_get(integer)', 'where user_id = uid and lesson = p_lesson));', 'where user_id = uid and lesson = p_lesson), ''proof'', public.tutor_proof_due(uid, p_lesson), ''challenge'', (select json_build_object(''id'', x->>''id'', ''task'', x->>''task'') from public.tutor_challenge_get(uid, p_lesson) x where x is not null));'),
    (8, 'exam_paper(uuid)', '(select json_build_object(''status'', g.status, ''reply'', g.reply) from public.grade_appeals g where g.kind = ''exam'' and g.target = a.id)', 'public.appeal_note(''exam'', a.id)'),
    (9, 'tutor_record(uuid,text)', '(select json_build_object(''status'', ga.status, ''reply'', ga.reply) from public.grade_appeals ga where ga.kind = ''exercise'' and ga.target = a.id)', 'public.appeal_note(''exercise'', a.id)'),
    (10, 'staff_appeal_decide(uuid,text,jsonb,text)', '  if p_outcome is null or p_outcome not in', E'  if g.round = 2 and (select f.decided_by from public.grade_appeals f where f.kind = g.kind and f.target = g.target and f.round = 1) is not distinct from (select auth.uid()) then raise exception ''You decided the first check, so a different person has to decide this one'' using errcode = ''42501''; end if;\n  if p_outcome is null or p_outcome not in'),
    (11, 'staff_exam_office()', '''reason'', g.reason,', '''reason'', g.reason, ''round'', g.round, ''first'', (select json_build_object(''reason'', f.reason, ''reply'', f.reply, ''mine'', f.decided_by = (select auth.uid())) from public.grade_appeals f where g.round = 2 and f.kind = g.kind and f.target = g.target and f.round = 1),'),
    (12, 'staff_exam_office()', '''task'', coalesce(q.task,', '''task'', coalesce(q.task, (select lc.task from public.lesson_challenges lc where lc.id = ta.challenge),'),
    (13, 'course_bank_version(text)', 'q.tutor = p_tutor and q.retired_at is null))::text', 'q.tutor = p_tutor and q.retired_at is null),
    (select jsonb_agg(jsonb_build_array(l.pos, c.code, c.task, c.criteria, c.marker_note) order by l.pos, c.code) from public.lesson_challenges c join public.tutor_lessons l on l.n = c.lesson where l.tutor = p_tutor and c.retired_at is null))::text')
  ) v(i, fn, old, new) order by i loop
    f := pg_get_functiondef(('public.' || c.fn)::regprocedure);
    if array_length(string_to_array(f, c.old), 1) <> 2 then raise exception 'text % not found once in %', c.i, c.fn; end if;
    execute replace(f, c.old, c.new);
  end loop;
end $$;
-- learners who are in the middle of a lesson they found hard
update public.tutor_levels v set proof_from = v.updated_at, proof_why = case when v.misses > 0 then 'lost' else 'misses' end where v.proof_from is null and (v.level = 'struggling'
  or exists (select 1 from public.tutor_attempts t where t.user_id = v.user_id and t.lesson = v.lesson and not t.extra and not t.passed group by t.exercise having count(*) >= 2));

do $$ declare f text; begin
  foreach f in array array['tutor_proof_due(uuid,int)','tutor_challenge_get(uuid,int)','lesson_challenges_load(text,jsonb)','appeal_note(text,uuid)','record_alert()','reviewer_ok(text)','grade_appeal(text,uuid,text)','boss_reviewer(text,text,text,text,date)','reviewer_home()','reviewer_pack(text)','reviewer_decide(text,int,text,jsonb)'] loop
    execute 'revoke all on function public.' || f || ' from public, anon, authenticated'; end loop;
  grant execute on function public.tutor_challenge_get(uuid,int) to service_role;
  foreach f in array array['grade_appeal(text,uuid,text)','boss_reviewer(text,text,text,text,date)','reviewer_home()','reviewer_pack(text)','reviewer_decide(text,int,text,jsonb)'] loop
    execute 'grant execute on function public.' || f || ' to authenticated'; end loop;
end $$;
