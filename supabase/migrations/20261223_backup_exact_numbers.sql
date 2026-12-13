-- Rows travel as text, so a number such as 2.50 arrives exactly as it was stored.
do $$ declare f text := pg_get_functiondef('public.backup_export()'::regprocedure); begin
  if array_length(string_to_array(f, '''rows'', rows,'), 1) <> 2 then raise exception 'text not found once'; end if;
  execute replace(f, '''rows'', rows,', '''rows'', rows::text,');
end $$;
