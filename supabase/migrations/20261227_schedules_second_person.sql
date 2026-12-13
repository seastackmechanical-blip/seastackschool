-- 1. Teacher schedules: open hours for one-to-one classes, time off, notice and breaks. 2. Facts for a fair search (no price, payment or ownership).
-- 3. Taking away a confirmed pass or a certificate needs a second person. 4. Nothing about past results is shown while an examination is open.
-- Parts 1 and 2 work only for staff and the accounts in market_pilot. Undo: supabase/rollback/20261227_schedules_second_person.sql
create schema if not exists undo_20261227;
revoke all on schema undo_20261227 from public;
create table if not exists undo_20261227.functions as
  select p.proname, pg_get_functiondef(p.oid) d from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('_book', 'cancel_session', 'board_add', 'grade_set', 'staff_grade_correct', 'staff_exam_void', 'exam_state', 'my_learning_data');
alter table undo_20261227.functions enable row level security;

-- ---------- 1. schedules ----------
create table public.teacher_schedules (
  teacher_id uuid primary key references public.teachers(id) on delete cascade,
  hours jsonb not null default '[]' check (jsonb_typeof(hours) = 'array'),       -- [[day 0-6, from minute, to minute], ...] on the teacher's own clock
  notice_hours int not null default 0 check (notice_hours between 0 and 168),
  break_min int not null default 0 check (break_min in (0, 5, 10, 15, 30)),
  updated_at timestamptz not null default now()
);
create table public.teacher_time_off (
  id uuid primary key default gen_random_uuid(),
  teacher_id uuid not null references public.teachers(id) on delete cascade,
  first_day date not null, last_day date not null, check (last_day >= first_day and last_day < first_day + 366), unique (teacher_id, first_day, last_day)
);
alter table public.classes add column open_hours boolean not null default false;
alter table public.teacher_schedules enable row level security; alter table public.teacher_time_off enable row level security;
revoke all on public.teacher_schedules, public.teacher_time_off from public, anon, authenticated; grant all on public.teacher_schedules, public.teacher_time_off to service_role;

-- is this one of the class's own times: its fixed weekly time, or a half-hour step inside the teacher's open hours
create function public.class_time_ok(p_class uuid, p_at timestamptz) returns boolean language sql stable security definer set search_path to '' as $$
  select exists (select 1 from public.classes c join public.teachers t on t.id = c.teacher_id cross join lateral (select p_at at time zone public.zone_at(t.timezone, p_at) loc) z
    where c.id = p_class and ((z.loc::time = c.start_time and extract(dow from z.loc)::int = any (c.days))
      or (c.open_hours and c.type = 'private' and public.market_on(c.teacher_id) and extract(second from z.loc) = 0 and exists (
        select 1 from public.teacher_schedules s, jsonb_array_elements(s.hours) h, lateral (select (extract(hour from z.loc) * 60 + extract(minute from z.loc))::int m) q
        where s.teacher_id = c.teacher_id and (h->>0)::int = extract(dow from z.loc)::int and q.m >= (h->>1)::int and q.m + c.duration_min <= (h->>2)::int and (q.m - (h->>1)::int) % 30 = 0)))) $$;
create function public.teacher_is_off(p_teacher uuid, p_from timestamptz, p_to timestamptz) returns boolean language sql stable security definer set search_path to '' as $$
  select exists (select 1 from public.teacher_time_off o join public.teachers t on t.id = o.teacher_id
    where o.teacher_id = p_teacher and p_from < public.day_start(o.last_day + 1, t.timezone) and p_to > public.day_start(o.first_day, t.timezone)) $$;
create function public.my_schedule() returns json language sql stable security definer set search_path to '' as $$
  select case when public.market_on((select auth.uid())) then json_build_object('hours', coalesce(s.hours, '[]'), 'notice', coalesce(s.notice_hours, 0), 'break', coalesce(s.break_min, 0), 'zone', t.timezone, 'classes', (select json_agg(json_build_object('id', c.id, 'title', c.title, 'mins', c.duration_min, 'on', c.open_hours) order by c.title) from public.classes c where c.teacher_id = t.id and c.type = 'private'),
    'off', (select coalesce(json_agg(json_build_object('id', o.id, 'from', o.first_day, 'to', o.last_day, 'booked', (select count(*) from public.bookings b join public.classes c on c.id = b.class_id where c.teacher_id = t.id and b.status = 'booked' and b.starts_at > now()
        and b.starts_at < public.day_start(o.last_day + 1, t.timezone) and b.starts_at + make_interval(mins => c.duration_min) > public.day_start(o.first_day, t.timezone))) order by o.first_day), '[]') from public.teacher_time_off o where o.teacher_id = t.id and o.last_day >= (now() at time zone public.zone_at(t.timezone, now()))::date)) end
  from public.teachers t left join public.teacher_schedules s on s.teacher_id = t.id where t.id = (select auth.uid()) $$;
create function public.schedule_save(p_hours jsonb, p_notice int, p_break int, p_classes uuid[]) returns void language plpgsql security definer set search_path to '' as $$
declare me uuid := (select auth.uid()); clean jsonb;
begin
  if not public.market_on(me) or not exists (select 1 from public.teachers where id = me and status <> 'suspended') then raise exception 'Only a teacher can do this' using errcode = '42501'; end if;
  if jsonb_typeof(p_hours) is distinct from 'array' or jsonb_array_length(p_hours) > 42 or exists (select 1 from jsonb_array_elements(p_hours) h where jsonb_typeof(h) <> 'array' or jsonb_array_length(h) <> 3 or h::text !~ '^\[\d{1,4}, \d{1,4}, \d{1,4}\]$') then raise exception 'These hours cannot be saved'; end if;
  if exists (select 1 from jsonb_array_elements(p_hours) h where (h->>0)::int > 6 or (h->>2)::int > 1440 or (h->>1)::int % 15 <> 0 or (h->>2)::int % 15 <> 0) then raise exception 'These hours cannot be saved'; end if;
  if exists (select 1 from jsonb_array_elements(p_hours) h where (h->>1)::int >= (h->>2)::int) then raise exception 'The end time has to be after the start time'; end if;
  if exists (select 1 from jsonb_array_elements(p_hours) with ordinality a(h, i), jsonb_array_elements(p_hours) with ordinality b(h, i) where a.i < b.i and a.h->0 = b.h->0 and (a.h->>1)::int < (b.h->>2)::int and (b.h->>1)::int < (a.h->>2)::int) then raise exception 'Two times on the same day overlap'; end if;
  select coalesce(jsonb_agg(h order by (h->>0)::int, (h->>1)::int), '[]') into clean from jsonb_array_elements(p_hours) h;
  insert into public.teacher_schedules (teacher_id, hours, notice_hours, break_min) values (me, clean, coalesce(p_notice, 0), coalesce(p_break, 0))
    on conflict (teacher_id) do update set hours = excluded.hours, notice_hours = excluded.notice_hours, break_min = excluded.break_min, updated_at = now();
  update public.classes set open_hours = (id = any (coalesce(p_classes, '{}'))) where teacher_id = me and type = 'private' and open_hours is distinct from (id = any (coalesce(p_classes, '{}')));
end $$;
create function public.time_off_add(p_from date, p_to date) returns void language plpgsql security definer set search_path to '' as $$
declare me uuid := (select auth.uid());
begin
  if not public.market_on(me) or not exists (select 1 from public.teachers where id = me) then raise exception 'Only a teacher can do this' using errcode = '42501'; end if;
  if p_from is null or p_to is null or p_to < p_from then raise exception 'The last day has to be the first day or later'; end if;
  if p_to < current_date - 1 or p_to >= p_from + 366 or p_from > current_date + 730 then raise exception 'Choose days in the next two years, up to one year at a time'; end if;
  if (select count(*) from public.teacher_time_off where teacher_id = me) >= 100 then raise exception 'Remove some old days off first'; end if;
  insert into public.teacher_time_off (teacher_id, first_day, last_day) values (me, p_from, p_to) on conflict do nothing;
end $$;
create function public.time_off_remove(p_id uuid) returns void language sql security definer set search_path to '' as $$ delete from public.teacher_time_off where id = p_id and teacher_id = (select auth.uid()) $$;

-- ---------- 2. facts for the search ----------
-- For each teacher in these tools: open hours, days off, busy times (no names), lessons given and lessons the teacher cancelled in the last 180 days.
create function public.market_teachers() returns json language sql stable security definer set search_path to '' as $$
  select case when public.market_on((select auth.uid())) then (select coalesce(json_agg(json_build_object('id', t.id, 'hours', coalesce(s.hours, '[]'), 'notice', coalesce(s.notice_hours, 0), 'break', coalesce(s.break_min, 0),
      'off', (select coalesce(json_agg(json_build_array(o.first_day, o.last_day)), '[]') from public.teacher_time_off o where o.teacher_id = t.id and o.last_day >= current_date - 1),
      'busy', (select coalesce(json_agg(distinct jsonb_build_array(b.class_id, (extract(epoch from b.starts_at) * 1000)::bigint, c.duration_min)), '[]') from public.bookings b join public.classes c on c.id = b.class_id where c.teacher_id = t.id and b.status = 'booked' and b.starts_at between now() - interval '3 hours' and now() + interval '16 days'),
      'given', r.given, 'dropped', r.dropped)), '[]')
    from public.teachers t left join public.teacher_schedules s on s.teacher_id = t.id
    cross join lateral (select count(distinct (b.class_id, b.starts_at)) filter (where b.status = 'booked') given, count(distinct (b.class_id, b.starts_at)) filter (where b.status = 'cancelled' and b.cancelled_by = t.id) dropped
      from public.bookings b join public.classes c on c.id = b.class_id where c.teacher_id = t.id and b.starts_at between now() - interval '180 days' and now()) r
    where t.status = 'approved' and public.market_on(t.id)) else '[]' end $$;

-- ---------- 3. a second person ----------
create table public.pass_removals (          -- somebody asks, somebody else decides; nothing changes for the student until then
  id uuid primary key default gen_random_uuid(),
  kind text not null check (kind in ('exam', 'exercise', 'paper')), target uuid not null, user_id uuid not null references auth.users(id) on delete cascade,
  tutor text not null, met jsonb, marks_before jsonb, reason text not null, asked_by uuid not null, asked_at timestamptz not null default now(),
  status text not null default 'open' check (status in ('open', 'approved', 'refused', 'withdrawn')), decided_by uuid, decided_at timestamptz, note text,
  check (decided_by is null or status = 'withdrawn' or decided_by <> asked_by)
);
create unique index pass_removals_one on public.pass_removals (kind, target) where status = 'open'; create index on public.pass_removals (user_id);
alter table public.pass_removals enable row level security; revoke all on public.pass_removals from public, anon, authenticated; grant all on public.pass_removals to service_role;
create function public.exam_running(p_uid uuid) returns boolean language sql stable security definer set search_path to '' as $$
  select exists (select 1 from public.exam_sittings z where z.user_id = p_uid and z.kind = 'exam' and z.status = 'open' and z.deadline > clock_timestamp()) $$;

CREATE OR REPLACE FUNCTION public._book(p_uid uuid, p_class_id uuid, p_starts_at timestamp with time zone, p_child_id uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare l public.learners; c public.classes; k public.children; tz text; tstatus text; nm text; taken int; bid uuid; loc timestamp; a int; gap int; notice int;
begin
  select * into l from public.learners where id = p_uid; if not found then raise exception 'Only student and parent accounts can book lessons'; end if;
  if l.status <> 'active' then raise exception 'This account is suspended'; end if;
  select * into c from public.classes where id = p_class_id for update; if not found then raise exception 'Class not found'; end if;
  if c.review_status <> 'approved' then raise exception 'This class is not available'; end if;
  select t.timezone, t.status into tz, tstatus from public.teachers t where t.id = c.teacher_id;
  if tstatus is distinct from 'approved' then raise exception 'This class is not available'; end if;
  if l.role = 'parent' then
    if p_child_id is null then raise exception 'Choose which child this lesson is for'; end if;
    select * into k from public.children where id = p_child_id and parent_id = p_uid; if not found then raise exception 'Child not found'; end if;
    a := coalesce(public.age_from_year(k.birth_year), k.age);
    if a < c.age_min or a > c.age_max then raise exception 'This class is for ages % to %', c.age_min, c.age_max; end if;
    nm := k.first_name;
  else
    if p_child_id is not null then raise exception 'Student accounts book for themselves'; end if;
    if c.age_max < 13 then raise exception 'This class is for children under 13, so a parent books it'; end if;
    if l.birth_year is null and l.birth_date is null then raise exception 'Add your date of birth under Account before booking'; end if;
    a := public.learner_age(l.birth_date, l.birth_year);
    if a < c.age_min or a > c.age_max then raise exception 'This class is for ages % to %', c.age_min, c.age_max; end if;
    nm := coalesce(nullif(btrim(l.full_name), ''), 'Student');
  end if;
  if p_starts_at <= now() or p_starts_at > now() + interval '15 days' then raise exception 'Choose a lesson time in the next two weeks'; end if;
  loc := p_starts_at at time zone tz;
  if not public.class_time_ok(c.id, p_starts_at) then raise exception 'That is not one of this class''s lesson times'; end if;
  if exists (select 1 from public.class_cancellations x where x.class_id = c.id and x.starts_at = p_starts_at) then raise exception 'The teacher has cancelled this lesson date'; end if;
  if exists (select 1 from public.bookings b where b.class_id = c.id and b.starts_at = p_starts_at and b.learner_id = p_uid and b.child_id is not distinct from p_child_id and b.status = 'booked') then raise exception 'This lesson is already booked for %', nm; end if;
  -- one teacher cannot be in two lessons at once; the lock makes two families booking at the same second wait for each other
  if public.market_on(c.teacher_id) then
    perform pg_advisory_xact_lock(hashtextextended('teacher:' || c.teacher_id, 0));
    select coalesce(max(s.break_min), 0), coalesce(max(s.notice_hours), 0) into gap, notice from public.teacher_schedules s where s.teacher_id = c.teacher_id;
    if p_starts_at < now() + make_interval(hours => notice) then raise exception 'This teacher needs at least % hours of notice', notice; end if;
    if public.teacher_is_off(c.teacher_id, p_starts_at, p_starts_at + make_interval(mins => c.duration_min)) then raise exception 'The teacher is away on this day. Please choose another time.'; end if;
    if exists (select 1 from public.bookings b join public.classes o on o.id = b.class_id where o.teacher_id = c.teacher_id and (o.id <> c.id or b.starts_at <> p_starts_at) and b.status = 'booked'
        and b.starts_at < p_starts_at + make_interval(mins => c.duration_min + gap) and b.starts_at + make_interval(mins => o.duration_min + gap) > p_starts_at) then
      raise exception 'The teacher already has another lesson at this time. Please choose another time.';
    end if;
  end if;
  select count(*) into taken from public.bookings b where b.class_id = c.id and b.starts_at = p_starts_at and b.status = 'booked';
  if taken >= c.capacity then raise exception 'That lesson is full'; end if;
  insert into public.bookings (class_id, learner_id, child_id, attendee_name, starts_at) values (c.id, p_uid, p_child_id, nm, p_starts_at) returning id into bid;
  return bid;
end $function$;

CREATE OR REPLACE FUNCTION public.cancel_session(p_class_id uuid, p_starts_at timestamp with time zone)
 RETURNS uuid[]
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare uid uuid := (select auth.uid()); c public.classes; tz text; loc timestamp; ids uuid[];
begin
  if uid is null then raise exception 'Sign in first' using errcode = '42501'; end if;
  select * into c from public.classes where id = p_class_id for update;
  if not found then raise exception 'Class not found'; end if;
  if c.teacher_id <> uid and not public.is_admin() then raise exception 'Only the teacher of this class can cancel a lesson date' using errcode = '42501'; end if;
  if p_starts_at <= now() then raise exception 'That lesson has already started'; end if;
  select t.timezone into tz from public.teachers t where t.id = c.teacher_id;
  loc := p_starts_at at time zone tz;
  if not public.class_time_ok(c.id, p_starts_at) and not exists (select 1 from public.bookings b where b.class_id = c.id and b.starts_at = p_starts_at and b.status = 'booked') then
    raise exception 'That is not one of this class''s lesson times';
  end if;
  insert into public.class_cancellations (class_id, starts_at, created_by) values (c.id, p_starts_at, uid) on conflict do nothing;
  with u as (
    update public.bookings set status = 'cancelled', cancelled_at = now(), cancelled_by = uid
     where class_id = c.id and starts_at = p_starts_at and status = 'booked' returning id)
  select array_agg(id) into ids from u;
  return coalesce(ids, '{}');
end;
$function$;

CREATE OR REPLACE FUNCTION public.board_add(p_class uuid, p_starts timestamp with time zone, p_item jsonb)
 RETURNS bigint
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare r text := public.board_role(p_class, p_starts); k text := p_item->>'k'; n bigint; c public.classes; tz text; loc timestamp; me uuid := (select auth.uid());
begin
  if r is null or r = 'school' then raise exception 'You can only watch this board' using errcode = '42501'; end if;
  if k is null or k not in ('line', 'text', 'undo', 'clear') or pg_column_size(p_item) > 12000 then raise exception 'That cannot be drawn'; end if;
  if k = 'line' and (jsonb_typeof(p_item->'p') is distinct from 'array' or jsonb_array_length(p_item->'p') not between 2 and 800 or coalesce(p_item->>'c', '') !~ '^[a-z]{3,8}$'
      or exists (select 1 from jsonb_array_elements(p_item->'p') x where jsonb_typeof(x) <> 'number' or (x#>>'{}')::numeric not between 0 and 1600)) then raise exception 'That cannot be drawn'; end if;
  if k = 'text' then
    if char_length(btrim(coalesce(p_item->>'s', ''))) not between 1 and 300 or jsonb_typeof(p_item->'x') is distinct from 'number' or jsonb_typeof(p_item->'y') is distinct from 'number' or (p_item->>'x')::numeric not between 0 and 1600 or (p_item->>'y')::numeric not between 0 and 1600 or coalesce(p_item->>'c', '') !~ '^[a-z]{3,8}$' then raise exception 'That cannot be drawn'; end if;
    perform public.room_check(p_item->>'s');
  end if;
  if r = 'teacher' then
    select * into c from public.classes where id = p_class; select timezone into tz from public.teachers where id = c.teacher_id; loc := p_starts at time zone tz;
    if not exists (select 1 from public.lesson_boards where class_id = p_class and starts_at = p_starts) then
      if (not public.class_time_ok(p_class, p_starts) or p_starts > now() + interval '30 days') and not exists (select 1 from public.bookings where class_id = p_class and starts_at = p_starts) then raise exception 'That is not one of this class''s lesson times'; end if;
      insert into public.lesson_boards (class_id, starts_at) values (p_class, p_starts) on conflict do nothing;
    end if;
  else
    if k = 'clear' then raise exception 'Only the teacher can clear the board'; end if;
    if not exists (select 1 from public.lesson_boards where class_id = p_class and starts_at = p_starts and students_draw) then raise exception 'The teacher has not opened the board for drawing'; end if;
    if now() not between p_starts - interval '1 hour' and p_starts + interval '1 day' then raise exception 'The board can be used from one hour before the lesson until one day after it'; end if;
  end if;
  if r = 'student' and (select count(*) from public.board_items where class_id = p_class and starts_at = p_starts and user_id = me) >= 1500 then raise exception 'You have drawn a lot on this board. Ask your teacher to clear it.'; end if;
  if k <> 'clear' and (select count(*) from public.board_items where class_id = p_class and starts_at = p_starts) >= 6000 then raise exception 'This board is full. Clear it to go on.'; end if;
  if k = 'clear' then delete from public.board_items where class_id = p_class and starts_at = p_starts; end if;
  insert into public.board_items (class_id, starts_at, user_id, from_teacher, item) values (p_class, p_starts, me, r = 'teacher', case k when 'line' then jsonb_build_object('k', k, 'p', p_item->'p', 'c', p_item->'c', 'w', least(greatest(coalesce((p_item->>'w')::numeric, 4), 1), 40))
    when 'text' then jsonb_build_object('k', k, 's', btrim(p_item->>'s'), 'x', p_item->'x', 'y', p_item->'y', 'c', p_item->'c') else jsonb_build_object('k', k) end) returning id into n;
  return n;
end $function$;

drop function public.grade_set(text, uuid, jsonb, text);
CREATE OR REPLACE FUNCTION public.grade_set(p_kind text, p_target uuid, p_met jsonb, p_reason text, p_second boolean DEFAULT false)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
  eff := jsonb_strip_nulls(eff || jsonb_build_object('certificate', public.certificate_recheck(sid, slug, had)));
  if not p_second and ((takes_away and (p_kind = 'exam' or not ok)) or eff->>'certificate' = 'withdrawn') then raise exception 'This would take away a pass or a certificate, so a second person has to agree' using errcode = 'SP002'; end if;
  insert into public.grade_corrections (user_id, tutor, kind, target, before, after, reason, effect, corrected_by) values (sid, slug, p_kind, p_target, was_marks, now_marks, btrim(p_reason), eff, me);
  perform public.audit('grade_correction', p_kind, p_target::text, slug, p_reason, eff);
  return eff;
end $function$;

create function public.pass_removal_ask(p_kind text, p_target uuid, p_met jsonb, p_reason text) returns void language plpgsql security definer set search_path to '' as $$
declare u uuid; tt text; m jsonb;
begin
  if p_kind = 'exercise' then select a.user_id, l.tutor, a.criteria into u, tt, m from public.tutor_attempts a join public.tutor_lessons l on l.n = a.lesson where a.id = p_target;
  elsif p_kind = 'exam' then select z.user_id, z.tutor, a.marks into u, tt, m from public.exam_answers a join public.exam_sittings z on z.id = a.sitting where a.id = p_target;
  else select z.user_id, z.tutor into u, tt from public.exam_sittings z where z.id = p_target; end if;
  if exists (select 1 from public.pass_removals where kind = p_kind and target = p_target and status = 'open') then raise exception 'A second person has already been asked to look at this'; end if;
  insert into public.pass_removals (kind, target, user_id, tutor, met, marks_before, reason, asked_by) values (p_kind, p_target, u, tt, p_met, m, btrim(p_reason), (select auth.uid()));
  perform public.audit('pass_removal_asked', p_kind, p_target::text, tt, p_reason, null);
end $$;

-- sets a paper aside at once; called only by the two functions that have checked who is asking
create function public.exam_void_now(p_sitting uuid, p_reason text) returns void language plpgsql security definer set search_path to '' as $$
declare s public.exam_sittings; had boolean;
begin
  select * into s from public.exam_sittings where id = p_sitting and status <> 'void' for update;
  if s.id is null then raise exception 'Not found'; end if;
  had := (public.certificate_check(s.user_id, s.tutor)->>'ready')::boolean;
  update public.exam_sittings set status = 'void' where id = s.id;
  perform public.certificate_recheck(s.user_id, s.tutor, had);
  perform public.audit('exam_void', 'exam', p_sitting::text, s.tutor, p_reason, null);
end $$;

drop function public.staff_exam_void(uuid, text);
create FUNCTION public.staff_exam_void(p_sitting uuid, p_reason text)
 RETURNS json
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare s public.exam_sittings; 
begin
  if not public.school_can('examinations') then raise exception 'Examinations staff only' using errcode = '42501'; end if;
  if char_length(btrim(coalesce(p_reason, ''))) < 10 then raise exception 'Write the reason'; end if;
  select * into s from public.exam_sittings where id = p_sitting and status <> 'void' for update;
  if s.id is null then raise exception 'Not found'; end if;
  if s.user_id = (select auth.uid()) and not public.is_boss() then raise exception 'You cannot change your own paper' using errcode = '42501'; end if;
  if s.status = 'decided' and s.result->>'decision' = 'pass' then perform public.pass_removal_ask('paper', p_sitting, null, p_reason); return json_build_object('second_person', true); end if;
  perform public.exam_void_now(p_sitting, p_reason); return '{}'::json;
end $function$;

create or replace function public.staff_grade_correct(p_kind text, p_target uuid, p_met jsonb, p_reason text) returns json language plpgsql security definer set search_path to '' as $$
declare r jsonb;
begin
  begin r := public.grade_set(p_kind, p_target, p_met, p_reason);
  exception when sqlstate 'SP002' then perform public.pass_removal_ask(p_kind, p_target, p_met, p_reason); return json_build_object('second_person', true); end;
  return r::json;
end $$;
create function public.staff_pass_removals() returns json language plpgsql stable security definer set search_path to '' as $$
begin
  if not public.school_can('examinations') then raise exception 'Examinations staff only' using errcode = '42501'; end if;
  return (select coalesce(json_agg(json_build_object('id', r.id, 'kind', r.kind, 'course', t.subject, 'reason', r.reason, 'at', r.asked_at, 'mine', r.asked_by = (select auth.uid()), 'before', r.marks_before, 'met', r.met,
      'task', coalesce(q.task, (select x->>'task' from public.tutor_lessons l, jsonb_array_elements(l.exercises) x where l.n = ta.lesson and x->>'id' = ta.exercise)), 'answer', ea.answer, 'note', q.marker_note) order by r.asked_at), '[]')
    from public.pass_removals r join public.tutors t on t.slug = r.tutor left join public.exam_answers ea on r.kind = 'exam' and ea.id = r.target left join public.exam_questions q on q.id = ea.question left join public.tutor_attempts ta on r.kind = 'exercise' and ta.id = r.target where r.status = 'open');
end $$;
create function public.staff_pass_removal_decide(p_id uuid, p_ok boolean, p_note text) returns void language plpgsql security definer set search_path to '' as $$
declare me uuid := (select auth.uid()); r public.pass_removals; now_marks jsonb;
begin
  if not public.school_can('examinations') then raise exception 'Examinations staff only' using errcode = '42501'; end if;
  select * into r from public.pass_removals where id = p_id and status = 'open' for update;
  if r.id is null then raise exception 'This is already decided'; end if;
  if p_ok is null or char_length(btrim(coalesce(p_note, ''))) < 10 then raise exception 'Write what you checked'; end if;
  if r.asked_by = me then
    if p_ok then raise exception 'You asked for this, so a different person has to agree' using errcode = '42501'; end if;
    update public.pass_removals set status = 'withdrawn', decided_by = me, decided_at = now(), note = btrim(p_note) where id = r.id;
    perform public.audit('pass_removal_withdrawn', r.kind, r.target::text, r.tutor, p_note, null); return;
  end if;
  if r.user_id = me then raise exception 'You cannot decide about your own work' using errcode = '42501'; end if;
  if p_ok then
    if r.kind = 'paper' then perform public.exam_void_now(r.target, r.reason);
    else
      now_marks := case when r.kind = 'exam' then (select a.marks from public.exam_answers a where a.id = r.target) else (select a.criteria from public.tutor_attempts a where a.id = r.target) end;
      if now_marks is distinct from r.marks_before then raise exception 'The marks changed after this was asked. Refuse it, and start again.'; end if;
      perform public.grade_set(r.kind, r.target, r.met, r.reason, true);
    end if;
  end if;
  update public.pass_removals set status = case when p_ok then 'approved' else 'refused' end, decided_by = me, decided_at = now(), note = btrim(p_note) where id = r.id;
  perform public.audit(case when p_ok then 'pass_removal_agreed' else 'pass_removal_refused' end, r.kind, r.target::text, r.tutor, p_note, jsonb_build_object('asked_by', r.asked_by));
end $$;

do $$ declare f text; begin
  for f in select p.oid::regprocedure::text from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('class_time_ok','teacher_is_off','my_schedule','schedule_save','time_off_add','time_off_remove','market_teachers','exam_running','pass_removal_ask','grade_set','exam_void_now','staff_pass_removals','staff_pass_removal_decide','staff_grade_correct','staff_exam_void') loop
    execute format('revoke all on function %s from public, anon, authenticated', f);
    if f !~ '(class_time_ok|teacher_is_off|exam_running|pass_removal_ask|grade_set|exam_void_now)' then execute format('grant execute on function %s to authenticated', f); end if;
    execute format('grant execute on function %s to service_role', f); end loop;
end $$;

-- ---------- 4. while an examination is open ----------
CREATE OR REPLACE FUNCTION public.exam_state(p_tutor text)
 RETURNS json
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
        'decided_at', s.decided_at, 'result', case when s.status = 'decided' and not public.exam_running(uid) then s.result - 'concern' - 'odd' end) order by s.started_at desc), '[]') from public.exam_sittings s where s.user_id = uid and s.tutor = p_tutor and s.status <> 'void'));
end $function$;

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

