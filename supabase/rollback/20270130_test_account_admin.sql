-- Undo 20270130_test_account_admin.sql. Pilot access and sign-in blocks already set stay as they are (undo them first in the page if needed).
-- Log rows with the new actions are removed so the old action rule can come back; copy them first if they are needed:
--   select * from public.account_test_mark_log where action not in ('set','removed');
drop function if exists public.admin_test_account_set(uuid, text, jsonb, text);
drop function if exists public.admin_test_accounts();
delete from public.account_test_mark_log where action not in ('set', 'removed');
alter table public.account_test_mark_log drop column if exists detail;
alter table public.account_test_mark_log drop constraint account_test_mark_log_action_check;
alter table public.account_test_mark_log add constraint account_test_mark_log_action_check check (action in ('set', 'removed'));
alter table public.account_test_marks drop column if exists activities;
-- Then put back the 20270129 admin_test_mark (without the activity check) by re-running its create statement from
-- supabase/migrations/20270129_test_marks.sql as "create or replace".
