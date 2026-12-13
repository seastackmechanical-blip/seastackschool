-- The academic framework every AI teacher and course shares: skills, question bank, examinations and projects, results, retakes,
-- grade corrections, appeals, certificate conditions, transcripts, kept versions, and teaching-quality figures.
-- Nothing here names a course: a course is added as data with boss_course_load. No course text is in this file (the repository is public).
-- Approved by the owner 13 Dec 2026. Staff only until course_exams.open is switched on.
-- To undo: supabase/rollback/20261218_academic_framework.sql

-- 1. skills and examination rules of a course
create table if not exists public.course_skills (
  tutor text not null references public.tutors(slug) on delete cascade,
  code text not null check (code ~ '^[a-z0-9-]{2,40}$'),
  name text not null, can_do text not null, sort int not null default 0,
  lessons int[] not null default '{}',          -- lesson positions
  primary key (tutor, code)
);
create table if not exists public.course_exams (
  tutor text primary key references public.tutors(slug) on delete cascade,
  open boolean not null default false,           -- students may sit it
  opened_at timestamptz,                         -- first opened: from then on the certificate needs it
  pass_mark int not null default 70 check (pass_mark between 1 and 100),
  min_per_skill int not null default 50 check (min_per_skill between 0 and 100),
  time_limit_min int not null default 90 check (time_limit_min between 5 and 600),
  questions_per_skill int not null default 2 check (questions_per_skill between 1 and 10),
  retake_wait_days int not null default 7 check (retake_wait_days between 0 and 365),
  max_attempts int not null default 3 check (max_attempts between 1 and 20),
  project_required boolean not null default true,
  project_pass_mark int not null default 100 check (project_pass_mark between 1 and 100),
  project_days int not null default 90 check (project_days between 1 and 90),
  appeal_days int not null default 30 check (appeal_days between 1 and 365),
  updated_at timestamptz not null default now()
);
-- extra time for a student who needs it. The reason is in the staff log, not here.
create table if not exists public.exam_extra_time (
  user_id uuid not null references auth.users(id) on delete cascade,
  tutor text not null references public.tutors(slug) on delete cascade,
  percent int not null check (percent between 1 and 200),
  set_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  primary key (user_id, tutor)
);
create index if not exists exam_extra_time_tutor on public.exam_extra_time (tutor);
create index if not exists exam_extra_time_by on public.exam_extra_time (set_by);

-- 2. question bank. A question is never edited: a change is a new version, so an old result always shows what was really asked.
create table if not exists public.exam_questions (
  id uuid primary key default gen_random_uuid(),
  tutor text not null,
  code text not null check (code ~ '^[A-Za-z0-9-]{1,40}$'),
  version int not null default 1,
  skill text not null,
  kind text not null check (kind in ('question','project')),
  task text not null,
  criteria jsonb not null check (jsonb_typeof(criteria) = 'array' and jsonb_array_length(criteria) between 1 and 12),
  marker_note text not null default '',          -- for markers only, never sent to a student
  retired_at timestamptz,
  created_at timestamptz not null default now(),
  unique (tutor, code, version),
  foreign key (tutor, skill) references public.course_skills(tutor, code)
);
create unique index if not exists exam_questions_now on public.exam_questions (tutor, code) where retired_at is null;
create index if not exists exam_questions_skill on public.exam_questions (tutor, skill);

-- 3. kept versions: the exact words of each lesson and course, so the version a student studied can always be read again
create table if not exists public.kept_versions (
  kind text not null check (kind in ('lesson','course')),
  ref text not null, version text not null, content jsonb not null,
  created_at timestamptz not null default now(),
  primary key (kind, ref, version)
);

-- 4. sittings, answers and marks
create table if not exists public.exam_sittings (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  tutor text not null references public.tutors(slug),
  kind text not null check (kind in ('exam','project')),
  practice boolean not null default false,        -- staff trying it: never counts for a certificate
  rules jsonb not null,                           -- the rules and skills on the day
  course_version text not null,
  started_at timestamptz not null default clock_timestamp(),
  deadline timestamptz not null,
  submitted_at timestamptz,
  status text not null default 'open' check (status in ('open','marking','review','decided','void')),
  result jsonb,                                   -- {score, skills, decision}
  mark_tries int not null default 0,
  decided_at timestamptz
);
create index if not exists exam_sittings_user on public.exam_sittings (user_id, tutor, kind, started_at desc);
create index if not exists exam_sittings_tutor on public.exam_sittings (tutor);
create unique index if not exists exam_sittings_one_open on public.exam_sittings (user_id, tutor, kind) where status in ('open','marking','review');
create table if not exists public.exam_answers (
  id uuid primary key default gen_random_uuid(),
  sitting uuid not null references public.exam_sittings(id) on delete cascade,
  pos int not null,
  question uuid not null references public.exam_questions(id),
  answer text not null default '' check (char_length(answer) <= 8000),
  ai_marks jsonb,                                 -- [{name, first, second}]: marked twice, separately. Never changed afterwards.
  marks jsonb,                                    -- [{name, met}]: the marks that count
  comment text not null default '',
  teacher_version text,
  marked_at timestamptz,
  corrected boolean not null default false,
  unique (sitting, pos)
);
create index if not exists exam_answers_question on public.exam_answers (question);

-- 5. appeals and corrections, for examinations and for lesson exercises
create table if not exists public.grade_appeals (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  tutor text not null references public.tutors(slug),
  kind text not null check (kind in ('exam','exercise')),
  target uuid not null,                           -- exam_answers.id or tutor_attempts.id
  reason text not null check (char_length(reason) between 10 and 1000),
  answer_copy text,
  status text not null default 'open' check (status in ('open','upheld','partly','declined')),
  reply text check (char_length(reply) <= 1000),
  decided_by uuid references auth.users(id) on delete set null,
  decided_at timestamptz,
  created_at timestamptz not null default now()
);
create unique index if not exists grade_appeals_one on public.grade_appeals (kind, target);
create index if not exists grade_appeals_open on public.grade_appeals (status, created_at);
create index if not exists grade_appeals_user on public.grade_appeals (user_id);
create index if not exists grade_appeals_tutor on public.grade_appeals (tutor);
create index if not exists grade_appeals_by on public.grade_appeals (decided_by);
create table if not exists public.grade_corrections (          -- add only
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  tutor text not null references public.tutors(slug),
  kind text not null check (kind in ('exam','exercise')),
  target uuid not null,
  before jsonb not null, after jsonb not null,
  reason text not null,
  effect jsonb,                                   -- what changed because of it
  corrected_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now()
);
create index if not exists grade_corrections_user on public.grade_corrections (user_id);
create index if not exists grade_corrections_tutor on public.grade_corrections (tutor, created_at);
create index if not exists grade_corrections_by on public.grade_corrections (corrected_by);

-- 6. approval of a course's skills, rules and question bank by a qualified person (the same idea as lesson_reviews)
create table if not exists public.course_reviews (
  id uuid primary key default gen_random_uuid(),
  tutor text not null references public.tutors(slug),
  version text not null,
  reviewer text not null check (char_length(reviewer) between 2 and 80),
  qualification text not null check (char_length(qualification) between 2 and 200),
  decision text not null check (decision in ('approved','changes')),
  notes text not null default '' check (char_length(notes) <= 2000),
  reviewed_on date not null,
  recorded_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now()
);
create index if not exists course_reviews_tutor on public.course_reviews (tutor, created_at desc);
create index if not exists course_reviews_by on public.course_reviews (recorded_by);

do $$ declare t text; begin
  foreach t in array array['exam_extra_time','course_skills','course_exams','exam_questions','kept_versions','exam_sittings','exam_answers','grade_appeals','grade_corrections','course_reviews'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon, authenticated', t);
  end loop; end $$;

alter table public.tutor_attempts add column if not exists message_id uuid references public.tutor_messages(id) on delete set null, add column if not exists corrected boolean not null default false;
create index if not exists tutor_attempts_message on public.tutor_attempts (message_id);
alter table public.tutor_certificates add column if not exists withdrawn_at timestamptz, add column if not exists course_version text;
alter table public.tutor_enrolments add column if not exists course_version text;
alter table public.tutor_conversations drop constraint if exists tutor_conversations_kind_check;
alter table public.tutor_conversations add constraint tutor_conversations_kind_check check (kind in ('lesson','question','exam'));

-- ---------- versions ----------
create or replace function public.course_bank_version(p_tutor text) returns text
language sql stable security definer set search_path to '' as $$
  select left(md5(jsonb_build_array(
    (select jsonb_agg(to_jsonb(s) order by s.code) from public.course_skills s where s.tutor = p_tutor),
    (select to_jsonb(e) - 'open' - 'opened_at' - 'updated_at' from public.course_exams e where e.tutor = p_tutor),
    (select jsonb_agg(jsonb_build_array(q.code, q.version, q.skill, q.task, q.criteria, q.marker_note) order by q.code) from public.exam_questions q where q.tutor = p_tutor and q.retired_at is null))::text), 12)
$$;
create or replace function public.course_version(p_tutor text) returns text
language sql stable security definer set search_path to '' as $$
  select left(md5(coalesce((select string_agg(public.tutor_lesson_version(n), ',' order by pos) from public.tutor_lessons where tutor = p_tutor), '') || coalesce(public.course_bank_version(p_tutor), '')), 12)
$$;
-- keeps the lessons and the course as they are now; does nothing when this version is already kept
create or replace function public.course_keep(p_tutor text) returns text
language plpgsql security definer set search_path to '' as $$
declare v text := public.course_version(p_tutor);
begin
  insert into public.kept_versions (kind, ref, version, content)
  select 'lesson', n::text, public.tutor_lesson_version(n), jsonb_build_object('title', title, 'summary', summary, 'teach', teach, 'exercises', exercises, 'steps', steps) from public.tutor_lessons where tutor = p_tutor
  on conflict do nothing;
  insert into public.kept_versions (kind, ref, version, content) values ('course', p_tutor, v, jsonb_build_object(
    'lessons', (select jsonb_agg(jsonb_build_object('n', n, 'pos', pos, 'title', title, 'version', public.tutor_lesson_version(n)) order by pos) from public.tutor_lessons where tutor = p_tutor),
    'skills', (select jsonb_agg(to_jsonb(s) order by s.sort) from public.course_skills s where s.tutor = p_tutor),
    'rules', (select to_jsonb(e) from public.course_exams e where e.tutor = p_tutor), 'bank', public.course_bank_version(p_tutor)))
  on conflict do nothing;
  return v;
end $$;
create or replace function public.tutor_lessons_keep() returns trigger
language plpgsql security definer set search_path to '' as $$
begin
  perform public.course_keep(x.tt) from (select distinct tutor tt from changed) x;
  update public.course_exams e set open = false where e.open and e.tutor in (select c.tutor from changed c join public.tutor_lessons l on l.n = c.n
    where not coalesce((select v.decision = 'approved' and v.version = public.tutor_lesson_version(l.n) from public.lesson_reviews v where v.lesson = l.n order by v.created_at desc limit 1), false));
  return null;
end $$;
drop trigger if exists tutor_lessons_keep_new on public.tutor_lessons;
create trigger tutor_lessons_keep_new after insert on public.tutor_lessons referencing new table as changed for each statement execute function public.tutor_lessons_keep();
drop trigger if exists tutor_lessons_keep_old on public.tutor_lessons;
create trigger tutor_lessons_keep_old after update on public.tutor_lessons referencing new table as changed for each statement execute function public.tutor_lessons_keep();
create or replace function public.tutor_enrolments_version() returns trigger
language plpgsql security definer set search_path to '' as $$ begin new.course_version := public.course_keep(new.tutor); return new; end $$;
drop trigger if exists tutor_enrolments_version on public.tutor_enrolments;
create trigger tutor_enrolments_version before insert on public.tutor_enrolments for each row execute function public.tutor_enrolments_version();

create or replace function public.exam_questions_fixed() returns trigger
language plpgsql set search_path to '' as $$
begin
  if (to_jsonb(new) - 'retired_at') is distinct from (to_jsonb(old) - 'retired_at') then raise exception 'A question is never edited. Add a new version.'; end if;
  return new;
end $$;
drop trigger if exists exam_questions_fixed on public.exam_questions;
create trigger exam_questions_fixed before update on public.exam_questions for each row execute function public.exam_questions_fixed();

-- ---------- adding or changing a course's framework, as data ----------
create or replace function public.course_load(p_tutor text, p jsonb) returns json
language plpgsql security definer set search_path to '' as $$
declare r jsonb := coalesce(p->'rules', '{}'); was text := public.course_bank_version(p_tutor); q jsonb; o public.exam_questions; added int := 0; gone int; miss text;
begin
  if not exists (select 1 from public.tutors where slug = p_tutor) then raise exception 'Course not found'; end if;
  if jsonb_typeof(p->'skills') is distinct from 'array' or jsonb_typeof(p->'questions') is distinct from 'array' then raise exception 'Skills and questions are needed'; end if;
  insert into public.course_skills (tutor, code, name, can_do, sort, lessons)
  select p_tutor, a.x->>'code', a.x->>'name', a.x->>'can_do', a.i, array(select jsonb_array_elements_text(a.x->'lessons')::int) from jsonb_array_elements(p->'skills') with ordinality a(x, i)
  on conflict (tutor, code) do update set name = excluded.name, can_do = excluded.can_do, sort = excluded.sort, lessons = excluded.lessons;
  insert into public.course_exams as e (tutor, pass_mark, min_per_skill, time_limit_min, questions_per_skill, retake_wait_days, max_attempts, project_required, project_pass_mark, project_days, appeal_days)
  values (p_tutor, coalesce((r->>'pass_mark')::int, 70), coalesce((r->>'min_per_skill')::int, 50), coalesce((r->>'time_limit_min')::int, 90), coalesce((r->>'questions_per_skill')::int, 2),
    coalesce((r->>'retake_wait_days')::int, 7), coalesce((r->>'max_attempts')::int, 3), coalesce((r->>'project_required')::boolean, true), coalesce((r->>'project_pass_mark')::int, 100), coalesce((r->>'project_days')::int, 90), coalesce((r->>'appeal_days')::int, 30))
  on conflict (tutor) do update set pass_mark = excluded.pass_mark, min_per_skill = excluded.min_per_skill, time_limit_min = excluded.time_limit_min, questions_per_skill = excluded.questions_per_skill,
    retake_wait_days = excluded.retake_wait_days, max_attempts = excluded.max_attempts, project_required = excluded.project_required, project_pass_mark = excluded.project_pass_mark, project_days = excluded.project_days, appeal_days = excluded.appeal_days, updated_at = now();
  update public.exam_questions set retired_at = now() where tutor = p_tutor and retired_at is null and code not in (select x->>'code' from jsonb_array_elements(p->'questions') x);
  get diagnostics gone = row_count;
  for q in select * from jsonb_array_elements(p->'questions') loop
    select * into o from public.exam_questions where tutor = p_tutor and code = q->>'code' order by version desc limit 1;
    if o.id is not null and o.retired_at is null and o.skill = q->>'skill' and o.kind = q->>'kind' and o.task = q->>'task' and o.criteria = q->'criteria' and o.marker_note = coalesce(q->>'marker_note', '') then continue; end if;
    update public.exam_questions set retired_at = now() where id = o.id and retired_at is null;
    insert into public.exam_questions (tutor, code, version, skill, kind, task, criteria, marker_note)
    values (p_tutor, q->>'code', coalesce(o.version, 0) + 1, q->>'skill', q->>'kind', q->>'task', q->'criteria', coalesce(q->>'marker_note', ''));
    added := added + 1;
  end loop;
  delete from public.course_skills s where s.tutor = p_tutor and s.code not in (select x->>'code' from jsonb_array_elements(p->'skills') x)
    and not exists (select 1 from public.exam_questions eq where eq.tutor = p_tutor and eq.skill = s.code);
  select string_agg(s.code, ', ') into miss from public.course_skills s join public.course_exams e on e.tutor = s.tutor where s.tutor = p_tutor and s.code in (select x->>'code' from jsonb_array_elements(p->'skills') x)
    and (select count(*) from public.exam_questions eq where eq.tutor = p_tutor and eq.skill = s.code and eq.kind = 'question' and eq.retired_at is null) < e.questions_per_skill * e.max_attempts;   -- every attempt can be a new paper
  if miss is not null then raise exception 'Not enough questions for: %', miss; end if;
  if (select project_required from public.course_exams where tutor = p_tutor) and not exists (select 1 from public.exam_questions where tutor = p_tutor and kind = 'project' and retired_at is null) then raise exception 'This course needs at least one project'; end if;
  if public.course_bank_version(p_tutor) is distinct from was then update public.course_exams set open = false where tutor = p_tutor; end if;   -- a change needs a new approval before students sit it
  return json_build_object('new_or_changed', added, 'retired', gone, 'version', public.course_keep(p_tutor));
end $$;
create or replace function public.boss_course_load(p_tutor text, p jsonb) returns json
language plpgsql security definer set search_path to '' as $$
declare j json;
begin
  if not public.is_boss() then raise exception 'Only the admin boss can change examinations' using errcode = '42501'; end if;
  j := public.course_load(p_tutor, p);
  perform public.audit('course_load', 'tutor', p_tutor, p_tutor, null, j::jsonb);
  return j;
end $$;

-- ---------- results ----------
-- p_mode: 'now' = the marks that count; 'low' = only points both AI markings agree on; 'high' = points either one gave
create or replace function public.exam_result(p_sitting uuid, p_mode text) returns jsonb
language sql stable security definer set search_path to '' as $$
  with s as (select * from public.exam_sittings where id = p_sitting),
  pts as (select q.skill, case when a.corrected or p_mode = 'now' then coalesce((z.m->>'met')::boolean, false)
        when p_mode = 'low' then coalesce((z.i->>'first')::boolean, false) and coalesce((z.i->>'second')::boolean, false)
        else coalesce((z.i->>'first')::boolean, false) or coalesce((z.i->>'second')::boolean, false) end ok
    from public.exam_answers a join public.exam_questions q on q.id = a.question
      cross join lateral jsonb_array_elements(q.criteria) with ordinality c(name, k)
      cross join lateral (select a.marks->(c.k::int - 1) m, a.ai_marks->(c.k::int - 1) i) z where a.sitting = p_sitting),
  sk as (select skill, count(*) points, count(*) filter (where ok) met, round(100.0 * count(*) filter (where ok) / count(*)) pct from pts group by 1),
  t as (select round(100.0 * count(*) filter (where ok) / greatest(count(*), 1)) score from pts),
  v as (select t.score, (s.rules->>(case when s.kind = 'exam' then 'pass_mark' else 'project_pass_mark' end))::int need, coalesce((select min(pct) from sk), 0) lowest, case when s.kind = 'exam' then (s.rules->>'min_per_skill')::int else 0 end floor, s.rules from s, t)
  select jsonb_build_object('score', v.score,
    'decision', case when v.score >= v.need and v.lowest >= v.floor then 'pass' else 'further_study' end,
    'skills', (select coalesce(jsonb_agg(jsonb_build_object('code', sk.skill, 'name', y->>'name', 'met', sk.met, 'points', sk.points, 'pct', sk.pct, 'lessons', y->'lessons') order by (y->>'sort')::int), '[]')
       from sk left join jsonb_array_elements(v.rules->'skills') y on y->>'code' = sk.skill)) from v
$$;
-- When the two markings would lead to different decisions, a person decides: the sitting waits in "review".
create or replace function public.exam_decide(p_sitting uuid, p_person boolean) returns void
language plpgsql security definer set search_path to '' as $$
declare o jsonb; r jsonb; sure boolean;
begin
  select coalesce(result, '{}') into o from public.exam_sittings where id = p_sitting;
  r := public.exam_result(p_sitting, 'now');
  sure := p_person or (not (o ?| array['concern','odd','unmarked']) and not exists (select 1 from public.exam_answers where sitting = p_sitting and marks is null)
    and public.exam_result(p_sitting, 'low')->>'decision' = public.exam_result(p_sitting, 'high')->>'decision');
  update public.exam_sittings set result = case when sure then r else o || r end, status = case when sure then 'decided' else 'review' end, decided_at = case when sure then coalesce(decided_at, now()) end where id = p_sitting;
end $$;

-- ---------- certificate conditions: one list for the student, for staff and for the certificate itself ----------
create or replace function public.certificate_check(p_uid uuid, p_tutor text) returns json
language sql stable security definer set search_path to '' as $$
  with l as (select public.tutor_lesson_status(p_uid, n) st from public.tutor_lessons where tutor = p_tutor),
  e as (select * from public.course_exams where tutor = p_tutor),
  c(k, label, ok) as (
    select 1, 'Pass every exercise in all lessons', (select count(*) > 0 and coalesce(bool_and(st in ('completed','shown')), false) from l)
    union all select 2, 'Pass the final examination', exists (select 1 from public.exam_sittings s where s.user_id = p_uid and s.tutor = p_tutor and s.kind = 'exam' and not s.practice and s.status = 'decided' and s.result->>'decision' = 'pass') from e
    union all select 3, 'Pass the practical project', exists (select 1 from public.exam_sittings s where s.user_id = p_uid and s.tutor = p_tutor and s.kind = 'project' and not s.practice and s.status = 'decided' and s.result->>'decision' = 'pass') from e where e.project_required)
  select json_build_object('ready', bool_and(ok), 'conditions', json_agg(json_build_object('label', label, 'ok', ok) order by k)) from c
$$;
-- after a correction: a certificate that is no longer earned is marked withdrawn, and comes back if it is earned again
create or replace function public.certificate_recheck(p_uid uuid, p_tutor text, p_before boolean) returns text
language plpgsql security definer set search_path to '' as $$
declare ok boolean := (public.certificate_check(p_uid, p_tutor)->>'ready')::boolean; n int;
begin
  if ok = p_before then return null; end if;   -- this correction made no difference to it
  update public.tutor_certificates set withdrawn_at = case when ok then null else now() end where user_id = p_uid and tutor = p_tutor and (withdrawn_at is null) is distinct from ok;
  get diagnostics n = row_count;
  return case when n = 0 then null when ok then 'restored' else 'withdrawn' end;
end $$;

-- ---------- the student's side ----------
create or replace function public.exam_state(p_tutor text) returns json
language plpgsql stable security definer set search_path to '' as $$
declare uid uuid := (select auth.uid()); e public.course_exams; staff boolean; done boolean;
begin
  if uid is null then raise exception 'Sign in first' using errcode = '42501'; end if;
  staff := public.is_admin();
  select x.* into e from public.course_exams x join public.tutors t on t.slug = x.tutor where x.tutor = p_tutor and (t.enabled or staff);
  if e.tutor is null then return json_build_object('ready', false); end if;
  done := (public.certificate_check(uid, p_tutor)->'conditions'->0->>'ok')::boolean;
  return json_build_object('ready', true, 'open', e.open, 'staff', staff, 'lessons_done', done,
    'rules', json_build_object('pass_mark', e.pass_mark, 'min_per_skill', e.min_per_skill, 'time_limit_min', e.time_limit_min, 'retake_wait_days', e.retake_wait_days, 'max_attempts', e.max_attempts,
       'project_required', e.project_required, 'project_pass_mark', e.project_pass_mark, 'project_days', e.project_days, 'appeal_days', e.appeal_days, 'questions', e.questions_per_skill * (select count(*) from public.course_skills where tutor = p_tutor)),
    'skills', (select coalesce(json_agg(json_build_object('name', name, 'can_do', can_do, 'lessons', lessons) order by sort), '[]') from public.course_skills where tutor = p_tutor),
    'certificate', public.certificate_check(uid, p_tutor),
    'projects', case when staff or (e.open and done) then (select coalesce(json_agg(json_build_object('code', code, 'task', task, 'criteria', criteria) order by code), '[]') from public.exam_questions where tutor = p_tutor and kind = 'project' and retired_at is null) end,
    'sittings', (select coalesce(json_agg(json_build_object('id', s.id, 'kind', s.kind, 'practice', s.practice, 'status', s.status, 'started_at', s.started_at, 'deadline', s.deadline, 'left', greatest(0, extract(epoch from s.deadline - clock_timestamp())::int),
        'decided_at', s.decided_at, 'result', case when s.status = 'decided' then s.result end) order by s.started_at desc), '[]') from public.exam_sittings s where s.user_id = uid and s.tutor = p_tutor and s.status <> 'void'));
end $$;

create or replace function public.exam_start(p_tutor text, p_kind text, p_project text default null) returns uuid
language plpgsql security definer set search_path to '' as $$
declare uid uuid := (select auth.uid()); e public.course_exams; staff boolean; done boolean; sid uuid; last public.exam_sittings; n int;
begin
  if uid is null then raise exception 'Sign in first' using errcode = '42501'; end if;
  if p_kind is null or p_kind not in ('exam','project') then raise exception 'Choose the examination or the project'; end if;
  select * into e from public.course_exams where tutor = p_tutor;
  staff := public.is_admin();
  if e.tutor is null or not (e.open or staff) then raise exception 'The examination is not open yet.'; end if;
  if not public.tutor_work_ok(uid, (select l.n from public.tutor_lessons l where l.tutor = p_tutor order by l.pos desc limit 1)) then raise exception 'This course is not open to you' using errcode = '42501'; end if;
  done := (public.certificate_check(uid, p_tutor)->'conditions'->0->>'ok')::boolean;
  if not done and not staff then raise exception 'Pass every exercise in all lessons first.'; end if;
  perform pg_advisory_xact_lock(hashtextextended('exam:' || uid::text || p_tutor, 0));
  select * into last from public.exam_sittings where user_id = uid and tutor = p_tutor and kind = p_kind and status <> 'void' order by started_at desc limit 1;
  if last.status in ('open','marking','review') then return last.id; end if;
  if not staff then
    if exists (select 1 from public.exam_sittings s where s.user_id = uid and s.tutor = p_tutor and s.kind = p_kind and not s.practice and s.status = 'decided' and s.result->>'decision' = 'pass') then raise exception 'You have already passed this.'; end if;
    if p_kind = 'project' and not exists (select 1 from public.exam_sittings s where s.user_id = uid and s.tutor = p_tutor and s.kind = 'exam' and not s.practice and s.submitted_at is not null and s.status <> 'void') then raise exception 'The project opens after you hand in the examination.'; end if;
    select count(*) into n from public.exam_sittings s where s.user_id = uid and s.tutor = p_tutor and s.kind = p_kind and not s.practice and s.status <> 'void';
    if p_kind = 'exam' and n >= e.max_attempts then raise exception 'You have used all % attempts. Please write to us so a person can help.', e.max_attempts; end if;
    if p_kind = 'exam' and last.id is not null and last.submitted_at + make_interval(days => e.retake_wait_days) > now() then raise exception 'You can try again from %.', to_char(last.submitted_at + make_interval(days => e.retake_wait_days), 'DD Mon YYYY'); end if;
  end if;
  insert into public.exam_sittings (user_id, tutor, kind, practice, rules, course_version, deadline)
  values (uid, p_tutor, p_kind, staff or not done, to_jsonb(e) || jsonb_build_object('skills', (select jsonb_agg(to_jsonb(s) - 'tutor' order by s.sort) from public.course_skills s where s.tutor = p_tutor)),
    public.course_keep(p_tutor), clock_timestamp() + case when p_kind = 'exam' then make_interval(secs => e.time_limit_min * 60 * (1 + coalesce((select x.percent from public.exam_extra_time x where x.user_id = uid and x.tutor = p_tutor), 0) / 100.0)) else make_interval(days => e.project_days) end) returning id into sid;
  if p_kind = 'project' then
    insert into public.exam_answers (sitting, pos, question) select sid, 1, id from public.exam_questions where tutor = p_tutor and kind = 'project' and code = p_project and retired_at is null;
    if not found then raise exception 'Choose one of the projects'; end if;
  else
    -- questions this student has not met come first, so a retake is a different paper
    insert into public.exam_answers (sitting, pos, question)
    select sid, row_number() over (order by x.sort, x.r), x.id from (
      select y.id, y.sort, row_number() over (partition by y.skill order by y.seen, random()) r from (
        select q.id, q.skill, s.sort, (select count(*) from public.exam_answers a join public.exam_sittings z on z.id = a.sitting join public.exam_questions oq on oq.id = a.question
            where z.user_id = uid and oq.tutor = q.tutor and oq.code = q.code) seen
        from public.exam_questions q join public.course_skills s on s.tutor = q.tutor and s.code = q.skill where q.tutor = p_tutor and q.kind = 'question' and q.retired_at is null) y) x where x.r <= e.questions_per_skill;
  end if;
  return sid;
end $$;

-- the paper. While it is open the student sees the tasks and how many points each is worth, never the points themselves.
-- A project is different: its marking points are shown from the start.
create or replace function public.exam_paper(p_sitting uuid) returns json
language plpgsql stable security definer set search_path to '' as $$
declare uid uuid := (select auth.uid()); s public.exam_sittings; seen boolean;
begin
  select * into s from public.exam_sittings where id = p_sitting and user_id = uid;
  if s.id is null then raise exception 'Not found' using errcode = '42501'; end if;
  seen := s.status = 'decided' and not exists (select 1 from public.exam_sittings z where z.user_id = uid and z.tutor = s.tutor and z.kind = 'exam' and z.status = 'open' and z.deadline > clock_timestamp());
  if s.status = 'decided' and not seen then raise exception 'Finish the examination you have open first.'; end if;
  return json_build_object('id', s.id, 'tutor', s.tutor, 'kind', s.kind, 'practice', s.practice, 'status', s.status, 'deadline', s.deadline, 'left', greatest(0, extract(epoch from s.deadline - clock_timestamp())::int), 'result', case when seen then s.result end,
    'appeal_until', s.decided_at + make_interval(days => (s.rules->>'appeal_days')::int),
    'answers', (select json_agg(json_build_object('id', a.id, 'pos', a.pos, 'task', q.task, 'points', jsonb_array_length(q.criteria), 'criteria', case when s.kind = 'project' then q.criteria end, 'answer', a.answer,
        'marks', case when seen then a.marks end, 'comment', case when seen then a.comment end, 'corrected', a.corrected,
        'appeal', (select json_build_object('status', g.status, 'reply', g.reply) from public.grade_appeals g where g.kind = 'exam' and g.target = a.id)) order by a.pos)
      from public.exam_answers a join public.exam_questions q on q.id = a.question where a.sitting = s.id));
end $$;

create or replace function public.exam_save(p_sitting uuid, p_pos int, p_answer text) returns void
language plpgsql security definer set search_path to '' as $$
declare s public.exam_sittings;
begin
  select * into s from public.exam_sittings where id = p_sitting and user_id = (select auth.uid()) for share;
  if s.id is null then raise exception 'Not found' using errcode = '42501'; end if;
  if s.status <> 'open' or clock_timestamp() > s.deadline + interval '30 seconds' then raise exception 'This paper is closed.'; end if;
  if char_length(coalesce(p_answer, '')) > (case when s.kind = 'exam' then 3000 else 8000 end) then raise exception 'That answer is too long.'; end if;
  update public.exam_answers set answer = coalesce(p_answer, '') where sitting = s.id and pos = p_pos;
end $$;
create or replace function public.exam_submit(p_sitting uuid) returns void
language plpgsql security definer set search_path to '' as $$
begin
  update public.exam_sittings set status = 'marking', submitted_at = least(clock_timestamp(), deadline) where id = p_sitting and user_id = (select auth.uid()) and status = 'open';
  if not found and not exists (select 1 from public.exam_sittings where id = p_sitting and user_id = (select auth.uid())) then raise exception 'Not found' using errcode = '42501'; end if;
end $$;

-- ---------- for the marking function only (service role) ----------
create or replace function public.exam_mark_begin(p_uid uuid, p_sitting uuid) returns json
language plpgsql security definer set search_path to '' as $$
declare s public.exam_sittings; st public.tutor_settings; g json; t public.tutors;
begin
  select * into s from public.exam_sittings where id = p_sitting and user_id = p_uid for update;
  if s.id is null then return json_build_object('blocked', 'Not found'); end if;
  if s.status <> 'marking' then return json_build_object('blocked', 'This paper is not waiting for marking.'); end if;
  if s.mark_tries >= 5 then
    update public.exam_sittings set status = 'review', result = coalesce(result, '{}') || '{"unmarked": true}' where id = s.id;   -- a person marks it
    return json_build_object('blocked', 'A person needs to look at this paper. We have your answers.');
  end if;
  g := public.tutor_gate(p_uid);
  select * into t from public.tutors where slug = s.tutor;
  if (g->>'paused')::boolean or (t.monthly_budget_usd is not null and public.tutor_teacher_spent(t.slug) >= t.monthly_budget_usd) then return json_build_object('blocked', 'Marking is paused for now. Your answers are safe. Please come back later.'); end if;
  update public.exam_sittings set mark_tries = mark_tries + 1 where id = s.id;
  select * into st from public.tutor_settings where id = 1;
  return json_build_object('model', st.model, 'subject', t.subject, 'slug', t.slug, 'kind', s.kind,
    'answers', (select coalesce(json_agg(json_build_object('id', a.id, 'task', q.task, 'criteria', q.criteria, 'note', q.marker_note, 'answer', a.answer) order by a.pos), '[]')
      from public.exam_answers a join public.exam_questions q on q.id = a.question where a.sitting = s.id and a.marks is null));
end $$;
create or replace function public.exam_mark_save(p_uid uuid, p_answer uuid, p_first jsonb, p_second jsonb, p_comment text, p_check jsonb, p_model text, p_in int, p_out int, p_cache_read int, p_cache_write int) returns void
language plpgsql security definer set search_path to '' as $$
declare s public.exam_sittings; crit jsonb; ai jsonb; conv uuid; ln int;
begin
  select z.* into s from public.exam_sittings z join public.exam_answers a on a.sitting = z.id where a.id = p_answer and z.user_id = p_uid and z.status = 'marking';
  if s.id is null then raise exception 'Not waiting for marking'; end if;
  select q.criteria into crit from public.exam_answers a join public.exam_questions q on q.id = a.question where a.id = p_answer;
  if jsonb_array_length(p_first) <> jsonb_array_length(crit) or jsonb_array_length(p_second) <> jsonb_array_length(crit) then raise exception 'Every point must be marked'; end if;
  select jsonb_agg(jsonb_build_object('name', x.c, 'first', p_first->(x.i::int - 1), 'second', p_second->(x.i::int - 1)) order by x.i) into ai from jsonb_array_elements(crit) with ordinality x(c, i);
  update public.exam_answers set ai_marks = ai, marks = (select jsonb_agg(jsonb_build_object('name', v.y->'name', 'met', coalesce((v.y->>'first')::boolean, false)) order by v.o) from jsonb_array_elements(ai) with ordinality v(y, o)),
    comment = left(coalesce(p_comment, ''), 600), teacher_version = public.tutor_teacher_version(s.tutor, p_check, p_model), marked_at = now() where id = p_answer and marks is null;
  -- the cost goes where every AI cost goes, so all budgets and reports include it. It holds no words of the student.
  if p_model is not null then
    select l.n into ln from public.tutor_lessons l where l.tutor = s.tutor order by l.pos desc limit 1;
    perform pg_advisory_xact_lock(hashtextextended('exam-cost:' || p_uid::text || s.tutor, 0));
    select c.id into conv from public.tutor_conversations c where c.user_id = p_uid and c.lesson = ln and c.kind = 'exam' limit 1;
    if conv is null then insert into public.tutor_conversations (user_id, lesson, kind) values (p_uid, ln, 'exam') returning id into conv;
    else update public.tutor_conversations set last_at = now() where id = conv; end if;
    insert into public.tutor_messages (conversation_id, user_id, role, body, fixed, hidden, model, in_tokens, out_tokens, cache_read_tokens, cache_write_tokens, cost_usd)
    values (conv, p_uid, 'assistant', 'Marking of one answer', true, true, p_model, p_in, p_out, p_cache_read, p_cache_write, 0);
  end if;
end $$;
create or replace function public.exam_mark_end(p_uid uuid, p_sitting uuid, p_concern boolean, p_odd boolean) returns text
language plpgsql security definer set search_path to '' as $$
declare st text;
begin
  perform 1 from public.exam_sittings where id = p_sitting and user_id = p_uid and status = 'marking' for update;
  if not found then return null; end if;
  if p_concern or p_odd then update public.exam_sittings set result = coalesce(result, '{}') || jsonb_strip_nulls(jsonb_build_object('concern', nullif(p_concern, false), 'odd', nullif(p_odd, false))) where id = p_sitting; end if;
  if p_concern then
    perform public.notify_admins('tutor_flag', 'A student may need help', 'An answer in an examination may show that a student is at risk. Open it in Manage accounts, AI teachers.', '#/admin', 'exam:' || p_sitting);
  end if;
  if exists (select 1 from public.exam_answers where sitting = p_sitting and marks is null) then return 'marking'; end if;
  perform public.exam_decide(p_sitting, false);   -- waits for a person when an answer was flagged or the markings disagree
  select status into st from public.exam_sittings where id = p_sitting;
  return st;
end $$;

-- ---------- appeals ----------
create or replace function public.grade_appeal(p_kind text, p_target uuid, p_reason text) returns void
language plpgsql security definer set search_path to '' as $$
declare uid uuid := (select auth.uid()); slug text; said text; until timestamptz;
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
  if now() > until then raise exception 'The time to ask for a check has passed.'; end if;
  insert into public.grade_appeals (user_id, tutor, kind, target, reason, answer_copy) values (uid, slug, p_kind, p_target, btrim(p_reason), said) on conflict do nothing;
  if not found then raise exception 'You have already asked for a check of this mark.'; end if;
end $$;

-- ---------- corrections by the Examinations department: the affected result, skills, level and certificate follow ----------
create or replace function public.tutor_level_redo(p_uid uuid, p_lesson int) returns text
language plpgsql security definer set search_path to '' as $$
declare a public.tutor_attempts; n int; lost boolean; lv text;
begin
  perform pg_advisory_xact_lock(hashtextextended('tutor_levels:' || p_uid::text || ':' || p_lesson, 0));
  select * into a from public.tutor_attempts where user_id = p_uid and lesson = p_lesson and not extra order by created_at desc limit 1;
  if a.id is null then return null; end if;
  select count(*) into n from public.tutor_attempts t where t.user_id = p_uid and t.lesson = p_lesson and not t.extra and not t.passed
    and t.created_at > coalesce((select max(o.created_at) from public.tutor_attempts o where o.user_id = p_uid and o.lesson = p_lesson and o.passed), '-infinity');
  select updated_at > a.created_at + interval '1 second' and misses > 0 into lost from public.tutor_levels where user_id = p_uid and lesson = p_lesson;   -- they said they were lost after their last answer
  if coalesce(lost, false) then n := n + 1; end if;
  update public.tutor_levels set misses = n, level = case when n >= 2 or coalesce(lost, false) then 'struggling' else 'partly' end,
    weak = (select coalesce(jsonb_agg(c->'name'), '[]') from jsonb_array_elements(a.criteria) c where not (c->>'met')::boolean) where user_id = p_uid and lesson = p_lesson;
  if public.tutor_lesson_status(p_uid, p_lesson) = 'shown' then update public.tutor_levels set level = 'understands' where user_id = p_uid and lesson = p_lesson; end if;
  select level into lv from public.tutor_levels where user_id = p_uid and lesson = p_lesson;
  return lv;
end $$;

create or replace function public.grade_set(p_kind text, p_target uuid, p_met jsonb, p_reason text) returns jsonb
language plpgsql security definer set search_path to '' as $$
declare me uuid := (select auth.uid()); sid uuid; slug text; was_marks jsonb; now_marks jsonb; eff jsonb; a public.tutor_attempts; s public.exam_sittings; was text; ok boolean := true; takes_away boolean := false; fresh boolean := false; had boolean;
begin
  if not public.school_can('examinations') then raise exception 'Examinations staff only' using errcode = '42501'; end if;
  if char_length(btrim(coalesce(p_reason, ''))) < 10 then raise exception 'Write the reason for this correction'; end if;
  if p_kind = 'exam' then
    select z.* into s from public.exam_sittings z join public.exam_answers x on x.sitting = z.id where x.id = p_target for update of z;
    if s.id is null or s.status not in ('review','decided') then raise exception 'This paper has no marks to correct yet'; end if;
    sid := s.user_id; slug := s.tutor;
    select a1.marks is null, coalesce(a1.marks, (select jsonb_agg(jsonb_build_object('name', c, 'met', false) order by i) from jsonb_array_elements(q1.criteria) with ordinality z(c, i))) into fresh, was_marks
      from public.exam_answers a1 join public.exam_questions q1 on q1.id = a1.question where a1.id = p_target;
  elsif p_kind = 'exercise' then
    select * into a from public.tutor_attempts where id = p_target for update;
    if a.id is null then raise exception 'Not found'; end if;
    sid := a.user_id; was_marks := a.criteria; select l.tutor into slug from public.tutor_lessons l where l.n = a.lesson;
  else raise exception 'Not found'; end if;
  if sid = me and not public.is_boss() then raise exception 'You cannot correct your own marks' using errcode = '42501'; end if;
  if jsonb_typeof(p_met) is distinct from 'array' or jsonb_array_length(p_met) <> jsonb_array_length(was_marks) or exists (select 1 from jsonb_array_elements(p_met) x where jsonb_typeof(x) <> 'boolean') then raise exception 'Give a decision for every marking point'; end if;
  select jsonb_agg(jsonb_build_object('name', x.o->'name', 'met', p_met->(x.i::int - 1)) order by x.i) into now_marks from jsonb_array_elements(was_marks) with ordinality x(o, i);
  if now_marks = was_marks and not fresh then raise exception 'No mark was changed'; end if;
  if left(btrim(p_reason), 7) = 'Appeal:' and exists (select 1 from generate_series(0, jsonb_array_length(was_marks) - 1) i where (was_marks->i->>'met')::boolean and not (now_marks->i->>'met')::boolean) then raise exception 'An appeal never takes a mark away'; end if;
  had := (public.certificate_check(sid, slug)->>'ready')::boolean;
  if p_kind = 'exam' then
    was := s.result->>'decision';
    update public.exam_answers set marks = now_marks, corrected = true where id = p_target;
    perform public.exam_decide(s.id, s.status = 'decided');
    select * into s from public.exam_sittings where id = s.id;
    takes_away := was = 'pass' and s.result->>'decision' <> 'pass';
    eff := jsonb_build_object('score', s.result->'score', 'before', was, 'decision', s.result->'decision', 'status', s.status);
  else
    was := public.tutor_lesson_status(sid, a.lesson); takes_away := a.passed;
    ok := not exists (select 1 from jsonb_array_elements(now_marks) x where not (x->>'met')::boolean);
    update public.tutor_attempts set criteria = now_marks, passed = ok, corrected = true where id = a.id;
    if ok then insert into public.tutor_progress (user_id, lesson, exercise) values (sid, a.lesson, a.exercise) on conflict do nothing;
    elsif a.passed and not exists (select 1 from public.tutor_attempts t where t.user_id = sid and t.lesson = a.lesson and t.exercise = a.exercise and t.passed) then
      delete from public.tutor_progress where user_id = sid and lesson = a.lesson and exercise = a.exercise; end if;
    eff := jsonb_build_object('level', public.tutor_level_redo(sid, a.lesson));
    eff := eff || jsonb_build_object('before', was, 'lesson', public.tutor_lesson_status(sid, a.lesson));
  end if;
  if takes_away and (p_kind = 'exam' or not ok) and not public.is_boss() then raise exception 'This would take away a pass, so the admin boss has to do it' using errcode = '42501'; end if;
  eff := jsonb_strip_nulls(eff || jsonb_build_object('certificate', public.certificate_recheck(sid, slug, had)));
  insert into public.grade_corrections (user_id, tutor, kind, target, before, after, reason, effect, corrected_by) values (sid, slug, p_kind, p_target, was_marks, now_marks, btrim(p_reason), eff, me);
  perform public.audit('grade_correction', p_kind, p_target::text, slug, p_reason, eff);
  return eff;
end $$;

create or replace function public.staff_grade_correct(p_kind text, p_target uuid, p_met jsonb, p_reason text) returns json
language sql security definer set search_path to '' as $$ select public.grade_set(p_kind, p_target, p_met, p_reason)::json $$;

create or replace function public.staff_appeal_decide(p_id uuid, p_outcome text, p_met jsonb, p_reply text) returns json
language plpgsql security definer set search_path to '' as $$
declare g public.grade_appeals; eff jsonb;
begin
  if not public.school_can('examinations') then raise exception 'Examinations staff only' using errcode = '42501'; end if;
  select * into g from public.grade_appeals where id = p_id and status = 'open' for update;
  if g.id is null then raise exception 'This appeal is already decided'; end if;
  if g.user_id = (select auth.uid()) and not public.is_boss() then raise exception 'You cannot decide your own appeal' using errcode = '42501'; end if;
  if p_outcome is null or p_outcome not in ('upheld','partly','declined') then raise exception 'Choose a decision'; end if;
  if char_length(btrim(coalesce(p_reply, ''))) not between 10 and 1000 then raise exception 'Write a reply the student can understand (10 to 1,000 letters)'; end if;
  if p_outcome <> 'declined' then eff := public.grade_set(g.kind, g.target, p_met, 'Appeal: ' || btrim(p_reply)); end if;
  update public.grade_appeals set status = p_outcome, reply = btrim(p_reply), decided_by = (select auth.uid()), decided_at = now() where id = g.id;
  perform public.audit('grade_appeal', g.kind, g.target::text, p_outcome, p_reply, eff);
  return coalesce(eff, '{}'::jsonb)::json;
end $$;

-- a paper where the two markings disagree: a person confirms it after looking (and correcting if needed)
create or replace function public.staff_exam_confirm(p_sitting uuid, p_reason text) returns json
language plpgsql security definer set search_path to '' as $$
declare s public.exam_sittings;
begin
  if not public.school_can('examinations') then raise exception 'Examinations staff only' using errcode = '42501'; end if;
  if char_length(btrim(coalesce(p_reason, ''))) < 10 then raise exception 'Write what you checked'; end if;
  select * into s from public.exam_sittings where id = p_sitting and status = 'review' for update;
  if s.id is null then raise exception 'This paper is not waiting for a person'; end if;
  if s.user_id = (select auth.uid()) and not public.is_boss() then raise exception 'You cannot confirm your own paper' using errcode = '42501'; end if;
  if exists (select 1 from public.exam_answers where sitting = p_sitting and marks is null) then raise exception 'Mark every answer first'; end if;
  perform public.exam_decide(p_sitting, true);
  perform public.audit('exam_confirm', 'exam', p_sitting::text, s.tutor, p_reason, null);
  return (select result::json from public.exam_sittings where id = p_sitting);
end $$;

-- something broke, or staff and student agreed on another try: the paper no longer counts. It is kept.
create or replace function public.staff_exam_void(p_sitting uuid, p_reason text) returns void
language plpgsql security definer set search_path to '' as $$
declare s public.exam_sittings; had boolean;
begin
  if not public.school_can('examinations') then raise exception 'Examinations staff only' using errcode = '42501'; end if;
  if char_length(btrim(coalesce(p_reason, ''))) < 10 then raise exception 'Write the reason'; end if;
  select * into s from public.exam_sittings where id = p_sitting and status <> 'void' for update;
  if s.id is null then raise exception 'Not found'; end if;
  if s.user_id = (select auth.uid()) and not public.is_boss() then raise exception 'You cannot change your own paper' using errcode = '42501'; end if;
  if s.status = 'decided' and s.result->>'decision' = 'pass' and not public.is_boss() then raise exception 'This would take away a pass, so the admin boss has to do it' using errcode = '42501'; end if;
  had := (public.certificate_check(s.user_id, s.tutor)->>'ready')::boolean;
  update public.exam_sittings set status = 'void' where id = s.id;
  perform public.certificate_recheck(s.user_id, s.tutor, had);
  perform public.audit('exam_void', 'exam', p_sitting::text, s.tutor, p_reason, null);
end $$;
create or replace function public.staff_exam_extra(p_email text, p_tutor text, p_percent int, p_reason text) returns void
language plpgsql security definer set search_path to '' as $$
declare sid uuid;
begin
  if not public.school_can('examinations') then raise exception 'Examinations staff only' using errcode = '42501'; end if;
  if char_length(btrim(coalesce(p_reason, ''))) < 5 then raise exception 'Give a reason'; end if;
  select id into sid from auth.users where lower(email) = lower(btrim(p_email));
  if sid is null then raise exception 'Student not found'; end if;
  if coalesce(p_percent, 0) = 0 then delete from public.exam_extra_time where user_id = sid and tutor = p_tutor;
  else insert into public.exam_extra_time (user_id, tutor, percent, set_by) values (sid, p_tutor, p_percent, (select auth.uid())) on conflict (user_id, tutor) do update set percent = excluded.percent, set_by = excluded.set_by, created_at = now(); end if;
  perform public.audit('exam_extra_time', 'student', sid::text, p_tutor, p_reason, jsonb_build_object('percent', p_percent));
end $$;
-- one student's papers, to check or correct a mark without an appeal
create or replace function public.staff_exam_find(p_email text, p_reason text) returns json
language plpgsql security definer set search_path to '' as $$
declare sid uuid;
begin
  if not public.school_can('examinations') then raise exception 'Examinations staff only' using errcode = '42501'; end if;
  if char_length(btrim(coalesce(p_reason, ''))) < 5 then raise exception 'Give a reason for opening these papers'; end if;
  select id into sid from auth.users where lower(email) = lower(btrim(p_email));
  if sid is null then raise exception 'Student not found'; end if;
  perform public.audit('exam_papers_read', 'student', sid::text, null, p_reason, null);
  return (select coalesce(json_agg(json_build_object('id', s.id, 'course', t.subject, 'kind', s.kind, 'practice', s.practice, 'status', s.status, 'result', s.result, 'answers',
      (select json_agg(json_build_object('id', a.id, 'pos', a.pos, 'task', q.task, 'note', q.marker_note, 'answer', a.answer, 'marks', coalesce(a.marks, (select jsonb_agg(jsonb_build_object('name', c, 'met', false) order by i) from jsonb_array_elements(q.criteria) with ordinality z(c, i))), 'ai', a.ai_marks) order by a.pos) from public.exam_answers a join public.exam_questions q on q.id = a.question where a.sitting = s.id)) order by s.started_at desc), '[]')
    from public.exam_sittings s join public.tutors t on t.slug = s.tutor where s.user_id = sid and s.status in ('marking','review','decided'));
end $$;

create or replace function public.staff_exam_office() returns json
language plpgsql stable security definer set search_path to '' as $$
begin
  if not public.school_can('examinations') then raise exception 'Examinations staff only' using errcode = '42501'; end if;
  return json_build_object(
    'courses', (select coalesce(json_agg(json_build_object('slug', t.slug, 'subject', t.subject, 'teacher', t.name, 'open', e.open, 'pass_mark', e.pass_mark, 'min_per_skill', e.min_per_skill, 'time_limit_min', e.time_limit_min,
        'questions_per_skill', e.questions_per_skill, 'retake_wait_days', e.retake_wait_days, 'max_attempts', e.max_attempts, 'version', public.course_bank_version(t.slug),
        'skills', (select json_agg(json_build_object('name', s.name, 'questions', (select count(*) from public.exam_questions q where q.tutor = t.slug and q.skill = s.code and q.kind = 'question' and q.retired_at is null)) order by s.sort) from public.course_skills s where s.tutor = t.slug),
        'projects', (select count(*) from public.exam_questions q where q.tutor = t.slug and q.kind = 'project' and q.retired_at is null),
        'review', (select json_build_object('reviewer', r.reviewer, 'decision', r.decision, 'on', r.reviewed_on, 'current', r.version = public.course_bank_version(t.slug)) from public.course_reviews r where r.tutor = t.slug order by r.created_at desc limit 1)) order by t.sort), '[]')
      from public.course_exams e join public.tutors t on t.slug = e.tutor),
    'appeals', (select coalesce(json_agg(json_build_object('id', g.id, 'kind', g.kind, 'course', t.subject, 'reason', g.reason, 'answer', g.answer_copy, 'at', g.created_at,
        'task', coalesce(q.task, (select x->>'task' from public.tutor_lessons l, jsonb_array_elements(l.exercises || case when jsonb_typeof(l.steps->'improve') = 'object' then jsonb_build_array(l.steps->'improve') else '[]'::jsonb end) x where l.n = ta.lesson and x->>'id' = ta.exercise)),
        'note', q.marker_note, 'marks', coalesce(ea.marks, ta.criteria)) order by g.created_at), '[]')
      from public.grade_appeals g join public.tutors t on t.slug = g.tutor left join public.exam_answers ea on g.kind = 'exam' and ea.id = g.target left join public.exam_questions q on q.id = ea.question
        left join public.tutor_attempts ta on g.kind = 'exercise' and ta.id = g.target where g.status = 'open'),
    'papers', (select coalesce(json_agg(json_build_object('id', s.id, 'course', t.subject, 'kind', s.kind, 'practice', s.practice, 'result', s.result, 'answers',
        (select json_agg(json_build_object('id', a.id, 'pos', a.pos, 'task', q.task, 'note', q.marker_note, 'answer', a.answer, 'marks', coalesce(a.marks, (select jsonb_agg(jsonb_build_object('name', c, 'met', false) order by i) from jsonb_array_elements(q.criteria) with ordinality z(c, i))), 'ai', a.ai_marks) order by a.pos) from public.exam_answers a join public.exam_questions q on q.id = a.question
           where a.sitting = s.id and (s.result ? 'concern' or s.result ? 'odd' or a.marks is null or exists (select 1 from jsonb_array_elements(a.ai_marks) x where x->'first' is distinct from x->'second')))) order by s.submitted_at), '[]')
      from public.exam_sittings s join public.tutors t on t.slug = s.tutor where s.status = 'review'));
end $$;

create or replace function public.staff_exam_bank(p_tutor text) returns json
language plpgsql security definer set search_path to '' as $$
begin
  if not (public.school_can('examinations') or public.school_can('academic_affairs')) then raise exception 'Examinations and Academic Affairs staff only' using errcode = '42501'; end if;
  perform public.audit('exam_bank_read', 'tutor', p_tutor, p_tutor, null, null);
  return (select coalesce(json_agg(json_build_object('code', q.code, 'version', q.version, 'skill', s.name, 'kind', q.kind, 'task', q.task, 'criteria', q.criteria, 'note', q.marker_note) order by q.kind desc, s.sort, q.code), '[]')
    from public.exam_questions q join public.course_skills s on s.tutor = q.tutor and s.code = q.skill where q.tutor = p_tutor and q.retired_at is null);
end $$;

create or replace function public.boss_course_review(p_tutor text, p_version text, p jsonb) returns void
language plpgsql security definer set search_path to '' as $$
declare d date := (p->>'on')::date;
begin
  if not public.is_boss() then raise exception 'Only the admin boss can record a review' using errcode = '42501'; end if;
  if p_version is distinct from public.course_bank_version(p_tutor) then raise exception 'The examination has changed since the page was opened. Read it again first.'; end if;
  if char_length(btrim(coalesce(p->>'reviewer',''))) < 2 or char_length(btrim(coalesce(p->>'qualification',''))) < 2 then raise exception 'Enter the name and qualification of the person who reviewed this'; end if;
  if d is null or d > current_date + 1 then raise exception 'Enter the date of the review'; end if;
  if p->>'decision' is null or p->>'decision' not in ('approved','changes') then raise exception 'Choose a decision'; end if;
  insert into public.course_reviews (tutor, version, reviewer, qualification, decision, notes, reviewed_on, recorded_by)
  values (p_tutor, p_version, btrim(p->>'reviewer'), btrim(p->>'qualification'), p->>'decision', btrim(coalesce(p->>'notes','')), d, (select auth.uid()));
  perform public.audit('course_review', 'tutor', p_tutor, p->>'decision', null, jsonb_build_object('version', p_version, 'reviewer', btrim(p->>'reviewer')));
end $$;

-- opening an examination to students needs a current approval of the question bank and of every lesson
create or replace function public.boss_exam_open(p_tutor text, p_open boolean) returns void
language plpgsql security definer set search_path to '' as $$
begin
  if not public.is_boss() then raise exception 'Only the admin boss can open an examination' using errcode = '42501'; end if;
  if p_open and not coalesce((select r.decision = 'approved' and r.version = public.course_bank_version(p_tutor) from public.course_reviews r where r.tutor = p_tutor order by r.created_at desc limit 1), false) then
    raise exception 'A qualified person must approve the examination first.'; end if;
  if p_open and exists (select 1 from public.tutor_lessons l where l.tutor = p_tutor and not coalesce((select r.decision = 'approved' and r.version = public.tutor_lesson_version(l.n) from public.lesson_reviews r where r.lesson = l.n order by r.created_at desc limit 1), false)) then
    raise exception 'Every lesson must be approved first.'; end if;
  update public.course_exams set open = coalesce(p_open, false), opened_at = case when p_open then coalesce(opened_at, now()) else opened_at end where tutor = p_tutor;
  if not found then raise exception 'This course has no examination yet'; end if;
  perform public.audit('exam_open', 'tutor', p_tutor, p_tutor, null, jsonb_build_object('open', p_open));
end $$;

-- ---------- transcript ----------
create or replace function public.student_transcript(p_uid uuid) returns json
language sql stable security definer set search_path to '' as $$
  select json_build_object('courses', (select coalesce(json_agg(json_build_object('course', t.subject, 'teacher', t.name, 'slug', t.slug,
      'studied_version', coalesce((select e.course_version from public.tutor_enrolments e where e.user_id = p_uid and e.tutor = t.slug), (select s.course_version from public.exam_sittings s where s.user_id = p_uid and s.tutor = t.slug order by s.started_at desc limit 1), public.course_version(t.slug)),
      'lessons', x.total, 'completed', x.completed, 'shown', x.shown, 'conditions', public.certificate_check(p_uid, t.slug),
      'results', (select coalesce(json_agg(json_build_object('kind', s.kind, 'practice', s.practice, 'on', s.decided_at, 'score', s.result->'score', 'decision', s.result->'decision', 'skills', s.result->'skills') order by s.decided_at), '[]') from public.exam_sittings s where s.user_id = p_uid and s.tutor = t.slug and s.status = 'decided'),
      'certificate', (select json_build_object('id', c.id, 'on', c.issued_at, 'withdrawn', c.withdrawn_at is not null) from public.tutor_certificates c where c.user_id = p_uid and c.tutor = t.slug)) order by t.sort), '[]')
    from public.tutors t cross join lateral (select count(*) total, count(*) filter (where q.st in ('completed','shown')) completed, count(*) filter (where q.st = 'shown') shown, coalesce(bool_or(q.st <> 'not_started'), false) begun
      from (select public.tutor_lesson_status(p_uid, l.n) st from public.tutor_lessons l where l.tutor = t.slug) q) x
    where x.begun or exists (select 1 from public.exam_sittings s where s.user_id = p_uid and s.tutor = t.slug)))
$$;
create or replace function public.my_transcript() returns json
language plpgsql stable security definer set search_path to '' as $$
begin if (select auth.uid()) is null then raise exception 'Sign in first' using errcode = '42501'; end if; return public.student_transcript((select auth.uid())); end $$;
create or replace function public.staff_transcript(p_email text, p_reason text) returns json
language plpgsql security definer set search_path to '' as $$
declare sid uuid;
begin
  if not public.school_can('student_records') then raise exception 'Student Records staff only' using errcode = '42501'; end if;
  if char_length(btrim(coalesce(p_reason,''))) < 5 then raise exception 'Give a reason for opening this record'; end if;
  select id into sid from auth.users where lower(email) = lower(btrim(p_email));
  if sid is null then raise exception 'Student not found'; end if;
  perform public.audit('transcript', 'student', sid::text, null, p_reason, null);
  return public.student_transcript(sid);
end $$;

-- ---------- what the AI teacher remembers: the student can clear it. The academic record stays. ----------
create or replace function public.tutor_forget(p_tutor text) returns void
language plpgsql security definer set search_path to '' as $$
declare uid uuid := (select auth.uid());
begin
  if uid is null then raise exception 'Sign in first' using errcode = '42501'; end if;
  delete from public.tutor_work w using public.tutor_lessons l where w.user_id = uid and l.n = w.lesson and l.tutor = p_tutor;
  update public.tutor_levels v set weak = '[]', level = 'partly', misses = least(v.misses, 1) from public.tutor_lessons l where v.user_id = uid and l.n = v.lesson and l.tutor = p_tutor;   -- the row stays, so forgetting never turns a lesson into "understood"
end $$;

-- ---------- faculty performance: counts only, no names. The page decides when there are enough to show a rate. ----------
create or replace function public.staff_faculty_quality(p_days int default 90, p_tests boolean default false) returns json
language plpgsql stable security definer set search_path to '' as $$
declare since timestamptz := now() - make_interval(days => least(greatest(coalesce(p_days, 90), 1), 365));
begin
  if not (public.school_can('ai_faculty') or public.school_can('quality')) then raise exception 'AI Faculty and Quality staff only' using errcode = '42501'; end if;
  return (with ours as (select user_id from public.admins),
    att as (select l.tutor, a.id from public.tutor_attempts a join public.tutor_lessons l on l.n = a.lesson where a.created_at >= since and (a.user_id in (select user_id from ours)) = p_tests),
    ans as (select s.tutor, a.id, exists (select 1 from jsonb_array_elements(a.ai_marks) x where x->'first' is distinct from x->'second') differ, a.teacher_version is not null by_ai from public.exam_answers a join public.exam_sittings s on s.id = a.sitting
        where a.marked_at >= since and (s.user_id in (select user_id from ours)) = p_tests),
    lev as (select l.tutor, v.level, v.updated_at from public.tutor_levels v join public.tutor_lessons l on l.n = v.lesson where v.updated_at >= since and v.updated_at < now() - interval '7 days' and (v.user_id in (select user_id from ours)) = p_tests)
    select coalesce(json_agg(json_build_object('slug', t.slug, 'name', t.name, 'subject', t.subject,
    'marks', (select count(*) from att where att.tutor = t.slug) + (select count(*) from ans where ans.tutor = t.slug),
    'corrected', (select count(distinct c.target) from public.grade_corrections c where c.tutor = t.slug and c.created_at >= since and (c.user_id in (select user_id from ours)) = p_tests),
    'pairs', (select count(*) from ans where ans.tutor = t.slug), 'differ', (select count(*) from ans where ans.tutor = t.slug and ans.differ),
    'appeals', (select count(*) from public.grade_appeals g where g.tutor = t.slug and g.decided_at >= since and (g.user_id in (select user_id from ours)) = p_tests),
    'upheld', (select count(*) from public.grade_appeals g where g.tutor = t.slug and g.decided_at >= since and g.status in ('upheld','partly') and (g.user_id in (select user_id from ours)) = p_tests),
    'replies', (select count(*) from public.tutor_messages m where m.tutor = t.slug and m.role = 'assistant' and not m.fixed and m.created_at >= since and m.is_staff = p_tests),
    'reports', (select count(*) from public.tutor_reports r join public.tutor_conversations c on c.id = r.conversation_id join public.tutor_lessons l on l.n = c.lesson where l.tutor = t.slug and r.kind = 'report' and r.reason = 'wrong' and r.created_at >= since and (c.user_id in (select user_id from ours)) = p_tests),
    'lessons', (select count(*) from lev where lev.tutor = t.slug), 'stuck', (select count(*) from lev where lev.tutor = t.slug and lev.level = 'struggling'),
    'cost', (select coalesce(sum(m.cost_usd), 0) from public.tutor_messages m where m.tutor = t.slug and m.created_at >= since and m.is_staff = p_tests)) order by t.sort), '[]') from public.tutors t);
end $$;

-- ---------- existing functions: changed in place; each text must be found once, or the whole change is refused ----------
do $$
declare f text; c record;
begin
  for c in select * from (values
    -- the AI teacher is closed while an examination is open, in every course. For a project it may teach, but is told not to do the work.
    (1, 'tutor_begin(uuid,uuid,integer,text,boolean,text,text)', 'exam_sittings z where z.user_id = p_uid and z.kind = ''exam''', '  acc := public.tutor_course_access(p_uid, t.slug);', E'  if k = ''exam'' then return json_build_object(''blocked'', ''Chat not found''); end if;\n  if p_flag is distinct from ''urgent'' and exists (select 1 from public.exam_sittings z where z.user_id = p_uid and z.kind = ''exam'' and z.status = ''open'' and z.deadline + interval ''30 seconds'' > clock_timestamp()) then\n    return json_build_object(''blocked'', ''You have an examination open. Your AI teacher is back when you finish it.'');\n  end if;\n  acc := public.tutor_course_access(p_uid, t.slug);'),
    (2, 'tutor_begin(uuid,uuid,integer,text,boolean,text,text)', '''project'', (', '''minor'', (g->>''minor'')::boolean, ''kind'', k,', '''minor'', (g->>''minor'')::boolean, ''kind'', k, ''project'', (select q.task from public.exam_sittings z join public.exam_answers a on a.sitting = z.id join public.exam_questions q on q.id = a.question where z.user_id = p_uid and z.tutor = t.slug and z.kind = ''project'' and z.status = ''open'' limit 1),'),
    (3, 'tutor_levels_update()', 'teacher_version, message_id)', 'lesson_version, teacher_version)', 'lesson_version, teacher_version, message_id)'),
    (4, 'tutor_levels_update()', 'new.model), new.id', 'public.tutor_teacher_version(slug, k, new.model));', 'public.tutor_teacher_version(slug, k, new.model), new.id);'),
    (5, 'tutor_record(uuid,text)', 'a.corrected', 'l.pos lesson, a.exercise, a.extra, a.passed,', 'a.id, a.corrected, (select json_build_object(''status'', ga.status, ''reply'', ga.reply) from public.grade_appeals ga where ga.kind = ''exercise'' and ga.target = a.id) appeal, l.pos lesson, a.exercise, a.extra, a.passed,'),
    (6, 'tutor_state()', 'kind <> ''exam''', 'where user_id = uid and deleted_at is null order by', 'where user_id = uid and deleted_at is null and kind <> ''exam'' order by'),
    (7, 'tutor_certificate_claim(text,text)', 'certificate_check', '''Finish every lesson, including the final project, first.''; end if;', E'''Finish every lesson, including the final project, first.''; end if;\n  if exists (select 1 from public.course_exams x where x.tutor = p_tutor and x.opened_at is not null) and not (public.certificate_check(uid, p_tutor)->>''ready'')::boolean then raise exception ''Pass the final examination and the project first.''; end if;'),
    (8, 'tutor_certificate_claim(text,text)', 'course_version', 'shown_name, course, tutor_name) values (uid, p_tutor, nm, t.subject, t.name)', 'shown_name, course, tutor_name, course_version) values (uid, p_tutor, nm, t.subject, t.name, public.course_keep(p_tutor))'),
    (9, 'tutor_certificate_claim(text,text)', 'withdrawn_at = null', 'do update set shown_name = excluded.shown_name', 'do update set shown_name = excluded.shown_name, withdrawn_at = null'),
    (10, 'tutor_certificate_view(uuid)', 'withdrawn', '''issued_at'', issued_at,', '''issued_at'', issued_at, ''withdrawn'', withdrawn_at is not null,')
  ) v(i, fn, mark, old, new) order by i loop
    f := pg_get_functiondef(('public.' || c.fn)::regprocedure);
    if position(c.mark in f) = 0 then
      if array_length(string_to_array(f, c.old), 1) <> 2 then raise exception 'text % not found once in %', c.i, c.fn; end if;
      execute replace(f, c.old, c.new);
    end if;
  end loop;
end $$;

-- who may call what
do $$ declare f text; open_to_signed_in text[] := array['boss_course_load(text,jsonb)','exam_state(text)','exam_start(text,text,text)','exam_paper(uuid)','exam_save(uuid,int,text)','exam_submit(uuid)','grade_appeal(text,uuid,text)',
    'staff_grade_correct(text,uuid,jsonb,text)','staff_appeal_decide(uuid,text,jsonb,text)','staff_exam_confirm(uuid,text)','staff_exam_void(uuid,text)','staff_exam_extra(text,text,int,text)','staff_exam_find(text,text)','staff_exam_office()','staff_exam_bank(text)','boss_course_review(text,text,jsonb)','boss_exam_open(text,boolean)',
    'my_transcript()','staff_transcript(text,text)','tutor_forget(text)','staff_faculty_quality(int,boolean)'];
  marking text[] := array['exam_mark_begin(uuid,uuid)','exam_mark_save(uuid,uuid,jsonb,jsonb,text,jsonb,text,int,int,int,int)','exam_mark_end(uuid,uuid,boolean,boolean)'];
begin
  foreach f in array open_to_signed_in || marking || array['course_bank_version(text)','course_version(text)','course_keep(text)','tutor_lessons_keep()','tutor_enrolments_version()','exam_questions_fixed()','course_load(text,jsonb)','exam_result(uuid,text)',
    'exam_decide(uuid,boolean)','certificate_check(uuid,text)','certificate_recheck(uuid,text,boolean)','tutor_level_redo(uuid,int)','grade_set(text,uuid,jsonb,text)','student_transcript(uuid)'] loop
    execute 'revoke all on function public.' || f || ' from public, anon, authenticated'; end loop;
  foreach f in array marking loop execute 'grant execute on function public.' || f || ' to service_role'; end loop;
  foreach f in array open_to_signed_in loop execute 'grant execute on function public.' || f || ' to authenticated'; end loop;
end $$;

select public.course_keep(slug) from public.tutors;   -- keep today's version of every course
