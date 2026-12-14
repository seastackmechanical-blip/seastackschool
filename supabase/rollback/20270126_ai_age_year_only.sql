-- undo of 20270126
do $m$ declare f text := pg_get_functiondef('public.tutor_gate(uuid)'::regprocedure); a text := 'age := public.learner_age(l.birth_date, l.birth_year);';
begin
  if (length(f) - length(replace(f, a, ''))) / length(a) <> 1 then raise exception 'tutor_gate has changed'; end if;
  execute replace(f, a || ' if l.birth_date is null and l.birth_year is not null then age := age - 1; end if;', a);
end $m$;
