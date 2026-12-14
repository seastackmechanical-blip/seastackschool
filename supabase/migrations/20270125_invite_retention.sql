-- Invitation links: how many people still learn after 30, 60 and 90 days. Only people whose time has passed are in the base.
create or replace function public.invite_counts(p_owner uuid) returns jsonb language sql stable security definer set search_path to '' as $$
  with j as (select j.learner_id from public.invite_joins j join auth.users u on u.id = j.learner_id where j.owner = p_owner and j.flag is null and u.email_confirmed_at is not null),
  b as (select b.id, b.learner_id, b.starts_at, b.status, b.status = 'booked' and b.attendance is distinct from 'no_show' and b.starts_at + make_interval(mins => c.duration_min) < now() as done
    from public.bookings b join j on j.learner_id = b.learner_id join public.classes c on c.id = b.class_id join public.teachers t on t.id = c.teacher_id where t.id = p_owner or t.school_id = p_owner),
  d as (select b.learner_id, count(*) n, min(b.starts_at) first from b where b.done group by 1),
  p as (select coalesce(sum(p.amount_cents), 0) gross, coalesce(sum(p.fee_cents), 0) fee, p.currency from public.payments p join b on b.id = p.booking_id where p.status in ('paid', 'kept') group by p.currency)
  select jsonb_build_object('visits', (select coalesce(sum(v.n), 0) from public.invite_visits v where v.owner = p_owner), 'joined', (select count(*) from j),
    'first_bookings', (select count(distinct b.learner_id) from b where b.status = 'booked'), 'completed', (select count(*) from b where b.done),
    'returning', (select count(*) from d where d.n >= 2),
    'keep', (select jsonb_agg(jsonb_build_object('days', k.n, 'base', (select count(*) from d where d.first < now() - make_interval(days => k.n)),
      'stayed', (select count(*) from d where d.first < now() - make_interval(days => k.n) and exists (select 1 from b where b.learner_id = d.learner_id and b.done and b.starts_at > d.first + make_interval(days => k.n - 30) and b.starts_at <= d.first + make_interval(days => k.n)))) order by k.n) from (values (30), (60), (90)) k(n)),
    'money', (select coalesce(jsonb_agg(jsonb_build_object('currency', p.currency, 'gross', p.gross, 'fee', p.fee)), '[]') from p)) $$;
