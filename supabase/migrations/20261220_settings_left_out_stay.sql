-- A limit left out of a settings change keeps its value. Before, greatest(null, 0) gave 0, so one change could set every other limit to 0.
do $$ declare f text := pg_get_functiondef('public.boss_tutor_settings(jsonb)'::regprocedure); g text; begin
  g := regexp_replace(f, 'coalesce\(least\(greatest\(\(p->>''(\w+)''\)::(numeric|int), 0\), (\d+)\), (\w+)\)', 'case when p->>''\1'' is null then \4 else least(greatest((p->>''\1'')::\2, 0), \3) end', 'g');
  if array_length(string_to_array(g, ' is null then '), 1) <> 6 then raise exception 'expected five limits'; end if;
  execute g;
end $$;
