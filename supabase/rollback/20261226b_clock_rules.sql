-- Undoes 20261226b. Run the undo of 20261227 first.
CREATE OR REPLACE FUNCTION public.fmt_when(p_ts timestamp with time zone, p_tz text)
 RETURNS text
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
declare z text := coalesce(nullif(p_tz, ''), 'UTC');
begin
  begin
    return to_char(p_ts at time zone z, 'FMDay, FMDD Mon, FMHH12:MI AM') || ' (' || replace(z, '_', ' ') || ' time)';
  exception when others then
    return to_char(p_ts at time zone 'UTC', 'FMDay, FMDD Mon, FMHH12:MI AM') || ' (UTC time)';
  end;
end $function$;
drop function public.zone_at(text, timestamptz), public.day_start(date, text); drop table public.clock_rules;
