-- Full date of birth for STUDENTS (13+). Owner: "dob students only" (13 Dec 2026).
-- Children keep the year of birth (privacy promise unchanged). birth_year stays filled from the date for compatibility.
-- Visible only to the student and staff (existing learners policy); never to teachers, schools or AI teachers.

alter table public.learners add column birth_date date check (birth_date >= date '1900-01-01');

-- exact age from a date
create or replace function public.age_from_date(d date) returns int language sql stable set search_path to '' as $$
  select case when d is null then null else extract(year from age(current_date, d))::int end
$$;
-- a learner's best-known age: exact from the date, else from the year
create or replace function public.learner_age(p_date date, p_year int) returns int language sql stable set search_path to '' as $$
  select coalesce(public.age_from_date(p_date), public.age_from_year(p_year))
$$;

grant select (birth_date) on public.learners to authenticated;

-- lock: set once; a year-only student may add a date in the same year; only staff change it afterwards
create or replace function public.learners_lock_birth_year()
returns trigger language plpgsql security definer set search_path to '' as $$
begin
  if new.birth_date is not null then new.birth_year := extract(year from new.birth_date)::int; end if;
  if not public.is_admin() then
    if old.birth_date is not null and new.birth_date is distinct from old.birth_date then
      raise exception 'Your date of birth is already saved. Write to us from the Help page if it is wrong.';
    end if;
    if old.birth_year is not null and new.birth_year is distinct from old.birth_year then
      raise exception 'Your date of birth must be in the year already saved (%). Write to us from the Help page if that year is wrong.', old.birth_year;
    end if;
  end if;
  if new.birth_date is not null and new.birth_date > current_date then raise exception 'Enter a real date of birth'; end if;
  if new.role = 'student' and public.learner_age(new.birth_date, new.birth_year) < 13 then
    raise exception 'Student accounts are for ages 13 and over. A parent account books for younger children.';
  end if;
  return new;
end $$;

-- the student sets their own date (once)
create or replace function public.set_my_birth_date(p_date date)
returns json language plpgsql security definer set search_path to '' as $$
declare uid uuid := (select auth.uid()); l public.learners;
begin
  if uid is null then raise exception 'Sign in first' using errcode = '42501'; end if;
  select * into l from public.learners where id = uid;
  if l.id is null or l.role <> 'student' then raise exception 'Only student accounts add a date of birth here'; end if;
  if p_date is null then raise exception 'Enter your date of birth'; end if;
  update public.learners set birth_date = p_date where id = uid returning * into l;
  return json_build_object('birth_date', l.birth_date, 'birth_year', l.birth_year);
end $$;
revoke execute on function public.set_my_birth_date(date) from public, anon;
grant execute on function public.set_my_birth_date(date) to authenticated;

-- staff correct a date (audited)
create or replace function public.admin_set_birth_date(p_uid uuid, p_date date, p_reason text)
returns void language plpgsql security definer set search_path to '' as $$
begin
  if not public.is_admin() then raise exception 'Staff only' using errcode = '42501'; end if;
  if char_length(btrim(coalesce(p_reason,''))) < 5 then raise exception 'Give a reason'; end if;
  update public.learners set birth_date = p_date, birth_year = coalesce(extract(year from p_date)::int, birth_year) where id = p_uid and role = 'student';
  if not found then raise exception 'Student not found'; end if;
  perform public.audit('birth_date_change', 'learner', p_uid::text, 'Date of birth corrected', p_reason, null);
end $$;
revoke execute on function public.admin_set_birth_date(uuid,date,text) from public, anon;

-- sign-up: accept birth_date (preferred) or the old birth_year
create or replace function public.handle_new_user()
returns trigger language plpgsql security definer set search_path to '' as $function$
declare kind text := coalesce(new.raw_user_meta_data ->> 'account_type', ''); nm text := left(coalesce(new.raw_user_meta_data ->> 'full_name', ''), 120); ref_code text := upper(left(coalesce(new.raw_user_meta_data ->> 'ref', ''), 16)); sch_code text := upper(left(coalesce(new.raw_user_meta_data ->> 'school_code', ''), 12)); ref_id uuid; sch_id uuid; base text; candidate text; tries int := 0; byr int; bdt date;
begin
  if ref_code <> '' then select a.id into ref_id from public.affiliates a where a.code = ref_code and a.status = 'approved'; end if;
  if exists (select 1 from public.admin_emails e where lower(e.email) = lower(new.email)) then insert into public.admins (user_id) values (new.id);
  elsif kind = 'teacher' then
    if sch_code <> '' then select p.id into sch_id from public.school_private p where p.join_code = sch_code; end if;
    insert into public.teachers (id, full_name, referred_by, referred_at, school_id) values (new.id, nm, ref_id, case when ref_id is not null then now() end, sch_id);
  elsif kind = 'school' then
    loop candidate := upper(substr(md5(random()::text || new.id::text), 1, 8)); exit when not exists (select 1 from public.school_private p where p.join_code = candidate); tries := tries + 1; exit when tries > 20; end loop;
    insert into public.schools (id, name) values (new.id, left(coalesce(new.raw_user_meta_data ->> 'school_name', ''), 140));
    insert into public.school_private (id, contact_name, join_code) values (new.id, nm, candidate);
  elsif kind = 'affiliate' then
    base := upper(left(regexp_replace(coalesce(nullif(nm, ''), 'PARTNER'), '[^A-Za-z]', '', 'g'), 8)); if char_length(base) < 2 then base := 'PARTNER'; end if;
    loop candidate := base || lpad((floor(random() * 10000))::int::text, 4, '0'); exit when not exists (select 1 from public.affiliates a where a.code = candidate); tries := tries + 1; if tries > 20 then candidate := 'P' || upper(substr(replace(new.id::text, '-', ''), 1, 11)); exit; end if; end loop;
    insert into public.affiliates (id, full_name, code, pitch, recruited_by) values (new.id, nm, candidate, nullif(left(coalesce(new.raw_user_meta_data ->> 'pitch', ''), 600), ''), ref_id);
  else
    begin bdt := nullif(new.raw_user_meta_data ->> 'birth_date', '')::date; exception when others then bdt := null; end;
    if bdt is not null and (bdt < date '1900-01-01' or bdt > current_date or public.age_from_date(bdt) < 13) then bdt := null; end if;
    begin byr := nullif(new.raw_user_meta_data ->> 'birth_year', '')::int; exception when others then byr := null; end;
    if bdt is not null then byr := extract(year from bdt)::int; end if;
    if byr is not null and (byr < 1900 or public.age_from_year(byr) < 13) then byr := null; bdt := null; end if;
    insert into public.learners (id, role, full_name, referred_by, referred_at, birth_year, birth_date) values (new.id, case when kind = 'parent' then 'parent' else 'student' end, nm, ref_id, case when ref_id is not null then now() end,
      case when kind = 'parent' then null else byr end, case when kind = 'parent' then null else bdt end);
  end if;
  return new;
end; $function$;

-- booking: exact age for students
create or replace function public._book(p_uid uuid, p_class_id uuid, p_starts_at timestamp with time zone, p_child_id uuid)
returns uuid language plpgsql security definer set search_path to '' as $function$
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
  select count(*) into taken from public.bookings b where b.class_id = c.id and b.starts_at = p_starts_at and b.status = 'booked';
  if taken >= c.capacity then raise exception 'That lesson is full'; end if;
  insert into public.bookings (class_id, learner_id, child_id, attendee_name, starts_at) values (c.id, p_uid, p_child_id, nm, p_starts_at) returning id into bid;
  return bid;
end $function$;

-- AI teacher gate: exact age
do $m$ declare d text := pg_get_functiondef('public.tutor_gate'::regproc); begin
  d := replace(d, 'age := case when l.birth_year is null then null else extract(year from now())::int - l.birth_year end;', 'age := public.learner_age(l.birth_date, l.birth_year);');
  if d not like '%learner_age(l.birth_date%' then raise exception 'tutor_gate patch failed'; end if;
  execute d;
end $m$;
