-- Internal test accounts never appear to the public (14 Dec 2026). A TEST teacher, school or class is visible only to staff and to other test accounts.
-- Undo: supabase/rollback/20270108_test_visibility.sql
create function public.is_test_account(p_uid uuid) returns boolean language sql stable security definer set search_path to '' as $$
  select p_uid is not null and exists (select 1 from public.test_accounts t where t.user_id = p_uid);
$$;
revoke all on function public.is_test_account(uuid) from public, anon; grant execute on function public.is_test_account(uuid) to anon, authenticated, service_role;
alter policy teachers_public_read on public.teachers using (status = 'approved' and (not public.is_test_account(id) or public.is_test_account((select auth.uid())) or (select public.is_admin())));
alter policy schools_public_read on public.schools using (status = 'approved' and (not public.is_test_account(id) or public.is_test_account((select auth.uid())) or (select public.is_admin())));
alter policy classes_public_read on public.classes using (review_status = 'approved' and exists (select 1 from public.teachers t where t.id = classes.teacher_id and t.status = 'approved')
  and (not public.is_test_account(teacher_id) or public.is_test_account((select auth.uid())) or (select public.is_admin())));
