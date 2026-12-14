-- Undo of 20270120_public_fields.sql: every column can be read again, as before. Both the old and the new pages work with it.
grant execute on function public.boss_tutor_invoice(date, numeric), public.boss_tutor_cohort(text, text), public.staff_tutor_cost_report(date, date, text, boolean) to anon;
grant select on public.teachers, public.classes, public.schools, public.reviews, public.payment_settings, public.teacher_qualifications to authenticated;
grant select on public.teachers, public.classes, public.schools, public.reviews, public.payment_settings to anon;
grant select (id, teacher_id, title, issuer, year, verified_at, created_at, school_verified_at, school_verified_by) on public.teacher_qualifications to anon;
grant all on public.tutor_access, public.tutor_certificates, public.tutor_conversations, public.tutor_enrolments, public.tutor_invoices, public.tutor_messages, public.tutor_model_prices, public.tutor_progress, public.tutor_reports, public.tutor_settings, public.tutor_testers to anon, authenticated;
grant insert, update, delete, truncate, references, trigger on public.tutor_lessons, public.tutors to anon, authenticated;
