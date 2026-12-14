-- Undo of 20270114_test_session_limit.sql
drop function public.test_session_begin(uuid);
create or replace function public.test_session_ok() returns boolean language sql stable security definer set search_path to '' as $$
  select case when not public.is_test_account((select auth.uid())) then true
    else exists (select 1 from auth.sessions s where s.id::text = (select auth.jwt()) ->> 'session_id' and s.user_id = (select auth.uid()) and (s.not_after is null or s.not_after > now())) end;
$$;
