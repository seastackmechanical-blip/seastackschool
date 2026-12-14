-- The owner's decisions of 14 December 2026 (hidden). Undo: supabase/rollback/20270116_owner_decisions.sql
-- 1 Country rules: his starting rules; independent schools get their own rules; regulator's source and next review date.
-- 2 Money: separate switches for new payments, refunds and payouts. Stopping new payments never stops a refund or money already owed.
-- 3 Teacher assistant: monthly allowance for a teacher and a school, kinds of draft, budget with a reserve, alerts.
-- 4 Test accounts: one switch that ends every test session at once. 5 Tuition: prerequisites and the whole compulsory commitment.
create function pg_temp.sw(f regprocedure, a text, b text) returns void language plpgsql as $$
declare d text := pg_get_functiondef(f); begin if position(a in d) = 0 then raise exception 'text not found in %: %', f, a; end if; execute replace(d, a, b); end $$;

-- ---------- 1 country rules ----------
alter table public.country_rules drop constraint country_rules_scope_check, drop constraint country_rules_check2,
  add constraint country_rules_scope_check check (scope in ('market', 'schools', 'school')),          -- independent teachers / independent schools / Seastack AI School
  add constraint country_rules_check2 check ((scope <> 'school' or activity not in ('teacher_registration','school_registration','draft_profile','public_profile','teacher_payout')) and (scope <> 'schools' or activity <> 'teacher_registration')),
  add column source text not null default '' check (char_length(source) <= 500), add column review_on date;
alter table public.education_rules drop constraint education_rules_scope_check, add constraint education_rules_scope_check check (scope in ('market', 'schools', 'school'));
select pg_temp.sw('public.country_rule_now(text,text,text,date)', '''evidence_kind'', r.evidence_kind,', '''evidence_kind'', r.evidence_kind, ''source'', r.source, ''review_on'', r.review_on,');
select pg_temp.sw('public.country_rules_load(text)', '''evidence_kind'', x.evidence_kind,', '''evidence_kind'', x.evidence_kind, ''source'', x.source, ''review_on'', x.review_on,');
select pg_temp.sw('public.country_rules_load(text)', 'unnest(array[''market'',''school'']) s', 'unnest(array[''market'',''schools'',''school'']) s');
drop function public.country_rule_propose(text,text,text,text,text,text,text,date,date);
create function public.country_rule_propose(p_country text, p_scope text, p_activity text, p_status text, p_reason text, p_evidence text, p_evidence_kind text, p_from date, p_to date, p_source text default '', p_review date default null) returns bigint language plpgsql security definer set search_path to '' as $$
declare n bigint; me text := coalesce((select email from auth.users where id = (select auth.uid())), '');
begin
  if not public.is_admin() then raise exception 'Only staff can propose a country rule' using errcode = '42501'; end if;
  if char_length(btrim(coalesce(p_reason, ''))) < 3 then raise exception 'Give the reason'; end if;
  if p_from < current_date then raise exception 'A rule cannot start in the past'; end if;
  if p_status in ('allowed','checks') and p_activity in ('paid_booking','payment_collection','teacher_payout','ai_enrolment') then
    if p_country = '*' then raise exception 'A commercial activity can be opened only for one named country'; end if;
    if p_evidence_kind not in ('statute','regulator','lawyer') or char_length(btrim(coalesce(p_evidence, ''))) < 10 then raise exception 'A commercial activity needs evidence from a law, a regulator or a lawyer'; end if;
    if char_length(btrim(coalesce(p_source, ''))) < 5 or p_review is null or p_review <= current_date then raise exception 'A commercial activity needs the source (web address or letter) and the date of the next review'; end if;
  end if;
  insert into public.country_rules (country, scope, activity, status, reason, evidence, evidence_kind, effective_from, effective_to, proposed_by, proposed_email, source, review_on)
  values (upper(btrim(p_country)), p_scope, p_activity, p_status, btrim(p_reason), btrim(coalesce(p_evidence, '')), p_evidence_kind, coalesce(p_from, current_date), p_to, (select auth.uid()), me, btrim(coalesce(p_source, '')), p_review) returning id into n;
  perform public.audit('country_rule_proposed', 'country_rule', n::text, upper(p_country) || ' ' || p_scope || ' ' || p_activity, p_reason, jsonb_build_object('status', p_status));
  return n;
end $$;
revoke all on function public.country_rule_propose(text,text,text,text,text,text,text,date,date,text,date) from public, anon, authenticated;
grant execute on function public.country_rule_propose(text,text,text,text,text,text,text,date,date,text,date) to authenticated, service_role;
insert into public.country_rules (country, scope, activity, status, reason, evidence, evidence_kind, state, decided_at, decision_reason, decision_no, proposed_email, decided_email)
select '*', v.s, v.a, v.st, v.r, 'Owner: approve country rules, 14 December 2026', 'owner', 'approved', now(), 'approve country rules', nextval('public.country_rules_no'), 'owner decision', 'owner decision' from (
  select s.s, r.a, r.st, r.r from (values
    ('browsing','allowed','Reading public pages, where the law allows it.'),
    ('student_registration','checks','After the basic legal, privacy, age, parental consent and identity checks that apply.'),
    ('teacher_registration','checks','After the basic legal, privacy, age and identity checks that apply.'),
    ('school_registration','checks','After the basic legal, privacy and identity checks that apply.'),
    ('draft_profile','draft_only','After the registration checks. Seen only by its owner and our staff.'),
    ('public_profile','review','Waits for a review of the country.'),
    ('draft_listing','draft_only','After the registration checks. Seen only by its owner and our staff.'),
    ('public_listing','review','Waits for a review of the country.'),
    ('messaging','held','Closed until the privacy and child-safety requirements are confirmed.'),
    ('free_lessons','review','Waits for a review of the country. Free teaching is not automatically outside the rules.'),
    ('paid_booking','held','Switched off until the country is approved.'),
    ('payment_collection','held','Switched off until the country is approved.'),
    ('teacher_payout','held','Switched off together with payments.')) r(a,st,r) cross join (values ('market'),('schools')) s(s)
    where not (s.s = 'schools' and r.a = 'teacher_registration') and not (s.s = 'market' and r.a = 'school_registration')
  union all select 'school', r.a, r.st, r.r from (values
    ('student_registration','checks','After the basic legal, privacy, age, parental consent and identity checks that apply.'),
    ('public_listing','review','Waits for a review of the country. No AI School course is public yet.'),
    ('messaging','held','Closed until the privacy and child-safety requirements are confirmed.'),
    ('free_lessons','review','Waits for a review of the country. Free teaching is not automatically outside the rules.'),
    ('ai_enrolment','review','Waits for a review of the country. Public enrolment stays closed.')) r(a,st,r)) v(s,a,st,r);
insert into public.education_rules (jurisdiction, scope, currency, min_tuition, min_hours, combine, only_if, evidence, evidence_kind, checked_on)
  select jurisdiction, 'schools', currency, min_tuition, min_hours, combine, only_if, evidence, evidence_kind, checked_on from public.education_rules where scope = 'market';

-- ---------- 2 money ----------
alter table public.payment_settings add column refunds_enabled boolean not null default true, add column payouts_enabled boolean not null default false;
-- only a NEW payment is checked. Refunds (a change of an old payment) and money already passed to a teacher are never touched by these switches.
create or replace function public.payment_country_check() returns trigger language plpgsql security definer set search_path to '' as $$
declare pc text := public.country_code((select t.country from public.teachers t where t.id = new.teacher_id)); sc text := case when new.school_id is null then 'market' else 'schools' end;
begin
  if not coalesce((select s.payouts_enabled from public.payment_settings s where s.id = 1), false) then raise exception 'Payments wait until teachers can be paid out.' using errcode = '42501'; end if;
  if new.school_id is not null then pc := public.country_code((select s.country from public.schools s where s.id = new.school_id)); end if;
  if not (public.country_pair_open(pc, null, sc, 'paid_booking') and public.country_pair_open(pc, null, sc, 'payment_collection') and coalesce((public.country_rule_now(pc, sc, 'teacher_payout') ->> 'open')::boolean, false)) then
    raise exception 'Payments are not open for these countries yet.' using errcode = '42501'; end if;
  return new;
end $$;
create function public.money_controls() returns jsonb language plpgsql stable security definer set search_path to '' as $$
begin
  if not public.is_admin() then raise exception 'Only staff can open this' using errcode = '42501'; end if;
  return (select jsonb_build_object('boss', public.is_boss(), 'payments', s.enabled and not s.paused, 'refunds', s.refunds_enabled, 'payouts', s.payouts_enabled, 'fee', s.fee_percent,
    'refunds_due', (select count(*) from public.payments p where p.status = 'refund_due')) from public.payment_settings s where s.id = 1);
end $$;
-- payments themselves are switched in the Payments tab (admin_set_payments_enabled). A new commission counts only for new payments: each payment keeps its own.
create function public.money_controls_save(p_refunds boolean, p_payouts boolean, p_fee integer, p_reason text) returns void language plpgsql security definer set search_path to '' as $$
declare o public.payment_settings;
begin
  if not public.is_boss() then raise exception 'Only the admin boss changes the money controls' using errcode = '42501'; end if;
  if char_length(btrim(coalesce(p_reason, ''))) < 3 then raise exception 'Give a reason for the change'; end if;
  if p_refunds is null or p_payouts is null or p_fee is null or p_fee not between 0 and 50 then raise exception 'The commission is a whole number from 0 to 50'; end if;
  select * into o from public.payment_settings where id = 1 for update;
  update public.payment_settings set refunds_enabled = p_refunds, payouts_enabled = p_payouts, fee_percent = p_fee where id = 1;
  perform public.audit('money_controls', 'payments', 'settings', 'Money controls', p_reason, jsonb_build_object('before', jsonb_build_object('refunds', o.refunds_enabled, 'payouts', o.payouts_enabled, 'fee', o.fee_percent), 'after', jsonb_build_object('refunds', p_refunds, 'payouts', p_payouts, 'fee', p_fee)));
end $$;

-- ---------- 3 teacher assistant ----------
-- ONE DRAFT = one request that came back with a complete text: the first version, a new version and a changed version each count.
-- Not counted: editing by hand, saving, sharing, a failed or refused request, a draft that was cut short.
-- Every request counts for the daily limit, and every real cost counts for the budget.
alter table public.assistant_settings add column monthly_free integer not null default 30 check (monthly_free between 0 and 10000);
create table public.assistant_models (code text primary key check (code ~ '^[a-z_]{2,20}$'), label text not null, model text not null, price_in numeric not null check (price_in >= 0), price_out numeric not null check (price_out >= 0),
  max_tokens integer not null check (max_tokens between 500 and 32000), units integer not null default 1 check (units between 1 and 20), active boolean not null default false);   -- prices: US$ for a million tokens
insert into public.assistant_models (code, label, model, price_in, price_out, max_tokens, units, active)
  select 'standard', 'Standard', s.model, s.price_in, s.price_out, s.max_output_tokens, 1, true from public.assistant_settings s where s.id = 1
  union all select 'long', 'Long', s.model, s.price_in, s.price_out, 12000, 2, false from public.assistant_settings s where s.id = 1;
create table public.assistant_allowances (kind text not null check (kind in ('teacher','school')), target uuid not null, monthly integer not null check (monthly between 0 and 100000), reason text not null, set_at timestamptz not null default now(), primary key (kind, target));
alter table public.assistant_usage add column size text not null default 'standard', add column units integer not null default 1, add column school_id uuid, add column state text not null default 'open' check (state in ('open','ok','cut','refused','failed'));
update public.assistant_usage set state = case when done then 'ok' else 'failed' end where state = 'open';
alter table public.assistant_models enable row level security; alter table public.assistant_allowances enable row level security;
revoke all on public.assistant_models, public.assistant_allowances from public, anon, authenticated;
create function public.assistant_left(p_uid uuid) returns jsonb language plpgsql stable security definer set search_path to '' as $$
declare s public.assistant_settings; sch uuid; m integer; u integer; pm integer; pl integer; d integer; m0 timestamptz := date_trunc('month', now());
begin
  select * into s from public.assistant_settings where id = 1; select school_id into sch from public.teachers where id = p_uid;
  m := coalesce((select monthly from public.assistant_allowances where kind = 'teacher' and target = p_uid), s.monthly_free);
  select coalesce(sum(units), 0) into u from public.assistant_usage where user_id = p_uid and at >= m0 and (state = 'ok' or (state = 'open' and at > now() - interval '10 minutes'));
  select monthly into pm from public.assistant_allowances where kind = 'school' and target = sch;
  if pm is not null then select greatest(pm - coalesce(sum(units), 0), 0) into pl from public.assistant_usage where school_id = sch and at >= m0 and (state = 'ok' or (state = 'open' and at > now() - interval '10 minutes')); end if;
  select count(*) into d from public.assistant_usage where user_id = p_uid and at >= date_trunc('day', now());
  return jsonb_build_object('month', m, 'used', u, 'left', least(greatest(m - u, 0), coalesce(pl, greatest(m - u, 0))), 'own_left', greatest(m - u, 0), 'school', pm, 'school_left', pl, 'tries_left', greatest(s.daily_per_teacher - d, 0), 'school_id', sch);
end $$;
drop function public.assistant_begin(uuid, text); drop function public.assistant_done(bigint, integer, integer); drop function public.assistant_settings_save(boolean, integer, numeric, text);
create function public.assistant_begin(p_uid uuid, p_kind text, p_size text default 'standard') returns jsonb language plpgsql security definer set search_path to '' as $$
declare s public.assistant_settings; k public.assistant_models; l jsonb; v_id bigint; reserve numeric;
begin
  if p_kind not in ('lesson_plan', 'worksheet') then return jsonb_build_object('blocked', 'This kind of resource is not ready yet.'); end if;
  if not public.market_on(p_uid) or not (exists (select 1 from public.teachers t where t.id = p_uid and t.status = 'approved') or exists (select 1 from public.admins a where a.user_id = p_uid)) then return jsonb_build_object('blocked', 'The assistant is for approved teachers.'); end if;
  select * into s from public.assistant_settings where id = 1 for update;     -- one at a time, so two requests cannot pass the same limit
  if not s.enabled then return jsonb_build_object('blocked', 'The assistant is switched off just now.'); end if;
  select * into k from public.assistant_models where code = coalesce(p_size, 'standard') and active;
  if k.code is null then return jsonb_build_object('blocked', 'This length is not available.'); end if;
  if exists (select 1 from public.assistant_usage where user_id = p_uid and state = 'open' and at > now() - interval '3 minutes') then return jsonb_build_object('blocked', 'Your last draft is still being written. Wait for it first.'); end if;
  l := public.assistant_left(p_uid);
  if (l ->> 'tries_left')::int < 1 then return jsonb_build_object('blocked', 'You have made too many requests today. The count starts again at midnight UTC.'); end if;
  if (l ->> 'own_left')::int < k.units then return jsonb_build_object('blocked', 'You have used your drafts for this month. You can still write and change your own materials.'); end if;
  if (l ->> 'school_left')::int < k.units then return jsonb_build_object('blocked', 'Your school has used its drafts for this month. You can still write and change your own materials.'); end if;
  reserve := round((8000 * k.price_in + k.max_tokens * k.price_out) / 1000000.0, 6);      -- the most this request can cost; replaced by the real cost
  if (select coalesce(sum(cost_usd), 0) from public.assistant_usage where at >= date_trunc('month', now())) + reserve > s.monthly_budget_usd then return jsonb_build_object('blocked', 'The assistant has reached its budget for this month.'); end if;
  insert into public.assistant_usage (user_id, kind, size, units, school_id, cost_usd) values (p_uid, p_kind, k.code, k.units, (l ->> 'school_id')::uuid, reserve) returning id into v_id;
  return jsonb_build_object('id', v_id, 'model', k.model, 'max_tokens', k.max_tokens);
end $$;
create function public.assistant_done(p_id bigint, p_in integer, p_out integer, p_state text default 'ok') returns void language plpgsql security definer set search_path to '' as $$
declare r public.assistant_usage; l jsonb; spent numeric; bud numeric; pct integer; mon text := to_char(now(), 'YYYY-MM'); b uuid; tag text;
begin
  update public.assistant_usage u set done = p_state in ('ok', 'cut'), state = p_state, tokens_in = greatest(p_in, 0), tokens_out = greatest(p_out, 0), cost_usd = round((greatest(p_in, 0) * k.price_in + greatest(p_out, 0) * k.price_out) / 1000000.0, 6)
    from public.assistant_models k where u.id = p_id and u.state = 'open' and k.code = u.size returning u.* into r;
  if r.id is null then return; end if;
  -- alerts inside the app only, once a month for each step; never an email
  l := public.assistant_left(r.user_id);
  if (l ->> 'month')::int > 0 and (l ->> 'used')::int * 5 >= (l ->> 'month')::int * 4 then tag := 'assistant-own-' || mon || '-' || r.user_id;
    perform public.notify(r.user_id, 'assistant', 'Assistant drafts left this month: ' || (l ->> 'left'), 'The count starts again on the first day of next month. You can always write your own materials.', '#/workspace', tag); update public.notifications set emailed_at = now() where dedup = tag and emailed_at is null; end if;
  select coalesce(sum(cost_usd), 0) into spent from public.assistant_usage where at >= date_trunc('month', now()); select monthly_budget_usd into bud from public.assistant_settings where id = 1;
  pct := case when bud <= 0 then 0 when spent >= bud * 0.97 then 100 when spent >= bud * 0.8 then 80 else 0 end;
  if pct > 0 then for b in select user_id from public.admins where role = 'boss' loop tag := 'assistant-budget-' || pct || '-' || mon || '-' || b;
    perform public.notify(b, 'assistant', 'The teacher assistant has used ' || round(100 * spent / bud) || '% of its budget for this month', 'It stops by itself when the budget is reached.', '#/workspace', tag); update public.notifications set emailed_at = now() where dedup = tag and emailed_at is null; end loop; end if;
end $$;
create function public.assistant_settings_save(p_enabled boolean, p_monthly integer, p_daily integer, p_budget numeric, p_reason text) returns void language plpgsql security definer set search_path to '' as $$
declare old jsonb;
begin
  if not public.is_boss() then raise exception 'Only the admin boss changes the assistant settings' using errcode = '42501'; end if;
  if char_length(btrim(coalesce(p_reason, ''))) < 3 then raise exception 'Give a reason for the change'; end if;
  if p_enabled is null or p_monthly is null or p_daily is null or p_budget is null or p_monthly not between 0 and 10000 or p_daily not between 0 and 500 or p_budget not between 0 and 1000 then raise exception 'Enter every number: drafts a month, requests a day (0 to 500) and the budget (0 to 1000)'; end if;
  select to_jsonb(s) - 'id' into old from public.assistant_settings s where id = 1;
  update public.assistant_settings set enabled = p_enabled, monthly_free = p_monthly, daily_per_teacher = p_daily, monthly_budget_usd = p_budget where id = 1;
  perform public.audit('assistant_settings', 'assistant', 'settings', 'Teacher assistant', p_reason, jsonb_build_object('before', old, 'after', (select to_jsonb(s) - 'id' from public.assistant_settings s where id = 1)));
end $$;
-- a teacher's or school's own number for a month; empty = back to the general number (teacher) or no shared limit (school)
create function public.assistant_allowance_save(p_kind text, p_target uuid, p_monthly integer, p_reason text) returns void language plpgsql security definer set search_path to '' as $$
declare old integer; nm text;
begin
  if not public.is_boss() then raise exception 'Only the admin boss changes an allowance' using errcode = '42501'; end if;
  if char_length(btrim(coalesce(p_reason, ''))) < 3 then raise exception 'Give a reason for the change'; end if;
  nm := case p_kind when 'teacher' then (select full_name from public.teachers where id = p_target) when 'school' then (select name from public.schools where id = p_target) end;
  if nm is null then raise exception 'There is no such teacher or school'; end if;
  select monthly into old from public.assistant_allowances where kind = p_kind and target = p_target;
  if p_monthly is null then delete from public.assistant_allowances where kind = p_kind and target = p_target;
  else insert into public.assistant_allowances (kind, target, monthly, reason) values (p_kind, p_target, p_monthly, btrim(p_reason)) on conflict (kind, target) do update set monthly = excluded.monthly, reason = excluded.reason, set_at = now(); end if;
  perform public.audit('assistant_allowance', 'assistant', p_target::text, nm, p_reason, jsonb_build_object('kind', p_kind, 'before', old, 'after', p_monthly));
end $$;
create function public.assistant_model_save(p_code text, p_active boolean, p_units integer, p_max_tokens integer, p_price_in numeric, p_price_out numeric, p_reason text) returns void language plpgsql security definer set search_path to '' as $$
declare old jsonb;
begin
  if not public.is_boss() then raise exception 'Only the admin boss changes the kinds of draft' using errcode = '42501'; end if;
  if char_length(btrim(coalesce(p_reason, ''))) < 3 then raise exception 'Give a reason for the change'; end if;
  select to_jsonb(m) into old from public.assistant_models m where code = p_code; if old is null then raise exception 'There is no such kind of draft'; end if;
  if p_code = 'standard' and p_active is not true then raise exception 'The standard draft stays on. Switch off the whole assistant instead.'; end if;
  update public.assistant_models set active = p_active, units = p_units, max_tokens = p_max_tokens, price_in = p_price_in, price_out = p_price_out where code = p_code;
  perform public.audit('assistant_model', 'assistant', p_code, p_code, p_reason, jsonb_build_object('before', old, 'after', (select to_jsonb(m) from public.assistant_models m where code = p_code)));
end $$;
select pg_temp.sw('public.resources_mine()', '''ai_left'', greatest(s.daily_per_teacher - (select count(*) from public.assistant_usage where user_id = me and at >= date_trunc(''day'', now())), 0), ''ai_day'', s.daily_per_teacher,',
  '''allow'', public.assistant_left(me) - ''school_id'', ''sizes'', (select jsonb_agg(jsonb_build_object(''code'', m.code, ''label'', m.label, ''units'', m.units) order by m.units, m.code) from public.assistant_models m where m.active),');
select pg_temp.sw('public.assistant_staff()', '''month_usd'',', '''models'', (select jsonb_agg(to_jsonb(m) order by m.units, m.code) from public.assistant_models m),
    ''states'', (select coalesce(jsonb_object_agg(state, n), ''{}''::jsonb) from (select state, count(*) n from public.assistant_usage where at >= date_trunc(''month'', now()) group by state) z),
    ''average_usd'', (select round(avg(cost_usd), 4) from public.assistant_usage where state = ''ok'' and at >= date_trunc(''month'', now())),
    ''people'', (select coalesce(jsonb_agg(jsonb_build_object(''kind'', ''teacher'', ''id'', t.id, ''name'', t.full_name, ''own'', a.monthly, ''left'', (public.assistant_left(t.id) ->> ''left'')::int, ''used'', (public.assistant_left(t.id) ->> ''used'')::int) order by t.full_name), ''[]''::jsonb) from public.teachers t left join public.assistant_allowances a on a.kind = ''teacher'' and a.target = t.id where t.status = ''approved''),
    ''schools'', (select coalesce(jsonb_agg(jsonb_build_object(''kind'', ''school'', ''id'', t.id, ''name'', t.name, ''own'', a.monthly) order by t.name), ''[]''::jsonb) from public.schools t left join public.assistant_allowances a on a.kind = ''school'' and a.target = t.id where t.status = ''approved''),
    ''month_usd'',');

-- ---------- 4 test accounts: one switch ----------
create table public.test_switch (id integer primary key default 1 check (id = 1), is_on boolean not null default true, changed_at timestamptz not null default now());
insert into public.test_switch default values; alter table public.test_switch enable row level security; revoke all on public.test_switch from public, anon, authenticated;
select pg_temp.sw('public.test_session_ok()', 'else exists (', 'else (select w.is_on from public.test_switch w where w.id = 1) and exists (');
select pg_temp.sw('public.test_session_begin(uuid)', 'if not public.is_test_account(p_user)', 'if not (select w.is_on from public.test_switch w where w.id = 1) then raise exception ''The test accounts are switched off'' using errcode = ''42501''; end if;
  if not public.is_test_account(p_user)');
select pg_temp.sw('public.test_accounts_mine()', '''boss'', public.is_boss(),', '''boss'', public.is_boss(), ''on'', (select w.is_on from public.test_switch w where w.id = 1),');
create function public.test_switch_set(p_on boolean, p_reason text) returns void language plpgsql security definer set search_path to '' as $$
begin
  if not public.is_boss() then raise exception 'Only the admin boss switches the test accounts' using errcode = '42501'; end if;
  if p_on is null or char_length(btrim(coalesce(p_reason, ''))) < 3 then raise exception 'Give a reason for the change'; end if;
  update public.test_switch set is_on = p_on, changed_at = now() where id = 1;
  if not p_on then delete from auth.sessions s where public.is_test_account(s.user_id); end if;       -- test accounts only, never genuine people
  perform public.audit(case when p_on then 'test_accounts_on' else 'test_accounts_off' end, 'test_account', 'all', 'All test accounts', p_reason);
end $$;

-- ---------- 5 tuition: what a student must buy in total ----------
alter table public.course_pricing add column required_prereq text[] not null default '{}', add column optional_prereq text[] not null default '{}', add column connected_paths text[] not null default '{}';
-- commitment = own price plus every compulsory course outside it, also when the student buys it separately. Empty: one of them has no price here.
select pg_temp.sw('public.pricing_totals(text,text)', 'return jsonb_build_object(''currency'', p.currency,', 'return jsonb_build_object(''required_prereq'', c.required_prereq, ''optional_prereq'', c.optional_prereq, ''connected_paths'', c.connected_paths, ''limit'', l.max_tuition,
    ''commitment'', case when (select count(*) from public.course_prices x where x.code = any(c.required_prereq) and x.region = p_region and x.currency = p.currency) = cardinality(c.required_prereq)
      then own + coalesce((select sum(x.regular + x.fee_exam + x.fee_platform + x.fee_materials + x.fee_upgrade) from public.course_prices x where x.code = any(c.required_prereq) and x.region = p_region and x.currency = p.currency), 0) end, ''currency'', p.currency,');
select pg_temp.sw('public.pricing_problems(text,text)', 'if c.regulatory = ''blocked'' then', 'if cardinality(c.required_prereq) > 0 and c.regulatory <> ''cleared'' then
    if z ->> ''commitment'' is null then out := out || ''A compulsory course has no price here, so the whole commitment is not known.''::text;
    elsif l.max_tuition is not null and p.currency = l.currency and (z ->> ''commitment'')::numeric > l.max_tuition then out := out || format(''With the compulsory courses bought separately, a student must pay %s %s, above our limit of %s: a question for the lawyer.'', z ->> ''commitment'', l.currency, l.max_tuition); end if; end if;
  if c.regulatory = ''blocked'' then');
-- kept as a warning for every path, whatever its kind and tuition (one program is already a problem, not only a warning)
select pg_temp.sw('public.pricing_warnings(text,text)', 'union all select ''The legal threshold', 'union all select format(''Bought one by one, the courses of this path cost %s %s. That is above our limit of %s, also when the path itself costs less.'', z.t ->> ''ref_sum'', l.currency, l.max_tuition) from public.course_pricing c join public.course_limits l on l.jurisdiction = c.jurisdiction cross join lateral (select public.pricing_totals(p_code, p_region) t) z where c.code = p_code and cardinality(c.bundle_of) > 0 and (z.t ->> ''ref_sum'')::numeric > l.max_tuition
    union all select ''The legal threshold');
select pg_temp.sw('public.pricing_load()', '''warnings'', public.pricing_warnings(p.code, p.region)', '''warnings'', public.pricing_warnings(p.code, p.region), ''totals'', public.pricing_totals(p.code, p.region)');
create function public.pricing_prereq_save(p_code text, p_required text[], p_optional text[], p_connected text[], p_reason text) returns void language plpgsql security definer set search_path to '' as $$
declare r text[] := array(select distinct x from unnest(coalesce(p_required, '{}')) x where x <> ''); o text[] := array(select distinct x from unnest(coalesce(p_optional, '{}')) x where x <> ''); k text[] := array(select distinct x from unnest(coalesce(p_connected, '{}')) x where x <> ''); old jsonb; b text[];
begin
  if not public.is_boss() then raise exception 'Only the admin boss changes the prerequisites' using errcode = '42501'; end if;
  if char_length(btrim(coalesce(p_reason, ''))) < 3 then raise exception 'Give a reason for the change'; end if;
  select jsonb_build_object('required', required_prereq, 'optional', optional_prereq, 'connected', connected_paths), bundle_of into old, b from public.course_pricing where code = p_code; if old is null then raise exception 'There is no such course'; end if;
  if p_code = any(r || o || k) or r && o or (r || o) && b then raise exception 'A course is listed twice, or is already part of this path'; end if;
  if exists (select 1 from unnest(r || o || k) x where not exists (select 1 from public.course_pricing c where c.code = x)) then raise exception 'One of these codes is not in the register'; end if;
  if exists (select 1 from public.course_pricing c where c.code = any(k) and cardinality(c.bundle_of) = 0) then raise exception 'A connected path must be a path, not a course'; end if;
  update public.course_pricing set required_prereq = r, optional_prereq = o, connected_paths = k, updated_at = now() where code = p_code;
  update public.course_prices p set status = 'compliance', updated_at = now() where p.code = p_code and p.status in ('owner', 'published') and cardinality(public.pricing_problems(p.code, p.region)) > 0;
  perform public.audit('course_prereq', 'course_price', p_code, p_code, p_reason, jsonb_build_object('before', old, 'after', jsonb_build_object('required', r, 'optional', o, 'connected', k)));
end $$;
revoke all on function public.money_controls(), public.money_controls_save(boolean,boolean,integer,text), public.assistant_left(uuid), public.assistant_begin(uuid,text,text), public.assistant_done(bigint,integer,integer,text), public.assistant_settings_save(boolean,integer,integer,numeric,text), public.assistant_allowance_save(text,uuid,integer,text), public.assistant_model_save(text,boolean,integer,integer,numeric,numeric,text), public.test_switch_set(boolean,text), public.pricing_prereq_save(text,text[],text[],text[],text) from public, anon, authenticated;
grant execute on function public.money_controls(), public.money_controls_save(boolean,boolean,integer,text), public.assistant_settings_save(boolean,integer,integer,numeric,text), public.assistant_allowance_save(text,uuid,integer,text), public.assistant_model_save(text,boolean,integer,integer,numeric,numeric,text), public.test_switch_set(boolean,text), public.pricing_prereq_save(text,text[],text[],text[],text) to authenticated, service_role;
grant execute on function public.assistant_begin(uuid,text,text), public.assistant_done(bigint,integer,integer,text) to service_role;
