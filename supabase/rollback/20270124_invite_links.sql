-- undo: removes the hidden invitation links and their counts; accounts and bookings are not touched
drop trigger if exists zz_invite_join on public.learners;
drop function if exists public.staff_invite_set(uuid, boolean, text), public.staff_invites(), public.my_invite(), public.invite_counts(uuid), public.invite_join(), public.invite_visit(text), public.plain_email(text), public.invite_owner(text);
drop table if exists public.invite_joins, public.invite_visits, public.invite_links;
