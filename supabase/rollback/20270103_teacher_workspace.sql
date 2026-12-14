-- Undo of 20270103_teacher_workspace.sql. Removes the saved resources and the use records of the assistant.
drop function public.assistant_settings_save(boolean,integer,numeric,text); drop function public.assistant_staff(); drop function public.resources_for_me(); drop function public.resource_remove(uuid); drop function public.resource_copy(uuid);
drop function public.resource_share(uuid,uuid,boolean); drop function public.resource_approve(uuid,boolean); drop function public.resource_save(uuid,text,text,text,text,text,text); drop function public.resources_mine();
drop function public.assistant_done(bigint,integer,integer); drop function public.assistant_begin(uuid,text); drop function public.workspace_teacher();
drop table public.teacher_resource_shares; drop table public.teacher_resources; drop table public.assistant_usage; drop table public.assistant_settings;
