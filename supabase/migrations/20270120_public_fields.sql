-- Public corrections approved by the owner on 14 December 2026, part 2. Undo: supabase/rollback/20270120_public_fields.sql
-- Put the new pages live BEFORE this: the old pages ask for every column and would be refused.

-- Internal fields. Until now every column of a public teacher, class, school or review could be read by anybody. Now only the public columns can be read directly.
revoke select on public.teachers, public.classes, public.schools, public.reviews, public.payment_settings, public.teacher_qualifications from anon, authenticated;
grant select (id, full_name, city, timezone, years_experience, languages, intro, experience, status, created_at, school_id, identity_checked_at, headline, country, education, subjects, teaches, photo) on public.teachers to anon, authenticated;
grant select (id, teacher_id, title, subject, language, type, price, capacity, level, age_min, age_max, days, start_time, duration_min, created_at, mode, place_city, review_status, trial_minutes, trial_price, open_hours) on public.classes to anon, authenticated;
grant select (id, name, country, city, website, about, status, created_at, school_type, founded_year, accreditation) on public.schools to anon, authenticated;
grant select (id, teacher_id, author, stars, body, hidden, created_at, updated_at) on public.reviews to anon, authenticated;
grant select (id, enabled, fee_percent, currency, refund_hours, paused, pause_note) on public.payment_settings to anon, authenticated;
grant select (id, teacher_id, title, issuer, year, verified_at, created_at, school_verified_at) on public.teacher_qualifications to anon, authenticated;
-- staff commands refuse a visitor inside; now a visitor cannot call them at all
revoke execute on function public.boss_tutor_invoice(date, numeric), public.boss_tutor_cohort(text, text), public.staff_tutor_cost_report(date, date, text, boolean) from public, anon;
grant execute on function public.boss_tutor_invoice(date, numeric), public.boss_tutor_cohort(text, text), public.staff_tutor_cost_report(date, date, text, boolean) to authenticated;
-- The AI School tables had every right for everybody, and only the row rules kept people out. No row could be read or changed, but one lock is not enough.
revoke all on public.tutor_access, public.tutor_certificates, public.tutor_conversations, public.tutor_enrolments, public.tutor_invoices, public.tutor_lessons, public.tutor_messages, public.tutor_model_prices, public.tutor_progress, public.tutor_reports, public.tutor_settings, public.tutor_testers, public.tutors from anon;
revoke insert, update, delete, truncate, references, trigger on public.tutor_access, public.tutor_certificates, public.tutor_conversations, public.tutor_enrolments, public.tutor_invoices, public.tutor_lessons, public.tutor_messages, public.tutor_model_prices, public.tutor_progress, public.tutor_reports, public.tutor_settings, public.tutor_testers, public.tutors from authenticated;
revoke select on public.tutor_access, public.tutor_certificates, public.tutor_invoices, public.tutor_model_prices, public.tutor_reports, public.tutor_settings, public.tutor_testers, public.tutor_messages from authenticated;
-- a student reads the words of their own chats, not the model, the tokens or the cost
grant select (id, conversation_id, user_id, role, body, hidden, fixed, redacted, check_result, created_at) on public.tutor_messages to authenticated;
