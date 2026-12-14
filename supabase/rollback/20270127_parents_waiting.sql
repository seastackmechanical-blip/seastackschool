-- undo of 20270127. First remove the test account of the kind "teen" under Authentication, then run this.
do $m$ declare f text := pg_get_functiondef('public.attention_counts()'::regprocedure); b text := '''parents'', (select count(*) from public.guardian_checks g where g.status = ''pending'' and not public.is_test_account(g.parent_id)),
    ';
begin execute replace(f, b, ''); end $m$;
alter table public.test_accounts drop constraint test_accounts_kind_check;
alter table public.test_accounts add constraint test_accounts_kind_check check (kind in ('teacher', 'school', 'adult', 'family', 'visitor'));
