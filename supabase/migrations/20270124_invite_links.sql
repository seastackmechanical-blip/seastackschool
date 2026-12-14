-- Invitation links for teachers and schools (hidden: only accounts that can see the new marketplace own one).
-- Only counts are kept: no name, address, country or device. No money: no reward, no discount, the 20% fee is not touched.
create table public.invite_links (owner uuid primary key references auth.users(id) on delete cascade, kind text not null check (kind in ('teacher', 'school')), code text not null unique check (code ~ '^[A-Z0-9]{10}$'), active boolean not null default true, created_at timestamptz not null default now());
create table public.invite_visits (owner uuid not null references public.invite_links(owner) on delete cascade, day date not null default current_date, n int not null default 0, primary key (owner, day));
-- one row for a student or parent account, written once at sign-up: the first invitation counts and nobody can be claimed twice
create table public.invite_joins (learner_id uuid primary key references public.learners(id) on delete cascade, owner uuid not null references public.invite_links(owner) on delete cascade, at timestamptz not null default now(), flag text check (flag in ('own_email', 'many', 'staff')));
create index invite_joins_owner on public.invite_joins(owner);
alter table public.invite_links enable row level security; alter table public.invite_visits enable row level security; alter table public.invite_joins enable row level security;
revoke all on public.invite_links, public.invite_visits, public.invite_joins from public, anon, authenticated;

create function public.invite_owner(p_code text) returns uuid language sql stable security definer set search_path to '' as $$
  select i.owner from public.invite_links i where i.code = upper(left(coalesce(p_code, ''), 12)) and i.active and public.market_on(i.owner)
    and (exists (select 1 from public.teachers t where t.id = i.owner and t.status = 'approved') or exists (select 1 from public.schools s where s.id = i.owner and s.status = 'approved')) $$;
-- the same mailbox written in another way ("a.b+1@gmail.com") is the same person
create function public.plain_email(e text) returns text language sql immutable set search_path to '' as $$
  select case when split_part(x, '@', 2) in ('gmail.com', 'googlemail.com') then replace(split_part(split_part(x, '@', 1), '+', 1), '.', '') || '@gmail.com' else split_part(split_part(x, '@', 1), '+', 1) || '@' || split_part(x, '@', 2) end from (select lower(btrim(coalesce(e, ''))) x) z $$;

create function public.invite_visit(p_code text) returns void language plpgsql security definer set search_path to '' as $$
declare h json := coalesce(nullif(current_setting('request.headers', true), ''), '{}')::json; ua text := coalesce(h ->> 'user-agent', ''); o uuid := public.invite_owner(p_code);
begin
  if o is null or ua = '' or ua ~* '(bot|crawl|spider|slurp|headless|lighthouse|preview|monitor|curl|python|wget)' or (select auth.uid()) = o then return; end if;
  insert into public.invite_visits as v (owner, n) values (o, 1) on conflict (owner, day) do update set n = least(v.n + 1, 2000);
end $$;

create function public.invite_join() returns trigger language plpgsql security definer set search_path to '' as $$
declare u record; o uuid; f text;
begin
  select a.email, a.raw_user_meta_data ->> 'invite' as code into u from auth.users a where a.id = new.id;
  if coalesce(u.code, '') = '' then return new; end if;
  o := public.invite_owner(u.code);
  if o is null or o = new.id then return new; end if;
  perform pg_advisory_xact_lock(hashtextextended('invite:' || o, 0));
  if exists (select 1 from auth.users a where public.plain_email(a.email) = public.plain_email(u.email) and a.id <> new.id) then f := 'own_email';
  elsif (select count(*) from public.invite_joins j where j.owner = o and j.at > now() - interval '1 hour') >= 20 then f := 'many'; end if;
  insert into public.invite_joins (learner_id, owner, flag) values (new.id, o, f) on conflict do nothing;
  return new;
exception when others then return new;      -- a counting problem never stops a sign-up
end $$;
create trigger zz_invite_join after insert on public.learners for each row execute function public.invite_join();

-- the counts of one owner. A join counts after the email address is confirmed and while it carries no flag.
create function public.invite_counts(p_owner uuid) returns jsonb language sql stable security definer set search_path to '' as $$
  with j as (select j.learner_id from public.invite_joins j join auth.users u on u.id = j.learner_id where j.owner = p_owner and j.flag is null and u.email_confirmed_at is not null),
  b as (select b.id, b.learner_id, b.starts_at, b.status, b.status = 'booked' and b.attendance is distinct from 'no_show' and b.starts_at + make_interval(mins => c.duration_min) < now() as done
    from public.bookings b join j on j.learner_id = b.learner_id join public.classes c on c.id = b.class_id join public.teachers t on t.id = c.teacher_id where t.id = p_owner or t.school_id = p_owner),
  d as (select b.learner_id, count(*) n, min(b.starts_at) first from b where b.done group by 1),
  p as (select coalesce(sum(p.amount_cents), 0) gross, coalesce(sum(p.fee_cents), 0) fee, p.currency from public.payments p join b on b.id = p.booking_id where p.status in ('paid', 'kept') group by p.currency)
  select jsonb_build_object('visits', (select coalesce(sum(v.n), 0) from public.invite_visits v where v.owner = p_owner), 'joined', (select count(*) from j),
    'first_bookings', (select count(distinct b.learner_id) from b where b.status = 'booked'), 'completed', (select count(*) from b where b.done),
    'returning', (select count(*) from d where d.n >= 2),
    'month_base', (select count(*) from d where d.first < now() - interval '30 days'),
    'month_stayed', (select count(*) from d where d.first < now() - interval '30 days' and exists (select 1 from b where b.learner_id = d.learner_id and b.done and b.starts_at > d.first and b.starts_at <= d.first + interval '30 days')),
    'money', (select coalesce(jsonb_agg(jsonb_build_object('currency', p.currency, 'gross', p.gross, 'fee', p.fee)), '[]') from p)) $$;

create function public.my_invite() returns jsonb language plpgsql security definer set search_path to '' as $$
declare me uuid := (select auth.uid()); k text; c text; l public.invite_links;
begin
  if me is null or not public.market_on(me) then raise exception 'This is not open yet' using errcode = '42501'; end if;
  k := case when exists (select 1 from public.teachers t where t.id = me and t.status = 'approved') then 'teacher' when exists (select 1 from public.schools s where s.id = me and s.status = 'approved') then 'school' end;
  if k is null then raise exception 'An approved teacher or school can invite students' using errcode = '42501'; end if;
  select * into l from public.invite_links where owner = me;
  if not found then
    loop c := upper(substr(md5(gen_random_uuid()::text), 1, 10)); begin insert into public.invite_links (owner, kind, code) values (me, k, c) on conflict (owner) do nothing; exit; exception when unique_violation then null; end; end loop;
    select * into l from public.invite_links where owner = me;
  end if;
  return public.invite_counts(me) || jsonb_build_object('code', l.code, 'kind', l.kind, 'active', l.active, 'since', l.created_at);
end $$;

create function public.staff_invites() returns jsonb language plpgsql stable security definer set search_path to '' as $$
begin
  if not public.is_admin() then raise exception 'Staff only' using errcode = '42501'; end if;
  return (select coalesce(jsonb_agg(public.invite_counts(i.owner) || jsonb_build_object('owner', i.owner, 'kind', i.kind, 'active', i.active, 'name', coalesce((select t.full_name from public.teachers t where t.id = i.owner), (select s.name from public.schools s where s.id = i.owner)),
    'held', (select coalesce(jsonb_object_agg(z.flag, z.n), '{}') from (select j.flag, count(*) n from public.invite_joins j where j.owner = i.owner and j.flag is not null group by 1) z)) order by i.created_at), '[]') from public.invite_links i);
end $$;
create function public.staff_invite_set(p_owner uuid, p_active boolean, p_reason text) returns void language plpgsql security definer set search_path to '' as $$
begin
  if not public.is_admin() then raise exception 'Staff only' using errcode = '42501'; end if;
  if char_length(btrim(coalesce(p_reason, ''))) < 5 then raise exception 'Write the reason'; end if;
  update public.invite_links set active = coalesce(p_active, active) where owner = p_owner; if not found then raise exception 'Invitation not found'; end if;
  perform public.audit('invite.set', 'invite', p_owner::text, 'Invitation link', p_reason, jsonb_build_object('active', p_active));
end $$;
revoke all on function public.invite_owner(text), public.plain_email(text), public.invite_visit(text), public.invite_join(), public.invite_counts(uuid), public.my_invite(), public.staff_invites(), public.staff_invite_set(uuid, boolean, text) from public, anon, authenticated;
grant execute on function public.invite_visit(text) to anon, authenticated;
grant execute on function public.my_invite(), public.staff_invites(), public.staff_invite_set(uuid, boolean, text) to authenticated;
