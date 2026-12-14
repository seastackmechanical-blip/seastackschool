-- Undo of 20270105_tuition_total.sql: fees and exchange rates go, the problem check is as it was.
drop function public.pricing_extras_save(text,text,numeric,numeric,numeric,numeric,numeric,text,date,text);
create or replace function public.pricing_problems(p_code text, p_region text) returns text[] language plpgsql stable security definer set search_path to '' as $$
declare c public.course_pricing; p public.course_prices; l public.course_limits; out text[] := '{}'; h numeric; t numeric; s numeric; r text; path boolean; over_h boolean; over_t boolean;
begin
  select * into c from public.course_pricing where code = p_code; select * into p from public.course_prices where code = p_code and region = p_region;
  if c.code is null or p.code is null then return array['There is no price for this course and region.']; end if;
  select * into l from public.course_limits where jurisdiction = c.jurisdiction;
  path := cardinality(c.bundle_of) > 0; h := c.hours; t := p.regular; r := coalesce(case when path then l.path_rule else l.rule end, 'each');
  if path then
    h := greatest(h, (select coalesce(sum(x.hours), 0) from public.course_pricing x where x.code = any(c.bundle_of)));
    select sum(x.regular) into s from public.course_prices x where x.code = any(c.bundle_of) and x.region = p_region and x.currency = p.currency;
    t := case coalesce(l.path_sum, 'higher') when 'own' then t when 'sum' then coalesce(s, t) else greatest(t, coalesce(s, 0)) end;
  end if;
  over_h := l.max_hours is not null and h > l.max_hours; over_t := l.max_tuition is not null and p.currency = l.currency and t > l.max_tuition;
  if r in ('each', 'review') then
    if over_h then out := out || format('%s instructional hours is above our limit of %s.', h, l.max_hours); end if;
    if over_t then out := out || format('Tuition %s %s is above our limit of %s.', t, p.currency, l.max_tuition); end if;
  elsif r = 'both' then
    if over_h and over_t then out := out || format('%s hours and tuition %s %s are both above our limits of %s hours and %s.', h, t, p.currency, l.max_hours, l.max_tuition); end if;
  elsif over_t then out := out || format('Tuition %s %s is above our limit of %s.', t, p.currency, l.max_tuition);
  end if;
  if l.max_tuition is not null and p.currency <> l.currency and c.regulatory <> 'cleared' then out := out || format('The price is in %s and the limit is in %s: compliance must clear it.', p.currency, l.currency); end if;
  if path and r = 'review' and c.regulatory <> 'cleared' then out := out || 'This is a bundle of courses: compliance must clear it.'::text; end if;
  if c.regulatory = 'blocked' then out := out || 'Compliance has blocked this course.'::text; end if;
  if p_region <> split_part(c.jurisdiction, '-', 1) and c.regulatory <> 'cleared' then out := out || format('Region %s is outside %s: a review for that country is needed.', p_region, c.jurisdiction); end if;
  return out;
end $$;
drop function public.pricing_totals(text,text);
alter table public.course_prices drop column fee_exam, drop column fee_platform, drop column fee_materials, drop column fee_upgrade, drop column fx_rate, drop column fx_source, drop column fx_date;
alter table public.course_limits drop column fx_margin_percent, drop column fx_max_age_days;
