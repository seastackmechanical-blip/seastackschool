-- Undo 20261224. Scenario answers stay as extra exercises; second checks and reviewer access are lost, so copy those tables first if they matter.
do $$ declare t text; f record; begin
  foreach t in array array['grade_corrections','grade_appeals','exam_sittings','tutor_certificates'] loop execute 'drop trigger if exists record_alert on public.' || t; end loop;
  for f in select definition from undo_20261224.functions loop execute f.definition; end loop;
end $$;
do $$ declare f text; begin
  foreach f in array array['tutor_proof_due(uuid,int)','tutor_challenge_get(uuid,int)','lesson_challenges_load(text,jsonb)','appeal_note(text,uuid)','record_alert()','reviewer_ok(text)','boss_reviewer(text,text,text,text,date)','reviewer_home()','reviewer_pack(text)','reviewer_decide(text,int,text,jsonb)'] loop
    execute 'drop function public.' || f; end loop;
end $$;
delete from public.grade_appeals where round = 2;
drop index public.grade_appeals_round;
alter table public.grade_appeals drop column round;
create unique index grade_appeals_one on public.grade_appeals (kind, target);
alter table public.tutor_attempts drop column challenge;
alter table public.tutor_levels drop column proof_from, drop column proof_why;
drop table public.lesson_challenges, public.academic_reviewers;
drop schema undo_20261224 cascade;
