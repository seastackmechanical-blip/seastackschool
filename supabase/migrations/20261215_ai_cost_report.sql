-- AI cost log + pilot cost report (Payments & Finance, owner: "build cost report", 13 Dec 2026).
-- Every tutor reply was already costed in tutor_messages. This adds:
--   * prices per model (so a model switch is costed correctly; unknown model = flagged, costed at the highest price)
--   * on each message: tutor, version (free/team/anytime) and is_staff, copied when written
--   * a pilot cohort marker on tutor_testers
--   * the monthly Anthropic invoice total typed in by the boss, for the 10% check
--   * staff_tutor_cost_report(): cost per lesson / per learner (median, 90th percentile, max) by course and version
--   * a weekly admin alert with the headline numbers
-- Learners see no change. No money is involved.

create table public.tutor_model_prices (
  model text not null,
  valid_from date not null default '2026-01-01',
  price_in numeric not null,            -- USD per million tokens
  price_out numeric not null,
  price_cache_read numeric not null,
  price_cache_write numeric not null,   -- 5-minute cache write (1.25 x input)
  note text,
  primary key (model, valid_from)
);
alter table public.tutor_model_prices enable row level security;   -- read only through definer functions
insert into public.tutor_model_prices (model, price_in, price_out, price_cache_read, price_cache_write, note) values
  ('claude-sonnet-5-5', 2.00, 10.00, 0.10, 2.50, 'Anthropic list price, Nov 2026'),
  ('claude-opus-5-5',   4.00, 20.00, 0.20, 5.00, 'Anthropic list price, Nov 2026'),
  ('claude-haiku-5-5',  0.10,  0.50, 0.01, 0.125, 'Anthropic list price, Nov 2026 (prompts up to 100K tokens); cache read assumed 10% of input');

alter table public.tutor_messages
  add column tutor text,
  add column version text check (version in ('free','team','anytime')),
  add column is_staff boolean not null default false,
  add column price_unknown boolean not null default false;
create index on public.tutor_messages (tutor, version, created_at);

alter table public.tutor_testers add column cohort text check (cohort is null or cohort ~ '^[a-z0-9-]{2,30}$');

create table public.tutor_invoices (
  month date primary key check (extract(day from month) = 1),
  amount_usd numeric(10,2) not null check (amount_usd >= 0),
  entered_by uuid references auth.users(id) on delete set null,
  entered_at timestamptz not null default now()
);
alter table public.tutor_invoices enable row level security;

-- Tag every message when it is written, and cost assistant replies from the price table.
create or replace function public.tutor_messages_tag()
returns trigger language plpgsql security definer set search_path to '' as $$
declare p public.tutor_model_prices; ver text;
begin
  select l.tutor into new.tutor from public.tutor_conversations c join public.tutor_lessons l on l.n = c.lesson where c.id = new.conversation_id;
  select e.version into ver from public.tutor_enrolments e where e.user_id = new.user_id and e.tutor = new.tutor;
  new.version := coalesce(ver, 'free');
  new.is_staff := exists (select 1 from public.admins a where a.user_id = new.user_id);
  if new.role = 'assistant' and new.model is not null then
    select * into p from public.tutor_model_prices m
      where new.model like m.model || '%' and m.valid_from <= current_date order by m.valid_from desc limit 1;
    if not found then
      select * into p from public.tutor_model_prices order by price_out desc limit 1;
      new.price_unknown := true;
    end if;
    new.cost_usd := (coalesce(new.in_tokens,0) * p.price_in + coalesce(new.out_tokens,0) * p.price_out
                   + coalesce(new.cache_read_tokens,0) * p.price_cache_read + coalesce(new.cache_write_tokens,0) * p.price_cache_write) / 1000000.0;
  end if;
  return new;
end $$;
revoke execute on function public.tutor_messages_tag() from public, anon, authenticated;
create trigger tutor_messages_tag before insert on public.tutor_messages for each row execute function public.tutor_messages_tag();

-- Boss: pilot cohort marker and the monthly invoice total
create or replace function public.boss_tutor_cohort(p_email text, p_cohort text)
returns void language plpgsql security definer set search_path to '' as $$
declare c text := nullif(lower(btrim(coalesce(p_cohort,''))), '');
begin
  if not public.is_boss() then raise exception 'Only the admin boss can change cohorts' using errcode = '42501'; end if;
  update public.tutor_testers set cohort = c where email = lower(btrim(p_email));
  if not found then raise exception 'That email is not on the tester list'; end if;
  perform public.audit('tutor_cohort', 'tutor_tester', lower(btrim(p_email)), coalesce(c,'(none)'), null, null);
end $$;

create or replace function public.boss_tutor_invoice(p_month date, p_amount numeric)
returns void language plpgsql security definer set search_path to '' as $$
declare m date := date_trunc('month', p_month)::date;
begin
  if not public.is_boss() then raise exception 'Only the admin boss can enter the invoice' using errcode = '42501'; end if;
  if p_amount is null or p_amount < 0 then raise exception 'Enter the invoice total in US dollars'; end if;
  insert into public.tutor_invoices (month, amount_usd, entered_by) values (m, p_amount, (select auth.uid()))
    on conflict (month) do update set amount_usd = excluded.amount_usd, entered_by = excluded.entered_by, entered_at = now();
  perform public.audit('tutor_invoice', 'tutor_invoice', m::text, p_amount::text, null, null);
end $$;

-- The report. p_cohort null = all learners; staff are left out unless p_staff.
create or replace function public.staff_tutor_cost_report(p_from date default null, p_to date default null, p_cohort text default null, p_staff boolean default false)
returns json language plpgsql stable security definer set search_path to '' as $$
declare f timestamptz := coalesce(p_from, date_trunc('month', now())::date); t timestamptz := coalesce(p_to, current_date) + 1;
begin
  if not public.is_admin() then raise exception 'Staff only' using errcode = '42501'; end if;
  return (
  with m as (
    select x.*, c.lesson, c.kind from public.tutor_messages x join public.tutor_conversations c on c.id = x.conversation_id
    where x.created_at >= f and x.created_at < t and (p_staff or not x.is_staff)
      and (p_cohort is null or exists (select 1 from public.tutor_testers tt join auth.users u on lower(u.email) = tt.email
                                       where u.id = x.user_id and tt.cohort = p_cohort))),
  per_lesson as (select tutor, version, user_id, lesson, sum(cost_usd) cost from m group by 1,2,3,4),
  per_learner as (select tutor, version, user_id, sum(cost_usd) cost, count(*) filter (where role = 'user') msgs from m group by 1,2,3),
  rws as (
    select g.tutor, g.version, tu.name,
      (select count(*) from public.tutor_lessons l where l.tutor = g.tutor) as course_lessons,
      count(distinct g.user_id) learners,
      (select count(*) from per_lesson pl where pl.tutor = g.tutor and pl.version = g.version) lessons_started,
      (select count(*) from public.tutor_progress p join public.tutor_lessons l on l.n = p.lesson
         where l.tutor = g.tutor and p.user_id in (select user_id from per_learner q where q.tutor = g.tutor and q.version = g.version)) exercises_passed,
      sum(g.msgs) learner_messages,
      round(sum(g.cost), 4) cost,
      round((select avg(cost) from per_lesson pl where pl.tutor = g.tutor and pl.version = g.version), 4) per_lesson_avg,
      round((select percentile_cont(0.9) within group (order by cost) from per_lesson pl where pl.tutor = g.tutor and pl.version = g.version)::numeric, 4) per_lesson_p90,
      round(percentile_cont(0.5) within group (order by g.cost)::numeric, 4) per_learner_median,
      round(percentile_cont(0.9) within group (order by g.cost)::numeric, 4) per_learner_p90,
      round(max(g.cost), 4) per_learner_max,
      round((select sum(cost_usd) from m where m.tutor = g.tutor and m.version = g.version and m.kind = 'question'), 4) ask_cost,
      count(*) filter (where g.msgs >= tu.course_cap) at_cap
    from per_learner g left join public.tutors tu on tu.slug = g.tutor
    group by g.tutor, g.version, tu.name, tu.course_cap)
  select json_build_object(
    'from', f::date, 'to', (t - interval '1 day')::date, 'cohort', p_cohort, 'staff_included', p_staff,
    'rows', (select coalesce(json_agg(r order by r.tutor, r.version), '[]') from (
       select rws.*, round(per_lesson_avg * course_lessons, 2) projected_course, round(per_lesson_p90 * course_lessons, 2) projected_course_p90 from rws) r),
    'total', (select round(coalesce(sum(cost_usd),0), 4) from m),
    'free_per_new_learner', (select round(sum(cost)/nullif(count(*),0), 4) from per_learner where version = 'free'),
    'cache_saved', (select round(coalesce(sum(x.cache_read_tokens * (p.price_in - p.price_cache_read) - x.cache_write_tokens * (p.price_cache_write - p.price_in)), 0) / 1000000.0, 4)
                    from m x join public.tutor_model_prices p on x.model like p.model || '%' where x.role = 'assistant'),
    'unknown_price', (select round(coalesce(sum(cost_usd),0),4) from m where price_unknown),
    'budget', (select monthly_budget_usd from public.tutor_settings where id = 1),
    'month_spent', (select round(coalesce(sum(cost_usd),0),4) from public.tutor_messages where created_at >= date_trunc('month', now())),
    'invoices', (select coalesce(json_agg(json_build_object('month', i.month, 'invoice', i.amount_usd,
        'logged', (select round(coalesce(sum(cost_usd),0),2) from public.tutor_messages x where x.created_at >= i.month and x.created_at < i.month + interval '1 month'))
        order by i.month desc), '[]') from (select * from public.tutor_invoices order by month desc limit 6) i),
    'cohorts', (select coalesce(json_agg(distinct cohort), '[]') from public.tutor_testers where cohort is not null)));
end $$;

-- Weekly headline to admins (Monday 08:00 UTC), only when there was use.
create or replace function public.tutor_cost_weekly()
returns void language plpgsql security definer set search_path to '' as $$
declare total numeric; learners int; replies int; per numeric;
begin
  select coalesce(sum(cost_usd),0), count(distinct user_id), count(*) filter (where role = 'assistant')
    into total, learners, replies from public.tutor_messages where created_at >= now() - interval '7 days' and not is_staff;
  if replies = 0 then return; end if;
  per := total / greatest(learners, 1);
  perform public.notify_admins('tutor_budget', 'AI teachers: weekly cost report',
    'Last 7 days: $' || round(total, 2) || ' of AI cost, ' || learners || ' learners, ' || replies || ' replies (about $' || round(per, 2)
    || ' per learner). Staff use not counted. Full report: Manage accounts > AI teachers > Cost report.',
    '#/admin', 'tutorweek:' || to_char(now(), 'IYYY-IW'));
end $$;
revoke execute on function public.tutor_cost_weekly() from public, anon, authenticated;
select cron.schedule('seastackschool-tutor-cost-weekly', '0 8 * * 1', 'select public.tutor_cost_weekly()');
