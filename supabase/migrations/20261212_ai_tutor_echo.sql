-- AI tutor "Echo" (12 Dec 2026). Applied through the Supabase MCP.
-- Closed launch: tutor_settings.enabled = false means only staff and listed testers can use it.

create table public.tutor_settings (
  id int primary key default 1 check (id = 1),
  enabled boolean not null default false,          -- false = testers and staff only
  paused boolean not null default false,           -- true = nobody (budget reached or staff pause)
  model text not null default 'claude-sonnet-5-5',
  effort text not null default 'low' check (effort in ('low','medium','high')),
  monthly_budget_usd numeric(10,2) not null default 100,
  daily_cap int not null default 40,
  monthly_cap int not null default 300,
  lesson_cap int not null default 40,              -- messages per conversation
  max_input_chars int not null default 2000,
  max_output_tokens int not null default 800,
  price_in numeric not null default 2.0,           -- USD per million tokens, for the cost counter
  price_out numeric not null default 10.0,
  price_cache_read numeric not null default 0.10,
  price_cache_write numeric not null default 2.5,
  alert80_month text,                              -- 'YYYY-MM' once the 80% alert was sent
  updated_at timestamptz not null default now()
);
insert into public.tutor_settings (id) values (1);

create table public.tutor_testers (
  email text primary key check (email = lower(btrim(email)) and email like '%@%'),
  added_by uuid references auth.users(id) on delete set null,
  added_at timestamptz not null default now()
);

create table public.tutor_access (
  user_id uuid primary key references auth.users(id) on delete cascade,
  accepted_terms_at timestamptz,
  parent_email text,
  consent_token uuid unique,
  consent_requested_at timestamptz,
  parent_consented_at timestamptz,
  consent_withdrawn_at timestamptz,
  paused_at timestamptz,
  paused_reason text
);

create table public.tutor_lessons (
  n int primary key,
  title text not null,
  summary text not null,
  teach text not null,         -- what Echo teaches in this lesson (sent to the model)
  exercises jsonb not null     -- [{id, task, criteria:[text]}]
);

create table public.tutor_conversations (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  lesson int not null references public.tutor_lessons(n),
  created_at timestamptz not null default now(),
  last_at timestamptz not null default now(),
  flagged text check (flagged in ('report','safety','urgent')),
  deleted_at timestamptz
);
create index on public.tutor_conversations (user_id, last_at desc);

create table public.tutor_messages (
  id uuid primary key default gen_random_uuid(),
  conversation_id uuid not null references public.tutor_conversations(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  role text not null check (role in ('user','assistant')),
  body text not null,
  redacted boolean not null default false,
  fixed boolean not null default false,   -- written by people (crisis / refusal), not the AI
  hidden boolean not null default false,  -- hidden after a report
  check_result jsonb,
  model text,
  in_tokens int, out_tokens int, cache_read_tokens int, cache_write_tokens int,
  cost_usd numeric(12,6) not null default 0,
  created_at timestamptz not null default now()
);
create index on public.tutor_messages (conversation_id, created_at);
create index on public.tutor_messages (user_id, created_at);
create index on public.tutor_messages (created_at);

create table public.tutor_progress (
  user_id uuid not null references auth.users(id) on delete cascade,
  lesson int not null references public.tutor_lessons(n),
  exercise text not null,
  passed_at timestamptz not null default now(),
  primary key (user_id, lesson, exercise)
);

-- A report keeps its own copy of the answer, so it survives account deletion.
create table public.tutor_reports (
  id uuid primary key default gen_random_uuid(),
  message_id uuid references public.tutor_messages(id) on delete set null,
  conversation_id uuid references public.tutor_conversations(id) on delete set null,
  reporter_id uuid references auth.users(id) on delete set null,
  kind text not null default 'report' check (kind in ('report','safety','urgent')),
  reason text not null check (reason in ('harmful','wrong','age','uncomfortable','other','auto')),
  details text check (char_length(details) <= 1000),
  answer_copy text,
  status text not null default 'open' check (status in ('open','resolved')),
  outcome text check (outcome in ('no_problem','answer_fixed','rules_changed','user_warned','access_paused','authorities')),
  staff_note text check (char_length(staff_note) <= 1000),
  resolved_by uuid references auth.users(id) on delete set null,
  resolved_at timestamptz,
  created_at timestamptz not null default now()
);
create index on public.tutor_reports (status, created_at desc);

alter table public.tutor_settings enable row level security;
alter table public.tutor_testers enable row level security;
alter table public.tutor_access enable row level security;
alter table public.tutor_lessons enable row level security;
alter table public.tutor_conversations enable row level security;
alter table public.tutor_messages enable row level security;
alter table public.tutor_progress enable row level security;
alter table public.tutor_reports enable row level security;
-- Everything is reached through the functions below; learners read only their own rows.
create policy tutor_lessons_read on public.tutor_lessons for select to anon, authenticated using (true);
create policy tutor_conv_own on public.tutor_conversations for select to authenticated using (user_id = (select auth.uid()) and deleted_at is null);
create policy tutor_msg_own on public.tutor_messages for select to authenticated using (user_id = (select auth.uid()) and exists (select 1 from public.tutor_conversations c where c.id = conversation_id and c.deleted_at is null));
create policy tutor_progress_own on public.tutor_progress for select to authenticated using (user_id = (select auth.uid()));

-- ---------- who may use Echo ----------
create or replace function public.tutor_gate(p_uid uuid)
returns json language plpgsql stable security definer set search_path to '' as $$
declare s public.tutor_settings; em text; staff boolean; tester boolean; l public.learners; a public.tutor_access; age int; used_day int; used_month int; spent numeric;
begin
  select * into s from public.tutor_settings where id = 1;
  select lower(u.email) into em from auth.users u where u.id = p_uid;
  staff := exists (select 1 from public.admins x where x.user_id = p_uid);
  tester := exists (select 1 from public.tutor_testers t where t.email = em);
  select * into l from public.learners where id = p_uid;
  select * into a from public.tutor_access where user_id = p_uid;
  age := case when l.birth_year is null then null else extract(year from now())::int - l.birth_year end;
  select count(*) into used_day from public.tutor_messages m where m.user_id = p_uid and m.role = 'user' and m.created_at > now() - interval '1 day';
  select count(*) into used_month from public.tutor_messages m where m.user_id = p_uid and m.role = 'user' and m.created_at >= date_trunc('month', now());
  select coalesce(sum(cost_usd), 0) into spent from public.tutor_messages m where m.created_at >= date_trunc('month', now());
  return json_build_object(
    'open', s.enabled or staff or tester, 'tester', tester, 'staff', staff, 'paused', s.paused or spent >= s.monthly_budget_usd,
    'learner', l.id is not null, 'role', l.role, 'age', age, 'suspended', coalesce(l.status, 'active') = 'suspended',
    'needs_birth_year', l.id is not null and l.birth_year is null and not staff,
    'under13', age is not null and age < 13,
    'minor', age is not null and age between 13 and 17,
    'accepted', a.accepted_terms_at is not null,
    'parent_email', a.parent_email, 'consent_requested_at', a.consent_requested_at,
    'consented', a.parent_consented_at is not null and (a.consent_withdrawn_at is null or a.consent_withdrawn_at < a.parent_consented_at),
    'access_paused', a.paused_at is not null,
    'used_day', used_day, 'used_month', used_month, 'daily_cap', s.daily_cap, 'monthly_cap', s.monthly_cap, 'lesson_cap', s.lesson_cap,
    'max_input_chars', s.max_input_chars
  );
end $$;

create or replace function public.tutor_can_chat(g json) returns text language sql immutable set search_path to '' as $$
  select case
    when not (g->>'open')::boolean then 'Echo is not open yet.'
    when (g->>'paused')::boolean then 'Echo is taking a short break. Please try again later.'
    when (g->>'suspended')::boolean or (g->>'access_paused')::boolean then 'Your access to Echo is paused. Use the Help page if you think this is a mistake.'
    when not (g->>'learner')::boolean and not (g->>'staff')::boolean then 'Echo is for student and parent accounts.'
    when (g->>'needs_birth_year')::boolean then 'Add your birth year under My account first.'
    when (g->>'under13')::boolean then 'Echo is for people aged 13 and over.'
    when not (g->>'accepted')::boolean then 'Please read and accept the AI tutor rules first.'
    when (g->>'minor')::boolean and not (g->>'consented')::boolean then 'A parent or guardian needs to agree first.'
    when (g->>'used_day')::int >= (g->>'daily_cap')::int then 'You have reached today''s message limit. Come back tomorrow.'
    when (g->>'used_month')::int >= (g->>'monthly_cap')::int then 'You have reached this month''s message limit.'
    else null end
$$;

create or replace function public.tutor_state()
returns json language plpgsql stable security definer set search_path to '' as $$
declare uid uuid := (select auth.uid()); g json;
begin
  if uid is null then return json_build_object('signed_in', false, 'lessons', (select json_agg(json_build_object('n',n,'title',title,'summary',summary) order by n) from public.tutor_lessons)); end if;
  g := public.tutor_gate(uid);
  return json_build_object('signed_in', true, 'gate', g, 'blocked', public.tutor_can_chat(g),
    'lessons', (select json_agg(json_build_object('n',n,'title',title,'summary',summary,'exercises',exercises) order by n) from public.tutor_lessons),
    'progress', (select coalesce(json_agg(json_build_object('lesson',lesson,'exercise',exercise)), '[]') from public.tutor_progress where user_id = uid),
    'conversations', (select coalesce(json_agg(json_build_object('id',id,'lesson',lesson,'last_at',last_at) order by last_at desc), '[]') from (select * from public.tutor_conversations where user_id = uid and deleted_at is null order by last_at desc limit 30) c));
end $$;

create or replace function public.tutor_accept_terms()
returns void language plpgsql security definer set search_path to '' as $$
declare uid uuid := (select auth.uid());
begin
  if uid is null then raise exception 'Sign in first' using errcode = '42501'; end if;
  insert into public.tutor_access (user_id, accepted_terms_at) values (uid, now())
  on conflict (user_id) do update set accepted_terms_at = coalesce(public.tutor_access.accepted_terms_at, now());
end $$;

create or replace function public.tutor_delete_conversation(p_id uuid)
returns void language plpgsql security definer set search_path to '' as $$
declare uid uuid := (select auth.uid());
begin
  if exists (select 1 from public.tutor_reports r where r.conversation_id = p_id and r.status = 'open') then
    raise exception 'This chat is being reviewed after a report, so it cannot be deleted yet.';
  end if;
  update public.tutor_conversations set deleted_at = now() where id = p_id and user_id = uid;
  delete from public.tutor_messages m where m.conversation_id = p_id and m.user_id = uid
    and not exists (select 1 from public.tutor_conversations c where c.id = p_id and c.flagged is not null);
end $$;

create or replace function public.tutor_report(p_message uuid, p_reason text, p_details text)
returns void language plpgsql security definer set search_path to '' as $$
declare uid uuid := (select auth.uid()); m public.tutor_messages;
begin
  if uid is null then raise exception 'Sign in first' using errcode = '42501'; end if;
  if p_reason not in ('harmful','wrong','age','uncomfortable','other') then raise exception 'Choose a reason'; end if;
  select * into m from public.tutor_messages where id = p_message and user_id = uid and role = 'assistant';
  if m.id is null then raise exception 'Answer not found'; end if;
  if (select count(*) from public.tutor_reports r where r.reporter_id = uid and r.created_at > now() - interval '1 day') >= 10 then
    raise exception 'You have sent several reports today. Please use the Help page for anything further.';
  end if;
  update public.tutor_messages set hidden = true where id = m.id;
  update public.tutor_conversations set flagged = coalesce(flagged, 'report') where id = m.conversation_id;
  insert into public.tutor_reports (message_id, conversation_id, reporter_id, reason, details, answer_copy)
  values (m.id, m.conversation_id, uid, p_reason, nullif(left(btrim(coalesce(p_details,'')), 1000), ''), m.body);
  perform public.notify_admins('tutor_report', 'AI tutor answer reported', 'A learner reported an Echo answer (' || p_reason || ').', '#/admin', null);
end $$;

-- Parent consent page (no sign-in: the token in the email is the key).
create or replace function public.tutor_consent_info(p_token uuid)
returns json language sql stable security definer set search_path to '' as $$
  select json_build_object('found', true, 'name', split_part(coalesce(l.full_name, 'your child'), ' ', 1),
    'consented', a.parent_consented_at is not null and (a.consent_withdrawn_at is null or a.consent_withdrawn_at < a.parent_consented_at),
    'lessons_done', (select coalesce(json_agg(distinct t.title), '[]') from public.tutor_progress p join public.tutor_lessons t on t.n = p.lesson where p.user_id = a.user_id),
    'messages_month', (select count(*) from public.tutor_messages m where m.user_id = a.user_id and m.role = 'user' and m.created_at >= date_trunc('month', now())))
  from public.tutor_access a left join public.learners l on l.id = a.user_id where a.consent_token = p_token
$$;

create or replace function public.tutor_consent_set(p_token uuid, p_agree boolean)
returns void language plpgsql security definer set search_path to '' as $$
declare a public.tutor_access;
begin
  select * into a from public.tutor_access where consent_token = p_token;
  if a.user_id is null then raise exception 'This link is not valid any more.'; end if;
  if p_agree then
    update public.tutor_access set parent_consented_at = now() where user_id = a.user_id;
    perform public.notify(a.user_id, 'tutor_consent', 'Your parent agreed', 'You can now use Echo, the AI tutor.', '#/tutor', null);
  else
    update public.tutor_access set consent_withdrawn_at = now() where user_id = a.user_id;
    perform public.notify(a.user_id, 'tutor_consent', 'Echo is locked', 'Your parent or guardian withdrew their agreement for Echo, the AI tutor.', '#/tutor', null);
  end if;
end $$;

-- ---------- called only by the ai-tutor edge function (service role) ----------
create or replace function public.tutor_set_parent(p_uid uuid, p_email text)
returns uuid language plpgsql security definer set search_path to '' as $$
declare tok uuid := gen_random_uuid(); e text := lower(btrim(coalesce(p_email,''))); a public.tutor_access;
begin
  if e !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then raise exception 'Enter a valid email address'; end if;
  if e = (select lower(u.email) from auth.users u where u.id = p_uid) then raise exception 'Use your parent''s or guardian''s own email address'; end if;
  select * into a from public.tutor_access where user_id = p_uid;
  if a.consent_requested_at > now() - interval '10 minutes' then raise exception 'An email was sent a few minutes ago. Please wait before sending another.'; end if;
  insert into public.tutor_access (user_id, parent_email, consent_token, consent_requested_at) values (p_uid, e, tok, now())
  on conflict (user_id) do update set parent_email = e, consent_token = tok, consent_requested_at = now(),
    parent_consented_at = case when public.tutor_access.parent_email = e then public.tutor_access.parent_consented_at else null end;
  return tok;
end $$;

create or replace function public.tutor_begin(p_uid uuid, p_conv uuid, p_lesson int, p_text text, p_redacted boolean, p_flag text)
returns json language plpgsql security definer set search_path to '' as $$
declare g json; why text; conv uuid := p_conv; s public.tutor_settings; cnt int; mid uuid;
begin
  g := public.tutor_gate(p_uid); why := public.tutor_can_chat(g);
  if why is not null then return json_build_object('blocked', why); end if;
  select * into s from public.tutor_settings where id = 1;
  if char_length(coalesce(p_text,'')) = 0 or char_length(p_text) > s.max_input_chars then
    return json_build_object('blocked', 'Messages can be up to ' || s.max_input_chars || ' characters.');
  end if;
  if conv is null then
    if not exists (select 1 from public.tutor_lessons tl where tl.n = p_lesson) then return json_build_object('blocked', 'Lesson not found'); end if;
    insert into public.tutor_conversations (user_id, lesson) values (p_uid, p_lesson) returning id into conv;
  elsif not exists (select 1 from public.tutor_conversations c where c.id = conv and c.user_id = p_uid and c.deleted_at is null) then
    return json_build_object('blocked', 'Chat not found');
  end if;
  select count(*) into cnt from public.tutor_messages where conversation_id = conv and role = 'user';
  if cnt >= s.lesson_cap then return json_build_object('blocked', 'This chat is full. Start a new chat for this lesson.'); end if;
  insert into public.tutor_messages (conversation_id, user_id, role, body, redacted) values (conv, p_uid, 'user', p_text, p_redacted) returning id into mid;
  update public.tutor_conversations set last_at = now(),
    flagged = case when p_flag = 'urgent' then 'urgent' when p_flag = 'safety' and flagged is null then 'safety' else flagged end where id = conv;
  if p_flag in ('urgent','safety') then
    insert into public.tutor_reports (message_id, conversation_id, kind, reason, answer_copy) values (mid, conv, p_flag, 'auto', p_text);
    perform public.notify_admins('tutor_flag', case when p_flag = 'urgent' then 'URGENT: AI tutor safety flag' else 'AI tutor safety flag' end,
      'An Echo chat was flagged automatically. Review it in Manage accounts, AI tutor.', '#/admin', null);
  end if;
  return json_build_object('conversation', conv, 'message', mid, 'model', s.model, 'effort', s.effort, 'max_output_tokens', s.max_output_tokens,
    'minor', (g->>'minor')::boolean,
    'lesson', (select row_to_json(t) from public.tutor_lessons t join public.tutor_conversations c on c.lesson = t.n where c.id = conv),
    'passed', (select coalesce(json_agg(p.exercise), '[]') from public.tutor_progress p join public.tutor_conversations c on c.id = conv where p.user_id = p_uid and p.lesson = c.lesson),
    'history', (select coalesce(json_agg(json_build_object('role', role, 'body', body) order by created_at), '[]') from
       (select role, body, created_at from public.tutor_messages where conversation_id = conv and not hidden order by created_at desc limit 21) h));
end $$;

create or replace function public.tutor_finish(p_uid uuid, p_conv uuid, p_body text, p_fixed boolean, p_check jsonb, p_model text,
  p_in int, p_out int, p_cache_read int, p_cache_write int)
returns json language plpgsql security definer set search_path to '' as $$
declare s public.tutor_settings; cost numeric; mid uuid; spent numeric; lesson int; ok boolean;
begin
  select * into s from public.tutor_settings where id = 1;
  cost := (coalesce(p_in,0) * s.price_in + coalesce(p_out,0) * s.price_out + coalesce(p_cache_read,0) * s.price_cache_read + coalesce(p_cache_write,0) * s.price_cache_write) / 1000000.0;
  insert into public.tutor_messages (conversation_id, user_id, role, body, fixed, check_result, model, in_tokens, out_tokens, cache_read_tokens, cache_write_tokens, cost_usd)
  values (p_conv, p_uid, 'assistant', p_body, coalesce(p_fixed,false), p_check, p_model, p_in, p_out, p_cache_read, p_cache_write, cost) returning id into mid;
  update public.tutor_conversations set last_at = now() where id = p_conv;
  select c.lesson into lesson from public.tutor_conversations c where c.id = p_conv;
  ok := coalesce((p_check->>'passed')::boolean, false);
  if ok and p_check->>'exercise' is not null and exists (select 1 from public.tutor_lessons t, jsonb_array_elements(t.exercises) e where t.n = lesson and e->>'id' = p_check->>'exercise') then
    insert into public.tutor_progress (user_id, lesson, exercise) values (p_uid, lesson, p_check->>'exercise') on conflict do nothing;
  end if;
  select coalesce(sum(cost_usd), 0) into spent from public.tutor_messages where created_at >= date_trunc('month', now());
  if spent >= s.monthly_budget_usd * 0.8 and coalesce(s.alert80_month, '') <> to_char(now(), 'YYYY-MM') then
    update public.tutor_settings set alert80_month = to_char(now(), 'YYYY-MM') where id = 1;
    perform public.notify_admins('tutor_budget', 'AI tutor at 80% of its monthly budget',
      'Echo has used $' || round(spent, 2) || ' of $' || s.monthly_budget_usd || ' this month. It pauses itself at 100%.', '#/admin', 'tutor80:' || to_char(now(), 'YYYY-MM'));
  end if;
  if spent >= s.monthly_budget_usd then
    perform public.notify_admins('tutor_budget', 'AI tutor paused: monthly budget reached',
      'Echo reached its $' || s.monthly_budget_usd || ' budget for this month and is paused until the 1st or until the boss raises the budget.', '#/admin', 'tutor100:' || to_char(now(), 'YYYY-MM'));
  end if;
  return json_build_object('id', mid, 'cost', cost);
end $$;

-- ---------- staff ----------
create or replace function public.staff_tutor_overview()
returns json language plpgsql stable security definer set search_path to '' as $$
begin
  if not public.is_admin() then raise exception 'Staff only' using errcode = '42501'; end if;
  return json_build_object(
    'settings', (select row_to_json(s) from public.tutor_settings s where id = 1),
    'spent_month', (select coalesce(sum(cost_usd), 0) from public.tutor_messages where created_at >= date_trunc('month', now())),
    'spent_today', (select coalesce(sum(cost_usd), 0) from public.tutor_messages where created_at >= date_trunc('day', now())),
    'messages_month', (select count(*) from public.tutor_messages where role = 'user' and created_at >= date_trunc('month', now())),
    'learners_month', (select count(distinct user_id) from public.tutor_messages where created_at >= date_trunc('month', now())),
    'top', (select coalesce(json_agg(x), '[]') from (select coalesce(l.full_name, u.email) as name, count(*) filter (where m.role = 'user') as messages, round(sum(m.cost_usd), 4) as cost
             from public.tutor_messages m join auth.users u on u.id = m.user_id left join public.learners l on l.id = m.user_id
             where m.created_at >= date_trunc('month', now()) group by 1 order by 3 desc limit 10) x),
    'testers', (select coalesce(json_agg(email order by email), '[]') from public.tutor_testers),
    'reports', (select coalesce(json_agg(x order by (x.kind = 'urgent') desc, x.created_at desc), '[]') from (
       select r.id, r.kind, r.reason, r.details, r.answer_copy, r.status, r.outcome, r.staff_note, r.created_at, r.conversation_id,
              coalesce(l.full_name, 'Deleted account') as reporter
       from public.tutor_reports r left join public.learners l on l.id = r.reporter_id
       where r.status = 'open' or r.resolved_at > now() - interval '30 days' order by r.created_at desc limit 200) x));
end $$;

create or replace function public.staff_tutor_read(p_conv uuid, p_reason text)
returns json language plpgsql security definer set search_path to '' as $$
declare c public.tutor_conversations;
begin
  if not public.is_admin() then raise exception 'Staff only' using errcode = '42501'; end if;
  if char_length(btrim(coalesce(p_reason,''))) < 5 then raise exception 'Give a reason for opening this chat'; end if;
  select * into c from public.tutor_conversations where id = p_conv;
  if c.id is null then raise exception 'Chat not found'; end if;
  perform public.audit('tutor_read', 'tutor_conversation', p_conv::text, 'Echo chat, lesson ' || c.lesson, p_reason, null);
  return json_build_object('lesson', c.lesson, 'flagged', c.flagged,
    'messages', (select coalesce(json_agg(json_build_object('id', id, 'role', role, 'body', body, 'hidden', hidden, 'fixed', fixed, 'redacted', redacted, 'at', created_at) order by created_at), '[]') from public.tutor_messages where conversation_id = p_conv));
end $$;

create or replace function public.staff_tutor_resolve(p_id uuid, p_outcome text, p_note text)
returns void language plpgsql security definer set search_path to '' as $$
declare r public.tutor_reports;
begin
  if not public.is_admin() then raise exception 'Staff only' using errcode = '42501'; end if;
  if p_outcome not in ('no_problem','answer_fixed','rules_changed','user_warned','access_paused','authorities') then raise exception 'Choose an outcome'; end if;
  update public.tutor_reports set status = 'resolved', outcome = p_outcome, staff_note = nullif(left(btrim(coalesce(p_note,'')),1000),''), resolved_by = (select auth.uid()), resolved_at = now()
  where id = p_id returning * into r;
  if r.id is null then raise exception 'Report not found'; end if;
  if p_outcome = 'access_paused' then
    insert into public.tutor_access (user_id, paused_at, paused_reason) select c.user_id, now(), 'After a report' from public.tutor_conversations c where c.id = r.conversation_id
    on conflict (user_id) do update set paused_at = now(), paused_reason = 'After a report';
  end if;
  if r.reporter_id is not null then
    perform public.notify(r.reporter_id, 'tutor_report', 'Your report was reviewed', 'Thank you. A person at SeastackSchool reviewed the Echo answer you reported.', '#/tutor', null);
  end if;
  perform public.audit('tutor_resolve', 'tutor_report', p_id::text, p_outcome, p_note, null);
end $$;

create or replace function public.boss_tutor_settings(p jsonb)
returns void language plpgsql security definer set search_path to '' as $$
begin
  if not public.is_boss() then raise exception 'Only the admin boss can change the AI tutor settings' using errcode = '42501'; end if;
  update public.tutor_settings set
    enabled = coalesce((p->>'enabled')::boolean, enabled),
    paused = coalesce((p->>'paused')::boolean, paused),
    model = case when p->>'model' in ('claude-sonnet-5-5','claude-haiku-5-5','claude-opus-5-5') then p->>'model' else model end,
    monthly_budget_usd = coalesce(least(greatest((p->>'monthly_budget_usd')::numeric, 0), 100000), monthly_budget_usd),
    daily_cap = coalesce(least(greatest((p->>'daily_cap')::int, 0), 1000), daily_cap),
    monthly_cap = coalesce(least(greatest((p->>'monthly_cap')::int, 0), 10000), monthly_cap),
    price_in = case p->>'model' when 'claude-haiku-5-5' then 0.10 when 'claude-opus-5-5' then 4 when 'claude-sonnet-5-5' then 2 else price_in end,
    price_out = case p->>'model' when 'claude-haiku-5-5' then 0.50 when 'claude-opus-5-5' then 20 when 'claude-sonnet-5-5' then 10 else price_out end,
    price_cache_read = case p->>'model' when 'claude-haiku-5-5' then 0.01 when 'claude-opus-5-5' then 0.20 when 'claude-sonnet-5-5' then 0.10 else price_cache_read end,
    price_cache_write = case p->>'model' when 'claude-haiku-5-5' then 0.125 when 'claude-opus-5-5' then 5 when 'claude-sonnet-5-5' then 2.5 else price_cache_write end,
    updated_at = now()
  where id = 1;
  perform public.audit('tutor_settings', 'tutor_settings', '1', 'AI tutor settings', null, p);
end $$;

create or replace function public.boss_tutor_tester(p_email text, p_add boolean)
returns void language plpgsql security definer set search_path to '' as $$
declare e text := lower(btrim(coalesce(p_email,'')));
begin
  if not public.is_boss() then raise exception 'Only the admin boss can change the tester list' using errcode = '42501'; end if;
  if e !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then raise exception 'Enter a valid email address'; end if;
  if p_add then insert into public.tutor_testers (email, added_by) values (e, (select auth.uid())) on conflict do nothing;
  else delete from public.tutor_testers where email = e; end if;
  perform public.audit(case when p_add then 'tutor_tester_add' else 'tutor_tester_remove' end, 'tutor_tester', e, e, null, null);
end $$;

-- Delete chats older than 12 months (flagged: 24 months). Open reports keep theirs.
create or replace function public.tutor_cleanup()
returns void language sql security definer set search_path to '' as $$
  delete from public.tutor_conversations c
  where not exists (select 1 from public.tutor_reports r where r.conversation_id = c.id and r.status = 'open')
    and ((c.flagged is null and c.last_at < now() - interval '12 months') or (c.flagged is not null and c.last_at < now() - interval '24 months')
         or (c.deleted_at is not null and c.flagged is null));
$$;
select cron.schedule('seastackschool-tutor-cleanup', '17 3 * * *', 'select public.tutor_cleanup()');

-- Permissions: learner-callable vs staff vs service-only.
revoke execute on function public.tutor_gate(uuid), public.tutor_set_parent(uuid,text), public.tutor_begin(uuid,uuid,int,text,boolean,text),
  public.tutor_finish(uuid,uuid,text,boolean,jsonb,text,int,int,int,int), public.tutor_cleanup() from public, anon, authenticated;
grant execute on function public.tutor_gate(uuid), public.tutor_set_parent(uuid,text), public.tutor_begin(uuid,uuid,int,text,boolean,text),
  public.tutor_finish(uuid,uuid,text,boolean,jsonb,text,int,int,int,int) to service_role;
revoke execute on function public.tutor_accept_terms(), public.tutor_delete_conversation(uuid), public.tutor_report(uuid,text,text),
  public.staff_tutor_overview(), public.staff_tutor_read(uuid,text), public.staff_tutor_resolve(uuid,text,text),
  public.boss_tutor_settings(jsonb), public.boss_tutor_tester(text,boolean) from public, anon;
grant execute on function public.tutor_state(), public.tutor_consent_info(uuid), public.tutor_consent_set(uuid,boolean) to anon, authenticated;

-- ---------- the course ----------
insert into public.tutor_lessons (n, title, summary, teach, exercises) values
(1, 'What AI is and isn''t', 'How chat AI makes its answers, why it can sound sure and still be wrong, and what it does not know about you.',
 'Explain simply: a chat AI predicts likely text from patterns in what it was trained on. It can be fluent and confident and still be wrong ("make things up"). It does not know the learner, today''s news, or private facts unless told, and it has no feelings or friendship. Good habits: treat it like a fast helper whose work you check.',
 '[{"id":"1a","task":"In your own words, explain to a friend in 2 or 3 sentences how a chat AI comes up with its answers.","criteria":["Says the AI predicts or generates likely text from patterns or training data","Says the AI can be wrong or make things up"]},
   {"id":"1b","task":"Name one thing a chat AI usually cannot know about you or about today, and say why.","criteria":["Names something personal, private or very recent","Gives a sensible reason (it was not told / not in its training)"]}]'::jsonb),
(2, 'Clear instructions', 'Say what you want, who it is for, how it should look and how long it should be.',
 'Teach the four parts of a clear request: the goal (what you want), the audience (who it is for), the format (list, table, email, steps) and the length. Show a vague request next to a clear one. Encourage plain words and one main task per request.',
 '[{"id":"2a","task":"Rewrite this vague request so an AI can do it well: \"write about dogs\".","criteria":["States a clear goal or purpose","Names an audience or reader","Asks for a format","Gives a length or size"]},
   {"id":"2b","task":"Write a request asking an AI for a plan to study for a test, with a clear format.","criteria":["Names the subject or the test","Says how much time there is","Asks for a specific format such as a day-by-day list or table"]}]'::jsonb),
(3, 'Context and examples', 'Give the AI the background it needs, and show an example of what good looks like.',
 'Teach that the AI only knows what is in the conversation, so give the useful background (the situation, what you already tried, limits). Teach showing one short example of the style or format wanted, and saying what to avoid. Remind them not to share personal details as context.',
 '[{"id":"3a","task":"Ask an AI to help you write a thank-you note to a teacher. Give it useful background, but no personal details like names or school.","criteria":["Gives background about the situation","Says the tone or style wanted","Contains no real names, school names or contact details"]},
   {"id":"3b","task":"Write a request that includes a short example of the answer style you want (for example, one sample flashcard).","criteria":["Includes an example of the wanted output","Explains what the example shows or asks the AI to follow it"]}]'::jsonb),
(4, 'Breaking a big task into steps', 'Split a big job into small requests, and build on each answer.',
 'Teach splitting a big task into steps: first ask for an outline or plan, then do one part at a time, then improve. Teach asking the AI to ask you questions first when the task is unclear. Show how to follow up: "make step 2 shorter", "give me 3 options".',
 '[{"id":"4a","task":"You want help organising a small class event. Write the FIRST request you would send, which should only ask for a plan or outline, not everything at once.","criteria":["Asks for a plan, outline or list of steps first","Does not ask for the whole finished job in one go","Gives at least one useful detail (size, time or budget)"]},
   {"id":"4b","task":"Write a follow-up message that improves one part of an earlier AI answer.","criteria":["Refers to a specific part of the earlier answer","Says clearly what to change"]}]'::jsonb),
(5, 'Checking answers', 'Ask for sources, test with questions you know, and spot made-up facts.',
 'Teach checking: ask where a fact comes from and check that source yourself; test the AI with a question you already know the answer to; ask it what it is unsure about; compare with a trusted source (book, teacher, official site); watch for made-up quotes, numbers, links and references.',
 '[{"id":"5a","task":"An AI tells you a surprising fact for a school project. List two things you would do to check it.","criteria":["Mentions checking a trusted outside source","Mentions a second different checking method (asking for sources, asking what it is unsure of, testing with a known answer, asking a teacher)"]},
   {"id":"5b","task":"Write a request that asks the AI to show how sure it is and what it might have wrong.","criteria":["Asks the AI to say how confident it is or what it is unsure about","Asks it to point out possible mistakes or things to check"]}]'::jsonb),
(6, 'When not to trust or use AI', 'Health, legal and money questions, personal data, and honest schoolwork.',
 'Teach when AI is the wrong tool or needs a real person: health, mental health, legal and money decisions (use a qualified person or trusted service); never share passwords, addresses, phone numbers or photos of yourself; schoolwork you hand in must be your own unless your teacher allows AI, and say when you used it. AI can be used to learn and practise, not to cheat.',
 '[{"id":"6a","task":"Give one example of a question you should take to a real person instead of an AI, and say who you would ask.","criteria":["Gives a fitting example (health, safety, legal, money or a personal crisis)","Names a suitable real person or service"]},
   {"id":"6b","task":"Write an honest request asking an AI to help you LEARN for a homework task, not do it for you.","criteria":["Asks for explanation, hints, feedback or practice","Does not ask the AI to write the work to hand in"]}]'::jsonb),
(7, 'Final project', 'Write a request for a real task of your own, improve it, and explain how you checked the answer.',
 'Guide the learner through their own task: they write a first request, Echo gives feedback using everything from lessons 2 to 6, they improve it, then they explain how they would check the result. Celebrate progress. Remind them not to include personal details.',
 '[{"id":"7a","task":"Write a full request for a real task of your own, using a goal, audience, format, length and useful background.","criteria":["Clear goal","Audience or purpose","Format","Length or size","Useful background without personal details"]},
   {"id":"7b","task":"Explain in a few sentences how you would check the answer the AI gives you for that task.","criteria":["Names at least two ways of checking","Says what you would do if something looks wrong"]}]'::jsonb);
