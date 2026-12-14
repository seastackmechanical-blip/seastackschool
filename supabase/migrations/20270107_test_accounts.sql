-- Internal test accounts and exchange-rate settings (14 Dec 2026).
-- test_accounts lists the synthetic accounts staff use for end-to-end tests. Only the test-signin server function writes it (service role).
-- The admin boss can sign in as one of THESE accounts only, through that function; each use is written to the staff audit trail. No password exists for them.
-- Undo: supabase/rollback/20270107_test_accounts.sql
create table public.test_accounts (
  user_id uuid primary key references auth.users(id) on delete cascade,
  kind text not null unique check (kind in ('teacher','school','adult','family','visitor')),
  label text not null check (label like 'TEST %'), created_at timestamptz not null default now());
alter table public.test_accounts enable row level security; revoke all on public.test_accounts from public, anon, authenticated;
-- who am I for testing: a test account learns that it is one (the page shows a banner); the boss gets the list.
create function public.test_accounts_mine() returns jsonb language sql stable security definer set search_path to '' as $$
  select jsonb_build_object('test', (select t.kind from public.test_accounts t where t.user_id = (select auth.uid())), 'label', (select t.label from public.test_accounts t where t.user_id = (select auth.uid())),
    'boss', public.is_boss(), 'list', case when public.is_boss() then (select coalesce(jsonb_agg(jsonb_build_object('kind', t.kind, 'label', t.label, 'at', t.created_at) order by t.kind), '[]'::jsonb) from public.test_accounts t) else '[]'::jsonb end);
$$;
-- the currency safety margin and how long an exchange rate stays valid are settings, changed by the boss with a reason
create function public.pricing_fx_save(p_jurisdiction text, p_margin_percent integer, p_max_age_days integer, p_reason text) returns void language plpgsql security definer set search_path to '' as $$
declare old jsonb;
begin
  if not public.is_boss() then raise exception 'Only the admin boss changes the compliance rules' using errcode = '42501'; end if;
  if char_length(btrim(coalesce(p_reason, ''))) < 3 then raise exception 'Give a reason for the change'; end if;
  if p_margin_percent is null or p_margin_percent < 0 or p_margin_percent > 50 then raise exception 'The safety margin must be between 0 and 50 percent'; end if;
  if p_max_age_days is null or p_max_age_days < 1 or p_max_age_days > 365 then raise exception 'An exchange rate can be valid for 1 to 365 days'; end if;
  select to_jsonb(l) into old from public.course_limits l where l.jurisdiction = p_jurisdiction;
  if old is null then raise exception 'There are no limits for this jurisdiction yet'; end if;
  update public.course_limits set fx_margin_percent = p_margin_percent, fx_max_age_days = p_max_age_days where jurisdiction = p_jurisdiction;
  update public.course_prices p set status = 'compliance', updated_at = now() from public.course_pricing c where c.code = p.code and c.jurisdiction = p_jurisdiction and p.status in ('owner', 'published') and cardinality(public.pricing_problems(p.code, p.region)) > 0;
  perform public.audit('price_rule', 'course_price', p_jurisdiction, p_jurisdiction, p_reason, jsonb_build_object('before', old, 'after', (select to_jsonb(l) from public.course_limits l where l.jurisdiction = p_jurisdiction)));
end $$;
revoke all on function public.test_accounts_mine(), public.pricing_fx_save(text,integer,integer,text) from public, anon, authenticated;
grant execute on function public.test_accounts_mine(), public.pricing_fx_save(text,integer,integer,text) to authenticated, service_role;
