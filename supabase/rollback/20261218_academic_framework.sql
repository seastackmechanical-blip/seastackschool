-- Undo 20261218_academic_framework.sql. Papers, appeals and corrections saved since then are lost, so copy those tables first if they matter.
-- The changed functions go back to the exact text kept in backup_20261213b._functions. No other data is touched.
drop trigger if exists tutor_lessons_keep_new on public.tutor_lessons;
drop trigger if exists tutor_lessons_keep_old on public.tutor_lessons;
drop trigger if exists tutor_enrolments_version on public.tutor_enrolments;
do $$ declare f record; begin
  for f in select definition from backup_20261213b._functions where proname in ('tutor_begin','tutor_levels_update','tutor_record','tutor_state','tutor_certificate_claim','tutor_certificate_view') loop execute f.definition; end loop;
  for f in select p.oid::regprocedure::text sig from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prokind = 'f' and p.proname = any(array['course_bank_version','course_version','course_keep','tutor_lessons_keep','tutor_enrolments_version',
    'course_load','exam_result','exam_decide','certificate_check','certificate_recheck','tutor_level_redo','grade_set','student_transcript','boss_course_load','exam_state','exam_start','exam_paper','exam_save','exam_submit','grade_appeal',
    'staff_grade_correct','staff_appeal_decide','staff_exam_confirm','staff_exam_void','staff_exam_extra','staff_exam_find','staff_exam_office','staff_exam_bank','boss_course_review','boss_exam_open','my_transcript','staff_transcript',
    'tutor_forget','staff_faculty_quality','exam_mark_begin','exam_mark_save','exam_mark_end']) loop execute 'drop function public.' || substring(f.sig from '[^.]*$'); end loop;
end $$;
drop table public.grade_corrections, public.grade_appeals, public.exam_answers, public.exam_sittings, public.exam_questions, public.exam_extra_time, public.course_reviews, public.course_exams, public.course_skills, public.kept_versions;
drop function public.exam_questions_fixed();
alter table public.tutor_attempts drop column message_id, drop column corrected;
alter table public.tutor_certificates drop column withdrawn_at, drop column course_version;
alter table public.tutor_enrolments drop column course_version;
delete from public.tutor_conversations where kind = 'exam';
alter table public.tutor_conversations drop constraint tutor_conversations_kind_check;
alter table public.tutor_conversations add constraint tutor_conversations_kind_check check (kind in ('lesson','question'));
