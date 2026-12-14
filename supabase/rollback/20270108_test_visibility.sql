-- Undo of 20270108_test_visibility.sql
alter policy teachers_public_read on public.teachers using (status = 'approved');
alter policy schools_public_read on public.schools using (status = 'approved');
alter policy classes_public_read on public.classes using (review_status = 'approved' and exists (select 1 from public.teachers t where t.id = classes.teacher_id and t.status = 'approved'));
drop function public.is_test_account(uuid);
