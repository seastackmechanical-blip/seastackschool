-- Undo 20270129_test_marks.sql. Classifications, marks and the mark log are dropped (the visits themselves were never changed).
-- Keep a copy of the log first if it is needed: select * from public.account_test_mark_log;
alter policy reviews_public_read on public.reviews using ((not hidden) and exists (select 1 from public.teachers t where t.id = reviews.teacher_id and t.status = 'approved'));
do $$
declare d text;
begin
  select pg_get_functiondef('public.admin_list_classes()'::regprocedure) into d;
  execute replace(d, ' and not public.is_test_account(b.learner_id)) as upcoming', ') as upcoming');
  select pg_get_functiondef('public.teacher_levels()'::regprocedure) into d;
  execute replace(d, ' and not r.hidden and not public.is_test_account(r.learner_id))', ' and not r.hidden)');
  select pg_get_functiondef('public.admin_visit_stats(integer,text)'::regprocedure) into d;
  d := replace(d, 'with v as (select * from public.visits x where x.at >= since and not exists (select 1 from public.visit_classifications k where k.session = x.session)),',
                  'with v as (select * from public.visits where at >= since),');
  d := regexp_replace(d, ' ''test_views_hidden'', \(select count\(\*\) from public.visits x where x.at >= since and exists \(select 1 from public.visit_classifications k where k.session = x.session\)\),', '');
  execute d;
end $$;
create or replace function public.affiliate_referrals(p_affiliate uuid) returns table(kind text, joined_at timestamptz, state text, active boolean)
language sql stable security definer set search_path to '' as $$
  select 'teacher', t.referred_at, t.status,
         (t.status = 'approved' and exists (select 1 from public.classes c where c.teacher_id = t.id))
  from public.teachers t where t.referred_by = p_affiliate
  union all
  select l.role, l.referred_at, l.status,
         (l.status = 'active' and exists (select 1 from public.bookings b where b.learner_id = l.id))
  from public.learners l where l.referred_by = p_affiliate;
$$;
create or replace function public.is_test_account(p_uid uuid) returns boolean language sql stable security definer set search_path to '' as $$
  select p_uid is not null and exists (select 1 from public.test_accounts t where t.user_id = p_uid);
$$;
drop function if exists public.admin_test_marks();
drop function if exists public.admin_test_mark(uuid, boolean, text);
drop table if exists public.account_test_mark_log;
drop table if exists public.account_test_marks;
drop table if exists public.visit_classifications;
