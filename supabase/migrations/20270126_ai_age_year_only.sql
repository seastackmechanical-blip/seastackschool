-- AI School: a birth year alone counts as the younger of the two possible ages, so nobody who may be 17 is taken for 18.
do $m$ declare f text := pg_get_functiondef('public.tutor_gate(uuid)'::regprocedure); a text := 'age := public.learner_age(l.birth_date, l.birth_year);';
begin
  if (length(f) - length(replace(f, a, ''))) / length(a) <> 1 then raise exception 'tutor_gate has changed'; end if;
  execute replace(f, a, a || ' if l.birth_date is null and l.birth_year is not null then age := age - 1; end if;');
end $m$;
