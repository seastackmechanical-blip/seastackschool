-- Owner: "keep all chats" (13 Dec 2026). "Delete chat" now only hides a chat from the learner;
-- every message is kept as a record (normal retention applies) and staff can still see it.
create or replace function public.tutor_delete_conversation(p_id uuid)
returns void language plpgsql security definer set search_path to '' as $function$
declare uid uuid := (select auth.uid());
begin
  update public.tutor_conversations set deleted_at = now() where id = p_id and user_id = uid and deleted_at is null;
end $function$;
