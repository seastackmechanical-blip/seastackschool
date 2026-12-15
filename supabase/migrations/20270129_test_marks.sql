-- Test activity kept out of real figures (owner Round 5, items 1 and 2; 15 Dec 2026).
-- Builds on public.test_accounts and public.is_test_account() (20270107/20270108/20270110). Nothing is deleted anywhere.
-- 1. Visits: a classification table. A classified visit session stays in public.visits, untouched; staff figures leave it out and say how many.
-- 2. Accounts: besides the six lab accounts in test_accounts, the owner can mark any other account as a test account. Only the boss can set or
--    remove a mark, always with a reason, and every change is written to a log that nobody can edit through the data API.
--    is_test_account() now also reads these marks, so every rule already built on it (public visibility, staff statistics, AI usage counted
--    as real cost, TEST certificates) applies to them too.
-- 3. More figures leave test accounts out: affiliate sign-ups and active referrals, upcoming bookings in the staff class list, public reviews.
--    Real costs, AI usage bills, security records and audit history are NOT filtered.
-- Undo: supabase/rollback/20270129_test_marks.sql

create table public.visit_classifications (
  session text primary key,
  classification text not null check (classification = 'test'),
  reason text not null check (char_length(reason) >= 10),
  evidence text not null,
  marked_by text not null,
  marked_at timestamptz not null default now());
alter table public.visit_classifications enable row level security;
revoke all on public.visit_classifications from public, anon, authenticated;

create table public.account_test_marks (
  user_id uuid primary key references auth.users(id) on delete cascade,
  reason text not null check (char_length(reason) >= 3),
  marked_by uuid,
  marked_at timestamptz not null default now());
alter table public.account_test_marks enable row level security;
revoke all on public.account_test_marks from public, anon, authenticated;

create table public.account_test_mark_log (
  id bigint generated always as identity primary key,
  user_id uuid not null,
  action text not null check (action in ('set', 'removed')),
  reason text not null,
  by_user uuid,
  at timestamptz not null default now());
alter table public.account_test_mark_log enable row level security;
revoke all on public.account_test_mark_log from public, anon, authenticated;

create or replace function public.is_test_account(p_uid uuid) returns boolean language sql stable security definer set search_path to '' as $$
  select p_uid is not null and (exists (select 1 from public.test_accounts t where t.user_id = p_uid)
                                or exists (select 1 from public.account_test_marks m where m.user_id = p_uid));
$$;

create function public.admin_test_mark(p_user uuid, p_on boolean, p_reason text) returns void language plpgsql security definer set search_path to '' as $$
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
    delete from public.account_test_marks m where m.user_id = p_user;
    insert into public.account_test_mark_log (user_id, action, reason, by_user) values (p_user, 'removed', trim(p_reason), (select auth.uid()));
  end if;
end $$;
revoke all on function public.admin_test_mark(uuid, boolean, text) from public, anon;
grant execute on function public.admin_test_mark(uuid, boolean, text) to authenticated, service_role;

create function public.admin_test_marks() returns json language plpgsql stable security definer set search_path to '' as $$
begin
  if not public.is_boss() then raise exception 'Only the owner can see test marks' using errcode = '42501'; end if;
  return json_build_object(
    'marked', coalesce((select json_agg(json_build_object('user_id', m.user_id, 'email', u.email, 'reason', m.reason, 'at', m.marked_at) order by m.marked_at desc)
                        from public.account_test_marks m join auth.users u on u.id = m.user_id), '[]'),
    'log', coalesce((select json_agg(l order by l.at desc) from (select * from public.account_test_mark_log order by at desc limit 200) l), '[]'),
    'visits', coalesce((select json_agg(json_build_object('reason', k.reason, 'evidence', k.evidence, 'at', k.marked_at,
                          'views', (select count(*) from public.visits v where v.session = k.session))) from public.visit_classifications k), '[]'));
end $$;
revoke all on function public.admin_test_marks() from public, anon;
grant execute on function public.admin_test_marks() to authenticated, service_role;

-- staff visit figures: classified test sessions left out, and counted openly
do $$
declare d text; n text;
begin
  select pg_get_functiondef('public.admin_visit_stats(integer,text)'::regprocedure) into d;
  n := replace(d, 'with v as (select * from public.visits where at >= since),',
    'with v as (select * from public.visits x where x.at >= since and not exists (select 1 from public.visit_classifications k where k.session = x.session)),');
  n := replace(n, '''views'', (select count(*) from v),',
    '''views'', (select count(*) from v), ''test_views_hidden'', (select count(*) from public.visits x where x.at >= since and exists (select 1 from public.visit_classifications k where k.session = x.session)),');
  if n = d or n !~ 'test_views_hidden' or n !~ 'not exists \(select 1 from public.visit_classifications' then raise exception 'admin_visit_stats changed shape'; end if;
  execute n;
end $$;

-- affiliates: test teachers and test learners are not referrals (nothing is paid on referrals yet; payments are off)
create or replace function public.affiliate_referrals(p_affiliate uuid) returns table(kind text, joined_at timestamptz, state text, active boolean)
language sql stable security definer set search_path to '' as $$
  select 'teacher', t.referred_at, t.status,
         (t.status = 'approved' and exists (select 1 from public.classes c where c.teacher_id = t.id))
  from public.teachers t where t.referred_by = p_affiliate and not public.is_test_account(t.id)
  union all
  select l.role, l.referred_at, l.status,
         (l.status = 'active' and exists (select 1 from public.bookings b where b.learner_id = l.id))
  from public.learners l where l.referred_by = p_affiliate and not public.is_test_account(l.id);
$$;

-- staff class list: upcoming real bookings only
do $$
declare d text; n text;
begin
  select pg_get_functiondef('public.admin_list_classes()'::regprocedure) into d;
  n := replace(d, 'where b.class_id = c.id and b.status = ''booked'' and b.starts_at > now()) as upcoming',
                  'where b.class_id = c.id and b.status = ''booked'' and b.starts_at > now() and not public.is_test_account(b.learner_id)) as upcoming');
  if n = d then raise exception 'admin_list_classes changed shape'; end if;
  execute n;
end $$;

-- public reviews: a review written by a test account is seen only by staff and test accounts (it never reaches the public or a rating)
alter policy reviews_public_read on public.reviews using ((not hidden) and exists (select 1 from public.teachers t where t.id = reviews.teacher_id and t.status = 'approved')
  and (not public.is_test_account(learner_id) or public.is_test_account((select auth.uid()))));

-- teacher levels (public): ratings written by test accounts do not count towards a teacher's rating or level
do $$
declare d text; n text;
begin
  select pg_get_functiondef('public.teacher_levels()'::regprocedure) into d;
  n := replace(replace(d,
    '(select count(*) from public.reviews r where r.teacher_id = t.id and not r.hidden)::int as ratings',
    '(select count(*) from public.reviews r where r.teacher_id = t.id and not r.hidden and not public.is_test_account(r.learner_id))::int as ratings'),
    '(select avg(r.stars) from public.reviews r where r.teacher_id = t.id and not r.hidden) as avg_stars',
    '(select avg(r.stars) from public.reviews r where r.teacher_id = t.id and not r.hidden and not public.is_test_account(r.learner_id)) as avg_stars');
  if n = d or n !~ 'avg\(r.stars\) from public.reviews r where r.teacher_id = t.id and not r.hidden and not public.is_test_account' then raise exception 'teacher_levels changed shape'; end if;
  execute n;
end $$;
