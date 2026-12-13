-- Natural voice test (staff only, 13 Dec 2026): a counter that keeps the voice service inside its free monthly amount.
-- The server asks voice_take before every request to the voice provider. Refused = the classroom uses the device voice.
-- Undo: supabase/rollback/20261230_voice_quota.sql
create table public.voice_usage (
  month date primary key,
  chars integer not null default 0,
  calls integer not null default 0,
  minute timestamptz not null default now(),
  minute_calls integer not null default 0);
alter table public.voice_usage enable row level security;
revoke all on public.voice_usage from public, anon, authenticated;
-- at most 450,000 letters a month (the free amount is 500,000) and 15 requests a minute (the free tier allows 20)
create function public.voice_take(p_chars integer) returns boolean language plpgsql security definer set search_path to '' as $$
declare m date := date_trunc('month', now())::date; u public.voice_usage;
begin
  if p_chars is null or p_chars < 1 or p_chars > 1500 then return false; end if;
  insert into public.voice_usage (month) values (m) on conflict do nothing;
  select * into u from public.voice_usage where month = m for update;
  if u.minute < now() - interval '1 minute' then u.minute := now(); u.minute_calls := 0; end if;
  if u.chars + p_chars > 450000 or u.minute_calls >= 15 then update public.voice_usage set minute = u.minute, minute_calls = u.minute_calls where month = m; return false; end if;
  update public.voice_usage set chars = u.chars + p_chars, calls = u.calls + 1, minute = u.minute, minute_calls = u.minute_calls + 1 where month = m;
  return true;
end $$;
revoke all on function public.voice_take(integer) from public, anon, authenticated; grant execute on function public.voice_take(integer) to service_role;
