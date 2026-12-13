-- The school watches its own backups. Every copy that was fetched, opened and counted is reported here; no good report for 36 hours = an alert to the boss.
-- Undo: supabase/rollback/20261226_backup_watch.sql
create table public.backup_log (id bigint generated always as identity primary key, place text not null check (place in ('computer', 'cloud')), ok boolean not null, tables int, row_count bigint, megabytes numeric(10,2), note text not null default '' check (char_length(note) <= 200), at timestamptz not null default now());
create index on public.backup_log (place, at desc);
alter table public.backup_log enable row level security; revoke all on public.backup_log from public, anon, authenticated; grant all on public.backup_log to service_role;

create function public.backup_report(p_place text, p_ok boolean, p_tables int, p_rows bigint, p_mb numeric, p_note text) returns void language plpgsql security definer set search_path to '' as $$
begin
  insert into public.backup_log (place, ok, tables, row_count, megabytes, note) values (p_place, p_ok, p_tables, p_rows, p_mb, left(coalesce(p_note, ''), 200));
  if not p_ok then perform public.notify_bosses('fault', 'A backup failed', 'The backup on the ' || p_place || ' did not finish: ' || coalesce(nullif(left(p_note, 160), ''), 'no reason given') || '. Older copies are still there.', '#/admin', 'backup-failed:' || p_place || ':' || current_date); end if;
  delete from public.backup_log where at < now() - interval '13 months';
end $$;
create function public.backup_watch() returns void language plpgsql security definer set search_path to '' as $$
declare r record;
begin
  -- a place is watched once it has sent one good copy
  for r in select place, max(at) last from public.backup_log where ok group by place having max(at) < now() - interval '36 hours' loop
    perform public.notify_bosses('fault', 'No new backup from the ' || r.place, 'The last good copy is from ' || to_char(r.last at time zone 'America/Vancouver', 'Mon FMDD, HH24:MI') || ' Vancouver time.' || case when r.place = 'computer' then ' Turn the computer on and connect it to the internet. It makes a copy by itself.' else ' Open Cloudflare and look at the backup worker.' end, '#/admin', 'backup-late:' || r.place || ':' || current_date);
  end loop;
end $$;
create function public.boss_backup_state() returns json language plpgsql stable security definer set search_path to '' as $$
begin
  if not public.is_boss() then raise exception 'Only the admin boss can do this' using errcode = '42501'; end if;
  return (select coalesce(json_agg(json_build_object('place', place, 'ok', ok, 'tables', tables, 'rows', row_count, 'mb', megabytes, 'note', note, 'at', at) order by at desc), '[]') from (select * from public.backup_log order by at desc limit 30) z);
end $$;
revoke all on function public.backup_report(text, boolean, int, bigint, numeric, text), public.backup_watch(), public.boss_backup_state() from public, anon, authenticated;
grant execute on function public.backup_report(text, boolean, int, bigint, numeric, text), public.backup_watch() to service_role; grant execute on function public.boss_backup_state() to authenticated;
select cron.schedule('seastackschool-backup-watch', '41 * * * *', 'select public.backup_watch()');
