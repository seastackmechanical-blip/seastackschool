-- A test session ends 60 minutes after it began, also when the tab was only closed, and cannot be renewed (14 Dec 2026).
-- A new sign-in to a test account ends the earlier sessions of that account. Only test accounts are touched, never genuine people.
-- Undo: supabase/rollback/20270114_test_session_limit.sql
create or replace function public.test_session_ok() returns boolean language sql stable security definer set search_path to '' as $$
  select case when not public.is_test_account((select auth.uid())) then true
    else exists (select 1 from auth.sessions s where s.id::text = (select auth.jwt()) ->> 'session_id' and s.user_id = (select auth.uid()) and (s.not_after is null or s.not_after > now()) and s.created_at > now() - interval '60 minutes') end;
$$;
create function public.test_session_begin(p_user uuid) returns integer language plpgsql security definer set search_path to '' as $$
declare n integer;
begin
  if not public.is_test_account(p_user) then raise exception 'This is not a test account' using errcode = '42501'; end if;
  delete from auth.sessions s where public.is_test_account(s.user_id) and (s.created_at < now() - interval '60 minutes'
    or (s.user_id = p_user and s.id <> (select x.id from auth.sessions x where x.user_id = p_user order by x.created_at desc, x.id limit 1)));
  update auth.sessions s set not_after = s.created_at + interval '60 minutes' where s.user_id = p_user and s.not_after is null;
  get diagnostics n = row_count; return n;
end $$;
revoke all on function public.test_session_begin(uuid) from public, anon, authenticated;
grant execute on function public.test_session_begin(uuid) to service_role;
