-- Classroom records: saved work on every device, full reports, academic record and understanding level, lesson approval,
-- department roles, and separate AI limits for students, staff, each AI teacher and the institution. Approved by the owner 13 Dec 2026 ("Approve build").
-- Additive: no existing row is changed. The triggers never stop a chat or a safety report if they fail.
-- To undo: supabase/rollback/20261217_classroom_records.sql (uses the copy in schema backup_20261213).

-- 1. unfinished work: private to the learner, no staff function reads it
create table if not exists public.tutor_work (
  user_id uuid not null references auth.users(id) on delete cascade,
  lesson int not null references public.tutor_lessons(n) on delete cascade,
  step int not null default 0 check (step between 0 and 4),
  drafts jsonb not null default '{}' check (jsonb_typeof(drafts) = 'object'),
  note text not null default '' check (char_length(note) <= 2000),
  updated_at timestamptz not null default now(),
  primary key (user_id, lesson)
);
create index if not exists tutor_work_lesson on public.tutor_work (lesson);

-- 2. understanding level, worked out from marked work and from the learner saying they are lost
create table if not exists public.tutor_levels (
  user_id uuid not null references auth.users(id) on delete cascade,
  lesson int not null references public.tutor_lessons(n) on delete cascade,
  level text not null check (level in ('struggling','partly','understands')),
  misses int not null default 0,          -- wrong or lost, in a row
  tries int not null default 0,           -- marked answers
  weak jsonb not null default '[]',       -- criteria missed in the latest marked answer
  updated_at timestamptz not null default now(),
  primary key (user_id, lesson)
);
create index if not exists tutor_levels_lesson on public.tutor_levels (lesson);

-- every marked answer, kept as the academic record. Chats are removed after 12 months; this is not. It holds no words the learner wrote.
create table if not exists public.tutor_attempts (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  lesson int not null references public.tutor_lessons(n),
  exercise text not null,
  extra boolean not null default false,
  passed boolean not null,
  criteria jsonb not null default '[]',   -- [{name, met}]
  answer_hash text not null,              -- only to tell a new answer from the same one sent again
  lesson_version text not null,
  teacher_version text not null,
  created_at timestamptz not null default clock_timestamp()
);
create index if not exists tutor_attempts_user on public.tutor_attempts (user_id, lesson, exercise, created_at);
create index if not exists tutor_attempts_lesson on public.tutor_attempts (lesson);

-- which department a member of staff works in. The boss can do everything; others only what their department allows.
create table if not exists public.school_roles (
  user_id uuid not null references public.admins(user_id) on delete cascade,
  department text not null check (department in ('academic_affairs','ai_faculty','student_records','quality','admissions','examinations')),
  added_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  primary key (user_id, department)
);
create index if not exists school_roles_by on public.school_roles (added_by);

-- 3. lesson approval by a qualified person: add only, tied to the exact words of the lesson
create table if not exists public.lesson_reviews (
  id uuid primary key default gen_random_uuid(),
  lesson int not null references public.tutor_lessons(n),
  version text not null,
  reviewer text not null check (char_length(reviewer) between 2 and 80),
  qualification text not null check (char_length(qualification) between 2 and 200),
  decision text not null check (decision in ('approved','changes')),
  checks jsonb not null default '[]',
  notes text not null default '' check (char_length(notes) <= 2000),
  reviewed_on date not null,
  recorded_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now()
);
create index if not exists lesson_reviews_lesson on public.lesson_reviews (lesson, created_at desc);
create index if not exists lesson_reviews_by on public.lesson_reviews (recorded_by);

alter table public.tutor_work enable row level security;
alter table public.tutor_levels enable row level security;
alter table public.lesson_reviews enable row level security;
alter table public.tutor_attempts enable row level security;
alter table public.school_roles enable row level security;
revoke all on public.tutor_work, public.tutor_levels, public.lesson_reviews, public.tutor_attempts, public.school_roles from anon, authenticated;

-- 4. what a report was about
alter table public.tutor_reports add column if not exists context jsonb;

create or replace function public.tutor_lesson_version(p_n int) returns text
language sql stable security definer set search_path to '' as $$
  select left(md5(jsonb_build_array(title, summary, teach, exercises, steps)::text), 12) from public.tutor_lessons where n = p_n
$$;

-- the AI teacher as it was for one reply: its own instructions, the shared engine and the model
create or replace function public.tutor_teacher_version(p_slug text, p_check jsonb, p_model text) returns text
language sql stable security definer set search_path to '' as $$
  select left(md5(name || subject || job), 8) || ' / engine ' || coalesce(p_check->>'engine', 'older') || ' / ' || coalesce(p_model, 'fixed text') from public.tutors where slug = p_slug
$$;

create or replace function public.school_can(p_department text) returns boolean
language sql stable security definer set search_path to '' as $$
  select public.is_boss() or (public.is_admin() and exists (select 1 from public.school_roles r where r.user_id = (select auth.uid()) and r.department = p_department))
$$;

create or replace function public.tutor_reports_context() returns trigger
language plpgsql security definer set search_path to '' as $$
declare m public.tutor_messages; b jsonb;
begin
  begin
    select * into m from public.tutor_messages where id = new.message_id;
    if m.id is null then return new; end if;
    b := case when m.role = 'assistant' then m.check_result else
      (select a.check_result from public.tutor_messages a where a.conversation_id = m.conversation_id and a.role = 'assistant' and a.created_at < m.created_at order by a.created_at desc limit 1) end;
    select jsonb_strip_nulls(jsonb_build_object('course', t.subject, 'teacher', t.name, 'slug', t.slug, 'lesson', l.n, 'pos', l.pos, 'title', l.title,
        'version', public.tutor_lesson_version(l.n), 'step', b->'step', 'board', b->'board', 'teacher_version', public.tutor_teacher_version(t.slug, b, m.model),
        'marking', case when b ? 'exercise' then jsonb_build_object('exercise', b->'exercise', 'passed', b->'passed', 'criteria', b->'criteria', 'tip', b->'tip') end,
        'asked', case when m.role = 'assistant' then (select left(q.body, 2000) from public.tutor_messages q
            where q.conversation_id = m.conversation_id and q.role = 'user' and q.created_at <= m.created_at order by q.created_at desc limit 1) end))
      into new.context
      from public.tutor_conversations c join public.tutor_lessons l on l.n = c.lesson join public.tutors t on t.slug = l.tutor
      where c.id = m.conversation_id;
  exception when others then new.context := null;   -- a report is always saved, even without this
  end;
  return new;
end $$;
drop trigger if exists tutor_reports_context on public.tutor_reports;
create trigger tutor_reports_context before insert on public.tutor_reports for each row execute function public.tutor_reports_context();

-- Reaching the end is not the same as understanding. Per lesson:
--   not_started, started,
--   completed = every exercise passed at least once,
--   shown = completed, and every exercise was passed with at most one earlier miss, or passed again with a different answer; and the learner is not lost now.
create or replace function public.tutor_lesson_status(p_uid uuid, p_lesson int) returns text
language sql stable security definer set search_path to '' as $$
  with ex as (select e->>'id' id from public.tutor_lessons l, jsonb_array_elements(l.exercises) e where l.n = p_lesson),
  a as (select * from public.tutor_attempts where user_id = p_uid and lesson = p_lesson and not extra),
  one as (select ex.id, exists (select 1 from public.tutor_progress p where p.user_id = p_uid and p.lesson = p_lesson and p.exercise = ex.id)
        or exists (select 1 from a where a.exercise = ex.id and a.passed) as done,
      (select count(distinct answer_hash) from a where a.exercise = ex.id and a.passed) as good,
      (select count(*) from a where a.exercise = ex.id and not a.passed
         and a.created_at < (select min(f.created_at) from a f where f.exercise = ex.id and f.passed)) as before
    from ex)
  select case
    when not exists (select 1 from a) and not exists (select 1 from one where done) then 'not_started'
    when exists (select 1 from one where not done) then 'started'
    when exists (select 1 from one where good = 0 or (good < 2 and before > 1))
      or exists (select 1 from public.tutor_levels v where v.user_id = p_uid and v.lesson = p_lesson and v.misses > 0) then 'completed'
    else 'shown' end
$$;

create or replace function public.tutor_levels_update() returns trigger
language plpgsql security definer set search_path to '' as $$
declare k jsonb := new.check_result; ln int; slug text; ok boolean := false; marked boolean; lost boolean; miss jsonb := '[]'; n_miss int; said text; is_extra boolean := false;
begin
  begin
    marked := coalesce(jsonb_typeof(k->'criteria') = 'array', false) and k->>'exercise' is not null;
    lost := not marked and coalesce(k->>'learner', '') = 'lost';
    if not marked and not lost then return null; end if;
    select c.lesson, l.tutor into ln, slug from public.tutor_conversations c join public.tutor_lessons l on l.n = c.lesson where c.id = new.conversation_id and c.kind = 'lesson';
    if ln is null then return null; end if;
    perform pg_advisory_xact_lock(hashtextextended('tutor_levels:' || new.user_id::text || ':' || ln, 0));   -- two devices at once
    if marked then
      select coalesce(jsonb_agg(x->'name'), '[]') into miss from jsonb_array_elements(k->'criteria') x where not coalesce((x->>'met')::boolean, false);
      ok := coalesce((k->>'passed')::boolean, false) and miss = '[]'::jsonb;   -- never the AI's word alone: every marking point must be met
      is_extra := not exists (select 1 from public.tutor_lessons l, jsonb_array_elements(l.exercises) e where l.n = ln and e->>'id' = k->>'exercise');
      select body into said from public.tutor_messages where conversation_id = new.conversation_id and role = 'user' order by created_at desc limit 1;
      insert into public.tutor_attempts (user_id, lesson, exercise, extra, passed, criteria, answer_hash, lesson_version, teacher_version)
      values (new.user_id, ln, k->>'exercise', is_extra, ok,
        (select coalesce(jsonb_agg(jsonb_build_object('name', x->'name', 'met', coalesce((x->>'met')::boolean, false))), '[]') from jsonb_array_elements(k->'criteria') x),
        md5(lower(regexp_replace(coalesce(said, ''), '\W+', '', 'g'))), public.tutor_lesson_version(ln), public.tutor_teacher_version(slug, k, new.model));
    end if;
    if is_extra and not ok then return null; end if;   -- trying a harder extra exercise never lowers the level
    select v.misses into n_miss from public.tutor_levels v where v.user_id = new.user_id and v.lesson = ln;
    n_miss := case when ok then 0 else coalesce(n_miss, 0) + 1 end;
    insert into public.tutor_levels as v (user_id, lesson, level, misses, tries, weak)
    values (new.user_id, ln, case when lost or n_miss >= 2 then 'struggling' else 'partly' end, n_miss, marked::int, miss)
    on conflict (user_id, lesson) do update set level = excluded.level, misses = excluded.misses, tries = v.tries + excluded.tries,
      weak = case when marked then excluded.weak else v.weak end, updated_at = now();
    if ok and public.tutor_lesson_status(new.user_id, ln) = 'shown' then
      update public.tutor_levels set level = 'understands' where user_id = new.user_id and lesson = ln;
    end if;
  exception when others then raise warning 'tutor level not saved: %', sqlerrm;   -- the reply still reaches the learner
  end;
  return null;
end $$;
drop trigger if exists tutor_levels_update on public.tutor_messages;
create trigger tutor_levels_update after insert on public.tutor_messages for each row
  when (new.role = 'assistant' and new.check_result is not null) execute function public.tutor_levels_update();

-- one student's record for one course. Skills are the course's own groups of lessons (tutors.page.groups).
create or replace function public.tutor_record(p_uid uuid, p_tutor text) returns json
language sql stable security definer set search_path to '' as $$
  with l as (select n, pos, title, public.tutor_lesson_status(p_uid, n) status from public.tutor_lessons where tutor = p_tutor),
  g as (select x->>'title' title, (x->>'to')::int upto, coalesce(lag((x->>'to')::int) over (order by (x->>'to')::int), 0) after
        from public.tutors t, jsonb_array_elements(coalesce(t.page->'groups', '[]')) x where t.slug = p_tutor),
  skills as (select title, after, upto from g union all select (select subject from public.tutors where slug = p_tutor), 0, 9999 where not exists (select 1 from g)),
  s as (select sk.title, sk.upto, count(*) lessons, count(*) filter (where l.status in ('completed','shown')) completed, count(*) filter (where l.status = 'shown') shown
        from skills sk join l on l.pos > sk.after and l.pos <= sk.upto group by 1, 2),
  last as (select distinct on (a.lesson, a.exercise) a.* from public.tutor_attempts a join l on l.n = a.lesson where a.user_id = p_uid order by a.lesson, a.exercise, a.created_at desc)
  select json_build_object('course', (select subject from public.tutors where slug = p_tutor),
    'lessons', (select coalesce(json_agg(json_build_object('pos', pos, 'title', title, 'status', status) order by pos), '[]') from l),
    'skills', (select coalesce(json_agg(json_build_object('title', title, 'lessons', lessons, 'completed', completed, 'shown', shown) order by upto), '[]') from s),
    'strengths', (select coalesce(json_agg(title order by upto), '[]') from s where shown = lessons),
    'improve', (select coalesce(json_agg(json_build_object('lesson', l.pos, 'title', l.title, 'points', (select json_agg(c->'name') from jsonb_array_elements(last.criteria) c where not (c->>'met')::boolean)) order by l.pos), '[]')
        from last join l on l.n = last.lesson where not last.passed and not last.extra),
    'history', (select coalesce(json_agg(x order by x.at desc), '[]') from (select l.pos lesson, a.exercise, a.extra, a.passed,
        (select count(*) from jsonb_array_elements(a.criteria) c where (c->>'met')::boolean) met, jsonb_array_length(a.criteria) points, a.lesson_version, a.teacher_version, a.created_at at
        from public.tutor_attempts a join l on l.n = a.lesson where a.user_id = p_uid order by a.created_at desc limit 300) x))
$$;

create or replace function public.tutor_my_record(p_tutor text) returns json
language plpgsql stable security definer set search_path to '' as $$
declare uid uuid := (select auth.uid());
begin
  if uid is null then raise exception 'Sign in first' using errcode = '42501'; end if;
  if not exists (select 1 from public.tutors t where t.slug = p_tutor and (t.enabled or public.is_admin())) then raise exception 'Course not found'; end if;
  return public.tutor_record(uid, p_tutor);
end $$;

create or replace function public.staff_student_record(p_email text, p_tutor text, p_reason text) returns json
language plpgsql security definer set search_path to '' as $$
declare sid uuid; j json;
begin
  if not public.school_can('student_records') then raise exception 'Student Records staff only' using errcode = '42501'; end if;
  if char_length(btrim(coalesce(p_reason,''))) < 5 then raise exception 'Give a reason for opening this record'; end if;
  select id into sid from auth.users where lower(email) = lower(btrim(p_email));
  if sid is null or not exists (select 1 from public.tutors where slug = p_tutor) then raise exception 'Student or course not found'; end if;
  j := public.tutor_record(sid, p_tutor);
  perform public.audit('student_record', 'student', sid::text, p_tutor, p_reason, null);
  return j;
end $$;

-- 5. the learner's own work. Same door as the classroom: staff, or an open course with the rules accepted (and a parent's yes under 18).
create or replace function public.tutor_work_ok(p_uid uuid, p_lesson int) returns boolean
language plpgsql stable security definer set search_path to '' as $$
declare g json; t public.tutors; ps int;
begin
  if p_uid is null then return false; end if;
  select pos into ps from public.tutor_lessons where n = p_lesson;
  select tt.* into t from public.tutors tt join public.tutor_lessons l on l.tutor = tt.slug where l.n = p_lesson;
  if t.slug is null then return false; end if;
  g := public.tutor_gate(p_uid);
  if (g->>'staff')::boolean then return true; end if;
  return coalesce(t.enabled and (g->>'open')::boolean and (g->>'learner')::boolean and (g->>'accepted')::boolean and not (g->>'suspended')::boolean
    and not (g->>'access_paused')::boolean and (g->>'age')::int >= t.min_age and (not (g->>'minor')::boolean or (g->>'consented')::boolean)
    and (ps <= t.free_lessons or public.tutor_course_access(p_uid, t.slug)->>'version' is not null), false);
end $$;

create or replace function public.tutor_work_get(p_lesson int) returns json
language plpgsql stable security definer set search_path to '' as $$
declare uid uuid := (select auth.uid());
begin
  if not public.tutor_work_ok(uid, p_lesson) then raise exception 'This lesson is not open to you' using errcode = '42501'; end if;
  return json_build_object(
    'work', (select json_build_object('step', step, 'drafts', drafts, 'note', note) from public.tutor_work where user_id = uid and lesson = p_lesson),
    'level', (select json_build_object('level', level, 'weak', weak, 'status', public.tutor_lesson_status(uid, p_lesson)) from public.tutor_levels where user_id = uid and lesson = p_lesson));
end $$;

-- only the parts that are sent change; an empty draft removes it
create or replace function public.tutor_work_save(p_lesson int, p jsonb) returns void
language plpgsql security definer set search_path to '' as $$
declare uid uuid := (select auth.uid()); d jsonb := coalesce(p->'drafts', '{}'); st int; nt text := left(p->>'note', 2000);
begin
  if not public.tutor_work_ok(uid, p_lesson) then raise exception 'This lesson is not open to you' using errcode = '42501'; end if;
  if jsonb_typeof(d) <> 'object' or (select count(*) from jsonb_object_keys(d)) > 12 then raise exception 'Too much to save'; end if;
  if exists (select 1 from jsonb_each(d) e where e.key !~ '^[A-Za-z0-9-]{1,12}$' or jsonb_typeof(e.value) <> 'string' or char_length(e.value #>> '{}') > 2000) then raise exception 'That answer cannot be saved'; end if;
  st := case when p->>'step' ~ '^[0-4]$' then (p->>'step')::int end;
  insert into public.tutor_work as w (user_id, lesson) values (uid, p_lesson) on conflict do nothing;
  update public.tutor_work w set step = coalesce(st, w.step), note = coalesce(nt, w.note), updated_at = now(),
    drafts = (select coalesce(jsonb_object_agg(e.key, e.value), '{}') from (select * from jsonb_each(w.drafts || d) limit 24) e where e.value <> '""'::jsonb)
  where w.user_id = uid and w.lesson = p_lesson;
end $$;

-- 6. staff: approval record
create or replace function public.staff_lesson_reviews() returns json
language plpgsql stable security definer set search_path to '' as $$
begin
  if not (public.school_can('academic_affairs') or public.school_can('quality')) then raise exception 'Academic Affairs and Quality staff only' using errcode = '42501'; end if;
  return (select coalesce(json_agg(json_build_object('n', l.n, 'pos', l.pos, 'tutor', l.tutor, 'course', t.subject, 'teacher', t.name, 'title', l.title, 'version', public.tutor_lesson_version(l.n),
      'reviews', (select coalesce(json_agg(json_build_object('version', r.version, 'reviewer', r.reviewer, 'qualification', r.qualification, 'decision', r.decision,
         'checks', r.checks, 'notes', r.notes, 'on', r.reviewed_on) order by r.created_at desc), '[]') from public.lesson_reviews r where r.lesson = l.n)) order by t.sort, t.slug, l.pos), '[]')
    from public.tutor_lessons l join public.tutors t on t.slug = l.tutor);
end $$;

create or replace function public.boss_lesson_review(p_lesson int, p_version text, p jsonb) returns void
language plpgsql security definer set search_path to '' as $$
declare need text[] := array['accurate','outcome','exercises','age','clear']; c jsonb := coalesce(p->'checks', '[]'); d date := (p->>'on')::date;
begin
  if not public.is_boss() then raise exception 'Only the admin boss can record a review' using errcode = '42501'; end if;
  if p_version is distinct from public.tutor_lesson_version(p_lesson) then raise exception 'This lesson has changed since the page was opened. Read it again first.'; end if;
  if char_length(btrim(coalesce(p->>'reviewer',''))) < 2 or char_length(btrim(coalesce(p->>'qualification',''))) < 2 then raise exception 'Enter the name and qualification of the person who reviewed this lesson'; end if;
  if d is null or d > current_date + 1 then raise exception 'Enter the date of the review'; end if;
  if p->>'decision' is null or p->>'decision' not in ('approved','changes') then raise exception 'Choose a decision'; end if;
  if jsonb_typeof(c) <> 'array' or exists (select 1 from jsonb_array_elements_text(c) x where x <> all(need)) then raise exception 'Unknown check'; end if;
  if p->>'decision' = 'approved' and not (c ?& need) then raise exception 'Every check must be ticked before a lesson is approved'; end if;
  if p->>'decision' = 'changes' and char_length(btrim(coalesce(p->>'notes',''))) < 5 then raise exception 'Write what needs to change'; end if;
  insert into public.lesson_reviews (lesson, version, reviewer, qualification, decision, checks, notes, reviewed_on, recorded_by)
  values (p_lesson, p_version, btrim(p->>'reviewer'), btrim(p->>'qualification'), p->>'decision', c, btrim(coalesce(p->>'notes','')), d, (select auth.uid()));
  perform public.audit('lesson_review', 'tutor_lesson', p_lesson::text, p->>'decision', null, jsonb_build_object('version', p_version, 'reviewer', btrim(p->>'reviewer')));
end $$;

-- 7. limits: the institution's monthly budget stays the top limit; students, staff and each AI teacher can have their own below it
alter table public.tutor_settings add column if not exists staff_daily_cap int not null default 300 check (staff_daily_cap between 0 and 1000),
  add column if not exists staff_monthly_cap int not null default 1500 check (staff_monthly_cap between 0 and 10000),
  add column if not exists student_budget_usd numeric check (student_budget_usd >= 0),
  add column if not exists staff_budget_usd numeric check (staff_budget_usd >= 0);
alter table public.tutors add column if not exists monthly_budget_usd numeric check (monthly_budget_usd >= 0);
update public.tutor_settings set daily_cap = 40, monthly_cap = 300 where id = 1 and daily_cap = 300 and monthly_cap = 1500;   -- 300 / 1,500 were for our own testing; students keep the earlier limits

create or replace function public.tutor_teacher_spent(p_slug text) returns numeric
language sql stable security definer set search_path to '' as $$
  select coalesce(sum(cost_usd), 0) from public.tutor_messages where tutor = p_slug and created_at >= date_trunc('month', now())
$$;

create or replace function public.staff_school_office() returns json
language plpgsql stable security definer set search_path to '' as $$
begin
  if not public.is_admin() then raise exception 'Staff only' using errcode = '42501'; end if;
  return json_build_object(
    'mine', (select coalesce(json_agg(d), '[]') from unnest(array['academic_affairs','ai_faculty','student_records','quality','admissions','examinations']) d where public.school_can(d)),
    'staff', case when public.is_boss() then (select coalesce(json_agg(json_build_object('email', u.email, 'role', a.role, 'departments', (select coalesce(json_agg(r.department), '[]') from public.school_roles r where r.user_id = a.user_id)) order by u.email), '[]')
        from public.admins a join auth.users u on u.id = a.user_id) end,
    'lessons', (select count(*) from public.tutor_lessons),
    'approved', (select count(*) from public.tutor_lessons l where (select r.decision = 'approved' and r.version = public.tutor_lesson_version(l.n) from public.lesson_reviews r where r.lesson = l.n order by r.created_at desc limit 1)),
    'open_reports', (select count(*) from public.tutor_reports where status = 'open'),
    'students', (select count(distinct a.user_id) from public.tutor_attempts a where not exists (select 1 from public.admins x where x.user_id = a.user_id)),
    'enrolled', (select count(*) from public.tutor_enrolments), 'certificates', (select count(*) from public.tutor_certificates),
    'spent', (select json_build_object('staff', coalesce(sum(cost_usd) filter (where is_staff), 0), 'students', coalesce(sum(cost_usd) filter (where not is_staff), 0)) from public.tutor_messages where created_at >= date_trunc('month', now())),
    'teachers', (select json_agg(json_build_object('slug', t.slug, 'name', t.name, 'subject', t.subject, 'budget', t.monthly_budget_usd, 'spent', public.tutor_teacher_spent(t.slug)) order by t.sort) from public.tutors t));
end $$;

create or replace function public.boss_school_role(p_email text, p_department text, p_add boolean) returns void
language plpgsql security definer set search_path to '' as $$
declare sid uuid;
begin
  if not public.is_boss() then raise exception 'Only the admin boss can change roles' using errcode = '42501'; end if;
  select a.user_id into sid from public.admins a join auth.users u on u.id = a.user_id where lower(u.email) = lower(btrim(p_email));
  if sid is null then raise exception 'That person is not staff yet. Add them on the Staff page first.'; end if;
  if p_add then insert into public.school_roles (user_id, department, added_by) values (sid, p_department, (select auth.uid())) on conflict do nothing;
  else delete from public.school_roles where user_id = sid and department = p_department; end if;
  perform public.audit('school_role', 'staff', sid::text, p_department, null, jsonb_build_object('add', p_add));
end $$;

create or replace function public.boss_tutor_budget(p_slug text, p_amount numeric) returns void
language plpgsql security definer set search_path to '' as $$
begin
  if not public.is_boss() then raise exception 'Only the admin boss can change limits' using errcode = '42501'; end if;
  update public.tutors set monthly_budget_usd = p_amount where slug = p_slug;
  if not found then raise exception 'AI teacher not found'; end if;
  perform public.audit('tutor_budget', 'tutor', p_slug, p_slug, null, jsonb_build_object('monthly_budget_usd', p_amount));
end $$;

-- who may call what
do $$ declare f text; begin
  foreach f in array array['tutor_lesson_version(int)','tutor_teacher_version(text,jsonb,text)','school_can(text)','tutor_reports_context()','tutor_lesson_status(uuid,int)','tutor_levels_update()',
    'tutor_record(uuid,text)','tutor_work_ok(uuid,int)','tutor_teacher_spent(text)','tutor_my_record(text)','staff_student_record(text,text,text)','tutor_work_get(int)','tutor_work_save(int,jsonb)',
    'staff_lesson_reviews()','boss_lesson_review(int,text,jsonb)','staff_school_office()','boss_school_role(text,text,boolean)','boss_tutor_budget(text,numeric)'] loop
    execute 'revoke all on function public.' || f || ' from public, anon, authenticated'; end loop;
  foreach f in array array['tutor_my_record(text)','staff_student_record(text,text,text)','tutor_work_get(int)','tutor_work_save(int,jsonb)',
    'staff_lesson_reviews()','boss_lesson_review(int,text,jsonb)','staff_school_office()','boss_school_role(text,text,boolean)','boss_tutor_budget(text,numeric)'] loop
    execute 'grant execute on function public.' || f || ' to authenticated'; end loop;
end $$;

-- 8. existing functions gain one part each, changed in place so nothing else in them can move. Each text must be found, or the whole change is refused.
do $$
declare f text; g text; c record;
begin
  for c in select * from (values
    -- what the learner wrote is left out of the list; staff read it by opening the chat with a reason
    ('staff_tutor_overview()', 'r.context', 'r.answer_copy, r.status', 'r.answer_copy, r.context - ''asked'' as context, r.status'),
    ('staff_tutor_read(uuid,text)', 'check_result', '''body'', body,', '''body'', body, ''check'', check_result,'),
    ('tutor_cleanup()', 'tutor_work', '  delete from public.tutor_conversations c', E'  delete from public.tutor_work where updated_at < now() - interval ''12 months'';\n  delete from public.tutor_conversations c'),
    ('tutor_gate(uuid)', 'staff_budget_usd', 's.paused or spent >= s.monthly_budget_usd', 's.paused or spent >= s.monthly_budget_usd or coalesce((select sum(b.cost_usd) from public.tutor_messages b where b.is_staff = staff and b.created_at >= date_trunc(''month'', now())), 0) >= case when staff then s.staff_budget_usd else s.student_budget_usd end is true'),
    ('tutor_gate(uuid)', 'staff_daily_cap', '''daily_cap'', s.daily_cap, ''monthly_cap'', s.monthly_cap', '''daily_cap'', case when staff then s.staff_daily_cap else s.daily_cap end, ''monthly_cap'', case when staff then s.staff_monthly_cap else s.monthly_cap end'),
    ('tutor_begin(uuid,uuid,integer,text,boolean,text,text)', 'tutor_teacher_spent', '  acc := public.tutor_course_access(p_uid, t.slug);', E'  if t.monthly_budget_usd is not null and public.tutor_teacher_spent(t.slug) >= t.monthly_budget_usd then\n    return json_build_object(''blocked'', t.name || '' is taking a short break. Please try again later.'');\n  end if;\n  acc := public.tutor_course_access(p_uid, t.slug);'),
    ('boss_tutor_settings(jsonb)', 'staff_daily_cap', E'    updated_at = now()\n', E'    staff_daily_cap = coalesce(least(greatest((p->>''staff_daily_cap'')::int, 0), 1000), staff_daily_cap),\n    staff_monthly_cap = coalesce(least(greatest((p->>''staff_monthly_cap'')::int, 0), 10000), staff_monthly_cap),\n    student_budget_usd = case when p ? ''student_budget_usd'' then nullif(p->>''student_budget_usd'', '''')::numeric else student_budget_usd end,\n    staff_budget_usd = case when p ? ''staff_budget_usd'' then nullif(p->>''staff_budget_usd'', '''')::numeric else staff_budget_usd end,\n    updated_at = now()\n')
  ) v(fn, mark, old, new) loop
    f := pg_get_functiondef(('public.' || c.fn)::regprocedure);
    if position(c.mark in f) = 0 then
      if array_length(string_to_array(f, c.old), 1) <> 2 then raise exception 'text not found once in %', c.fn; end if;
      execute replace(f, c.old, c.new);
    end if;
  end loop;
end $$;
