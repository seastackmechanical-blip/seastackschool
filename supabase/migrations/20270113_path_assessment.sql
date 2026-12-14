-- Learning paths of Seastack AI School: assessed one by one, never added up automatically (owner's decision, 14 Dec 2026).
-- The courses' tuition is added together only when the path is one compulsory or integrated program. Uncertain kinds are not added, but are
-- flagged for the lawyer when the courses together are above our limit. This is our own screening rule, not the legal definition of tuition.
-- course_limits.path_sum is no longer used. Undo: supabase/rollback/20270113_path_assessment.sql
alter table public.course_pricing add column connection text not null default 'not_assessed'
  check (connection in ('not_assessed','optional','further','sequence','prerequisite','bundled','integrated','qualification')), add column connection_note text not null default '';
create or replace function public.pricing_totals(p_code text, p_region text) returns jsonb language plpgsql stable security definer set search_path to '' as $$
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
end $$;
create or replace function public.pricing_problems(p_code text, p_region text) returns text[] language plpgsql stable security definer set search_path to '' as $$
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
end $$;
-- a path whose courses change must be assessed again
create function public.course_pricing_reassess() returns trigger language plpgsql set search_path to '' as $$
begin if new.bundle_of is distinct from old.bundle_of then new.connection := 'not_assessed'; new.connection_note := ''; end if; return new; end $$;
create trigger course_pricing_reassess before update on public.course_pricing for each row execute function public.course_pricing_reassess();
create function public.pricing_connection_save(p_code text, p_connection text, p_reason text) returns void language plpgsql security definer set search_path to '' as $$
declare old text;
begin
  if not public.is_boss() then raise exception 'Only the admin boss decides how the courses of a path are connected' using errcode = '42501'; end if;
  if char_length(btrim(coalesce(p_reason, ''))) < 3 then raise exception 'Give a reason for the change'; end if;
  select connection into old from public.course_pricing where code = p_code and cardinality(bundle_of) > 0;
  if old is null then raise exception 'This is not a learning path'; end if;
  update public.course_pricing set connection = p_connection, connection_note = btrim(p_reason), updated_at = now() where code = p_code;
  update public.course_prices p set status = 'compliance', updated_at = now() where p.code = p_code and p.status in ('owner', 'published') and cardinality(public.pricing_problems(p.code, p.region)) > 0;
  perform public.audit('path_assessed', 'course_price', p_code, p_code, p_reason, jsonb_build_object('from', old, 'to', p_connection));
end $$;
revoke all on function public.pricing_connection_save(text,text,text), public.course_pricing_reassess() from public, anon, authenticated;
grant execute on function public.pricing_connection_save(text,text,text) to authenticated, service_role;
