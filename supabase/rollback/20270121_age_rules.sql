-- Undo of 20270121_age_rules.sql
create or replace function public.gate_learner(l public.learners) returns jsonb language sql stable security definer set search_path to '' as $$
  select public.gate_party('student', l.id, l.country, 'student_registration', array[case when l.role = 'parent' then null when l.birth_year is null and l.birth_date is null then 'the date of birth'
    when public.learner_age(l.birth_date, l.birth_year) < 18 then 'a parent''s consent (under 18)' end]);
$$;
drop function public.staff_age_rules(); drop function public.boss_age_rule(text, int, int, int, text, text, boolean, text); drop function public.age_rule(text);
drop table public.age_rule_log; drop table public.age_rules;
