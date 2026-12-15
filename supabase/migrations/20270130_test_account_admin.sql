-- Owner-only Test Account Management (owner approval, 15 Dec 2026). Builds on 20270129_test_marks.
-- The owner can see every synthetic account (the six lab accounts, owner-marked accounts, and unmarked accounts on the reserved
-- @seastackschool.test domain waiting for a decision), and, for test accounts only:
--   * list the testing activities each extra account is allowed (a record of intent; the database rules stay as they are),
--   * give or take marketplace pilot access,
--   * deactivate (sign-in blocked, open sessions ended) or reactivate,
-- always with a reason, each change written to the existing mark log. Marking and unmarking keep using admin_test_mark().
-- Nothing here can touch a real account: every change refuses an account that is not a test account, and staff accounts.
-- AI School access is shown, never changed here (the Teaching Engine is frozen).
-- Undo: supabase/rollback/20270130_test_account_admin.sql
alter table public.account_test_marks add column activities text[] not null default '{}'
  check (activities <@ array['marketplace_booking', 'messaging', 'reviews', 'school', 'affiliate']::text[]);
alter table public.account_test_mark_log drop constraint account_test_mark_log_action_check;
alter table public.account_test_mark_log add constraint account_test_mark_log_action_check
  check (action in ('set', 'removed', 'activities', 'pilot_on', 'pilot_off', 'deactivated', 'activated'));
alter table public.account_test_mark_log add column detail text;

create function public.admin_test_accounts() returns json language plpgsql stable security definer set search_path to '' as $$
begin
  if not public.is_boss() then raise exception 'Only the owner can open test account management' using errcode = '42501'; end if;
  return json_build_object(
    'accounts', coalesce((select json_agg(x order by x.lab desc, x.created_at) from (
      select u.id, u.email, u.created_at,
        coalesce(l.full_name, t.full_name, s.name, '') as name,
        coalesce(ta.kind, case when t.id is not null then 'teacher' when s.id is not null then 'school' when l.role = 'parent' then 'parent' when l.id is not null then 'adult student' else 'account' end) as role,
        ta.user_id is not null as lab, m.user_id is not null as marked, public.is_test_account(u.id) as is_test,
        coalesce(m.activities, '{}') as activities, m.reason as mark_reason,
        exists (select 1 from public.market_pilot p where p.user_id = u.id) as pilot,
        (u.banned_until is null or u.banned_until < now()) as active,
        exists (select 1 from public.tutor_enrolments e where e.user_id = u.id) or exists (select 1 from public.test_designated d where d.user_id = u.id) as ai_access,
        exists (select 1 from public.admins a where a.user_id = u.id) as staff
      from auth.users u
      left join public.test_accounts ta on ta.user_id = u.id
      left join public.account_test_marks m on m.user_id = u.id
      left join public.learners l on l.id = u.id left join public.teachers t on t.id = u.id left join public.schools s on s.id = u.id
      where ta.user_id is not null or m.user_id is not null or lower(u.email) like '%@seastackschool.test') x), '[]'),
    'log', coalesce((select json_agg(g order by g.at desc) from (
      select l.at, l.action, l.reason, l.detail, l.user_id, u.email as account, b.email as by_whom
      from public.account_test_mark_log l left join auth.users u on u.id = l.user_id left join auth.users b on b.id = l.by_user
      order by l.at desc limit 300) g), '[]'));
end $$;
revoke all on function public.admin_test_accounts() from public, anon;
grant execute on function public.admin_test_accounts() to authenticated, service_role;

create function public.admin_test_account_set(p_user uuid, p_what text, p_value jsonb, p_reason text) returns void
language plpgsql security definer set search_path to '' as $$
declare r text := trim(coalesce(p_reason, '')); acts text[];
begin
  if not public.is_boss() then raise exception 'Only the owner can change test accounts' using errcode = '42501'; end if;
  if char_length(r) < 3 then raise exception 'Write the reason' using errcode = '22023'; end if;
  if not public.is_test_account(p_user) then raise exception 'This is not a test account. Mark it as TEST first.' using errcode = '42501'; end if;
  if exists (select 1 from public.admins a where a.user_id = p_user) then raise exception 'Staff accounts cannot be changed here' using errcode = '42501'; end if;
  if p_what = 'pilot' then
    if (p_value #>> '{}')::boolean then
      if exists (select 1 from public.market_pilot p where p.user_id = p_user) then return; end if;
      insert into public.market_pilot (user_id, added_by) values (p_user, (select auth.uid()));
      insert into public.account_test_mark_log (user_id, action, reason, by_user) values (p_user, 'pilot_on', r, (select auth.uid()));
    else
      if not exists (select 1 from public.market_pilot p where p.user_id = p_user) then return; end if;
      delete from public.market_pilot p where p.user_id = p_user;
      insert into public.account_test_mark_log (user_id, action, reason, by_user) values (p_user, 'pilot_off', r, (select auth.uid()));
    end if;
  elsif p_what = 'active' then
    if (p_value #>> '{}')::boolean then
      update auth.users set banned_until = null where id = p_user and banned_until is not null;
      if not found then return; end if;
      insert into public.account_test_mark_log (user_id, action, reason, by_user) values (p_user, 'activated', r, (select auth.uid()));
    else
      update auth.users set banned_until = 'infinity' where id = p_user and (banned_until is null or banned_until < now());
      if not found then return; end if;
      delete from auth.sessions s where s.user_id = p_user;
      insert into public.account_test_mark_log (user_id, action, reason, by_user) values (p_user, 'deactivated', r, (select auth.uid()));
    end if;
  elsif p_what = 'activities' then
    if not exists (select 1 from public.account_test_marks m where m.user_id = p_user) then raise exception 'Activities are recorded for owner-marked accounts only' using errcode = '22023'; end if;
    select coalesce(array_agg(distinct v order by v), '{}') into acts from jsonb_array_elements_text(p_value) v;
    update public.account_test_marks set activities = acts where user_id = p_user;
    insert into public.account_test_mark_log (user_id, action, reason, detail, by_user) values (p_user, 'activities', r, array_to_string(acts, ', '), (select auth.uid()));
  else
    raise exception 'Unknown change' using errcode = '22023';
  end if;
end $$;
revoke all on function public.admin_test_account_set(uuid, text, jsonb, text) from public, anon;
grant execute on function public.admin_test_account_set(uuid, text, jsonb, text) to authenticated, service_role;

-- Removing a TEST mark must never turn past synthetic activity into genuine records (owner condition, 15 Dec).
-- So removal is refused once the account appears in ANY other table that points at the account
-- (bookings, reviews, referrals, payments, enrolments, messages...). It can only be unmarked while it has done nothing.
create or replace function public.admin_test_mark(p_user uuid, p_on boolean, p_reason text) returns void language plpgsql security definer set search_path to '' as $$
declare f record; hit boolean;
begin
  if not public.is_boss() then raise exception 'Only the owner can mark test accounts' using errcode = '42501'; end if;
  if char_length(trim(coalesce(p_reason, ''))) < 3 then raise exception 'Write the reason' using errcode = '22023'; end if;
  if not exists (select 1 from auth.users u where u.id = p_user) then raise exception 'No such account' using errcode = '22023'; end if;
  if p_on then
    if exists (select 1 from public.account_test_marks m where m.user_id = p_user) then return; end if;
    insert into public.account_test_marks (user_id, reason, marked_by) values (p_user, trim(p_reason), (select auth.uid()));
    insert into public.account_test_mark_log (user_id, action, reason, by_user) values (p_user, 'set', trim(p_reason), (select auth.uid()));
  else
    if not exists (select 1 from public.account_test_marks m where m.user_id = p_user) then return; end if;
    for f in select c.conrelid::regclass::text as tbl, a.attname as col
             from pg_constraint c join pg_attribute a on a.attrelid = c.conrelid and a.attnum = c.conkey[1]
             where c.contype = 'f' and array_length(c.conkey, 1) = 1 and c.connamespace = 'public'::regnamespace
               and c.confrelid in ('auth.users'::regclass, 'public.learners'::regclass, 'public.teachers'::regclass, 'public.schools'::regclass)
               and c.conrelid not in ('public.account_test_marks'::regclass, 'public.account_test_mark_log'::regclass, 'public.market_pilot'::regclass,
                                      'public.learners'::regclass, 'public.teachers'::regclass, 'public.schools'::regclass, 'public.school_private'::regclass)
    loop
      execute format('select exists (select 1 from %s where %I = $1)', f.tbl, f.col) into hit using p_user;
      if hit then raise exception 'This test account already has test activity (%), so it stays marked as TEST. Deactivate its sign-in instead.', f.tbl using errcode = '42501'; end if;
    end loop;
    delete from public.account_test_marks m where m.user_id = p_user;
    insert into public.account_test_mark_log (user_id, action, reason, by_user) values (p_user, 'removed', trim(p_reason), (select auth.uid()));
  end if;
end $$;
