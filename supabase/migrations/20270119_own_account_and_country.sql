-- Public corrections approved by the owner on 14 December 2026, part 1: adds only, so the old and the new pages both work. Undo: supabase/rollback/20270119_own_account_and_country.sql

-- 1. A person's own records, in one answer instead of ten. Always for the person who asks: there is no id to send.
create function public.my_account() returns jsonb language sql stable security definer set search_path to '' as $$
  with me as (select (select auth.uid()) id)
  select case when me.id is null then null else jsonb_build_object(
    'staff', public.staff_state(),
    'teacher', (select to_jsonb(t) - array['referred_by', 'referred_at', 'approved_via'] from public.teachers t where t.id = me.id),
    'classes', (select coalesce(jsonb_agg(to_jsonb(c) - 'reviewed_by' order by c.created_at), '[]') from public.classes c where c.teacher_id = me.id),
    'quals', (select coalesce(jsonb_agg(to_jsonb(x) - array['verified_by', 'school_verified_by'] order by x.created_at), '[]') from public.teacher_qualifications x where x.teacher_id = me.id),
    'learner', (select to_jsonb(l) - array['referred_by', 'referred_at'] from public.learners l where l.id = me.id),
    'children', (select coalesce(jsonb_agg(to_jsonb(k) order by k.created_at), '[]') from public.children k where k.parent_id = me.id),
    'affiliate', (select to_jsonb(a) from public.affiliates a where a.id = me.id),
    'school', (select to_jsonb(s) from public.schools s where s.id = me.id),
    'school_private', (select to_jsonb(p) from public.school_private p where p.id = me.id),
    'reviews', (select coalesce(jsonb_agg(jsonb_build_object('id', r.id, 'teacher_id', r.teacher_id, 'stars', r.stars, 'body', r.body, 'hidden', r.hidden)), '[]') from public.reviews r where r.learner_id = me.id)) end from me $$;
-- a school sees the full records of its own teachers, as before; the reviewer's account number is no longer included
create function public.my_school_rows() returns jsonb language sql stable security definer set search_path to '' as $$
  with mine as (select t.* from public.teachers t where t.school_id = (select auth.uid()))
  select jsonb_build_object(
    'teachers', (select coalesce(jsonb_agg(to_jsonb(t) - array['referred_by', 'referred_at', 'approved_via'] order by t.created_at), '[]') from mine t),
    'classes', (select coalesce(jsonb_agg(to_jsonb(c) - 'reviewed_by' order by c.created_at), '[]') from public.classes c where c.teacher_id in (select id from mine)),
    'reviews', (select coalesce(jsonb_agg(to_jsonb(r) - array['learner_id', 'hidden_by'] order by r.updated_at desc), '[]') from public.reviews r where r.teacher_id in (select id from mine)),
    'quals', (select coalesce(jsonb_agg(to_jsonb(x) - array['verified_by', 'school_verified_by'] order by x.created_at), '[]') from public.teacher_qualifications x where x.teacher_id in (select id from mine))) $$;
create function public.staff_qualifications() returns jsonb language plpgsql stable security definer set search_path to '' as $$
begin
  if not public.is_admin() then raise exception 'Staff only' using errcode = '42501'; end if;
  return (select coalesce(jsonb_agg(to_jsonb(x) order by x.created_at), '[]') from public.teacher_qualifications x);
end $$;
revoke all on function public.my_account(), public.my_school_rows(), public.staff_qualifications() from public, anon; grant execute on function public.my_account(), public.my_school_rows(), public.staff_qualifications() to authenticated;

-- 2. Country of residence. A change is kept with its date; the person can read the list, and it goes when the account goes.
create table public.country_changes (id bigint generated always as identity primary key, user_id uuid not null references auth.users (id) on delete cascade, account text not null check (account in ('teachers', 'schools', 'learners')),
  old_country text not null default '', new_country text not null default '', by_staff boolean not null default false, changed_at timestamptz not null default now());
create index country_changes_user on public.country_changes (user_id, changed_at desc);
alter table public.country_changes enable row level security; revoke all on public.country_changes from anon, authenticated; grant select on public.country_changes to authenticated;
create policy country_changes_own on public.country_changes for select to authenticated using (user_id = (select auth.uid()));
create function public.country_change_keep() returns trigger language plpgsql security definer set search_path to '' as $$
begin
  if tg_op = 'INSERT' then
    if coalesce(btrim(new.country), '') <> '' then insert into public.country_changes (user_id, account, new_country) values (new.id, tg_table_name, new.country); end if;
  elsif new.country is distinct from old.country then
    insert into public.country_changes (user_id, account, old_country, new_country, by_staff) values (new.id, tg_table_name, coalesce(old.country, ''), coalesce(new.country, ''), coalesce((select auth.uid()) <> new.id, true));
  end if; return null;
end $$;
-- a name we cannot read is refused when somebody changes it; old values stay until the person changes them
create function public.country_known() returns trigger language plpgsql security definer set search_path to '' as $$
begin
  if new.country is distinct from old.country and coalesce(btrim(new.country), '') <> '' and public.country_code(new.country) is null then raise exception 'Choose the country from the list.' using errcode = '22023'; end if;
  return new;
end $$;
revoke all on function public.country_change_keep(), public.country_known() from public, anon, authenticated;
create trigger aa_country_known before update of country on public.teachers for each row execute function public.country_known();
create trigger aa_country_known before update of country on public.schools for each row execute function public.country_known();
create trigger aa_country_known before update of country on public.learners for each row execute function public.country_known();
create trigger zz_country_change after insert or update of country on public.teachers for each row execute function public.country_change_keep();
create trigger zz_country_change after insert or update of country on public.schools for each row execute function public.country_change_keep();
create trigger zz_country_change after insert or update of country on public.learners for each row execute function public.country_change_keep();
