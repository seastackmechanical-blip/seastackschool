-- Undo of 20270117_country_gates.sql. No account, class, booking or message is changed.
drop trigger zz_country_gate on public.teachers; drop trigger zz_country_gate on public.schools; drop trigger zz_country_gate on public.learners; drop trigger zz_country_gate on public.classes; drop trigger zz_country_gate on public.bookings; drop trigger zz_country_gate on public.messages; drop trigger zz_country_gate on public.tutor_enrolments;
drop function public.country_gate_trg(), public.country_gate_report(), public.country_gate_set(text,text,integer,text), public.country_gate_impact(), public.gate_sides(uuid,uuid), public.country_gate(text,text,jsonb), public.gate_reason(text,text,jsonb), public.gate_teacher(public.teachers), public.gate_school(public.schools), public.gate_learner(public.learners), public.gate_party(text,uuid,text,text,text[]);
alter function public.country_code(text) security invoker; create or replace function public.country_code(p text) returns text language sql immutable set search_path to '' as $$
  select case when upper(btrim(p)) ~ '^[A-Z]{2}$' then upper(btrim(p)) else case lower(btrim(p)) when 'canada' then 'CA' when 'nigeria' then 'NG' when 'united states' then 'US' when 'usa' then 'US' when 'united kingdom' then 'GB' else null end end;
$$;
create or replace function public.payment_country_check() returns trigger language plpgsql security definer set search_path to '' as $$
declare pc text := public.country_code((select t.country from public.teachers t where t.id = new.teacher_id)); sc text := case when new.school_id is null then 'market' else 'schools' end;
begin
  if not coalesce((select s.payouts_enabled from public.payment_settings s where s.id = 1), false) then raise exception 'Payments wait until teachers can be paid out.' using errcode = '42501'; end if;
  if new.school_id is not null then pc := public.country_code((select s.country from public.schools s where s.id = new.school_id)); end if;
  if not (public.country_pair_open(pc, null, sc, 'paid_booking') and public.country_pair_open(pc, null, sc, 'payment_collection') and coalesce((public.country_rule_now(pc, sc, 'teacher_payout') ->> 'open')::boolean, false)) then
    raise exception 'Payments are not open for these countries yet.' using errcode = '42501'; end if;
  return new;
end $$;
drop table public.country_gates, public.country_gate_log, public.country_names;
alter table public.country_rules disable trigger country_rules_locked; delete from public.country_rules where country = 'XA'; alter table public.country_rules enable trigger country_rules_locked;
