-- Undo of 20261231_lesson_files.sql. Stored files in the bucket "lesson-files" must be removed in the Supabase dashboard first; then delete the bucket there.
drop policy lesson_files_upload on storage.objects; drop policy lesson_files_read on storage.objects; drop policy lesson_files_delete on storage.objects;
drop function public.lesson_files_for_me(); drop function public.lesson_file_remove(uuid); drop function public.lesson_file_share(uuid,uuid,boolean); drop function public.lesson_file_set(uuid,text,text);
drop function public.lesson_file_add(text,text,text); drop function public.lesson_files_mine(); drop function public.lesson_file_may_read(text); drop function public.lesson_file_may_upload();
drop table public.lesson_file_shares; drop table public.lesson_files;
