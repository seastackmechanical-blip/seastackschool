-- undo: the rule is off again and the older text is back; no message is touched
update public.safeguard_settings set hold_minor_messages = false, reason = 'Message protection undone', changed_at = now() where id = 1;
drop function if exists public.my_message_holds();
create or replace function public.minor_message_guard() returns trigger language plpgsql security definer set search_path to '' as $$
begin
  if (select s.hold_minor_messages from public.safeguard_settings s where s.id = 1) and exists (select 1 from public.learners l where l.id = new.learner_id and l.role = 'student' and public.learner_stage(l) <> 'adult') then
    raise exception 'Messages with a student under 18 go through a parent account' using errcode = '42501'; end if;
  return new;
end $$;
drop trigger aa_minor_guard on public.messages;
create trigger aa_minor_guard before insert on public.messages for each row execute function public.minor_message_guard();
