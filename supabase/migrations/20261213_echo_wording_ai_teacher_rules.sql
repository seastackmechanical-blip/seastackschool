-- Applied 13 Dec 2026 (owner: "fix echo errors"): "AI tutor rules" -> "AI teacher rules" in tutor_can_chat.
CREATE OR REPLACE FUNCTION public.tutor_can_chat(g json)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO ''
AS $function$
  select case
    when not (g->>'open')::boolean then 'Echo is not open yet.'
    when (g->>'paused')::boolean then 'Echo is taking a short break. Please try again later.'
    when (g->>'suspended')::boolean or (g->>'access_paused')::boolean then 'Your access to Echo is paused. Use the Help page if you think this is a mistake.'
    when not (g->>'learner')::boolean and not (g->>'staff')::boolean then 'Echo is for student and parent accounts.'
    when (g->>'needs_birth_year')::boolean then 'Add your birth year under My account first.'
    when (g->>'under13')::boolean then 'Echo is for people aged 13 and over.'
    when not (g->>'accepted')::boolean then 'Please read and accept the AI teacher rules first.'
    when (g->>'minor')::boolean and not (g->>'consented')::boolean then 'A parent or guardian needs to agree first.'
    when (g->>'used_day')::int >= (g->>'daily_cap')::int then 'You have reached today''s message limit. Come back tomorrow.'
    when (g->>'used_month')::int >= (g->>'monthly_cap')::int then 'You have reached this month''s message limit.'
    else null end
$function$;
