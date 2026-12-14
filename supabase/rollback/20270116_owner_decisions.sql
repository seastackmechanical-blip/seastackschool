-- Undo of 20270116_owner_decisions.sql. The owner's starting rules of 14 December, allowances, kinds of draft and prerequisites recorded by it are lost: save them first.
drop function public.country_rule_propose(text,text,text,text,text,text,text,date,date,text,date); drop function public.money_controls(); drop function public.money_controls_save(boolean,boolean,integer,text);
drop function public.assistant_begin(uuid,text,text); drop function public.assistant_done(bigint,integer,integer,text); drop function public.assistant_settings_save(boolean,integer,integer,numeric,text); drop function public.assistant_allowance_save(text,uuid,integer,text);
drop function public.assistant_model_save(text,boolean,integer,integer,numeric,numeric,text); drop function public.test_switch_set(boolean,text); drop function public.pricing_prereq_save(text,text[],text[],text[],text);
CREATE OR REPLACE FUNCTION public.assistant_begin(p_uid uuid, p_kind text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare s public.assistant_settings; v_id bigint;
begin
  if p_kind not in ('lesson_plan', 'worksheet') then return jsonb_build_object('blocked', 'This kind of resource is not ready yet.'); end if;
  if not public.market_on(p_uid) or not (exists (select 1 from public.teachers t where t.id = p_uid and t.status = 'approved') or exists (select 1 from public.admins a where a.user_id = p_uid)) then return jsonb_build_object('blocked', 'The assistant is for approved teachers.'); end if;
  select * into s from public.assistant_settings where id = 1 for update;
  if not s.enabled then return jsonb_build_object('blocked', 'The assistant is switched off just now.'); end if;
  if (select count(*) from public.assistant_usage where user_id = p_uid and at >= date_trunc('day', now())) >= s.daily_per_teacher then return jsonb_build_object('blocked', 'You have used today''s drafts. The count starts again at midnight UTC.'); end if;
  if (select coalesce(sum(cost_usd), 0) from public.assistant_usage where at >= date_trunc('month', now())) >= s.monthly_budget_usd then return jsonb_build_object('blocked', 'The assistant has reached its budget for this month.'); end if;
  insert into public.assistant_usage (user_id, kind) values (p_uid, p_kind) returning id into v_id;
  return jsonb_build_object('id', v_id, 'model', s.model, 'max_tokens', s.max_output_tokens);
end $function$
;
CREATE OR REPLACE FUNCTION public.assistant_done(p_id bigint, p_in integer, p_out integer)
 RETURNS void
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
  update public.assistant_usage u set done = true, tokens_in = greatest(p_in, 0), tokens_out = greatest(p_out, 0),
    cost_usd = round((greatest(p_in, 0) * s.price_in + greatest(p_out, 0) * s.price_out) / 1000000.0, 6)
  from public.assistant_settings s where u.id = p_id and s.id = 1;
$function$
;
CREATE OR REPLACE FUNCTION public.assistant_settings_save(p_enabled boolean, p_daily integer, p_budget numeric, p_reason text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare old jsonb;
begin
  if not public.is_boss() then raise exception 'Only the admin boss changes the assistant settings' using errcode = '42501'; end if;
  if char_length(btrim(coalesce(p_reason, ''))) < 3 then raise exception 'Give a reason for the change'; end if;
  select to_jsonb(s) - 'id' into old from public.assistant_settings s where id = 1;
  update public.assistant_settings set enabled = p_enabled, daily_per_teacher = p_daily, monthly_budget_usd = p_budget where id = 1;
  perform public.audit('assistant_settings', 'assistant', 'settings', 'Teacher assistant', p_reason, jsonb_build_object('before', old, 'after', (select to_jsonb(s) - 'id' from public.assistant_settings s where id = 1)));
end $function$
;
CREATE OR REPLACE FUNCTION public.assistant_staff()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if not public.is_admin() then raise exception 'Only staff can open this' using errcode = '42501'; end if;
  return jsonb_build_object('boss', public.is_boss(), 'settings', (select to_jsonb(s) - 'id' from public.assistant_settings s where id = 1),
    'month_usd', (select coalesce(sum(cost_usd), 0) from public.assistant_usage where at >= date_trunc('month', now())),
    'month_drafts', (select count(*) from public.assistant_usage where not public.is_test_account(user_id) and at >= date_trunc('month', now())), 'month_failed', (select count(*) from public.assistant_usage where not public.is_test_account(user_id) and at >= date_trunc('month', now()) and not done),
    'teachers', (select count(distinct user_id) from public.assistant_usage where not public.is_test_account(user_id) and at >= date_trunc('month', now())),
    'by_kind', (select coalesce(jsonb_object_agg(kind, n), '{}'::jsonb) from (select kind, count(*) n from public.assistant_usage where not public.is_test_account(user_id) and at >= date_trunc('month', now()) group by kind) k),
    'resources', (select count(*) from public.teacher_resources where not public.is_test_account(teacher_id)), 'shared', (select count(distinct x.resource_id) from public.teacher_resource_shares x join public.teacher_resources y on y.id = x.resource_id where not public.is_test_account(y.teacher_id)));
end $function$
;
CREATE OR REPLACE FUNCTION public.country_rule_now(p_country text, p_scope text, p_activity text, p_on date DEFAULT CURRENT_DATE)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
end $function$
;
CREATE OR REPLACE FUNCTION public.country_rule_propose(p_country text, p_scope text, p_activity text, p_status text, p_reason text, p_evidence text, p_evidence_kind text, p_from date, p_to date)
 RETURNS bigint
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
end $function$
;
CREATE OR REPLACE FUNCTION public.country_rules_load(p_country text DEFAULT '*'::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
end $function$
;
CREATE OR REPLACE FUNCTION public.payment_country_check()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare pc text := public.country_code((select t.country from public.teachers t where t.id = new.teacher_id));
begin
  if not (public.country_pair_open(pc, null, 'market', 'paid_booking') and public.country_pair_open(pc, null, 'market', 'payment_collection')) then
    raise exception 'Payments are not open for these countries yet.' using errcode = '42501'; end if;
  return new;
end $function$
;
CREATE OR REPLACE FUNCTION public.pricing_load()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if not public.is_admin() then raise exception 'Only staff can open tuition' using errcode = '42501'; end if;
  return jsonb_build_object('boss', public.is_boss(),
    'limits', (select coalesce(jsonb_agg(to_jsonb(l) order by l.jurisdiction), '[]'::jsonb) from public.course_limits l),
    'courses', (select coalesce(jsonb_agg(to_jsonb(c) || jsonb_build_object('prices', (select coalesce(jsonb_agg(to_jsonb(p) - 'updated_by' || jsonb_build_object('problems', public.pricing_problems(p.code, p.region), 'warnings', public.pricing_warnings(p.code, p.region)) order by p.region), '[]'::jsonb) from public.course_prices p where p.code = c.code)) order by c.code), '[]'::jsonb) from public.course_pricing c),
    'history', (select coalesce(jsonb_agg(jsonb_build_object('at', a.at, 'who', a.actor_email, 'action', a.action, 'course', a.target_id, 'reason', a.reason, 'detail', a.detail) order by a.at desc), '[]'::jsonb) from (select * from public.staff_audit where target_kind = 'course_price' order by at desc limit 200) a));
end $function$
;
CREATE OR REPLACE FUNCTION public.pricing_problems(p_code text, p_region text)
 RETURNS text[]
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare c public.course_pricing; p public.course_prices; l public.course_limits; out text[] := '{}'; h numeric; t numeric; r text; path boolean; over_h boolean; over_t boolean; z jsonb; one_program boolean; unsure boolean; s numeric;
begin
  select * into c from public.course_pricing where code = p_code; select * into p from public.course_prices where code = p_code and region = p_region;
  if c.code is null or p.code is null then return array['There is no price for this course and region.']; end if;
  select * into l from public.course_limits where jurisdiction = c.jurisdiction;
  z := public.pricing_totals(p_code, p_region);
  path := cardinality(c.bundle_of) > 0; h := c.hours; r := coalesce(case when path then l.path_rule else l.rule end, 'each');
  one_program := path and c.connection in ('integrated', 'qualification'); unsure := path and c.connection in ('not_assessed', 'prerequisite', 'bundled'); s := (z ->> 'ref_sum')::numeric;
  if one_program then h := greatest(h, (select coalesce(sum(x.hours), 0) from public.course_pricing x where x.code in (select distinct unnest(c.bundle_of)))); end if;
  t := (z ->> 'ref_assessed')::numeric;
  over_h := l.max_hours is not null and h > l.max_hours; over_t := l.max_tuition is not null and t is not null and t > l.max_tuition;
  if r in ('each', 'review') then
    if over_h then out := out || format('%s instructional hours is above our limit of %s.', h, l.max_hours); end if;
    if over_t then out := out || format('Tuition %s %s is above our limit of %s.', t, l.currency, l.max_tuition); end if;
  elsif r = 'both' then
    if over_h and over_t then out := out || format('%s hours and tuition %s %s are both above our limits of %s hours and %s.', h, t, l.currency, l.max_hours, l.max_tuition); end if;
  elsif over_t then out := out || format('Tuition %s %s is above our limit of %s.', t, l.currency, l.max_tuition);
  end if;
  if l.max_tuition is not null and not (z ->> 'fx_ok')::boolean and c.regulatory <> 'cleared' then out := out || format('The price is in %s and the limit is in %s: enter a current exchange rate, or compliance must clear it.', p.currency, l.currency); end if;
  if path and r <> 'review' and (one_program or unsure) and coalesce((z ->> 'courses_priced')::int, 0) < (z ->> 'courses_in_path')::int and c.regulatory <> 'cleared' then
    out := out || format('Only %s of the %s courses in this path have a price in %s: the added-up tuition is not complete, compliance must look at it.', coalesce((z ->> 'courses_priced')::int, 0), z ->> 'courses_in_path', p.currency); end if;
  if path and r = 'review' and c.regulatory <> 'cleared' then out := out || 'This is a bundle of courses: compliance must clear it.'::text; end if;
  if path and c.connection = 'not_assessed' and c.regulatory <> 'cleared' then out := out || 'Nobody has assessed yet whether the courses in this path are one program.'::text; end if;
  if unsure and l.max_tuition is not null and s > l.max_tuition and c.regulatory <> 'cleared' then out := out || format('Bought one by one the courses cost %s %s, above our limit of %s. Whether they count as one program is uncertain: a question for the lawyer.', s, l.currency, l.max_tuition); end if;
  if c.regulatory = 'blocked' then out := out || 'Compliance has blocked this course.'::text; end if;
  if p_region <> split_part(c.jurisdiction, '-', 1) and c.regulatory <> 'cleared' then out := out || format('Region %s is outside %s: a review for that country is needed.', p_region, c.jurisdiction); end if;
  return out;
end $function$
;
CREATE OR REPLACE FUNCTION public.pricing_totals(p_code text, p_region text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare c public.course_pricing; p public.course_prices; l public.course_limits; own numeric; s numeric; n int; m int; t numeric; fx boolean; ref numeric;
begin
  select * into c from public.course_pricing where code = p_code; select * into p from public.course_prices where code = p_code and region = p_region;
  if c.code is null or p.code is null then return null; end if;
  select * into l from public.course_limits where jurisdiction = c.jurisdiction;
  own := p.regular + p.fee_exam + p.fee_platform + p.fee_materials + p.fee_upgrade; t := own;
  if cardinality(c.bundle_of) > 0 then
    select sum(x.regular + x.fee_exam + x.fee_platform + x.fee_materials + x.fee_upgrade), count(*) into s, n from public.course_prices x
      where x.code in (select distinct unnest(c.bundle_of)) and x.region = p_region and x.currency = p.currency;
    m := (select count(distinct u) from unnest(c.bundle_of) u);
    if c.connection in ('integrated', 'qualification') then t := greatest(own, coalesce(s, 0)); end if;   -- added up only when the courses are one program
  end if;
  fx := l.currency is not null and p.currency <> l.currency;
  if fx and p.fx_rate is not null and p.fx_date is not null and p.fx_date >= current_date - coalesce(l.fx_max_age_days, 30) and p.fx_date <= current_date then
    ref := round(t * p.fx_rate * (1 + coalesce(l.fx_margin_percent, 10) / 100.0), 2); end if;
  return jsonb_build_object('currency', p.currency, 'advertised', p.regular, 'fees', own - p.regular, 'own_total', own, 'courses_sum', s, 'courses_priced', n, 'courses_in_path', m, 'connection', case when cardinality(c.bundle_of) > 0 then c.connection end,
    'ref_sum', case when fx then round(s * p.fx_rate * (1 + coalesce(l.fx_margin_percent, 10) / 100.0), 2) else s end,
    'assessed', t, 'foreign', fx, 'ref_currency', l.currency, 'ref_assessed', case when fx then ref else t end, 'fx_ok', (not fx) or ref is not null);
end $function$
;
CREATE OR REPLACE FUNCTION public.pricing_warnings(p_code text, p_region text)
 RETURNS text[]
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select coalesce(array_agg(w), '{}') from (
    select format('%s hours is close to our limit of %s.', c.hours, l.max_hours) w from public.course_pricing c join public.course_limits l on l.jurisdiction = c.jurisdiction where c.code = p_code and c.hours <= l.max_hours and c.hours >= l.max_hours * l.warn_percent / 100.0
    union all select format('Tuition %s is close to our limit of %s.', p.regular, l.max_tuition) from public.course_pricing c join public.course_limits l on l.jurisdiction = c.jurisdiction join public.course_prices p on p.code = c.code and p.region = p_region where c.code = p_code and p.currency = l.currency and p.regular <= l.max_tuition and p.regular >= l.max_tuition * l.warn_percent / 100.0
    union all select 'The legal threshold has not been confirmed by a lawyer.' from public.course_pricing c join public.course_limits l on l.jurisdiction = c.jurisdiction where c.code = p_code and not l.verified) q;
$function$
;
CREATE OR REPLACE FUNCTION public.resources_mine()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare me uuid := auth.uid(); s public.assistant_settings;
begin
  if me is null or not public.workspace_teacher() then raise exception 'The workspace is for approved teachers.'; end if;
  select * into s from public.assistant_settings where id = 1;
  return jsonb_build_object('ai', s.enabled, 'ai_left', greatest(s.daily_per_teacher - (select count(*) from public.assistant_usage where user_id = me and at >= date_trunc('day', now())), 0), 'ai_day', s.daily_per_teacher,
    'classes', (select coalesce(jsonb_agg(jsonb_build_object('id', c.id, 'title', c.title) order by c.title), '[]'::jsonb) from public.classes c where c.teacher_id = me),
    'list', (select coalesce(jsonb_agg(jsonb_build_object('id', r.id, 'kind', r.kind, 'title', r.title, 'body', r.body, 'folder', r.folder, 'language', r.language, 'made_by', r.made_by, 'approved', r.approved, 'updated', r.updated_at,
        'classes', (select coalesce(jsonb_agg(x.class_id), '[]'::jsonb) from public.teacher_resource_shares x where x.resource_id = r.id)) order by r.folder, r.title), '[]'::jsonb) from public.teacher_resources r where r.teacher_id = me));
end $function$
;
CREATE OR REPLACE FUNCTION public.test_accounts_mine()
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select jsonb_build_object('test', (select t.kind from public.test_accounts t where t.user_id = (select auth.uid())), 'label', (select t.label from public.test_accounts t where t.user_id = (select auth.uid())),
    'boss', public.is_boss(), 'list', case when public.is_boss() then (select coalesce(jsonb_agg(jsonb_build_object('kind', t.kind, 'label', t.label, 'at', t.created_at) order by t.kind), '[]'::jsonb) from public.test_accounts t) else '[]'::jsonb end);
$function$
;
CREATE OR REPLACE FUNCTION public.test_session_begin(p_user uuid)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare n integer;
begin
  if not public.is_test_account(p_user) then raise exception 'This is not a test account' using errcode = '42501'; end if;
  delete from auth.sessions s where public.is_test_account(s.user_id) and (s.created_at < now() - interval '60 minutes'
    or (s.user_id = p_user and s.id <> (select x.id from auth.sessions x where x.user_id = p_user order by x.created_at desc, x.id limit 1)));
  update auth.sessions s set not_after = s.created_at + interval '60 minutes' where s.user_id = p_user and s.not_after is null;
  get diagnostics n = row_count; return n;
end $function$
;
CREATE OR REPLACE FUNCTION public.test_session_ok()
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select case when not public.is_test_account((select auth.uid())) then true
    else exists (select 1 from auth.sessions s where s.id::text = (select auth.jwt()) ->> 'session_id' and s.user_id = (select auth.uid()) and (s.not_after is null or s.not_after > now()) and s.created_at > now() - interval '60 minutes') end;
$function$
;

drop function public.assistant_left(uuid); drop table public.test_switch; drop table public.assistant_models; drop table public.assistant_allowances;
alter table public.assistant_usage drop column size, drop column units, drop column school_id, drop column state; alter table public.assistant_settings drop column monthly_free;
alter table public.payment_settings drop column refunds_enabled, drop column payouts_enabled; alter table public.course_pricing drop column required_prereq, drop column optional_prereq, drop column connected_paths;
alter table public.country_rules disable trigger country_rules_locked; delete from public.country_rules where scope = 'schools' or decision_reason = 'approve country rules'; alter table public.country_rules enable trigger country_rules_locked; delete from public.education_rules where scope = 'schools';
alter table public.country_rules drop constraint country_rules_scope_check, drop constraint country_rules_check2, add constraint country_rules_scope_check check (scope in ('market', 'school')),
  add constraint country_rules_check2 check (scope = 'market' or activity not in ('teacher_registration','school_registration','draft_profile','public_profile','teacher_payout')), drop column source, drop column review_on;
alter table public.education_rules drop constraint education_rules_scope_check, add constraint education_rules_scope_check check (scope in ('market', 'school'));
revoke all on function public.country_rule_propose(text,text,text,text,text,text,text,date,date), public.assistant_begin(uuid,text), public.assistant_done(bigint,integer,integer), public.assistant_settings_save(boolean,integer,numeric,text) from public, anon, authenticated;
grant execute on function public.country_rule_propose(text,text,text,text,text,text,text,date,date), public.assistant_settings_save(boolean,integer,numeric,text) to authenticated, service_role;
grant execute on function public.assistant_begin(uuid,text), public.assistant_done(bigint,integer,integer) to service_role;
