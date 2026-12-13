-- Undo of 20270101_course_pricing.sql. The audit trail keeps its lines.
drop function public.pricing_limit_save(text,text,numeric,numeric,numeric,numeric,boolean,text,text); drop function public.pricing_step(text,text,text,text); drop function public.pricing_price_save(text,text,text,numeric,numeric,integer,date,text);
drop function public.pricing_course_save(jsonb,text); drop function public.pricing_load(); drop function public.pricing_warnings(text,text); drop function public.pricing_problems(text,text);
alter table public.tutor_enrolments drop column price_agreed, drop column price_currency, drop column price_agreed_at;
drop table public.course_prices; drop table public.course_pricing; drop table public.course_limits;
