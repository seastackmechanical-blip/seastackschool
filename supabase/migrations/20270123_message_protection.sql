-- Private messages between a teacher and a student who is not a confirmed adult are stopped on the server, on every route.
-- Parent accounts and adult students write as before. Nothing is deleted: old messages stay readable for both sides and for staff.
create or replace function public.minor_message_guard() returns trigger language plpgsql security definer set search_path to '' as $$
declare stage text;
begin
  if not coalesce((select s.hold_minor_messages from public.safeguard_settings s where s.id = 1), true) then return new; end if;
  select public.learner_stage(l) into stage from public.learners l where l.id = new.learner_id and l.role = 'student';
  if stage is null or stage = 'adult' then return new; end if;
  -- the other person never learns the age, or that an age is missing
  if new.from_teacher then raise exception 'You cannot write to this account at the moment. For a question about a lesson, write to us on the Help page.' using errcode = '42501'; end if;
  if stage = 'minor' then raise exception 'Students under % do not write to a teacher in private. A parent or legal guardian can write from a parent account. You can always write to us on the Help page.', (select public.minor_limit(l.country) from public.learners l where l.id = new.learner_id) using errcode = '42501'; end if;
  raise exception 'Add your full date of birth under Account to write to a teacher. You can always write to us on the Help page.' using errcode = '42501';
end $$;
drop trigger aa_minor_guard on public.messages;
create trigger aa_minor_guard before insert or update of body, teacher_id, learner_id, from_teacher on public.messages for each row execute function public.minor_message_guard();

-- what the pages need to explain it: the student's own state, and for a teacher only "which conversations are closed", without a reason
create function public.my_message_holds() returns jsonb language sql stable security definer set search_path to '' as $$
  select case when not (select s.hold_minor_messages from public.safeguard_settings s where s.id = 1) then '{"mine":null,"closed":[]}'::jsonb
    else jsonb_build_object(
      'mine', (select nullif(public.learner_stage(l), 'adult') from public.learners l where l.id = (select auth.uid()) and l.role = 'student'),
      'closed', (select coalesce(jsonb_agg(l.id), '[]') from public.learners l where l.role = 'student' and public.learner_stage(l) <> 'adult'
        and (exists (select 1 from public.messages m where m.learner_id = l.id and m.teacher_id = (select auth.uid()))
          or exists (select 1 from public.bookings b join public.classes c on c.id = b.class_id where b.learner_id = l.id and c.teacher_id = (select auth.uid()))))) end $$;
revoke all on function public.my_message_holds() from public, anon;
grant execute on function public.my_message_holds() to authenticated;
update public.safeguard_settings set hold_minor_messages = true, reason = 'Owner approved message protection, 14 December 2026', changed_at = now() where id = 1;
select public.audit('safeguard.setting', 'setting', '1', 'Safeguarding', 'Owner approved message protection, 14 December 2026', '{"hold_messages": true}'::jsonb);
