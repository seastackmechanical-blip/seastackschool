-- The live API refuses an UPDATE without WHERE ("UPDATE requires a WHERE clause"), so the two settings buttons failed live. Found in the live test of 14 Dec 2026.
-- The sources above (20270102, 20270106) are corrected too; on a fresh database this file changes nothing. No undo: the old text never worked.
do $$ declare f regprocedure; d text; begin
  foreach f in array array['public.lesson_limits_save(numeric,integer,numeric,integer,text)'::regprocedure, 'public.av_settings_save(boolean,integer,integer,integer,integer,text)'::regprocedure] loop
    d := pg_get_functiondef(f);
    d := replace(d, 'link_seconds = p_link_seconds;', 'link_seconds = p_link_seconds where one;'); d := replace(d, 'av_batch = p_batch;', 'av_batch = p_batch where one;');
    execute d;
  end loop;
end $$;
