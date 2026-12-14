-- Undo of 20270119_own_account_and_country.sql. Put the old pages back first.
drop trigger zz_country_change on public.teachers; drop trigger zz_country_change on public.schools; drop trigger zz_country_change on public.learners;
drop trigger aa_country_known on public.teachers; drop trigger aa_country_known on public.schools; drop trigger aa_country_known on public.learners;
drop function public.country_change_keep(); drop function public.country_known(); drop table public.country_changes;
drop function public.my_account(); drop function public.my_school_rows(); drop function public.staff_qualifications();
