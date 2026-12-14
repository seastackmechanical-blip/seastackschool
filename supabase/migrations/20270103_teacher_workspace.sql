-- Teacher workspace: saved teaching resources and the optional AI assistant (hidden marketplace tools, 14 Dec 2026).
-- A teacher writes or generates a resource (lesson plan, worksheet; later quiz, slides, board, feedback, curriculum, report),
-- edits it, keeps it in folders, copies it and exports it. A resource reaches students only when the teacher approves it AND shares it with a class.
-- The assistant only returns a draft to the teacher's screen. It saves nothing, shares nothing and reads no data of other people.
-- Its use and cost are counted on their own (assistant_usage), apart from the AI School teachers. Nothing is charged to teachers.
-- Undo: supabase/rollback/20270103_teacher_workspace.sql
create table public.assistant_settings (
  id integer primary key default 1 check (id = 1),
  enabled boolean not null default true,
  model text not null default 'claude-sonnet-5-5',
  price_in numeric not null default 2, price_out numeric not null default 10,        -- US dollars for a million tokens, for the estimate
  max_output_tokens integer not null default 2500 check (max_output_tokens between 500 and 8000),
  daily_per_teacher integer not null default 20 check (daily_per_teacher between 0 and 500),
  monthly_budget_usd numeric not null default 5 check (monthly_budget_usd between 0 and 1000));
insert into public.assistant_settings default values;
create table public.assistant_usage (
  id bigint generated always as identity primary key,
  user_id uuid not null, kind text not null, done boolean not null default false,
  tokens_in integer not null default 0, tokens_out integer not null default 0, cost_usd numeric not null default 0,
  at timestamptz not null default now());
create index assistant_usage_user on public.assistant_usage (user_id, at desc);
create table public.teacher_resources (
  id uuid primary key default gen_random_uuid(),
  teacher_id uuid not null references public.teachers(id) on delete cascade,
  kind text not null check (kind in ('lesson_plan','worksheet','quiz','slides','board','feedback','curriculum','report','other')),
  title text not null check (char_length(title) between 1 and 160),
  body text not null check (char_length(body) between 1 and 60000),
  folder text not null default '' check (char_length(folder) <= 60),
  language text not null default 'English' check (char_length(language) <= 40),
  made_by text not null default 'teacher' check (made_by in ('teacher','assistant')),
  approved boolean not null default false, approved_at timestamptz,
  copy_of uuid,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now());
create index teacher_resources_teacher on public.teacher_resources (teacher_id);
create table public.teacher_resource_shares (
  resource_id uuid not null references public.teacher_resources(id) on delete cascade,
  class_id uuid not null references public.classes(id) on delete cascade,
  shared_at timestamptz not null default now(),
  primary key (resource_id, class_id));
create index teacher_resource_shares_class on public.teacher_resource_shares (class_id);
alter table public.assistant_settings enable row level security; alter table public.assistant_usage enable row level security; alter table public.teacher_resources enable row level security; alter table public.teacher_resource_shares enable row level security;
revoke all on public.assistant_settings, public.assistant_usage, public.teacher_resources, public.teacher_resource_shares from public, anon, authenticated;

create function public.workspace_teacher() returns boolean language sql stable security definer set search_path to '' as $$
  select public.market_on((select auth.uid())) and exists (select 1 from public.teachers t where t.id = (select auth.uid()) and t.status = 'approved');
$$;
-- the assistant asks before each draft (server only). One at a time, so the limits hold when several requests arrive together.
create function public.assistant_begin(p_uid uuid, p_kind text) returns jsonb language plpgsql security definer set search_path to '' as $$
declare s public.assistant_settings; v_id bigint;
begin
  if p_kind not in ('lesson_plan', 'worksheet') then return jsonb_build_object('blocked', 'This kind of resource is not ready yet.'); end if;
  if not public.market_on(p_uid) or not (exists (select 1 from public.teachers t where t.id = p_uid and t.status = 'approved') or exists (select 1 from public.admins a where a.user_id = p_uid)) then return jsonb_build_object('blocked', 'The assistant is for approved teachers.'); end if;
  select * into s from public.assistant_settings where id = 1 for update;
  if not s.enabled then return jsonb_build_object('blocked', 'The assistant is switched off just now.'); end if;
  if (select count(*) from public.assistant_usage where user_id = p_uid and at >= date_trunc('day', now())) >= s.daily_per_teacher then return jsonb_build_object('blocked', 'You have used today''s drafts. The count starts again at midnight UTC.'); end if;
  if (select coalesce(sum(cost_usd), 0) from public.assistant_usage where at >= date_trunc('month', now())) >= s.monthly_budget_usd then return jsonb_build_object('blocked', 'The assistant has reached its budget for this month.'); end if;
  insert into public.assistant_usage (user_id, kind) values (p_uid, p_kind) returning id into v_id;
  return jsonb_build_object('id', v_id, 'model', s.model, 'max_tokens', s.max_output_tokens);
end $$;
create function public.assistant_done(p_id bigint, p_in integer, p_out integer) returns void language sql security definer set search_path to '' as $$
  update public.assistant_usage u set done = true, tokens_in = greatest(p_in, 0), tokens_out = greatest(p_out, 0),
    cost_usd = round((greatest(p_in, 0) * s.price_in + greatest(p_out, 0) * s.price_out) / 1000000.0, 6)
  from public.assistant_settings s where u.id = p_id and s.id = 1;
$$;
create function public.resources_mine() returns jsonb language plpgsql stable security definer set search_path to '' as $$
declare me uuid := auth.uid(); s public.assistant_settings;
begin
  if me is null or not public.workspace_teacher() then raise exception 'The workspace is for approved teachers.'; end if;
  select * into s from public.assistant_settings where id = 1;
  return jsonb_build_object('ai', s.enabled, 'ai_left', greatest(s.daily_per_teacher - (select count(*) from public.assistant_usage where user_id = me and at >= date_trunc('day', now())), 0), 'ai_day', s.daily_per_teacher,
    'classes', (select coalesce(jsonb_agg(jsonb_build_object('id', c.id, 'title', c.title) order by c.title), '[]'::jsonb) from public.classes c where c.teacher_id = me),
    'list', (select coalesce(jsonb_agg(jsonb_build_object('id', r.id, 'kind', r.kind, 'title', r.title, 'body', r.body, 'folder', r.folder, 'language', r.language, 'made_by', r.made_by, 'approved', r.approved, 'updated', r.updated_at,
        'classes', (select coalesce(jsonb_agg(x.class_id), '[]'::jsonb) from public.teacher_resource_shares x where x.resource_id = r.id)) order by r.folder, r.title), '[]'::jsonb) from public.teacher_resources r where r.teacher_id = me));
end $$;
-- save a new resource or a change. A draft from the assistant always starts unapproved. Changing the text of a shared resource is the teacher's own act.
create function public.resource_save(p_id uuid, p_kind text, p_title text, p_body text, p_folder text, p_language text, p_made_by text) returns uuid language plpgsql security definer set search_path to '' as $$
declare me uuid := auth.uid(); v_id uuid;
begin
  if me is null or not public.workspace_teacher() then raise exception 'The workspace is for approved teachers.'; end if;
  if btrim(coalesce(p_title, '')) = '' or btrim(coalesce(p_body, '')) = '' then raise exception 'Give the resource a title and some text.'; end if;
  if char_length(p_body) > 60000 then raise exception 'This text is too long. Split it into two resources.'; end if;
  if p_id is null then
    perform 1 from public.teachers where id = me for update;
    if (select count(*) from public.teacher_resources where teacher_id = me) >= 500 then raise exception 'Your workspace is full (500 resources). Remove one first.'; end if;
    insert into public.teacher_resources (teacher_id, kind, title, body, folder, language, made_by)
    values (me, p_kind, left(btrim(p_title), 160), p_body, left(btrim(coalesce(p_folder, '')), 60), left(coalesce(nullif(btrim(p_language), ''), 'English'), 40), case when p_made_by = 'assistant' then 'assistant' else 'teacher' end) returning id into v_id;
  else
    update public.teacher_resources set title = left(btrim(p_title), 160), body = p_body, folder = left(btrim(coalesce(p_folder, '')), 60), language = left(coalesce(nullif(btrim(p_language), ''), 'English'), 40), updated_at = now() where id = p_id and teacher_id = me returning id into v_id;
    if v_id is null then raise exception 'This is not your resource.'; end if;
  end if;
  return v_id;
end $$;
create function public.resource_approve(p_id uuid, p_on boolean) returns void language plpgsql security definer set search_path to '' as $$
begin
  if not public.workspace_teacher() then raise exception 'The workspace is for approved teachers.'; end if;
  update public.teacher_resources set approved = coalesce(p_on, false), approved_at = case when p_on then now() end where id = p_id and teacher_id = auth.uid();
  if not found then raise exception 'This is not your resource.'; end if;
  if not coalesce(p_on, false) then delete from public.teacher_resource_shares where resource_id = p_id; end if;
end $$;
create function public.resource_share(p_id uuid, p_class uuid, p_on boolean) returns void language plpgsql security definer set search_path to '' as $$
declare me uuid := auth.uid();
begin
  if not public.workspace_teacher() or not exists (select 1 from public.teacher_resources r where r.id = p_id and r.teacher_id = me) or not exists (select 1 from public.classes c where c.id = p_class and c.teacher_id = me) then raise exception 'You can share only your own resources with your own classes.'; end if;
  if p_on and not exists (select 1 from public.teacher_resources r where r.id = p_id and r.approved) then raise exception 'Approve this resource first. Students see only what you have approved.'; end if;
  if p_on then insert into public.teacher_resource_shares (resource_id, class_id) values (p_id, p_class) on conflict do nothing;
  else delete from public.teacher_resource_shares where resource_id = p_id and class_id = p_class; end if;
end $$;
create function public.resource_copy(p_id uuid) returns uuid language plpgsql security definer set search_path to '' as $$
declare me uuid := auth.uid(); v_id uuid;
begin
  if not public.workspace_teacher() then raise exception 'The workspace is for approved teachers.'; end if;
  if (select count(*) from public.teacher_resources where teacher_id = me) >= 500 then raise exception 'Your workspace is full (500 resources). Remove one first.'; end if;
  insert into public.teacher_resources (teacher_id, kind, title, body, folder, language, made_by, copy_of)
  select me, r.kind, left('Copy of ' || r.title, 160), r.body, r.folder, r.language, r.made_by, r.id from public.teacher_resources r where r.id = p_id and r.teacher_id = me returning id into v_id;
  if v_id is null then raise exception 'This is not your resource.'; end if;
  return v_id;
end $$;
create function public.resource_remove(p_id uuid) returns void language plpgsql security definer set search_path to '' as $$
begin
  delete from public.teacher_resources where id = p_id and teacher_id = auth.uid();
  if not found then raise exception 'This is not your resource.'; end if;
end $$;
-- for a family: approved resources shared with a class it has booked
create function public.resources_for_me() returns jsonb language sql stable security definer set search_path to '' as $$
  select case when (select auth.uid()) is null or not public.market_on((select auth.uid())) then '[]'::jsonb else coalesce((select jsonb_agg(x order by x ->> 'class', x ->> 'title') from (
    select distinct jsonb_build_object('id', r.id, 'kind', r.kind, 'title', r.title, 'body', r.body, 'class', c.title, 'teacher', t.full_name) x
    from public.teacher_resource_shares s join public.teacher_resources r on r.id = s.resource_id join public.classes c on c.id = s.class_id join public.teachers t on t.id = r.teacher_id
    where r.approved and exists (select 1 from public.bookings b where b.class_id = s.class_id and b.learner_id = (select auth.uid()) and b.status = 'booked')) q), '[]'::jsonb) end;
$$;
-- staff: use and cost of the assistant. No resource text.
create function public.assistant_staff() returns jsonb language plpgsql stable security definer set search_path to '' as $$
begin
  if not public.is_admin() then raise exception 'Only staff can open this' using errcode = '42501'; end if;
  return jsonb_build_object('boss', public.is_boss(), 'settings', (select to_jsonb(s) - 'id' from public.assistant_settings s where id = 1),
    'month_usd', (select coalesce(sum(cost_usd), 0) from public.assistant_usage where at >= date_trunc('month', now())),
    'month_drafts', (select count(*) from public.assistant_usage where at >= date_trunc('month', now())), 'month_failed', (select count(*) from public.assistant_usage where at >= date_trunc('month', now()) and not done),
    'teachers', (select count(distinct user_id) from public.assistant_usage where at >= date_trunc('month', now())),
    'by_kind', (select coalesce(jsonb_object_agg(kind, n), '{}'::jsonb) from (select kind, count(*) n from public.assistant_usage where at >= date_trunc('month', now()) group by kind) k),
    'resources', (select count(*) from public.teacher_resources), 'shared', (select count(distinct resource_id) from public.teacher_resource_shares));
end $$;
create function public.assistant_settings_save(p_enabled boolean, p_daily integer, p_budget numeric, p_reason text) returns void language plpgsql security definer set search_path to '' as $$
declare old jsonb;
begin
  if not public.is_boss() then raise exception 'Only the admin boss changes the assistant settings' using errcode = '42501'; end if;
  if char_length(btrim(coalesce(p_reason, ''))) < 3 then raise exception 'Give a reason for the change'; end if;
  select to_jsonb(s) - 'id' into old from public.assistant_settings s where id = 1;
  update public.assistant_settings set enabled = p_enabled, daily_per_teacher = p_daily, monthly_budget_usd = p_budget where id = 1;
  perform public.audit('assistant_settings', 'assistant', 'settings', 'Teacher assistant', p_reason, jsonb_build_object('before', old, 'after', (select to_jsonb(s) - 'id' from public.assistant_settings s where id = 1)));
end $$;
revoke all on function public.workspace_teacher(), public.assistant_begin(uuid,text), public.assistant_done(bigint,integer,integer), public.resources_mine(), public.resource_save(uuid,text,text,text,text,text,text), public.resource_approve(uuid,boolean), public.resource_share(uuid,uuid,boolean), public.resource_copy(uuid), public.resource_remove(uuid), public.resources_for_me(), public.assistant_staff(), public.assistant_settings_save(boolean,integer,numeric,text) from public, anon, authenticated;
grant execute on function public.resources_mine(), public.resource_save(uuid,text,text,text,text,text,text), public.resource_approve(uuid,boolean), public.resource_share(uuid,uuid,boolean), public.resource_copy(uuid), public.resource_remove(uuid), public.resources_for_me(), public.assistant_staff(), public.assistant_settings_save(boolean,integer,numeric,text) to authenticated, service_role;
grant execute on function public.assistant_begin(uuid,text), public.assistant_done(bigint,integer,integer) to service_role;
