-- Undo of 20270115_country_rules.sql. The decisions recorded in these tables are lost: save them first.
drop trigger payment_country_check on public.payments; drop function public.payment_country_check();
drop function public.country_rules_load(text); drop function public.country_rule_propose(text,text,text,text,text,text,text,date,date); drop function public.country_rule_decide(bigint,boolean,text);
drop function public.country_pair_open(text,text,text,text); drop function public.country_rule_now(text,text,text,date); drop function public.country_code(text);
drop table public.country_rules; drop table public.education_rules; drop function public.country_rules_locked(); drop sequence public.country_rules_no;
