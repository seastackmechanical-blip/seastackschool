-- Undoes 20261226. The backups themselves are not touched.
select cron.unschedule('seastackschool-backup-watch');
drop function public.backup_report(text, boolean, int, bigint, numeric, text); drop function public.backup_watch(); drop function public.boss_backup_state(); drop table public.backup_log;
