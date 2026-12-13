-- The same right answer sent again never counts as new proof of understanding:
-- 1. the answer box and the chat now give the same answer the same mark of identity; 2. after a miss or "I am lost", repeating an old right answer changes nothing.
-- To undo: run the three replacements the other way round.
do $$ declare f text := pg_get_functiondef('public.tutor_levels_update()'::regprocedure); c record; begin
  for c in select * from (values
    ('md5(lower(regexp_replace(coalesce(said, ''''), ''\W+'', '''', ''g'')))', 'said'),
    ('    if is_extra and not ok then return null; end if;', E'    if ok and exists (select 1 from public.tutor_attempts t where t.user_id = new.user_id and t.lesson = ln and t.exercise = k->>''exercise'' and t.passed and t.answer_hash = said and t.message_id is distinct from new.id)\n      and exists (select 1 from public.tutor_levels v where v.user_id = new.user_id and v.lesson = ln and v.misses > 0) then return null; end if;   -- an old answer again proves nothing new\n    if is_extra and not ok then return null; end if;'),
    ('order by created_at desc limit 1;', E'order by created_at desc limit 1;\n      said := md5(lower(regexp_replace(regexp_replace(coalesce(said, ''''), ''^\\s*Exercise \\w+\\. My answer:'', ''''), ''\\W+'', '''', ''g'')));')
  ) v(old, new) loop
    if array_length(string_to_array(f, c.old), 1) <> 2 then raise exception 'text not found once: %', c.old; end if;
    f := replace(f, c.old, c.new);
  end loop;
  execute f;
end $$;
