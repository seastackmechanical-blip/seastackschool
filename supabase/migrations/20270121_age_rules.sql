-- Age and parental-consent requirements per country, as settings instead of one number in the code. Undo: supabase/rollback/20270121_age_rules.sql
-- Nothing changes for a genuine account: the country checks for people still only count. No country has an approved rule yet.
create table public.age_rules (
  country text primary key check (country = '*' or country ~ '^[A-Z]{2}$'),
  min_account_age int check (min_account_age between 5 and 21),          -- youngest age for an account of one's own
  consent_under int check (consent_under between 13 and 21),             -- below this age a parent or guardian agrees
  contract_under int check (contract_under between 13 and 21),           -- below this age the parent or guardian is the buyer
  consent_method text not null default '' check (char_length(consent_method) <= 300),
  evidence text not null default '' check (char_length(evidence) <= 600),
  confirmed boolean not null default false,                              -- true only after a lawyer confirmed it in writing
  updated_at timestamptz not null default now());
create table public.age_rule_log (id bigint generated always as identity primary key, country text not null, old_rule jsonb, new_rule jsonb not null, reason text not null, by_user uuid, by_email text, at timestamptz not null default now());
alter table public.age_rules enable row level security; alter table public.age_rule_log enable row level security;
revoke all on public.age_rules, public.age_rule_log from anon, authenticated;
-- the cautious starting value for every country. It is our own choice, not a statement of any law.
insert into public.age_rules (country, min_account_age, consent_under, contract_under, evidence) values ('*', 13, 18, 18, 'Cautious starting value chosen by SeastackSchool on 14 December 2026. Not legal advice and not checked for any country.');

-- the rule for a country: an unconfirmed country rule may only be stricter than the starting value, never looser
create function public.age_rule(p_country text) returns jsonb language sql stable security definer set search_path to '' as $$
  select jsonb_build_object('country', coalesce(c.country, '*'), 'confirmed', coalesce(c.confirmed, false),
    'min_account_age', case when c.confirmed then coalesce(c.min_account_age, d.min_account_age) else greatest(c.min_account_age, d.min_account_age) end,
    'consent_under', case when c.confirmed then coalesce(c.consent_under, d.consent_under) else greatest(c.consent_under, d.consent_under) end,
    'contract_under', case when c.confirmed then coalesce(c.contract_under, d.contract_under) else greatest(c.contract_under, d.contract_under) end)
  from public.age_rules d left join public.age_rules c on c.country = public.country_code(p_country) where d.country = '*';
$$;
create function public.boss_age_rule(p_country text, p_min int, p_consent int, p_contract int, p_method text, p_evidence text, p_confirmed boolean, p_reason text) returns jsonb language plpgsql security definer set search_path to '' as $$
declare o public.age_rules; r public.age_rules; c text := case when btrim(p_country) = '*' then '*' else public.country_code(p_country) end;
begin
  if not public.is_boss() then raise exception 'Only the owner can change age rules' using errcode = '42501'; end if;
  if c is null then raise exception 'Choose the country from the list.'; end if;
  if char_length(btrim(coalesce(p_reason, ''))) < 5 then raise exception 'Write the reason'; end if;
  if coalesce(p_confirmed, false) and c = '*' then raise exception 'The starting value is not law and cannot be marked as confirmed'; end if;
  if coalesce(p_confirmed, false) and char_length(btrim(coalesce(p_evidence, ''))) < 20 then raise exception 'Write which lawyer confirmed this, and when'; end if;
  if c = '*' and (p_min is null or p_consent is null or p_contract is null) then raise exception 'The starting value needs all three ages'; end if;
  select * into o from public.age_rules where country = c;
  insert into public.age_rules (country, min_account_age, consent_under, contract_under, consent_method, evidence, confirmed) values (c, p_min, p_consent, p_contract, coalesce(p_method, ''), coalesce(p_evidence, ''), coalesce(p_confirmed, false))
  on conflict (country) do update set min_account_age = excluded.min_account_age, consent_under = excluded.consent_under, contract_under = excluded.contract_under, consent_method = excluded.consent_method, evidence = excluded.evidence, confirmed = excluded.confirmed, updated_at = now() returning * into r;
  insert into public.age_rule_log (country, old_rule, new_rule, reason, by_user, by_email) values (c, case when o.country is null then null else to_jsonb(o) end, to_jsonb(r), btrim(p_reason), (select auth.uid()), (select u.email from auth.users u where u.id = (select auth.uid())));
  return public.age_rule(c);
end $$;
create function public.staff_age_rules() returns jsonb language plpgsql stable security definer set search_path to '' as $$
begin
  if not public.is_admin() then raise exception 'Staff only' using errcode = '42501'; end if;
  return jsonb_build_object('rules', (select coalesce(jsonb_agg(to_jsonb(r) order by r.country), '[]') from public.age_rules r), 'log', (select coalesce(jsonb_agg(to_jsonb(x) order by x.id desc), '[]') from (select * from public.age_rule_log order by id desc limit 100) x));
end $$;
create or replace function public.gate_learner(l public.learners) returns jsonb language sql stable security definer set search_path to '' as $$
  select public.gate_party('student', l.id, l.country, 'student_registration', array[case when l.role = 'parent' then null when l.birth_year is null and l.birth_date is null then 'the date of birth'
    when public.learner_age(l.birth_date, l.birth_year) < (public.age_rule(l.country) ->> 'consent_under')::int then 'a parent''s consent (under ' || (public.age_rule(l.country) ->> 'consent_under') || ')' end]);
$$;
revoke all on function public.age_rule(text), public.boss_age_rule(text, int, int, int, text, text, boolean, text), public.staff_age_rules() from public, anon, authenticated;
grant execute on function public.boss_age_rule(text, int, int, int, text, text, boolean, text), public.staff_age_rules() to authenticated;
