-- Undoes 20261227. Open hours, days off and open requests to take away a pass are deleted; bookings and decided marks stay.
set check_function_bodies = off;
drop function public.staff_exam_void(uuid, text); drop function public.grade_set(text, uuid, jsonb, text, boolean);
do $$ declare f text; begin
  for f in select d from undo_20261227.functions loop execute f; end loop;
end $$;
drop function public.class_time_ok(uuid, timestamptz), public.teacher_is_off(uuid, timestamptz, timestamptz), public.my_schedule(), public.schedule_save(jsonb, int, int, uuid[]), public.time_off_add(date, date), public.time_off_remove(uuid), public.market_teachers(),
  public.exam_running(uuid), public.pass_removal_ask(text, uuid, jsonb, text), public.exam_void_now(uuid, text), public.staff_pass_removals(), public.staff_pass_removal_decide(uuid, boolean, text);
drop table public.teacher_schedules, public.teacher_time_off, public.pass_removals;
alter table public.classes drop column open_hours;
revoke all on function public.grade_set(text, uuid, jsonb, text), public.staff_exam_void(uuid, text) from public, anon, authenticated;
grant execute on function public.grade_set(text, uuid, jsonb, text), public.staff_exam_void(uuid, text) to service_role; grant execute on function public.staff_exam_void(uuid, text) to authenticated;
drop schema undo_20261227 cascade;
