-- Places that stopped changing their clocks in 2026. The list of time zones inside the database is older than these changes, so lesson times
-- there would be one hour wrong. Source: tz database releases 2026b to 2026f (data.iana.org/time-zones/tzdb/NEWS). The website has the same list (zoneFix).
-- When the database knows the new rules, these rows do no harm. Undo: supabase/rollback/20261226b_clock_rules.sql
create table public.clock_rules (zone text not null, from_at timestamptz not null, until_at timestamptz not null default 'infinity', use_zone text not null, primary key (zone, from_at));
comment on column public.clock_rules.use_zone is 'Etc/GMT+7 means 7 hours behind UTC';
alter table public.clock_rules enable row level security; revoke all on public.clock_rules from public, anon, authenticated; grant all on public.clock_rules to service_role;
insert into public.clock_rules (zone, from_at, until_at, use_zone) values
  ('America/Vancouver', '2026-11-01 09:00+00', 'infinity', 'Etc/GMT+7'), ('Canada/Pacific', '2026-11-01 09:00+00', 'infinity', 'Etc/GMT+7'),
  ('America/Edmonton', '2026-11-01 08:00+00', 'infinity', 'Etc/GMT+6'), ('Canada/Mountain', '2026-11-01 08:00+00', 'infinity', 'Etc/GMT+6'), ('America/Yellowknife', '2026-11-01 08:00+00', 'infinity', 'Etc/GMT+6'), ('America/Inuvik', '2026-11-01 08:00+00', 'infinity', 'Etc/GMT+6'),
  ('America/Winnipeg', '2026-11-01 07:00+00', 'infinity', 'Etc/GMT+5'), ('Canada/Central', '2026-11-01 07:00+00', 'infinity', 'Etc/GMT+5'), ('America/Rainy_River', '2026-11-01 07:00+00', 'infinity', 'Etc/GMT+5'),
  ('Africa/Casablanca', '2026-09-20 01:00+00', 'infinity', 'Etc/GMT'), ('Africa/El_Aaiun', '2026-09-20 01:00+00', 'infinity', 'Etc/GMT'),
  ('America/Havana', '2026-11-01 05:00+00', '2027-11-07 05:00+00', 'Etc/GMT+4');
create function public.zone_at(p_zone text, p_at timestamptz) returns text language sql stable security definer set search_path to '' as $$
  select coalesce((select r.use_zone from public.clock_rules r where r.zone = p_zone and p_at >= r.from_at and p_at < r.until_at), p_zone) $$;
-- the start of a day on somebody's own clock
create function public.day_start(p_day date, p_zone text) returns timestamptz language sql stable security definer set search_path to '' as $$
  select p_day::timestamp at time zone public.zone_at(p_zone, p_day::timestamp at time zone 'UTC' + interval '12 hours') $$;
revoke all on function public.zone_at(text, timestamptz), public.day_start(date, text) from public, anon, authenticated;
grant execute on function public.zone_at(text, timestamptz) to anon, authenticated, service_role;      -- fmt_when runs as the person who asks
grant execute on function public.day_start(date, text) to service_role;

CREATE OR REPLACE FUNCTION public.fmt_when(p_ts timestamp with time zone, p_tz text)
 RETURNS text
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
declare z text := coalesce(nullif(p_tz, ''), 'UTC');
begin
  begin
    return to_char(p_ts at time zone public.zone_at(z, p_ts), 'FMDay, FMDD Mon, FMHH12:MI AM') || ' (' || replace(z, '_', ' ') || ' time)';
  exception when others then
    return to_char(p_ts at time zone 'UTC', 'FMDay, FMDD Mon, FMHH12:MI AM') || ' (UTC time)';
  end;
end $function$;
