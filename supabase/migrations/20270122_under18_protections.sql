-- Interim safeguarding, approved by the owner on 14 December 2026: a student under 18 does not book alone, and a class that accepts under-18s waits for staff.
-- The age comes from age_rules (a setting for each country), never from this file. It is our own policy, not a statement of any law. Undo: supabase/rollback/20270122_under18_protections.sql
create table public.safeguard_settings (id int primary key default 1 check (id = 1), minors_paused boolean not null default false, hold_minor_messages boolean not null default false, reason text not null default '', changed_at timestamptz not null default now());
insert into public.safeguard_settings (id) values (1);
-- one record for each child: the parent declares, a person on the staff checks. No document is kept here.
create table public.guardian_checks (
  child_id uuid primary key references public.children(id) on delete cascade, parent_id uuid not null references public.learners(id) on delete cascade,
  relation text not null check (relation in ('parent', 'legal_guardian')), status text not null default 'pending' check (status in ('pending', 'confirmed', 'refused')),
  method text not null default '' check (char_length(method) <= 300), note text not null default '' check (char_length(note) <= 500),
  declared_at timestamptz not null default now(), decided_at timestamptz, decided_by uuid);
create index guardian_checks_parent on public.guardian_checks (parent_id);
-- the history of every decision about a class that accepts under-18s
create table public.class_minor_reviews (
  id bigint generated always as identity primary key, class_id uuid not null, teacher_id uuid not null, age_min int not null, age_max int not null, approved boolean not null,
  checks jsonb not null default '{}', note text not null default '', by_user uuid, by_email text, at timestamptz not null default now());
create index class_minor_reviews_class on public.class_minor_reviews (class_id, id desc);
alter table public.safeguard_settings enable row level security; alter table public.guardian_checks enable row level security; alter table public.class_minor_reviews enable row level security;
revoke all on public.safeguard_settings, public.guardian_checks, public.class_minor_reviews from anon, authenticated;

-- the age below which a parent books, for one person's country; and the highest such age anywhere, for classes, which are open to every country
create function public.minor_limit(p_country text) returns int language sql stable security definer set search_path to '' as $$
  select coalesce(greatest((r ->> 'consent_under')::int, (r ->> 'contract_under')::int), 18) from (select public.age_rule(p_country) r) x;
$$;
create function public.class_minor_limit() returns int language sql stable security definer set search_path to '' as $$
  select coalesce(greatest(max(consent_under), max(contract_under)), 18) from public.age_rules;
$$;
-- 'adult', 'minor', 'year_only' (the year alone cannot tell) or 'unknown'. Nobody is assumed to be an adult.
create function public.learner_stage(l public.learners) returns text language sql stable security definer set search_path to '' as $$
  select case when l.birth_date is null and l.birth_year is null then 'unknown'
    when l.birth_date is not null then case when public.age_from_date(l.birth_date) >= public.minor_limit(l.country) then 'adult' else 'minor' end
    when public.age_from_year(l.birth_year) > public.minor_limit(l.country) then 'adult'
    when public.age_from_year(l.birth_year) = public.minor_limit(l.country) then 'year_only' else 'minor' end;
$$;
create function public.class_minor_ok(p_class uuid) returns boolean language sql stable security definer set search_path to '' as $$
  select coalesce((select r.approved and r.teacher_id = c.teacher_id and r.age_min = c.age_min and r.age_max = c.age_max and c.review_status = 'approved'
    from public.classes c join public.class_minor_reviews r on r.class_id = c.id where c.id = p_class order by r.id desc limit 1), false);
$$;

-- 1. Bookings: on the table itself, so every way to book passes here (the normal one, a trial, a paid lesson, a direct insert)
create function public.minor_guard() returns trigger language plpgsql security definer set search_path to '' as $$
declare l public.learners; st text;
begin
  if new.status <> 'booked' or (tg_op = 'UPDATE' and old.status = 'booked' and new.class_id = old.class_id and new.learner_id = old.learner_id and new.child_id is not distinct from old.child_id) then return new; end if;
  select * into l from public.learners where id = new.learner_id;
  if new.child_id is null then
    if l.role = 'parent' then raise exception 'Choose which child this lesson is for' using errcode = '42501'; end if;
    st := public.learner_stage(l);
    if st = 'unknown' or st is null then raise exception 'Add your date of birth under Account before booking' using errcode = '42501'; end if;
    if st = 'year_only' then raise exception 'Add your full date of birth under Account before booking. The year alone does not show whether you are %.', public.minor_limit(l.country) using errcode = '42501'; end if;
    if st <> 'adult' then raise exception 'Students under % do not book alone. A parent or legal guardian books for you from a parent account.', public.minor_limit(l.country) using errcode = '42501'; end if;
    return new;
  end if;
  if not exists (select 1 from public.children k where k.id = new.child_id and k.parent_id = new.learner_id) then raise exception 'Child not found' using errcode = '42501'; end if;
  if (select s.minors_paused from public.safeguard_settings s where s.id = 1) then raise exception 'Lessons for children are paused for a short time. Please try again later.' using errcode = '42501'; end if;
  if not exists (select 1 from public.guardian_checks g where g.child_id = new.child_id and g.parent_id = new.learner_id and g.status = 'confirmed') then
    raise exception 'Before the first lesson we check that you are this child''s parent or legal guardian. Start it under Account, My children.' using errcode = '42501'; end if;
  if not public.class_minor_ok(new.class_id) then raise exception 'This class is not approved for students under %', public.class_minor_limit() using errcode = '42501'; end if;
  return new;
end $$;
create trigger aa_minor_guard before insert or update on public.bookings for each row execute function public.minor_guard();

-- prepared, switched off: messages between a teacher and a student account that is not known to be an adult
create function public.minor_message_guard() returns trigger language plpgsql security definer set search_path to '' as $$
begin
  if (select s.hold_minor_messages from public.safeguard_settings s where s.id = 1) and exists (select 1 from public.learners l where l.id = new.learner_id and l.role = 'student' and public.learner_stage(l) <> 'adult') then
    raise exception 'Messages with a student under 18 go through a parent account' using errcode = '42501'; end if;
  return new;
end $$;
create trigger aa_minor_guard before insert on public.messages for each row execute function public.minor_message_guard();

-- 2. Classes: one more reason to hold a class, in the check that already exists
create function pg_temp.sw(f regprocedure, a text, b text) returns void language plpgsql as $$ declare d text := pg_get_functiondef(f); begin if (length(d) - length(replace(d, a, ''))) / length(a) <> 1 then raise exception 'text not found once in %', f; end if; execute replace(d, a, b); end $$;
select pg_temp.sw('public.class_flags(public.classes)', '  return f;', '  if c.age_min < public.class_minor_limit() then f := array_append(f, ''minors''); end if;
  return f;');
select pg_temp.sw('public.class_flag_words(text[])', 'when ''mixed_ages'' then', 'when ''minors'' then ''it accepts students under 18, and staff check every such class first''
    when ''mixed_ages'' then');
-- a class handed to another teacher is a new decision when it accepts under-18s
select pg_temp.sw('public.classes_review()', 'and new.age_min = old.age_min and new.age_max = old.age_max then', 'and new.age_min = old.age_min and new.age_max = old.age_max
       and (new.teacher_id = old.teacher_id or new.age_min >= public.class_minor_limit()) then');
select pg_temp.sw('public.staff_review_class(uuid,boolean,text)', '  perform set_config(''app.class_review'', ''1'', true);', '  if c.age_min < public.class_minor_limit() then
    if coalesce(p_approve, false) then raise exception ''This class accepts students under %. Use the checklist to approve it.'', public.class_minor_limit(); end if;
    insert into public.class_minor_reviews (class_id, teacher_id, age_min, age_max, approved, note, by_user, by_email) values (c.id, c.teacher_id, c.age_min, c.age_max, false, nt, (select auth.uid()), (select u.email from auth.users u where u.id = (select auth.uid())));
  end if;
  perform set_config(''app.class_review'', ''1'', true);');
create function public.staff_approve_minor_class(p_id uuid, p_checks jsonb, p_note text) returns void language plpgsql security definer set search_path to '' as $$
declare c public.classes; nt text := left(btrim(coalesce(p_note, '')), 500); k text;
begin
  if not public.is_admin() then raise exception 'Admins only' using errcode = '42501'; end if;
  select * into c from public.classes where id = p_id for update;
  if not found then raise exception 'Class not found'; end if;
  if c.age_min >= public.class_minor_limit() then raise exception 'This class is for adults. Approve it in the normal way.'; end if;
  if not exists (select 1 from public.teachers t where t.id = c.teacher_id and t.status = 'approved' and t.identity_checked_at is not null) then raise exception 'First approve this teacher and check their identity'; end if;
  foreach k in array array['identity', 'qualifications', 'age', 'materials', 'safeguarding', 'communication', 'parents', 'background'] loop
    if (p_checks -> k) is distinct from 'true'::jsonb then raise exception 'Every point of the checklist has to be looked at'; end if;
  end loop;
  if char_length(nt) < 20 then raise exception 'Write what you checked, and which background check applies in this teacher''s country'; end if;
  insert into public.class_minor_reviews (class_id, teacher_id, age_min, age_max, approved, checks, note, by_user, by_email) values (c.id, c.teacher_id, c.age_min, c.age_max, true, p_checks, nt, (select auth.uid()), (select u.email from auth.users u where u.id = (select auth.uid())));
  perform set_config('app.class_review', '1', true);
  update public.classes set review_status = 'approved', review_note = null, reviewed_by = (select auth.uid()), reviewed_at = now() where id = p_id;
  perform set_config('app.class_review', '', true);
  perform public.audit('class.approve_minors', 'class', p_id::text, c.title, nt, jsonb_build_object('checks', p_checks, 'ages', c.age_min || '-' || c.age_max));
end $$;

-- 3. The parent's declaration and the staff check
create function public.guardian_declare(p_child uuid, p_relation text, p_adult boolean, p_right boolean) returns text language plpgsql security definer set search_path to '' as $$
declare me uuid := (select auth.uid()); k public.children; g public.guardian_checks;
begin
  if not exists (select 1 from public.learners l where l.id = me and l.role = 'parent' and l.status = 'active') then raise exception 'Only a parent account can do this' using errcode = '42501'; end if;
  select * into k from public.children where id = p_child and parent_id = me; if not found then raise exception 'Child not found'; end if;
  if p_relation is null or p_relation not in ('parent', 'legal_guardian') then raise exception 'Choose parent or legal guardian'; end if;
  if not coalesce(p_adult, false) or not coalesce(p_right, false) then raise exception 'Confirm both statements first'; end if;
  select * into g from public.guardian_checks where child_id = p_child for update;
  if g.status in ('pending', 'confirmed') then return g.status; end if;
  insert into public.guardian_checks (child_id, parent_id, relation) values (p_child, me, p_relation)
    on conflict (child_id) do update set relation = excluded.relation, status = 'pending', method = '', note = '', declared_at = now(), decided_at = null, decided_by = null;
  perform public.notify_admins('guardian_check', 'A parent is waiting for a check', 'A parent account declared that it is the parent or guardian of a child. Check it before the first lesson.', '#/admin', 'guardian:' || p_child || ':' || current_date);
  return 'pending';
end $$;
create function public.my_guardian_checks() returns jsonb language sql stable security definer set search_path to '' as $$
  select coalesce(jsonb_object_agg(g.child_id, jsonb_build_object('status', g.status, 'note', case when g.status = 'refused' then g.note else '' end)), '{}') from public.guardian_checks g where g.parent_id = (select auth.uid());
$$;
create function public.staff_guardians() returns jsonb language plpgsql stable security definer set search_path to '' as $$
begin
  if not public.is_admin() then raise exception 'Staff only' using errcode = '42501'; end if;
  return jsonb_build_object('settings', (select to_jsonb(s) from public.safeguard_settings s where s.id = 1), 'list', (select coalesce(jsonb_agg(x order by x.status <> 'pending', x.declared_at desc), '[]') from (
    select g.child_id, g.relation, g.status, g.method, g.note, g.declared_at, g.decided_at, k.first_name child, k.birth_year, l.full_name parent, l.country, l.created_at parent_since, u.email
    from public.guardian_checks g join public.children k on k.id = g.child_id join public.learners l on l.id = g.parent_id join auth.users u on u.id = g.parent_id order by g.status <> 'pending', g.declared_at desc limit 300) x));
end $$;
create function public.staff_guardian_decide(p_child uuid, p_ok boolean, p_method text, p_note text) returns void language plpgsql security definer set search_path to '' as $$
declare g public.guardian_checks; m text := left(btrim(coalesce(p_method, '')), 300); nt text := left(btrim(coalesce(p_note, '')), 500);
begin
  if not public.is_admin() then raise exception 'Staff only' using errcode = '42501'; end if;
  select * into g from public.guardian_checks where child_id = p_child for update; if not found then raise exception 'This parent has not asked for a check'; end if;
  if coalesce(p_ok, false) and char_length(m) < 10 then raise exception 'Write how you checked it, for example a video call with the parent. Do not write document numbers.'; end if;
  if not coalesce(p_ok, false) and char_length(nt) < 5 then raise exception 'Write the reason. The parent is shown it.'; end if;
  update public.guardian_checks set status = case when coalesce(p_ok, false) then 'confirmed' else 'refused' end, method = m, note = nt, decided_at = now(), decided_by = (select auth.uid()) where child_id = p_child;
  perform public.audit(case when coalesce(p_ok, false) then 'guardian.confirm' else 'guardian.refuse' end, 'guardian', p_child::text, 'Parent check', coalesce(nullif(nt, ''), m), jsonb_build_object('method', m, 'was', g.status));
  perform public.notify(g.parent_id, 'guardian_check', case when coalesce(p_ok, false) then 'You can now book lessons for your child' else 'We could not confirm the parent check' end, case when coalesce(p_ok, false) then 'Your parent check is complete.' else 'Reason: ' || nt end, '#/account', null);
end $$;
-- another name on the same record could be another child: ask again
create function public.child_renamed() returns trigger language plpgsql security definer set search_path to '' as $$
begin
  if lower(btrim(new.first_name)) is distinct from lower(btrim(old.first_name)) or new.birth_year is distinct from old.birth_year or new.parent_id <> old.parent_id then delete from public.guardian_checks where child_id = new.id; end if;
  return new;
end $$;
create trigger zz_child_renamed after update on public.children for each row execute function public.child_renamed();

-- 4. The emergency stop for all lessons of children, and the prepared rule for messages. Owner only.
create function public.boss_safeguard(p_pause boolean, p_hold_messages boolean, p_reason text) returns void language plpgsql security definer set search_path to '' as $$
begin
  if not public.is_boss() then raise exception 'Only the owner can change this' using errcode = '42501'; end if;
  if char_length(btrim(coalesce(p_reason, ''))) < 5 then raise exception 'Write the reason'; end if;
  update public.safeguard_settings set minors_paused = coalesce(p_pause, minors_paused), hold_minor_messages = coalesce(p_hold_messages, hold_minor_messages), reason = left(btrim(p_reason), 500), changed_at = now() where id = 1;
  perform public.audit('safeguard.setting', 'setting', '1', 'Safeguarding', p_reason, jsonb_build_object('pause', p_pause, 'hold_messages', p_hold_messages));
end $$;
create function public.staff_minor_history(p_class uuid) returns jsonb language plpgsql stable security definer set search_path to '' as $$
begin
  if not public.is_admin() then raise exception 'Staff only' using errcode = '42501'; end if;
  return (select coalesce(jsonb_agg(to_jsonb(r) - 'by_user' order by r.id desc), '[]') from public.class_minor_reviews r where r.class_id = p_class);
end $$;
revoke all on function public.minor_limit(text), public.class_minor_limit(), public.learner_stage(public.learners), public.class_minor_ok(uuid), public.minor_guard(), public.minor_message_guard(), public.child_renamed(),
  public.staff_approve_minor_class(uuid, jsonb, text), public.guardian_declare(uuid, text, boolean, boolean), public.my_guardian_checks(), public.staff_guardians(), public.staff_guardian_decide(uuid, boolean, text, text), public.boss_safeguard(boolean, boolean, text), public.staff_minor_history(uuid) from public, anon, authenticated;
grant execute on function public.staff_approve_minor_class(uuid, jsonb, text), public.guardian_declare(uuid, text, boolean, boolean), public.my_guardian_checks(), public.staff_guardians(), public.staff_guardian_decide(uuid, boolean, text, text), public.boss_safeguard(boolean, boolean, text), public.staff_minor_history(uuid) to authenticated;
-- classes that are public already and accept under-18s wait for staff too (none on the day this was written)
select set_config('app.class_review', '1', true);
update public.classes set review_status = 'pending', review_flags = array_append(review_flags, 'minors'), reviewed_by = null, reviewed_at = null where age_min < public.class_minor_limit() and review_status = 'approved';
select set_config('app.class_review', '', true);
