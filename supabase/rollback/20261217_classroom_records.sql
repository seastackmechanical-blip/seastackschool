-- Undo 20261217_classroom_records.sql. Student work, records and reviews saved since then are lost, so copy those tables first if they matter.
-- The six changed functions go back to the exact text kept in backup_20261213._functions. No other data is touched.
drop trigger if exists tutor_reports_context on public.tutor_reports;
drop trigger if exists tutor_levels_update on public.tutor_messages;
do $$ declare f record; begin
  for f in select definition from backup_20261213._functions where proname in ('staff_tutor_overview','staff_tutor_read','tutor_cleanup','tutor_gate','tutor_begin','boss_tutor_settings') loop execute f.definition; end loop;
end $$;
drop function public.tutor_my_record(text), public.staff_student_record(text,text,text), public.tutor_record(uuid,text), public.tutor_work_get(int), public.tutor_work_save(int,jsonb),
  public.tutor_work_ok(uuid,int), public.staff_lesson_reviews(), public.boss_lesson_review(int,text,jsonb), public.staff_school_office(), public.boss_school_role(text,text,boolean),
  public.boss_tutor_budget(text,numeric), public.tutor_teacher_spent(text), public.school_can(text), public.tutor_levels_update(), public.tutor_lesson_status(uuid,int),
  public.tutor_reports_context(), public.tutor_teacher_version(text,jsonb,text), public.tutor_lesson_version(int);
drop table public.tutor_work, public.tutor_levels, public.tutor_attempts, public.lesson_reviews, public.school_roles;
alter table public.tutor_reports drop column context;
alter table public.tutors drop column monthly_budget_usd;
alter table public.tutor_settings drop column staff_daily_cap, drop column staff_monthly_cap, drop column student_budget_usd, drop column staff_budget_usd;
update public.tutor_settings s set daily_cap = b.daily_cap, monthly_cap = b.monthly_cap from backup_20261213.tutor_settings b where s.id = b.id;
