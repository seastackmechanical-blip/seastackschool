-- Undo of 20270104_compliance_rules.sql: the rule settings go, and the problem check is as it was.
drop function public.pricing_rule_save(text,text,text,text,text);
create or replace function public.pricing_problems(p_code text, p_region text) returns text[] language plpgsql stable security definer set search_path to '' as $$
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
alter table public.course_limits drop column rule, drop column path_rule, drop column path_sum;
