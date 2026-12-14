-- Undo of 20270107_test_accounts.sql. The test accounts themselves (auth users) are not deleted here; remove them in the Supabase dashboard if wanted.
drop function public.pricing_fx_save(text,integer,integer,text); drop function public.test_accounts_mine(); drop table public.test_accounts;
