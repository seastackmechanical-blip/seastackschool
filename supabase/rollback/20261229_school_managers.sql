-- Undo of 20261229_school_managers.sql: the school office is again for the school account only. Managers and open invitations are removed.
create or replace function public.market_state() returns json language sql stable security definer set search_path to '' as $$
  select json_build_object('on', public.market_on((select auth.uid())), 'open', (select open from public.market_settings where id = 1), 'boss', public.is_boss()) $$;
create or replace function public.school_page_save(p jsonb) returns void language plpgsql security definer set search_path to '' as $$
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
create or replace function public.market_schools() returns json language sql stable security definer set search_path to '' as $$
  select case when public.market_on((select auth.uid())) then (select coalesce(json_agg(json_build_object('id', p.school_id, 'line', p.line, 'color', p.color, 'courses', p.courses, 'rules', p.rules)), '[]')
    from public.school_pages p join public.schools s on s.id = p.school_id where s.status = 'approved' or s.id = (select auth.uid())) else '[]' end $$;
create or replace function public.school_office() returns json language sql stable security definer set search_path to '' as $$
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
drop function public.school_manager_invite(), public.school_manager_join(text), public.school_manager_remove(uuid), public.school_invites_cancel(), public.acting_school();
drop table public.school_invites, public.school_managers;
