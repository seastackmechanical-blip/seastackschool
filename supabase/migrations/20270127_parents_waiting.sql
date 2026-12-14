-- Staff see parents who wait for the check, in "Waiting for you" and in the daily email. And a sixth internal test account: a student aged 15.
do $m$ declare f text := pg_get_functiondef('public.attention_counts()'::regprocedure); a text := '''classes'', (select'; b text := '''parents'', (select count(*) from public.guardian_checks g where g.status = ''pending'' and not public.is_test_account(g.parent_id)),
    ';
begin
  if (length(f) - length(replace(f, a, ''))) / length(a) <> 1 or position('''parents''' in f) > 0 then raise exception 'attention_counts has changed'; end if;
  execute replace(f, a, b || a);
end $m$;
alter table public.test_accounts drop constraint test_accounts_kind_check;
alter table public.test_accounts add constraint test_accounts_kind_check check (kind in ('teacher', 'school', 'adult', 'family', 'visitor', 'teen'));
