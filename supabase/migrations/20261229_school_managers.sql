-- Several managers for one school (hidden marketplace, 14 Dec 2026).
-- The school account stays the owner. A manager is another account that may open the school office (timetable, teachers, students) and edit the school page.
-- Only the owner approves or removes teachers, checks qualifications, reads messages, hides reviews, and invites or removes managers.
-- A manager joins with a code the owner passes on. No email address is looked up, so nobody can test which addresses have an account.
-- Undo: supabase/rollback/20261229_school_managers.sql

create table public.school_managers (
  school_id uuid not null references public.schools(id) on delete cascade,
  user_id uuid not null unique references auth.users(id) on delete cascade,
  added_at timestamptz not null default now(),
  primary key (school_id, user_id));
create table public.school_invites (
  code_hash text primary key,
  school_id uuid not null references public.schools(id) on delete cascade,
  created_at timestamptz not null default now(),
  expires_at timestamptz not null default now() + interval '7 days');
create index school_invites_school on public.school_invites (school_id);
alter table public.school_managers enable row level security; alter table public.school_invites enable row level security;
revoke all on public.school_managers, public.school_invites from public, anon, authenticated;

-- the school the signed-in account acts for: its own, or the one it manages
create function public.acting_school() returns uuid language sql stable security definer set search_path to '' as $$
  select coalesce((select s.id from public.schools s where s.id = (select auth.uid())), (select m.school_id from public.school_managers m where m.user_id = (select auth.uid()))) $$;

create or replace function public.market_state() returns json language sql stable security definer set search_path to '' as $$
  select json_build_object('on', public.market_on((select auth.uid())) or public.market_on(public.acting_school()), 'open', (select open from public.market_settings where id = 1), 'boss', public.is_boss(), 'school', (select json_build_object('id', s.id, 'name', s.name, 'owner', s.id = (select auth.uid())) from public.schools s where s.id = public.acting_school())) $$;
create or replace function public.school_page_save(p jsonb) returns void language plpgsql security definer set search_path to '' as $$
declare me uuid := public.acting_school(); cs jsonb := '[]'; rs jsonb := '{}'; x jsonb; k text; t text;
begin
  if me is null or not public.market_on(me) or not exists (select 1 from public.schools where id = me and status <> 'suspended') then raise exception 'Only a school account can do this' using errcode = '42501'; end if;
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
create or replace function public.market_schools() returns json language sql stable security definer set search_path to '' as $$
  select case when public.market_on((select auth.uid())) or public.market_on(public.acting_school()) then (select coalesce(json_agg(json_build_object('id', p.school_id, 'line', p.line, 'color', p.color, 'courses', p.courses, 'rules', p.rules)), '[]')
    from public.school_pages p join public.schools s on s.id = p.school_id where s.status = 'approved' or s.id = public.acting_school()) else '[]' end $$;
create or replace function public.school_office() returns json language sql stable security definer set search_path to '' as $$
  with me as (select s.id from public.schools s where s.id = public.acting_school() and s.status <> 'suspended' and public.market_on(s.id)),
  b as (select b.*, c.teacher_id, c.title, c.duration_min from public.bookings b join public.classes c on c.id = b.class_id join public.teachers t on t.id = c.teacher_id join me on me.id = t.school_id)
  select case when exists (select 1 from me) then json_build_object('school', (select json_build_object('id', s.id, 'name', s.name, 'owner', s.id = (select auth.uid())) from public.schools s where s.id = public.acting_school()),
    'managers', (select coalesce(json_agg(json_build_object('id', m.user_id, 'name', coalesce((select full_name from public.teachers where id = m.user_id), (select full_name from public.learners where id = m.user_id), 'Manager'), 'since', m.added_at) order by m.added_at), '[]') from public.school_managers m join me on me.id = m.school_id),
    'invites', (select count(*) from public.school_invites i join me on me.id = i.school_id where i.expires_at > now()),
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

create function public.school_manager_invite() returns text language plpgsql security definer set search_path to '' as $$
declare me uuid := (select auth.uid()); code text;
begin
  if not public.market_on(me) or not exists (select 1 from public.schools where id = me and status <> 'suspended') then raise exception 'Only the school account itself can invite a manager' using errcode = '42501'; end if;
  delete from public.school_invites where expires_at < now();
  if (select count(*) from public.school_managers where school_id = me) + (select count(*) from public.school_invites where school_id = me) >= 10 then raise exception 'A school can have 10 managers and open invitations at most'; end if;
  code := upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 12));
  insert into public.school_invites (code_hash, school_id) values (encode(sha256(convert_to(code, 'UTF8')), 'hex'), me);
  return code;
end $$;
create function public.school_manager_join(p_code text) returns json language plpgsql security definer set search_path to '' as $$
declare me uuid := (select auth.uid()); i public.school_invites; nm text;
begin
  if me is null then raise exception 'Sign in first' using errcode = '42501'; end if;
  if exists (select 1 from public.schools where id = me) then raise exception 'A school account cannot manage another school'; end if;
  if exists (select 1 from public.school_managers where user_id = me) then raise exception 'You already manage a school. Leave it first.'; end if;
  -- the code is taken away in the same step, so two people cannot use one code at the same moment
  delete from public.school_invites where code_hash = encode(sha256(convert_to(upper(regexp_replace(coalesce(p_code, ''), '[^0-9A-Za-z]', '', 'g')), 'UTF8')), 'hex') and expires_at > now() returning * into i;
  if not found then raise exception 'This code is not valid, or it is older than 7 days'; end if;
  insert into public.school_managers (school_id, user_id) values (i.school_id, me);
  select name into nm from public.schools where id = i.school_id;
  return json_build_object('school', nm);
end $$;
-- the owner removes a manager; a manager can leave
create function public.school_manager_remove(p_user uuid) returns void language plpgsql security definer set search_path to '' as $$
declare me uuid := (select auth.uid());
begin
  delete from public.school_managers where user_id = p_user and (school_id = me or p_user = me);
  if not found then raise exception 'That person is not a manager of your school' using errcode = '42501'; end if;
end $$;
create function public.school_invites_cancel() returns void language sql security definer set search_path to '' as $$
  delete from public.school_invites where school_id = (select auth.uid()) $$;
do $$ declare f text; begin
  foreach f in array array['public.acting_school()', 'public.school_manager_invite()', 'public.school_manager_join(text)', 'public.school_manager_remove(uuid)', 'public.school_invites_cancel()'] loop
    execute format('revoke all on function %s from public, anon, authenticated', f); execute format('grant execute on function %s to authenticated, service_role', f); end loop;
end $$;
