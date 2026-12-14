-- Which activity is open in which country, separately for the marketplace and for Seastack AI School (hidden, 14 Dec 2026).
-- One row = one proposal. Rows are never changed after the decision and never deleted, so the table is also the approval history.
-- Staff propose with a reason and evidence; only the admin boss approves. Closing (hold) works at once.
-- FAIL CLOSED: no approved rule in effect = closed. "Not set", "review", "held", "not allowed" and an expired rule = closed.
-- The five commercial activities can be opened only for one named country, and only with evidence from a law, a regulator or a lawyer.
-- Nothing here opens anything: payments need this AND the payment switch. No page for the public reads these tables.
-- Undo: supabase/rollback/20270115_country_rules.sql
create table public.country_rules (
  id bigint generated always as identity primary key,
  country text not null check (country = '*' or country ~ '^[A-Z]{2}$'),            -- '*' = every country without its own rule
  scope text not null check (scope in ('market', 'school')),                        -- independent teachers and schools / Seastack AI School
  activity text not null check (activity in ('browsing','student_registration','teacher_registration','school_registration','draft_profile','public_profile','draft_listing','public_listing','messaging','free_lessons','paid_booking','payment_collection','teacher_payout','ai_enrolment')),
  status text not null check (status in ('allowed','checks','draft_only','review','held','not_allowed','not_set')),
  reason text not null check (char_length(btrim(reason)) between 3 and 1000),       -- why it is open or restricted
  evidence text not null default '' check (char_length(evidence) <= 2000),          -- law and section, guidance page, letter of the lawyer
  evidence_kind text not null default 'none' check (evidence_kind in ('statute','regulator','lawyer','owner','ai_view','none')),
  effective_from date not null default current_date, effective_to date,
  state text not null default 'proposed' check (state in ('proposed','approved','refused')),
  proposed_by uuid, proposed_email text not null default '', proposed_at timestamptz not null default now(),
  decided_by uuid, decided_email text not null default '', decided_at timestamptz, decision_reason text not null default '', decision_no bigint,
  check (effective_to is null or effective_to >= effective_from),
  check (status <> 'draft_only' or activity in ('draft_profile','draft_listing','public_profile','public_listing')),
  check (scope = 'market' or activity not in ('teacher_registration','school_registration','draft_profile','public_profile','teacher_payout')),
  check (scope = 'school' or activity <> 'ai_enrolment'),
  constraint country_rules_commercial check (not (status in ('allowed','checks') and activity in ('paid_booking','payment_collection','teacher_payout','ai_enrolment')
    and (country = '*' or evidence_kind not in ('statute','regulator','lawyer') or char_length(btrim(evidence)) < 10))));
create sequence public.country_rules_no;
create index on public.country_rules (country, scope, activity, decision_no desc);
-- the training laws of a place: what makes a course regulated. Empty numbers mean "we do not know", never "no rule".
create table public.education_rules (
  jurisdiction text not null check (jurisdiction ~ '^[A-Z]{2}(-[A-Z]{2,3})?$'), scope text not null check (scope in ('market', 'school')),
  currency text check (currency ~ '^[A-Z]{3}$'), min_tuition numeric check (min_tuition > 0), min_hours numeric check (min_hours > 0),
  combine text not null default 'both' check (combine in ('both','either')), only_if text not null default '',
  evidence text not null default '', evidence_kind text not null default 'none' check (evidence_kind in ('statute','regulator','lawyer','owner','ai_view','none')),
  lawyer_confirmed text not null default '', checked_on date, updated_at timestamptz not null default now(), primary key (jurisdiction, scope));
alter table public.country_rules enable row level security; alter table public.education_rules enable row level security;
revoke all on public.country_rules, public.education_rules from public, anon, authenticated; revoke all on sequence public.country_rules_no from public, anon, authenticated;
-- the rule in effect: the last decision counts, so a new hold also stops an opening that was approved earlier for a later day
create function public.country_rule_now(p_country text, p_scope text, p_activity text, p_on date default current_date) returns jsonb language plpgsql stable security definer set search_path to '' as $$
declare r public.country_rules; c text := upper(btrim(coalesce(p_country, ''))); op boolean;
begin
  if p_activity in ('paid_booking','payment_collection','teacher_payout','ai_enrolment') and c !~ '^[A-Z]{2}$' then
    return jsonb_build_object('open', false, 'status', 'not_set', 'reason', 'The country is not known.', 'from', null); end if;
  select * into r from public.country_rules x where x.country = c and x.scope = p_scope and x.activity = p_activity and x.state = 'approved' and x.effective_from <= p_on order by x.decision_no desc limit 1;
  if r.id is null then select * into r from public.country_rules x where x.country = '*' and x.scope = p_scope and x.activity = p_activity and x.state = 'approved' and x.effective_from <= p_on order by x.decision_no desc limit 1; end if;
  if r.id is null then return jsonb_build_object('open', false, 'status', 'not_set', 'reason', 'Nobody has decided yet.', 'from', null); end if;
  op := r.status in ('allowed', 'checks') or (r.status = 'draft_only' and r.activity in ('draft_profile', 'draft_listing'));
  if r.effective_to < p_on then return jsonb_build_object('open', false, 'status', r.status, 'expired', true, 'reason', 'The rule ended on ' || r.effective_to || ' and has not been renewed.', 'from', r.country, 'id', r.id); end if;
  return jsonb_build_object('open', op, 'checks', r.status = 'checks', 'status', r.status, 'reason', r.reason, 'evidence', r.evidence, 'evidence_kind', r.evidence_kind, 'from', r.country, 'id', r.id, 'effective_from', r.effective_from, 'effective_to', r.effective_to, 'decided_at', r.decided_at, 'decided_by', r.decided_email);
end $$;
-- a lesson between two countries needs both
create function public.country_pair_open(p_provider text, p_student text, p_scope text, p_activity text) returns boolean language sql stable security definer set search_path to '' as $$
  select coalesce((public.country_rule_now(p_provider, p_scope, p_activity) ->> 'open')::boolean, false) and coalesce((public.country_rule_now(p_student, p_scope, p_activity) ->> 'open')::boolean, false);
$$;
create function public.country_code(p text) returns text language sql immutable set search_path to '' as $$
  select case when upper(btrim(p)) ~ '^[A-Z]{2}$' then upper(btrim(p)) else case lower(btrim(p)) when 'canada' then 'CA' when 'nigeria' then 'NG' when 'united states' then 'US' when 'usa' then 'US' when 'united kingdom' then 'GB' else null end end;
$$;
create function public.country_rules_load(p_country text default '*') returns jsonb language plpgsql stable security definer set search_path to '' as $$
declare c text := upper(btrim(coalesce(p_country, '*')));
begin
  if not public.is_admin() then raise exception 'Only staff can open the country rules' using errcode = '42501'; end if;
  return jsonb_build_object('boss', public.is_boss(), 'country', c,
    'now', (select jsonb_object_agg(s || ':' || a, case when c = '*' then (select jsonb_build_object('open', x.status in ('allowed','checks') or (x.status = 'draft_only' and a in ('draft_profile','draft_listing')), 'status', x.status, 'reason', x.reason, 'evidence', x.evidence, 'evidence_kind', x.evidence_kind, 'from', '*', 'effective_from', x.effective_from, 'effective_to', x.effective_to, 'decided_at', x.decided_at, 'decided_by', x.decided_email)
        from public.country_rules x where x.country = '*' and x.scope = s and x.activity = a and x.state = 'approved' and x.effective_from <= current_date order by x.decision_no desc limit 1) else public.country_rule_now(c, s, a) end)
      from unnest(array['market','school']) s, unnest(array['browsing','student_registration','teacher_registration','school_registration','draft_profile','public_profile','draft_listing','public_listing','messaging','free_lessons','paid_booking','payment_collection','teacher_payout','ai_enrolment']) a),
    'waiting', (select coalesce(jsonb_agg(to_jsonb(x) - 'proposed_by' - 'decided_by' order by x.id), '[]'::jsonb) from public.country_rules x where x.state = 'proposed'),
    'history', (select coalesce(jsonb_agg(to_jsonb(x) - 'proposed_by' - 'decided_by' order by x.decision_no desc), '[]'::jsonb) from (select * from public.country_rules where state <> 'proposed' and country = c order by decision_no desc limit 100) x),
    'countries', (select coalesce(jsonb_agg(distinct x.country), '[]'::jsonb) from public.country_rules x where x.country <> '*'),
    'education', (select coalesce(jsonb_agg(to_jsonb(e) order by e.jurisdiction, e.scope), '[]'::jsonb) from public.education_rules e where c = '*' or split_part(e.jurisdiction, '-', 1) = c));
end $$;
create function public.country_rule_propose(p_country text, p_scope text, p_activity text, p_status text, p_reason text, p_evidence text, p_evidence_kind text, p_from date, p_to date) returns bigint language plpgsql security definer set search_path to '' as $$
declare n bigint; me text := coalesce((select email from auth.users where id = (select auth.uid())), '');
begin
  if not public.is_admin() then raise exception 'Only staff can propose a country rule' using errcode = '42501'; end if;
  if char_length(btrim(coalesce(p_reason, ''))) < 3 then raise exception 'Give the reason'; end if;
  if p_from < current_date then raise exception 'A rule cannot start in the past'; end if;
  if p_status in ('allowed','checks') and p_activity in ('paid_booking','payment_collection','teacher_payout','ai_enrolment') then
    if p_country = '*' then raise exception 'A commercial activity can be opened only for one named country'; end if;
    if p_evidence_kind not in ('statute','regulator','lawyer') or char_length(btrim(coalesce(p_evidence, ''))) < 10 then raise exception 'A commercial activity needs evidence from a law, a regulator or a lawyer'; end if;
  end if;
  insert into public.country_rules (country, scope, activity, status, reason, evidence, evidence_kind, effective_from, effective_to, proposed_by, proposed_email)
  values (upper(btrim(p_country)), p_scope, p_activity, p_status, btrim(p_reason), btrim(coalesce(p_evidence, '')), p_evidence_kind, coalesce(p_from, current_date), p_to, (select auth.uid()), me) returning id into n;
  perform public.audit('country_rule_proposed', 'country_rule', n::text, upper(p_country) || ' ' || p_scope || ' ' || p_activity, p_reason, jsonb_build_object('status', p_status));
  return n;
end $$;
create function public.country_rule_decide(p_id bigint, p_approve boolean, p_reason text) returns void language plpgsql security definer set search_path to '' as $$
declare r public.country_rules;
begin
  if not public.is_boss() then raise exception 'Only the admin boss decides on a country rule' using errcode = '42501'; end if;
  if p_approve is null or char_length(btrim(coalesce(p_reason, ''))) < 3 then raise exception 'Give the reason for the decision'; end if;
  select * into r from public.country_rules where id = p_id for update;
  if r.id is null or r.state <> 'proposed' then raise exception 'This proposal is not waiting any more'; end if;
  update public.country_rules set state = case when p_approve then 'approved' else 'refused' end, decided_by = (select auth.uid()), decided_at = now(), decision_reason = btrim(p_reason), decision_no = nextval('public.country_rules_no'),
    decided_email = coalesce((select email from auth.users where id = (select auth.uid())), '') where id = p_id;
  perform public.audit(case when p_approve then 'country_rule_approved' else 'country_rule_refused' end, 'country_rule', p_id::text, r.country || ' ' || r.scope || ' ' || r.activity, p_reason, jsonb_build_object('status', r.status));
end $$;
-- a decided row stays as it is
create function public.country_rules_locked() returns trigger language plpgsql set search_path to '' as $$
begin if tg_op = 'DELETE' or old.state <> 'proposed' then raise exception 'Decided country rules stay in the history. Make a new one.'; end if; return new; end $$;
create trigger country_rules_locked before update or delete on public.country_rules for each row execute function public.country_rules_locked();
-- second lock on money, next to the payment switch: both countries must be open. A student's country is not recorded yet, so no payment can pass today.
create function public.payment_country_check() returns trigger language plpgsql security definer set search_path to '' as $$
declare pc text := public.country_code((select t.country from public.teachers t where t.id = new.teacher_id));
begin
  if not (public.country_pair_open(pc, null, 'market', 'paid_booking') and public.country_pair_open(pc, null, 'market', 'payment_collection')) then
    raise exception 'Payments are not open for these countries yet.' using errcode = '42501'; end if;
  return new;
end $$;
create trigger payment_country_check before insert on public.payments for each row execute function public.payment_country_check();
revoke all on function public.country_rule_now(text,text,text,date), public.country_pair_open(text,text,text,text), public.country_code(text), public.country_rules_load(text), public.country_rule_propose(text,text,text,text,text,text,text,date,date), public.country_rule_decide(bigint,boolean,text), public.country_rules_locked(), public.payment_country_check() from public, anon, authenticated;
grant execute on function public.country_rules_load(text), public.country_rule_propose(text,text,text,text,text,text,text,date,date), public.country_rule_decide(bigint,boolean,text) to authenticated, service_role;
grant execute on function public.country_rule_now(text,text,text,date), public.country_pair_open(text,text,text,text) to service_role;
-- the owner's starting policy for every country without its own rule. What he has not named is "not set", which is closed.
insert into public.country_rules (country, scope, activity, status, reason, evidence, evidence_kind, state, decided_at, decision_reason, decision_no, proposed_email, decided_email)
select '*', v.s, v.a, v.st, v.r, v.e, v.k, 'approved', now(), 'Starting policy of 14 December 2026', nextval('public.country_rules_no'), 'starting policy', 'starting policy' from (values
  ('market','browsing','allowed','Reading public pages.','Owner decision of 14 December 2026','owner'),
  ('market','student_registration','not_set','The owner has not decided yet.','','none'),
  ('market','teacher_registration','checks','After basic legal and privacy checks.','Owner decision of 14 December 2026','owner'),
  ('market','school_registration','not_set','The owner has not decided yet.','','none'),
  ('market','draft_profile','draft_only','A draft is seen only by its owner and our staff.','Owner decision of 14 December 2026','owner'),
  ('market','public_profile','review','Needs a review of the country.','Owner decision of 14 December 2026','owner'),
  ('market','draft_listing','draft_only','A draft is seen only by its owner and our staff.','Owner decision of 14 December 2026','owner'),
  ('market','public_listing','not_set','Possibly regulated courses stay unpublished. The owner has not decided yet on ordinary courses.','Owner decision of 14 December 2026','owner'),
  ('market','messaging','not_set','The owner has not decided yet.','','none'),
  ('market','free_lessons','not_set','The owner has not decided yet.','','none'),
  ('market','paid_booking','review','Needs approval of the country.','Owner decision of 14 December 2026','owner'),
  ('market','payment_collection','held','Closed until commercial compliance is confirmed.','Owner decision of 14 December 2026','owner'),
  ('market','teacher_payout','held','Closed together with payments.','Owner decision of 14 December 2026','owner'),
  ('school','browsing','allowed','Reading public pages.','Owner decision of 14 December 2026','owner'),
  ('school','student_registration','not_set','The owner has not decided yet.','','none'),
  ('school','draft_listing','draft_only','Courses in preparation, seen only by staff.','Owner decision of 14 December 2026','owner'),
  ('school','public_listing','held','No AI School course is public yet.','Owner decision of 13 December 2026','owner'),
  ('school','messaging','not_set','The owner has not decided yet.','','none'),
  ('school','free_lessons','not_set','The owner has not decided yet.','','none'),
  ('school','paid_booking','held','No paid AI School course yet.','Owner decision of 13 December 2026','owner'),
  ('school','payment_collection','held','Closed until commercial compliance is confirmed.','Owner decision of 14 December 2026','owner'),
  ('school','ai_enrolment','held','Public enrolment is closed everywhere.','Owner decision of 13 December 2026','owner')) v(s,a,st,r,e,k);
insert into public.education_rules (jurisdiction, scope, currency, min_tuition, min_hours, combine, only_if, evidence, evidence_kind, checked_on)
select 'CA-BC', s, 'CAD', 4000, 40, 'both', 'Career-related program', 'Private Training Act s. 2; Private Training Regulation s. 4. Read by the AI, not confirmed by a lawyer.', 'statute', date '2026-12-14' from unnest(array['market','school']) s;
