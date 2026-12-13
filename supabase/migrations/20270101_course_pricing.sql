-- Seastack AI School: tuition for each course, set by staff without changing code (hidden, 13 Dec 2026).
-- One row for each course (or bundle of courses), one price for each course and region, limits for each jurisdiction, and a fixed path:
-- draft -> research -> commercial -> compliance -> owner -> published. Only the admin boss gives owner approval and publishes.
-- "Published" here means an approved price on record. Nothing in this file shows a price to the public or takes a payment.
-- Every change is written to the staff audit trail (who, when, old value, new value, reason). Independent teachers' prices are not touched.
-- Undo: supabase/rollback/20270101_course_pricing.sql
create table public.course_limits (
  jurisdiction text primary key check (jurisdiction ~ '^[A-Z]{2}(-[A-Z]{2,3})?$'),
  currency text not null check (currency ~ '^[A-Z]{3}$'),
  ref_hours numeric, ref_tuition numeric,            -- the threshold in the law, as we understand it
  max_hours numeric, max_tuition numeric,            -- our own lower limit
  warn_percent integer not null default 90 check (warn_percent between 50 and 100),
  verified boolean not null default false,           -- true only after a lawyer has confirmed the threshold
  note text not null default '');
insert into public.course_limits (jurisdiction, currency, ref_hours, ref_tuition, max_hours, max_tuition, note)
values ('CA-BC', 'CAD', 40, 4000, 32, 3200, 'Private career training threshold as the owner understands it; internal limit is 80%. Not yet confirmed by a lawyer.');

create table public.course_pricing (
  code text primary key check (code ~ '^[A-Z0-9][A-Z0-9-]{0,19}$'),
  tutor text references public.tutors(slug) on delete set null,     -- the built course, when there is one
  title text not null check (char_length(title) between 2 and 160),
  teacher text not null default '', subject text not null default '', specialization text not null default '',
  level text not null default 'Beginner' check (level in ('Beginner','Intermediate','Professional','Advanced','Specialist')),
  lessons integer not null default 20 check (lessons between 1 and 200),
  hours numeric not null default 15 check (hours > 0 and hours <= 1000),
  study_hours numeric not null default 0 check (study_hours >= 0),
  stage text not null default 'planned' check (stage in ('planned','development','tested','reviewed','ready')),
  bundle_of text[] not null default '{}',             -- for a learning path: the course codes it contains
  free_first boolean not null default true,
  cost_ai numeric, cost_voice numeric, cost_payment_percent numeric, target_margin_percent numeric,   -- estimates per student, in the limit currency
  jurisdiction text not null default 'CA-BC' references public.course_limits(jurisdiction),
  regulatory text not null default 'not_reviewed' check (regulatory in ('not_reviewed','in_review','cleared','blocked')),
  note text not null default '',
  updated_at timestamptz not null default now());
create table public.course_prices (
  code text not null references public.course_pricing(code) on delete cascade,
  region text not null check (region ~ '^[A-Z]{2}$'),              -- CA, US, GB, EU, NG ...
  currency text not null check (currency ~ '^[A-Z]{3}$'),
  regular numeric not null check (regular >= 0), intro numeric check (intro >= 0 and intro <= regular),
  promo_percent integer not null default 0 check (promo_percent between 0 and 90), promo_until date,
  status text not null default 'draft' check (status in ('draft','research','commercial','compliance','owner','published')),
  effective_from date,
  updated_at timestamptz not null default now(), updated_by uuid,
  primary key (code, region));
-- the price a student agreed to stays with the enrolment; later price changes never touch it
alter table public.tutor_enrolments add column price_agreed numeric, add column price_currency text, add column price_agreed_at timestamptz;
alter table public.course_limits enable row level security; alter table public.course_pricing enable row level security; alter table public.course_prices enable row level security;
revoke all on public.course_limits, public.course_pricing, public.course_prices from public, anon, authenticated;

-- what stands in the way of publishing this price. Empty = nothing.
create function public.pricing_problems(p_code text, p_region text) returns text[] language plpgsql stable security definer set search_path to '' as $$
declare c public.course_pricing; p public.course_prices; l public.course_limits; out text[] := '{}'; h numeric;
begin
  select * into c from public.course_pricing where code = p_code; select * into p from public.course_prices where code = p_code and region = p_region;
  if c.code is null or p.code is null then return array['There is no price for this course and region.']; end if;
  select * into l from public.course_limits where jurisdiction = c.jurisdiction;
  h := c.hours; if cardinality(c.bundle_of) > 0 then h := greatest(h, (select coalesce(sum(x.hours), 0) from public.course_pricing x where x.code = any(c.bundle_of))); end if;
  if l.max_hours is not null and h > l.max_hours then out := out || format('%s instructional hours is above our limit of %s.', h, l.max_hours); end if;
  if l.max_tuition is not null and p.currency = l.currency and p.regular > l.max_tuition then out := out || format('Tuition %s %s is above our limit of %s.', p.regular, p.currency, l.max_tuition); end if;
  if l.max_tuition is not null and p.currency <> l.currency and c.regulatory <> 'cleared' then out := out || format('The price is in %s and the limit is in %s: compliance must clear it.', p.currency, l.currency); end if;
  if cardinality(c.bundle_of) > 0 and c.regulatory <> 'cleared' then out := out || 'This is a bundle of courses: compliance must clear it.'::text; end if;
  if c.regulatory = 'blocked' then out := out || 'Compliance has blocked this course.'::text; end if;
  if p_region <> split_part(c.jurisdiction, '-', 1) and c.regulatory <> 'cleared' then out := out || format('Region %s is outside %s: a review for that country is needed.', p_region, c.jurisdiction); end if;
  return out;
end $$;
create function public.pricing_warnings(p_code text, p_region text) returns text[] language sql stable security definer set search_path to '' as $$
  select coalesce(array_agg(w), '{}') from (
    select format('%s hours is close to our limit of %s.', c.hours, l.max_hours) w from public.course_pricing c join public.course_limits l on l.jurisdiction = c.jurisdiction where c.code = p_code and c.hours <= l.max_hours and c.hours >= l.max_hours * l.warn_percent / 100.0
    union all select format('Tuition %s is close to our limit of %s.', p.regular, l.max_tuition) from public.course_pricing c join public.course_limits l on l.jurisdiction = c.jurisdiction join public.course_prices p on p.code = c.code and p.region = p_region where c.code = p_code and p.currency = l.currency and p.regular <= l.max_tuition and p.regular >= l.max_tuition * l.warn_percent / 100.0
    union all select 'The legal threshold has not been confirmed by a lawyer.' from public.course_pricing c join public.course_limits l on l.jurisdiction = c.jurisdiction where c.code = p_code and not l.verified) q;
$$;
create function public.pricing_load() returns jsonb language plpgsql stable security definer set search_path to '' as $$
begin
  if not public.is_admin() then raise exception 'Only staff can open tuition' using errcode = '42501'; end if;
  return jsonb_build_object('boss', public.is_boss(),
    'limits', (select coalesce(jsonb_agg(to_jsonb(l) order by l.jurisdiction), '[]'::jsonb) from public.course_limits l),
    'courses', (select coalesce(jsonb_agg(to_jsonb(c) || jsonb_build_object('prices', (select coalesce(jsonb_agg(to_jsonb(p) - 'updated_by' || jsonb_build_object('problems', public.pricing_problems(p.code, p.region), 'warnings', public.pricing_warnings(p.code, p.region)) order by p.region), '[]'::jsonb) from public.course_prices p where p.code = c.code)) order by c.code), '[]'::jsonb) from public.course_pricing c),
    'history', (select coalesce(jsonb_agg(jsonb_build_object('at', a.at, 'who', a.actor_email, 'action', a.action, 'course', a.target_id, 'reason', a.reason, 'detail', a.detail) order by a.at desc), '[]'::jsonb) from (select * from public.staff_audit where target_kind = 'course_price' order by at desc limit 200) a));
end $$;
create function public.pricing_course_save(p jsonb, p_reason text) returns void language plpgsql security definer set search_path to '' as $$
declare v_code text := upper(btrim(p ->> 'code')); old jsonb; neu jsonb; v_reg text;
begin
  if not public.is_admin() then raise exception 'Only staff can change tuition' using errcode = '42501'; end if;
  if char_length(btrim(coalesce(p_reason, ''))) < 3 then raise exception 'Give a reason for the change'; end if;
  select to_jsonb(c) into old from public.course_pricing c where c.code = v_code;
  v_reg := coalesce(p ->> 'regulatory', old ->> 'regulatory', 'not_reviewed');
  if v_reg is distinct from coalesce(old ->> 'regulatory', 'not_reviewed') and not public.is_boss() then raise exception 'Only the admin boss records the compliance result' using errcode = '42501'; end if;
  insert into public.course_pricing as c (code, tutor, title, teacher, subject, specialization, level, lessons, hours, study_hours, stage, bundle_of, free_first, cost_ai, cost_voice, cost_payment_percent, target_margin_percent, jurisdiction, regulatory, note)
  values (v_code, nullif(p ->> 'tutor', ''), btrim(p ->> 'title'), coalesce(p ->> 'teacher', ''), coalesce(p ->> 'subject', ''), coalesce(p ->> 'specialization', ''), coalesce(p ->> 'level', 'Beginner'), coalesce((p ->> 'lessons')::int, 20), coalesce((p ->> 'hours')::numeric, 15), coalesce((p ->> 'study_hours')::numeric, 0),
    coalesce(p ->> 'stage', 'planned'), coalesce((select array_agg(upper(x)) from jsonb_array_elements_text(coalesce(p -> 'bundle_of', '[]'::jsonb)) x), '{}'), coalesce((p ->> 'free_first')::boolean, true), (p ->> 'cost_ai')::numeric, (p ->> 'cost_voice')::numeric, (p ->> 'cost_payment_percent')::numeric, (p ->> 'target_margin_percent')::numeric,
    coalesce(p ->> 'jurisdiction', 'CA-BC'), v_reg, coalesce(p ->> 'note', ''))
  on conflict (code) do update set tutor = excluded.tutor, title = excluded.title, teacher = excluded.teacher, subject = excluded.subject, specialization = excluded.specialization, level = excluded.level, lessons = excluded.lessons, hours = excluded.hours, study_hours = excluded.study_hours,
    stage = excluded.stage, bundle_of = excluded.bundle_of, free_first = excluded.free_first, cost_ai = excluded.cost_ai, cost_voice = excluded.cost_voice, cost_payment_percent = excluded.cost_payment_percent, target_margin_percent = excluded.target_margin_percent, jurisdiction = excluded.jurisdiction, regulatory = excluded.regulatory, note = excluded.note, updated_at = now();
  select to_jsonb(c) into neu from public.course_pricing c where c.code = v_code;
  -- more hours, another jurisdiction or another bundle: every approved price of this course goes back to compliance
  if old is not null and ((old ->> 'hours') is distinct from (neu ->> 'hours') or (old ->> 'jurisdiction') is distinct from (neu ->> 'jurisdiction') or (old -> 'bundle_of') is distinct from (neu -> 'bundle_of')) then
    update public.course_prices set status = 'compliance', updated_at = now() where code = v_code and status in ('owner', 'published'); end if;
  perform public.audit('course_details', 'course_price', v_code, neu ->> 'title', p_reason, jsonb_build_object('before', old, 'after', neu));
end $$;
create function public.pricing_price_save(p_code text, p_region text, p_currency text, p_regular numeric, p_intro numeric, p_promo_percent integer, p_promo_until date, p_reason text) returns text[] language plpgsql security definer set search_path to '' as $$
declare old jsonb; neu jsonb;
begin
  if not public.is_admin() then raise exception 'Only staff can change tuition' using errcode = '42501'; end if;
  if char_length(btrim(coalesce(p_reason, ''))) < 3 then raise exception 'Give a reason for the change'; end if;
  select to_jsonb(x) - 'updated_by' into old from public.course_prices x where x.code = p_code and x.region = upper(p_region);
  -- a changed price always starts again as a draft: an approval never carries over to a new amount
  insert into public.course_prices as x (code, region, currency, regular, intro, promo_percent, promo_until, status, updated_by)
  values (p_code, upper(p_region), upper(p_currency), p_regular, p_intro, coalesce(p_promo_percent, 0), p_promo_until, 'draft', (select auth.uid()))
  on conflict (code, region) do update set currency = excluded.currency, regular = excluded.regular, intro = excluded.intro, promo_percent = excluded.promo_percent, promo_until = excluded.promo_until, status = 'draft', effective_from = null, updated_at = now(), updated_by = excluded.updated_by;
  select to_jsonb(x) - 'updated_by' into neu from public.course_prices x where x.code = p_code and x.region = upper(p_region);
  perform public.audit('price_change', 'course_price', p_code, upper(p_region), p_reason, jsonb_build_object('region', upper(p_region), 'before', old, 'after', neu));
  return public.pricing_problems(p_code, upper(p_region)) || public.pricing_warnings(p_code, upper(p_region));
end $$;
-- move a price one step along the path, or back to draft
create function public.pricing_step(p_code text, p_region text, p_to text, p_reason text) returns void language plpgsql security definer set search_path to '' as $$
declare steps text[] := array['draft','research','commercial','compliance','owner','published']; cur text; bad text[];
begin
  if not public.is_admin() then raise exception 'Only staff can change tuition' using errcode = '42501'; end if;
  if char_length(btrim(coalesce(p_reason, ''))) < 3 then raise exception 'Give a reason for the step'; end if;
  select status into cur from public.course_prices where code = p_code and region = p_region for update;
  if cur is null then raise exception 'There is no price for this course and region'; end if;
  if p_to = 'draft' then null;
  elsif array_position(steps, p_to) is null or array_position(steps, p_to) <> array_position(steps, cur) + 1 then raise exception 'A price moves one step at a time: % comes after %.', steps[array_position(steps, cur) + 1], cur;
  end if;
  if p_to in ('owner', 'published') then
    if not public.is_boss() then raise exception 'Only the admin boss gives owner approval and publishes a price' using errcode = '42501'; end if;
    bad := public.pricing_problems(p_code, p_region); if cardinality(bad) > 0 then raise exception 'This price cannot be approved yet: %', array_to_string(bad, ' '); end if;
  end if;
  update public.course_prices set status = p_to, effective_from = case when p_to = 'published' then current_date else null end, updated_at = now(), updated_by = (select auth.uid()) where code = p_code and region = p_region;
  perform public.audit('price_step', 'course_price', p_code, p_region, p_reason, jsonb_build_object('region', p_region, 'from', cur, 'to', p_to));
end $$;
create function public.pricing_limit_save(p_jurisdiction text, p_currency text, p_ref_hours numeric, p_ref_tuition numeric, p_max_hours numeric, p_max_tuition numeric, p_verified boolean, p_note text, p_reason text) returns void language plpgsql security definer set search_path to '' as $$
declare old jsonb;
begin
  if not public.is_boss() then raise exception 'Only the admin boss changes the limits' using errcode = '42501'; end if;
  if char_length(btrim(coalesce(p_reason, ''))) < 3 then raise exception 'Give a reason for the change'; end if;
  select to_jsonb(l) into old from public.course_limits l where l.jurisdiction = p_jurisdiction;
  insert into public.course_limits (jurisdiction, currency, ref_hours, ref_tuition, max_hours, max_tuition, verified, note) values (p_jurisdiction, upper(p_currency), p_ref_hours, p_ref_tuition, p_max_hours, p_max_tuition, coalesce(p_verified, false), coalesce(p_note, ''))
  on conflict (jurisdiction) do update set currency = excluded.currency, ref_hours = excluded.ref_hours, ref_tuition = excluded.ref_tuition, max_hours = excluded.max_hours, max_tuition = excluded.max_tuition, verified = excluded.verified, note = excluded.note;
  -- a changed limit sends approved prices that no longer pass back to compliance
  update public.course_prices p set status = 'compliance', updated_at = now() from public.course_pricing c where c.code = p.code and c.jurisdiction = p_jurisdiction and p.status in ('owner', 'published') and cardinality(public.pricing_problems(p.code, p.region)) > 0;
  perform public.audit('price_limit', 'course_price', p_jurisdiction, p_jurisdiction, p_reason, jsonb_build_object('before', old, 'after', (select to_jsonb(l) from public.course_limits l where l.jurisdiction = p_jurisdiction)));
end $$;
revoke all on function public.pricing_problems(text,text), public.pricing_warnings(text,text), public.pricing_load(), public.pricing_course_save(jsonb,text), public.pricing_price_save(text,text,text,numeric,numeric,integer,date,text), public.pricing_step(text,text,text,text), public.pricing_limit_save(text,text,numeric,numeric,numeric,numeric,boolean,text,text) from public, anon;
grant execute on function public.pricing_load(), public.pricing_course_save(jsonb,text), public.pricing_price_save(text,text,text,numeric,numeric,integer,date,text), public.pricing_step(text,text,text,text), public.pricing_limit_save(text,text,numeric,numeric,numeric,numeric,boolean,text,text) to authenticated, service_role;
revoke all on function public.pricing_problems(text,text), public.pricing_warnings(text,text) from authenticated;
