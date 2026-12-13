-- Tools for independent human teachers: a question before booking, trial lessons, a clash check, a shared teaching board,
-- homework, tests, notes and goals for each student. Closed for everyone except staff and the accounts the boss adds (market_pilot).
-- The teacher sets every rule here: pass mark, tries, trial price. Nothing comes from Seastack AI School.
-- Undo: supabase/rollback/20261225_human_teacher_classroom.sql

create schema if not exists undo_20261225;
revoke all on schema undo_20261225 from public;
create table if not exists undo_20261225.functions as
  select p.proname, pg_get_functiondef(p.oid) d from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('_book', 'send_message', 'my_message_contacts');

create table public.market_settings (id int primary key default 1 check (id = 1), open boolean not null default false);
insert into public.market_settings default values;
create table public.market_pilot (user_id uuid primary key references auth.users(id) on delete cascade, added_by uuid, created_at timestamptz not null default now());

create function public.market_on(p_uid uuid) returns boolean language sql stable security definer set search_path to '' as $$
  select p_uid is not null and ((select open from public.market_settings where id = 1)
    or exists (select 1 from public.admins a where a.user_id = p_uid) or exists (select 1 from public.market_pilot m where m.user_id = p_uid)) $$;
create function public.market_state() returns json language sql stable security definer set search_path to '' as $$
  select json_build_object('on', public.market_on((select auth.uid())), 'open', (select open from public.market_settings where id = 1), 'boss', public.is_boss()) $$;
create function public.boss_market_pilot(p_email text, p_on boolean) returns void language plpgsql security definer set search_path to '' as $$
declare u uuid;
begin
  if not public.is_boss() then raise exception 'Only the admin boss can do this' using errcode = '42501'; end if;
  select id into u from auth.users where lower(email) = lower(btrim(p_email)); if u is null then raise exception 'No account has that email address'; end if;
  if p_on then insert into public.market_pilot (user_id, added_by) values (u, (select auth.uid())) on conflict do nothing;
  else delete from public.market_pilot where user_id = u; end if;
  perform public.audit(case when p_on then 'market_pilot_add' else 'market_pilot_remove' end, 'user', u::text, 'New teaching tools', '');
end $$;

-- ---------- trial lessons: chosen by the teacher for a class, at that class's own times ----------
alter table public.classes add column trial_minutes int check (trial_minutes between 10 and 60), add column trial_price numeric(8,2) check (trial_price between 0 and 10000),
  add constraint classes_trial_whole check ((trial_minutes is null) = (trial_price is null));
alter table public.bookings add column trial boolean not null default false;

-- teachers may edit their own class row, so the trial fields are kept as they were unless teacher_trial_set is the one writing
create function public.trial_fields_guard() returns trigger language plpgsql set search_path to '' as $$
begin
  if coalesce(current_setting('app.trial', true), '') <> '1' then
    if tg_op = 'INSERT' then new.trial_minutes := null; new.trial_price := null; else new.trial_minutes := old.trial_minutes; new.trial_price := old.trial_price; end if;
  end if;
  if new.trial_minutes > new.duration_min or new.trial_price > new.price then new.trial_minutes := null; new.trial_price := null; end if;
  return new;
end $$;
create trigger classes_trial_fields before insert or update on public.classes for each row execute function public.trial_fields_guard();

create function public.teacher_trial_set(p_class uuid, p_minutes int, p_price numeric) returns void language plpgsql security definer set search_path to '' as $$
declare me uuid := (select auth.uid()); c public.classes;
begin
  select * into c from public.classes where id = p_class;
  if not found or not (c.teacher_id = me or (public.in_my_school(c.teacher_id) and public.my_school_is_open())) then raise exception 'This is not your class' using errcode = '42501'; end if;
  if not public.market_on(me) then raise exception 'Trial lessons are not open yet'; end if;
  if c.teacher_id = me and exists (select 1 from public.teachers t where t.id = me and t.school_id is not null) then raise exception 'Your school decides about trial lessons'; end if;
  if p_minutes is not null and p_minutes > c.duration_min then raise exception 'A trial cannot be longer than the class'; end if;
  if p_price is not null and p_price > c.price then raise exception 'A trial cannot cost more than the class'; end if;
  perform set_config('app.trial', '1', true);
  update public.classes set trial_minutes = p_minutes, trial_price = case when p_minutes is not null then coalesce(p_price, 0) end where id = p_class;
  perform set_config('app.trial', '', true);
end $$;

create or replace function public._book(p_uid uuid, p_class_id uuid, p_starts_at timestamptz, p_child_id uuid) returns uuid language plpgsql security definer set search_path to '' as $function$
declare l public.learners; c public.classes; k public.children; tz text; tstatus text; nm text; taken int; bid uuid; loc timestamp; a int;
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
  if loc::time <> c.start_time or not (extract(dow from loc)::int = any (c.days)) then raise exception 'That is not one of this class''s lesson times'; end if;
  if exists (select 1 from public.class_cancellations x where x.class_id = c.id and x.starts_at = p_starts_at) then raise exception 'The teacher has cancelled this lesson date'; end if;
  if exists (select 1 from public.bookings b where b.class_id = c.id and b.starts_at = p_starts_at and b.learner_id = p_uid and b.child_id is not distinct from p_child_id and b.status = 'booked') then raise exception 'This lesson is already booked for %', nm; end if;
  -- one teacher cannot be in two lessons at once; the lock makes two families booking at the same second wait for each other
  if public.market_on(c.teacher_id) then
    perform pg_advisory_xact_lock(hashtextextended('teacher:' || c.teacher_id, 0));
    if exists (select 1 from public.bookings b join public.classes o on o.id = b.class_id where o.teacher_id = c.teacher_id and o.id <> c.id and b.status = 'booked'
        and b.starts_at < p_starts_at + make_interval(mins => c.duration_min) and b.starts_at + make_interval(mins => o.duration_min) > p_starts_at) then
      raise exception 'The teacher already has another lesson at this time. Please choose another time.';
    end if;
  end if;
  select count(*) into taken from public.bookings b where b.class_id = c.id and b.starts_at = p_starts_at and b.status = 'booked';
  if taken >= c.capacity then raise exception 'That lesson is full'; end if;
  insert into public.bookings (class_id, learner_id, child_id, attendee_name, starts_at) values (c.id, p_uid, p_child_id, nm, p_starts_at) returning id into bid;
  return bid;
end $function$;

create function public.book_trial(p_class_id uuid, p_starts_at timestamptz, p_child_id uuid default null) returns uuid language plpgsql security definer set search_path to '' as $$
declare me uuid := (select auth.uid()); c public.classes; s public.payment_settings; bid uuid;
begin
  if me is null then raise exception 'Sign in to book a lesson' using errcode = '42501'; end if;
  select * into c from public.classes where id = p_class_id; if not found then raise exception 'Class not found'; end if;
  if not public.market_on(me) or not public.market_on(c.teacher_id) then raise exception 'Trial lessons are not open yet'; end if;
  if c.trial_minutes is null then raise exception 'This teacher does not offer a trial for this class'; end if;
  select * into s from public.payment_settings where id = 1;
  if s.paused then raise exception 'Booking is paused for a short time. Please try again later.'; end if;
  if s.enabled and c.trial_price > 0 then raise exception 'Paid trials cannot be booked yet'; end if;
  perform pg_advisory_xact_lock(hashtextextended('trial:' || me || c.teacher_id, 0));
  if exists (select 1 from public.bookings b join public.classes o on o.id = b.class_id where o.teacher_id = c.teacher_id and b.learner_id = me and b.child_id is not distinct from p_child_id and (b.status = 'booked' or (b.trial and b.cancelled_by = me and b.cancelled_at > b.starts_at - interval '24 hours')))
    then raise exception 'A trial is only for the first lesson with a teacher'; end if;
  bid := public._book(me, p_class_id, p_starts_at, p_child_id);
  update public.bookings set trial = true where id = bid;
  return bid;
end $$;

-- ---------- a question before booking: the same messages, with the family writing first ----------
create or replace function public.send_message(p_other uuid, p_body text) returns uuid language plpgsql security definer set search_path to '' as $function$
declare me uuid := (select auth.uid()); v_teacher uuid; v_learner uuid; v_from_teacher boolean; v_id uuid; v_body text := btrim(coalesce(p_body, ''));
begin
  if me is null then raise exception 'Sign in first' using errcode = '42501'; end if;
  if char_length(v_body) < 1 or char_length(v_body) > 2000 then raise exception 'Write a message of up to 2000 characters'; end if;
  if public.has_contact_details(v_body) then raise exception 'For everyone''s safety, phone numbers, email addresses and other apps can''t be shared in messages. Keep talking here; the lesson link goes in the lesson''s own link box.'; end if;
  if exists (select 1 from public.teachers t where t.id = me) then v_teacher := me; v_learner := p_other; v_from_teacher := true;
  elsif exists (select 1 from public.learners l where l.id = me) then v_teacher := p_other; v_learner := me; v_from_teacher := false;
  else raise exception 'Only teachers, students and parents can send messages'; end if;
  if not exists (select 1 from public.teachers t where t.id = v_teacher and t.status = 'approved') or not exists (select 1 from public.learners l where l.id = v_learner and l.status <> 'suspended') then raise exception 'This account cannot send or receive messages right now'; end if;
  if not exists (select 1 from public.bookings b join public.classes c on c.id = b.class_id where c.teacher_id = v_teacher and b.learner_id = v_learner) then
    if not (public.market_on(v_teacher) and public.market_on(v_learner)) then raise exception 'You can message each other once a lesson has been booked'; end if;
    if v_from_teacher then
      -- a teacher may answer, but may not write first to a family that never asked
      if not exists (select 1 from public.messages m where m.teacher_id = me and m.learner_id = v_learner and not m.from_teacher) then raise exception 'You can answer here once this family has written to you'; end if;
    else
      perform pg_advisory_xact_lock(hashtextextended('ask:' || me, 0));
      if (select count(*) from public.messages m where m.teacher_id = v_teacher and m.learner_id = me and not m.from_teacher
          and m.created_at > coalesce((select max(r.created_at) from public.messages r where r.teacher_id = v_teacher and r.learner_id = me and r.from_teacher), '-infinity')) >= 3 then raise exception 'You have sent three messages. Please wait for the teacher''s answer.'; end if;
      if not exists (select 1 from public.messages m where m.teacher_id = v_teacher and m.learner_id = me)
        and (select count(distinct m.teacher_id) from public.messages m where m.learner_id = me and not m.from_teacher and m.created_at > now() - interval '1 day') >= 5 then raise exception 'You have written to five teachers today. Please try again tomorrow.'; end if;
    end if;
  end if;
  if (select count(*) from public.messages m where m.created_at > now() - interval '1 hour' and ((v_from_teacher and m.from_teacher and m.teacher_id = me) or (not v_from_teacher and not m.from_teacher and m.learner_id = me))) >= 40 then raise exception 'You have sent a lot of messages. Try again in a little while.'; end if;
  insert into public.messages (teacher_id, learner_id, from_teacher, body) values (v_teacher, v_learner, v_from_teacher, v_body) returning id into v_id;
  return v_id;
end $function$;

create or replace function public.my_message_contacts() returns table(other_id uuid, other_name text, detail text, last_at timestamptz, last_body text, unread integer) language sql stable security definer set search_path to '' as $function$
  with me as (select (select auth.uid()) as id),
  pairs as (
    select z.teacher_id, z.learner_id, string_agg(distinct z.who, ', ') as attendees from (
      select c.teacher_id, b.learner_id, b.attendee_name who from public.bookings b join public.classes c on c.id = b.class_id, me where c.teacher_id = me.id or b.learner_id = me.id
      union all select m.teacher_id, m.learner_id, null from public.messages m, me where m.teacher_id = me.id or m.learner_id = me.id) z
    group by 1, 2
  )
  select case when p.teacher_id = me.id then p.learner_id else p.teacher_id end,
         case when p.teacher_id = me.id then l.full_name else t.full_name end,
         case when p.teacher_id = me.id then (case when p.attendees is null then 'Question before booking' when l.role = 'parent' then 'Parent of ' || p.attendees else 'Student' end) else 'Teacher' end,
         (select max(m.created_at) from public.messages m where m.teacher_id = p.teacher_id and m.learner_id = p.learner_id),
         (select m.body from public.messages m where m.teacher_id = p.teacher_id and m.learner_id = p.learner_id order by m.created_at desc limit 1),
         (select count(*) from public.messages m where m.teacher_id = p.teacher_id and m.learner_id = p.learner_id and m.read_at is null
            and m.from_teacher = (p.learner_id = me.id))::int
  from pairs p join public.teachers t on t.id = p.teacher_id join public.learners l on l.id = p.learner_id, me
  order by 4 desc nulls last, 2;
$function$;

-- ---------- one room for each teacher and student: goals, notes, homework and tests ----------
create table public.room_goals (id uuid primary key default gen_random_uuid(), teacher_id uuid not null references public.teachers(id) on delete cascade, learner_id uuid not null references public.learners(id) on delete cascade,
  child_id uuid references public.children(id) on delete cascade, name text not null check (char_length(btrim(name)) between 1 and 160), state smallint not null default 0 check (state between 0 and 2), created_at timestamptz not null default now(), updated_at timestamptz not null default now());
create table public.room_notes (id uuid primary key default gen_random_uuid(), teacher_id uuid not null references public.teachers(id) on delete cascade, learner_id uuid not null references public.learners(id) on delete cascade,
  child_id uuid references public.children(id) on delete cascade, body text not null check (char_length(btrim(body)) between 1 and 4000), shared boolean not null default false, created_at timestamptz not null default now());
create table public.room_work (id uuid primary key default gen_random_uuid(), teacher_id uuid not null references public.teachers(id) on delete cascade, learner_id uuid not null references public.learners(id) on delete cascade,
  child_id uuid references public.children(id) on delete cascade, kind text not null check (kind in ('homework', 'test')), title text not null check (char_length(btrim(title)) between 1 and 160), task text not null check (char_length(btrim(task)) between 1 and 6000),
  points text[] not null default '{}' check (cardinality(points) <= 20), pass_points int check (pass_points >= 0), tries int check (tries between 1 and 20), due date,
  status text not null default 'draft' check (status in ('draft', 'sent', 'handed_in', 'marked')), answer text not null default '' check (char_length(answer) <= 8000), marks boolean[], comment text not null default '' check (char_length(comment) <= 3000),
  try_no int not null default 1, created_at timestamptz not null default now(), sent_at timestamptz, handed_at timestamptz, marked_at timestamptz, check (pass_points is null or pass_points <= cardinality(points)));
create index on public.room_goals (teacher_id, learner_id); create index on public.room_goals (learner_id); create index on public.room_goals (child_id);
create index on public.room_notes (teacher_id, learner_id); create index on public.room_notes (learner_id); create index on public.room_notes (child_id);
create index on public.room_work (teacher_id, learner_id); create index on public.room_work (learner_id); create index on public.room_work (child_id);

-- 'teacher', 'family', 'school' or nothing. A room exists only after a lesson was booked.
create function public.room_role(p_teacher uuid, p_learner uuid, p_child uuid) returns text language sql stable security definer set search_path to '' as $$
  select case when not public.market_on((select auth.uid())) then null
    when not exists (select 1 from public.bookings b join public.classes c on c.id = b.class_id where c.teacher_id = p_teacher and b.learner_id = p_learner and b.child_id is not distinct from p_child) then null
    -- a suspended account loses the room; so does a teacher whose only bookings were cancelled, or whose family cannot see these tools
    when (select auth.uid()) = p_teacher then (select 'teacher' from public.teachers t where t.id = p_teacher and t.status = 'approved' and public.market_on(p_learner)
        and exists (select 1 from public.bookings b join public.classes c on c.id = b.class_id where c.teacher_id = p_teacher and b.learner_id = p_learner and b.child_id is not distinct from p_child and b.status = 'booked')) when (select auth.uid()) = p_learner then (select 'family' from public.learners l where l.id = p_learner and l.status <> 'suspended') when public.in_my_school(p_teacher) then 'school' end $$;
-- like has_contact_details, but a row of numbers in a maths answer ("2 4 6 8 10 12 14") is not taken for a phone number
create function public.room_check(p_text text) returns text language plpgsql immutable set search_path to '' as $$
begin
  if public.has_contact_details(regexp_replace(coalesce(p_text, ''), '[0-9]', 'x', 'g')) or p_text ~ '\+[0-9][0-9 ().-]{8,}[0-9]' or p_text ~ '(^|[^0-9])\(?[0-9]{3}\)?[ .-]?[0-9]{3}[ .-]?[0-9]{4}([^0-9]|$)' then raise exception 'For everyone''s safety, phone numbers, email addresses and other apps can''t be shared here.'; end if;
  return btrim(coalesce(p_text, ''));
end $$;

create function public.my_rooms() returns json language sql stable security definer set search_path to '' as $$
  with me as (select (select auth.uid()) id), r as (
    select c.teacher_id, b.learner_id, b.child_id, max(b.attendee_name) student, count(*) filter (where b.status = 'booked' and b.starts_at < now()) lessons,
      min(b.starts_at) filter (where b.status = 'booked' and b.starts_at + make_interval(mins => c.duration_min) > now()) next_at
    from public.bookings b join public.classes c on c.id = b.class_id, me where public.market_on(me.id) and (c.teacher_id = me.id or b.learner_id = me.id or public.in_my_school(c.teacher_id)) group by 1, 2, 3)
  select coalesce(json_agg(json_build_object('teacher', r.teacher_id, 'learner', r.learner_id, 'child', r.child_id, 'student', r.student, 'teacher_name', t.full_name, 'lessons', r.lessons, 'next_at', r.next_at,
      'next_class', (select b.class_id from public.bookings b join public.classes c on c.id = b.class_id where c.teacher_id = r.teacher_id and b.learner_id = r.learner_id and b.child_id is not distinct from r.child_id and b.starts_at = r.next_at and b.status = 'booked' limit 1),
      'role', public.room_role(r.teacher_id, r.learner_id, r.child_id),
      'to_mark', (select count(*) from public.room_work w where w.teacher_id = r.teacher_id and w.learner_id = r.learner_id and w.child_id is not distinct from r.child_id and w.status = 'handed_in'),
      'to_do', (select count(*) from public.room_work w where w.teacher_id = r.teacher_id and w.learner_id = r.learner_id and w.child_id is not distinct from r.child_id and w.status = 'sent')) order by r.next_at nulls last, r.student), '[]')
  from r join public.teachers t on t.id = r.teacher_id where public.room_role(r.teacher_id, r.learner_id, r.child_id) is not null $$;

create function public.room_get(p_teacher uuid, p_learner uuid, p_child uuid) returns json language plpgsql stable security definer set search_path to '' as $$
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
end $$;

create function public.room_goal(p_teacher uuid, p_learner uuid, p_child uuid, p_id uuid, p_name text, p_state int) returns void language plpgsql security definer set search_path to '' as $$
begin
  if public.room_role(p_teacher, p_learner, p_child) is distinct from 'teacher' then raise exception 'Only the teacher can change goals' using errcode = '42501'; end if;
  if p_id is null then
    if (select count(*) from public.room_goals where teacher_id = p_teacher and learner_id = p_learner and child_id is not distinct from p_child) >= 60 then raise exception 'That is the most goals one student can have'; end if;
    insert into public.room_goals (teacher_id, learner_id, child_id, name) values (p_teacher, p_learner, p_child, public.room_check(p_name));
  elsif p_state is null and p_name is null then delete from public.room_goals where id = p_id and teacher_id = p_teacher and learner_id = p_learner and child_id is not distinct from p_child;
  else update public.room_goals set name = case when p_name is null then name else public.room_check(p_name) end, state = coalesce(p_state, state), updated_at = now() where id = p_id and teacher_id = p_teacher and learner_id = p_learner and child_id is not distinct from p_child and (p_name is null or btrim(p_name) <> '');
  end if;
end $$;

create function public.room_note(p_teacher uuid, p_learner uuid, p_child uuid, p_body text, p_shared boolean) returns void language plpgsql security definer set search_path to '' as $$
begin
  if public.room_role(p_teacher, p_learner, p_child) is distinct from 'teacher' then raise exception 'Only the teacher can write notes' using errcode = '42501'; end if;
  insert into public.room_notes (teacher_id, learner_id, child_id, body, shared) values (p_teacher, p_learner, p_child, case when p_shared then public.room_check(p_body) else btrim(p_body) end, coalesce(p_shared, false));
  if p_shared then perform public.notify(p_learner, 'work', 'Your teacher wrote a lesson note', left(btrim(p_body), 160), '#/room/' || p_teacher || '/' || p_learner || coalesce('/' || p_child, '')); end if;
end $$;
create function public.room_note_delete(p_id uuid) returns void language plpgsql security definer set search_path to '' as $$
begin delete from public.room_notes where id = p_id and teacher_id = (select auth.uid()); if not found then raise exception 'Note not found'; end if; end $$;

create function public.room_work_save(p_teacher uuid, p_learner uuid, p_child uuid, p_id uuid, p jsonb, p_send boolean) returns uuid language plpgsql security definer set search_path to '' as $$
declare w uuid; pts text[] := coalesce((select array_agg(btrim(x)) from jsonb_array_elements_text(coalesce(p->'points', '[]')) x where btrim(x) <> ''), '{}');
begin
  if public.room_role(p_teacher, p_learner, p_child) is distinct from 'teacher' then raise exception 'Only the teacher can set work' using errcode = '42501'; end if;
  perform public.room_check(concat_ws(' ', p->>'title', p->>'task', array_to_string(pts, ' ')));
  if nullif(btrim(coalesce(p->>'title', '')), '') is null or nullif(btrim(coalesce(p->>'task', '')), '') is null then raise exception 'Give the work a title and say what to do'; end if;
  if p->>'kind' = 'test' and p_send and cardinality(pts) = 0 then raise exception 'A test needs at least one marking point'; end if;
  if (p->>'pass_points')::int > cardinality(pts) then raise exception 'The pass mark is higher than the number of points'; end if;
  if p_id is null then
    insert into public.room_work (teacher_id, learner_id, child_id, kind, title, task, points, pass_points, tries, due) values (p_teacher, p_learner, p_child, coalesce(p->>'kind', 'homework'), btrim(p->>'title'), btrim(p->>'task'), pts, (p->>'pass_points')::int, (p->>'tries')::int, (p->>'due')::date) returning id into w;
  else
    update public.room_work set kind = coalesce(p->>'kind', kind), title = btrim(p->>'title'), task = btrim(p->>'task'), points = pts, pass_points = (p->>'pass_points')::int, tries = (p->>'tries')::int, due = (p->>'due')::date
      where id = p_id and teacher_id = p_teacher and learner_id = p_learner and child_id is not distinct from p_child and status = 'draft' returning id into w;
    if w is null then raise exception 'This work was already sent, so it cannot change'; end if;
  end if;
  if p_send then
    update public.room_work set status = 'sent', sent_at = now() where id = w;
    perform public.notify(p_learner, 'work', case when p->>'kind' = 'test' then 'A test from your teacher' else 'Homework from your teacher' end, btrim(p->>'title'), '#/room/' || p_teacher || '/' || p_learner || coalesce('/' || p_child, ''), 'work:s:' || w);
  end if;
  return w;
end $$;
create function public.room_work_delete(p_id uuid) returns void language plpgsql security definer set search_path to '' as $$
begin delete from public.room_work where id = p_id and teacher_id = (select auth.uid()) and status in ('draft', 'sent'); if not found then raise exception 'Only work that is not handed in can be removed'; end if; end $$;

create function public.room_work_answer(p_id uuid, p_answer text, p_hand_in boolean) returns void language plpgsql security definer set search_path to '' as $$
declare w public.room_work;
begin
  select * into w from public.room_work where id = p_id for update;
  if not found or w.status = 'draft' or public.room_role(w.teacher_id, w.learner_id, w.child_id) is distinct from 'family' then raise exception 'This work is not open to you' using errcode = '42501'; end if;
  if w.status <> 'sent' then raise exception 'This work was already handed in'; end if;
  if p_hand_in then
    if char_length(btrim(coalesce(p_answer, ''))) < 1 then raise exception 'Write your answer first'; end if;
    perform public.room_check(p_answer);
  end if;
  update public.room_work set answer = left(coalesce(p_answer, ''), 8000), status = case when p_hand_in then 'handed_in' else status end, handed_at = case when p_hand_in then now() end where id = p_id;
  if p_hand_in then perform public.notify(w.teacher_id, 'work', 'Work handed in', w.title, '#/room/' || w.teacher_id || '/' || w.learner_id || coalesce('/' || w.child_id, ''), 'work:h:' || w.id || ':' || w.try_no); end if;
end $$;

-- the teacher decides every mark, and whether the student may try again
create function public.room_work_mark(p_id uuid, p_marks boolean[], p_comment text, p_again boolean) returns void language plpgsql security definer set search_path to '' as $$
declare w public.room_work;
begin
  select * into w from public.room_work where id = p_id for update;
  if not found or public.room_role(w.teacher_id, w.learner_id, w.child_id) is distinct from 'teacher' then raise exception 'Only the teacher can mark this' using errcode = '42501'; end if;
  if w.status not in ('handed_in', 'marked') then raise exception 'This work is not handed in yet'; end if;
  if cardinality(coalesce(p_marks, '{}')) <> cardinality(w.points) or array_position(p_marks, null) is not null then raise exception 'Mark every point'; end if;
  if p_again and w.tries is not null and w.try_no >= w.tries then raise exception 'The student has used every try you allowed'; end if;
  update public.room_work set marks = p_marks, comment = public.room_check(p_comment), marked_at = now(), status = case when p_again then 'sent' else 'marked' end, try_no = try_no + case when p_again then 1 else 0 end where id = p_id;
  perform public.notify(w.learner_id, 'work', case when p_again then 'Your teacher asks you to try again' else 'Your work is marked' end, w.title, '#/room/' || w.teacher_id || '/' || w.learner_id || coalesce('/' || w.child_id, ''));
end $$;

-- ---------- the teaching board: one for each lesson, controlled by the teacher ----------
create table public.lesson_boards (class_id uuid not null references public.classes(id) on delete cascade, starts_at timestamptz not null, students_draw boolean not null default false, created_at timestamptz not null default now(), primary key (class_id, starts_at));
create table public.board_items (id bigint generated always as identity primary key, class_id uuid not null, starts_at timestamptz not null, user_id uuid references auth.users(id) on delete set null, from_teacher boolean not null, item jsonb not null, at timestamptz not null default now(),
  foreign key (class_id, starts_at) references public.lesson_boards(class_id, starts_at) on delete cascade);
create index on public.board_items (class_id, starts_at, id); create index on public.board_items (user_id);

create function public.board_role(p_class uuid, p_starts timestamptz) returns text language sql stable security definer set search_path to '' as $$
  select case when not public.market_on((select auth.uid())) then null
    when exists (select 1 from public.classes c where c.id = p_class and c.teacher_id = (select auth.uid())) then (select 'teacher' from public.teachers t where t.id = (select auth.uid()) and t.status = 'approved')
    when exists (select 1 from public.bookings b join public.learners l on l.id = b.learner_id where b.class_id = p_class and b.starts_at = p_starts and b.learner_id = (select auth.uid()) and b.status = 'booked' and l.status <> 'suspended') then 'student'
    when exists (select 1 from public.classes c where c.id = p_class and public.in_my_school(c.teacher_id)) then 'school' end $$;
create function public.board_get(p_class uuid, p_starts timestamptz, p_after bigint default 0) returns json language plpgsql stable security definer set search_path to '' as $$
declare r text := public.board_role(p_class, p_starts);
begin
  if r is null then raise exception 'This board is not open to you' using errcode = '42501'; end if;
  return json_build_object('role', r, 'title', (select title from public.classes where id = p_class), 'draw', r = 'teacher' or (r = 'student' and coalesce((select students_draw from public.lesson_boards where class_id = p_class and starts_at = p_starts), false) and now() between p_starts - interval '1 hour' and p_starts + interval '1 day'),
    'students_draw', coalesce((select students_draw from public.lesson_boards where class_id = p_class and starts_at = p_starts), false),
    'items', (select coalesce(json_agg(json_build_object('id', id, 'mine', user_id = (select auth.uid()), 'a', left(md5(coalesce(user_id::text, '') || p_class), 8), 't', from_teacher, 'i', item) order by id), '[]') from (select * from public.board_items where class_id = p_class and starts_at = p_starts and id > coalesce(p_after, 0) order by id limit 6000) z));
end $$;
create function public.board_add(p_class uuid, p_starts timestamptz, p_item jsonb) returns bigint language plpgsql security definer set search_path to '' as $$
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
      if (loc::time <> c.start_time or not (extract(dow from loc)::int = any (c.days)) or p_starts > now() + interval '30 days') and not exists (select 1 from public.bookings where class_id = p_class and starts_at = p_starts) then raise exception 'That is not one of this class''s lesson times'; end if;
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
end $$;
create function public.board_open(p_class uuid, p_starts timestamptz, p_on boolean) returns void language plpgsql security definer set search_path to '' as $$
begin
  if public.board_role(p_class, p_starts) is distinct from 'teacher' then raise exception 'Only the teacher can do this' using errcode = '42501'; end if;
  if not exists (select 1 from public.lesson_boards where class_id = p_class and starts_at = p_starts) and not exists (select 1 from public.bookings where class_id = p_class and starts_at = p_starts and status = 'booked') then raise exception 'Nobody has booked this lesson yet'; end if;
  insert into public.lesson_boards (class_id, starts_at, students_draw) values (p_class, p_starts, p_on) on conflict (class_id, starts_at) do update set students_draw = excluded.students_draw;
end $$;

-- boards are kept 90 days after the lesson
create function public.market_cleanup() returns void language sql security definer set search_path to '' as $$ delete from public.lesson_boards where starts_at < now() - interval '90 days' $$;
select cron.schedule('seastackschool-market-cleanup', '27 3 * * *', 'select public.market_cleanup()');

-- nobody reads or writes these tables directly
do $$ declare t text; f text; begin
  foreach t in array array['market_settings', 'market_pilot', 'room_goals', 'room_notes', 'room_work', 'lesson_boards', 'board_items'] loop
    execute format('alter table public.%I enable row level security', t); execute format('revoke all on public.%I from public, anon, authenticated', t); execute format('grant all on public.%I to service_role', t); end loop;
  for f in select p.oid::regprocedure::text from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname ~ '^(market_|boss_market|trial_fields|teacher_trial|book_trial|room_|my_rooms|board_)' loop
    execute format('revoke all on function %s from public, anon, authenticated', f);
    if f !~ '(market_on|market_cleanup|trial_fields|room_role|room_check|board_role)' then execute format('grant execute on function %s to authenticated', f); end if;
    execute format('grant execute on function %s to service_role', f); end loop;
end $$;
