-- A private store that only staff can open (14 Dec 2026). First use: the temporary 3D test figure for #/demo3d. The boss adds and removes files.
-- Undo: remove the files in the Storage page first, then drop the three policies and delete the bucket.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types) values ('staff-files', 'staff-files', false, 15728640, array['model/gltf-binary']) on conflict (id) do nothing;
create policy staff_files_read on storage.objects for select to authenticated using (bucket_id = 'staff-files' and (select public.is_admin()));
create policy staff_files_add on storage.objects for insert to authenticated with check (bucket_id = 'staff-files' and (select public.is_boss()));
create policy staff_files_remove on storage.objects for delete to authenticated using (bucket_id = 'staff-files' and (select public.is_boss()));
