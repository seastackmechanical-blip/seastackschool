-- A wall around the TEST accounts (14 Dec 2026). They deal only with each other, never with a genuine person, and never with money or email.
-- It does not depend on payments being closed: it also holds on the day payments open. The stripe-connect function has the same rule before it calls Stripe.
-- Undo: supabase/rollback/20270111_test_wall.sql
create function public.test_wall() returns trigger language plpgsql security definer set search_path to '' as $$
declare a boolean; b boolean;
begin
  if tg_table_name = 'bookings' then
    a := public.is_test_account(new.learner_id); b := public.is_test_account((select c.teacher_id from public.classes c where c.id = new.class_id));
    if a is distinct from b then raise exception 'Test accounts can book only with each other.'; end if;
    if a then insert into public.booking_notifications (booking_id, event, recipients) values (new.id, 'booked', 0), (new.id, 'cancelled', 0); end if;   -- counts as sent, so no email goes out
  elsif tg_table_name = 'messages' then
    if public.is_test_account(new.learner_id) is distinct from public.is_test_account(new.teacher_id) then raise exception 'Test accounts can write only to each other.'; end if;
  elsif tg_table_name = 'payments' then
    if public.is_test_account(new.learner_id) or public.is_test_account(new.teacher_id) then raise exception 'Test accounts cannot pay or be paid.'; end if;
  elsif tg_table_name = 'teacher_payouts' then
    if public.is_test_account(new.teacher_id) then raise exception 'Test accounts cannot pay or be paid.'; end if;
  elsif tg_table_name = 'school_payouts' then
    if public.is_test_account(new.school_id) then raise exception 'Test accounts cannot pay or be paid.'; end if;
  elsif tg_table_name = 'notifications' then
    if public.is_test_account(new.user_id) then new.emailed_at := now(); new.email_error := 'test account: no email'; end if;
  end if;
  return new;
end $$;
revoke all on function public.test_wall() from public, anon, authenticated;
create trigger test_wall after insert on public.bookings for each row execute function public.test_wall();
create trigger test_wall before insert on public.messages for each row execute function public.test_wall();
create trigger test_wall before insert or update on public.payments for each row execute function public.test_wall();
create trigger test_wall before insert or update on public.teacher_payouts for each row execute function public.test_wall();
create trigger test_wall before insert or update on public.school_payouts for each row execute function public.test_wall();
create trigger aa_test_wall before insert on public.notifications for each row execute function public.test_wall();
