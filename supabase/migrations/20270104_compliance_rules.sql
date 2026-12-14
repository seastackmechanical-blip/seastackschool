-- Configurable compliance rules for tuition (14 Dec 2026). Nothing changes until the boss changes a setting:
-- the defaults keep today's behaviour (each course under BOTH our hour limit and our tuition limit; every learning path waits for compliance).
-- rule       how a single course is judged:  each = hours and tuition are separate limits; both = a problem only when hours AND tuition are above our limits
--            (the shape of the BC rule as the owner reads it); tuition = only the tuition limit counts.
-- path_rule  how a learning path (bundle) is judged: review = compliance must clear every path by hand; each / both / tuition = as above, by rule.
-- path_sum   which tuition counts for a path: own = the path's own price; sum = the prices of its courses added up; higher = the greater of the two.
-- Undo: supabase/rollback/20270104_compliance_rules.sql
alter table public.course_limits
  add column rule text not null default 'each' check (rule in ('each','both','tuition')),
  add column path_rule text not null default 'review' check (path_rule in ('review','each','both','tuition')),
  add column path_sum text not null default 'higher' check (path_sum in ('own','sum','higher'));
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
create function public.pricing_rule_save(p_jurisdiction text, p_rule text, p_path_rule text, p_path_sum text, p_reason text) returns void language plpgsql security definer set search_path to '' as $$
declare old jsonb;
begin
  if not public.is_boss() then raise exception 'Only the admin boss changes the compliance rules' using errcode = '42501'; end if;
  if char_length(btrim(coalesce(p_reason, ''))) < 3 then raise exception 'Give a reason for the change'; end if;
  select to_jsonb(l) into old from public.course_limits l where l.jurisdiction = p_jurisdiction;
  if old is null then raise exception 'There are no limits for this jurisdiction yet'; end if;
  update public.course_limits set rule = p_rule, path_rule = p_path_rule, path_sum = p_path_sum where jurisdiction = p_jurisdiction;
  update public.course_prices p set status = 'compliance', updated_at = now() from public.course_pricing c where c.code = p.code and c.jurisdiction = p_jurisdiction and p.status in ('owner', 'published') and cardinality(public.pricing_problems(p.code, p.region)) > 0;
  perform public.audit('price_rule', 'course_price', p_jurisdiction, p_jurisdiction, p_reason, jsonb_build_object('before', old, 'after', (select to_jsonb(l) from public.course_limits l where l.jurisdiction = p_jurisdiction)));
end $$;
revoke all on function public.pricing_rule_save(text,text,text,text,text) from public, anon, authenticated;
grant execute on function public.pricing_rule_save(text,text,text,text,text) to authenticated, service_role;
