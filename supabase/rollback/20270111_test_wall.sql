-- Undo of 20270111_test_wall.sql
drop trigger if exists test_wall on public.bookings; drop trigger if exists test_wall on public.messages; drop trigger if exists test_wall on public.payments;
drop trigger if exists test_wall on public.teacher_payouts; drop trigger if exists test_wall on public.school_payouts; drop trigger if exists aa_test_wall on public.notifications;
drop function public.test_wall();
