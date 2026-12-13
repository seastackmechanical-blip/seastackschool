-- Undoes 20261225. Homework, notes, goals, boards and trial settings made with the new tools are deleted; bookings and messages stay.
select cron.unschedule('seastackschool-market-cleanup');
drop trigger classes_trial_fields on public.classes;
do $$ declare f text; begin
  for f in select p.oid::regprocedure::text from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname ~ '^(boss_market|trial_fields|teacher_trial|book_trial|room_|my_rooms|board_|market_state|market_cleanup)' loop execute 'drop function ' || f; end loop;
  for f in select d from undo_20261225.functions loop execute f; end loop;
end $$;
drop function public.market_on(uuid);
drop table public.board_items, public.lesson_boards, public.room_work, public.room_notes, public.room_goals, public.market_pilot, public.market_settings;
alter table public.bookings drop column trial;
alter table public.classes drop constraint classes_trial_whole, drop column trial_minutes, drop column trial_price;
drop schema undo_20261225 cascade;
