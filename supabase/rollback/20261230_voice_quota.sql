-- Undo of 20261230_voice_quota.sql. Remove the teacher-voice function from the server first.
drop function public.voice_take(integer); drop table public.voice_usage;
