-- Undo of 20270113_path_assessment.sql: the path tuition follows course_limits.path_sum again.
drop trigger course_pricing_reassess on public.course_pricing; drop function public.course_pricing_reassess(); drop function public.pricing_connection_save(text,text,text);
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
    t := case coalesce(l.path_sum, 'higher') when 'own' then own when 'sum' then coalesce(s, own) else greatest(own, coalesce(s, 0)) end;
  end if;
  fx := l.currency is not null and p.currency <> l.currency;
  if fx and p.fx_rate is not null and p.fx_date is not null and p.fx_date >= current_date - coalesce(l.fx_max_age_days, 30) and p.fx_date <= current_date then
    ref := round(t * p.fx_rate * (1 + coalesce(l.fx_margin_percent, 10) / 100.0), 2); end if;
  return jsonb_build_object('currency', p.currency, 'advertised', p.regular, 'fees', own - p.regular, 'own_total', own, 'courses_sum', s, 'courses_priced', n, 'courses_in_path', m,
    'assessed', t, 'foreign', fx, 'ref_currency', l.currency, 'ref_assessed', case when fx then ref else t end, 'fx_ok', (not fx) or ref is not null);
end $$;
create or replace function public.pricing_problems(p_code text, p_region text) returns text[] language plpgsql stable security definer set search_path to '' as $$
declare c public.course_pricing; p public.course_prices; l public.course_limits; out text[] := '{}'; h numeric; t numeric; r text; path boolean; over_h boolean; over_t boolean; z jsonb;
begin
  select * into c from public.course_pricing where code = p_code; select * into p from public.course_prices where code = p_code and region = p_region;
  if c.code is null or p.code is null then return array['There is no price for this course and region.']; end if;
  select * into l from public.course_limits where jurisdiction = c.jurisdiction;
  z := public.pricing_totals(p_code, p_region);
  path := cardinality(c.bundle_of) > 0; h := c.hours; r := coalesce(case when path then l.path_rule else l.rule end, 'each');
  if path then h := greatest(h, (select coalesce(sum(x.hours), 0) from public.course_pricing x where x.code in (select distinct unnest(c.bundle_of)))); end if;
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
  if path and r <> 'review' and coalesce((z ->> 'courses_priced')::int, 0) < (z ->> 'courses_in_path')::int and coalesce(l.path_sum, 'higher') <> 'own' and c.regulatory <> 'cleared' then
    out := out || format('Only %s of the %s courses in this path have a price in %s: the added-up tuition is not complete, compliance must look at it.', coalesce((z ->> 'courses_priced')::int, 0), z ->> 'courses_in_path', p.currency); end if;
  if path and r = 'review' and c.regulatory <> 'cleared' then out := out || 'This is a bundle of courses: compliance must clear it.'::text; end if;
  if c.regulatory = 'blocked' then out := out || 'Compliance has blocked this course.'::text; end if;
  if p_region <> split_part(c.jurisdiction, '-', 1) and c.regulatory <> 'cleared' then out := out || format('Region %s is outside %s: a review for that country is needed.', p_region, c.jurisdiction); end if;
  return out;
end $$;
alter table public.course_pricing drop column connection, drop column connection_note;
