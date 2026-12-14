-- Learning pathways get a full record; the teacher assistant keeps the true cost of every request (14 December 2026). Undo: supabase/rollback/20270118_paths_and_assistant_costs.sql
-- Staff only. Nothing here is public, nothing is charged and no price is published.

-- 1. The record of one pathway: outcomes, order, exercises, assessment, completion. The text itself is kept in the office folder, not in this public repository.
alter table public.course_pricing add column if not exists path_detail jsonb not null default '{}';
create or replace function public.pricing_path_save(p_code text, p_title text, p jsonb, p_reason text) returns void language plpgsql security definer set search_path to '' as $$
declare old jsonb; b text[]; k text;
begin
  if not public.is_boss() then raise exception 'Only the admin boss changes a learning path' using errcode = '42501'; end if;
  if char_length(btrim(coalesce(p_reason, ''))) < 3 then raise exception 'Give a reason for the change'; end if;
  select jsonb_build_object('title', title, 'detail', path_detail), bundle_of into old, b from public.course_pricing where code = p_code and cardinality(bundle_of) > 0 for update;
  if old is null then raise exception 'This is not a learning path'; end if;
  foreach k in array array['outcomes', 'required', 'optional', 'sequence', 'exercises', 'assessment', 'completion'] loop
    if jsonb_typeof(p -> k) is distinct from 'array' then raise exception 'The list "%" is missing', k; end if; end loop;
  if jsonb_array_length(p -> 'outcomes') = 0 or jsonb_array_length(p -> 'assessment') = 0 or jsonb_array_length(p -> 'completion') = 0 then raise exception 'Outcomes, assessment and completion cannot be empty'; end if;
  -- the courses in the record must be exactly the courses that are counted in the tuition and the hours
  if (select array_agg(x order by x) from jsonb_array_elements_text(p -> 'required') x) is distinct from (select array_agg(x order by x) from unnest(b) x) then raise exception 'The required courses must be the same as the courses of the path'; end if;
  if (select array_agg(x order by x) from jsonb_array_elements_text(p -> 'sequence') x) is distinct from (select array_agg(x order by x) from unnest(b) x) then raise exception 'The order must hold each required course once'; end if;
  if exists (select 1 from jsonb_array_elements_text(p -> 'optional') x where x = any(b) or not exists (select 1 from public.course_pricing c where c.code = x)) then raise exception 'An optional course is not in the register, or is already required'; end if;
  if coalesce(p_title, '') || p::text ~* '(accredited|recogni[sz]ed) (qualification|diploma|degree)' then raise exception 'A path is not an accredited or recognised qualification'; end if;
  update public.course_pricing set title = coalesce(nullif(btrim(p_title), ''), title), path_detail = p, updated_at = now() where code = p_code;
  perform public.audit('path_record', 'course_price', p_code, p_code, p_reason, jsonb_build_object('before', old));
end $$;
revoke all on function public.pricing_path_save(text, text, jsonb, text) from public, anon; grant execute on function public.pricing_path_save(text, text, jsonb, text) to authenticated;

-- 2. The true cost of every request. "unknown" = the connection broke after the request was sent, so the provider may have charged: the reserved highest cost stays in the budget.
alter table public.assistant_usage drop constraint if exists assistant_usage_state_check;
alter table public.assistant_usage add constraint assistant_usage_state_check check (state in ('open', 'ok', 'cut', 'refused', 'failed', 'unknown'));
alter table public.assistant_usage add column if not exists again boolean not null default false;        -- a new version of the same material
drop function public.assistant_begin(uuid, text, text);
create function public.assistant_begin(p_uid uuid, p_kind text, p_size text default 'standard', p_again boolean default false) returns jsonb language plpgsql security definer set search_path to '' as $$
declare s public.assistant_settings; k public.assistant_models; l jsonb; v_id bigint; reserve numeric;
begin
  if p_kind not in ('lesson_plan', 'worksheet') then return jsonb_build_object('blocked', 'This kind of resource is not ready yet.'); end if;
  if not public.market_on(p_uid) or not (exists (select 1 from public.teachers t where t.id = p_uid and t.status = 'approved') or exists (select 1 from public.admins a where a.user_id = p_uid)) then return jsonb_build_object('blocked', 'The assistant is for approved teachers.'); end if;
  select * into s from public.assistant_settings where id = 1 for update;     -- one at a time, so two requests cannot pass the same limit
  if not s.enabled then return jsonb_build_object('blocked', 'The assistant is switched off just now.'); end if;
  select * into k from public.assistant_models where code = coalesce(p_size, 'standard') and active;
  if k.code is null then return jsonb_build_object('blocked', 'This length is not available.'); end if;
  if exists (select 1 from public.assistant_usage where user_id = p_uid and state = 'open' and at > now() - interval '3 minutes') then return jsonb_build_object('blocked', 'Your last draft is still being written. Wait for it first.'); end if;
  l := public.assistant_left(p_uid);
  if (l ->> 'tries_left')::int < 1 then return jsonb_build_object('blocked', 'You have made too many requests today. The count starts again at midnight UTC.'); end if;
  if (l ->> 'own_left')::int < k.units then return jsonb_build_object('blocked', 'You have used your drafts for this month. You can still write and change your own materials.'); end if;
  if (l ->> 'school_left')::int < k.units then return jsonb_build_object('blocked', 'Your school has used its drafts for this month. You can still write and change your own materials.'); end if;
  reserve := round((8000 * k.price_in + k.max_tokens * k.price_out) / 1000000.0, 6);      -- the most this request can cost; replaced by the real cost
  if (select coalesce(sum(cost_usd), 0) from public.assistant_usage where at >= date_trunc('month', now())) + reserve > s.monthly_budget_usd then return jsonb_build_object('blocked', 'The assistant has reached its budget for this month.'); end if;
  insert into public.assistant_usage (user_id, kind, size, units, school_id, cost_usd, again) values (p_uid, p_kind, k.code, k.units, (l ->> 'school_id')::uuid, reserve, coalesce(p_again, false)) returning id into v_id;
  return jsonb_build_object('id', v_id, 'model', k.model, 'max_tokens', k.max_tokens);
end $$;
revoke all on function public.assistant_begin(uuid, text, text, boolean) from public, anon, authenticated; grant execute on function public.assistant_begin(uuid, text, text, boolean) to service_role;

create function pg_temp.sw(f regprocedure, a text, b text) returns void language plpgsql as $$ declare d text := pg_get_functiondef(f); begin if (length(d) - length(replace(d, a, ''))) / length(a) <> 1 then raise exception 'text not found once in %', f; end if; execute replace(d, a, b); end $$;
select pg_temp.sw('public.assistant_done(bigint,integer,integer,text)', 'cost_usd = round((greatest(p_in, 0) * k.price_in + greatest(p_out, 0) * k.price_out) / 1000000.0, 6)',
  'cost_usd = case when p_state = ''unknown'' then u.cost_usd else round((greatest(p_in, 0) * k.price_in + greatest(p_out, 0) * k.price_out) / 1000000.0, 6) end');

-- 3. Commercial options: prepared as settings, none of them on sale. The table itself refuses to switch on anything but the free allowance.
create table public.assistant_plans (code text primary key check (code ~ '^[a-z_]{2,30}$'), audience text not null check (audience in ('teacher', 'school')), name text not null check (char_length(name) between 2 and 80),
  drafts integer not null check (drafts between 0 and 100000), repeats boolean not null default true, shared boolean not null default false, long_drafts boolean not null default false, note text not null default '' check (char_length(note) <= 400),
  active boolean not null default false, updated_at timestamptz not null default now(), constraint assistant_plans_nothing_on_sale check (not active or code = 'free'));
alter table public.assistant_plans enable row level security; revoke all on public.assistant_plans from anon, authenticated;
insert into public.assistant_plans (code, audience, name, drafts, repeats, shared, long_drafts, note, active) values
  ('free', 'teacher', 'Free teacher account', 30, true, false, false, 'For controlled testing. The general rule in the settings decides the number.', true),
  ('premium', 'teacher', 'Premium teacher account', 200, true, false, true, 'Not on sale. Price, tax and demand are not known.', false),
  ('credits', 'teacher', 'Extra drafts, bought once', 100, false, false, false, 'Not on sale. A card payment has a fixed fee, so small packs do not work.', false),
  ('school', 'school', 'School subscription: a number for each teacher', 60, true, false, true, 'Not on sale. Needs a school contract that a lawyer has read.', false),
  ('school_shared', 'school', 'School subscription: one shared number', 500, true, true, true, 'Not on sale. The shared number itself can already be tested with "One teacher or one school".', false);
create function public.assistant_plan_save(p_code text, p_drafts integer, p_note text, p_reason text) returns void language plpgsql security definer set search_path to '' as $$
declare old integer;
begin
  if not public.is_boss() then raise exception 'Only the admin boss changes the commercial options' using errcode = '42501'; end if;
  if char_length(btrim(coalesce(p_reason, ''))) < 3 then raise exception 'Give a reason for the change'; end if;
  select drafts into old from public.assistant_plans where code = p_code and code <> 'free'; if old is null then raise exception 'This option cannot be changed here'; end if;
  update public.assistant_plans set drafts = p_drafts, note = left(btrim(coalesce(p_note, note)), 400), updated_at = now() where code = p_code;
  perform public.audit('assistant_plan', 'assistant', p_code, p_code, p_reason, jsonb_build_object('from', old, 'to', p_drafts));
end $$;
revoke all on function public.assistant_plan_save(text, integer, text, text) from public, anon; grant execute on function public.assistant_plan_save(text, integer, text, text) to authenticated;

-- 4. What staff see: the cost of each outcome, and whether the promised drafts fit in the budget
select pg_temp.sw('public.assistant_staff()', '''states'', (select', '''plans'', (select jsonb_agg(to_jsonb(p) order by p.audience desc, p.drafts, p.code) from public.assistant_plans p),
    ''costs'', (select coalesce(jsonb_object_agg(k, jsonb_build_object(''n'', n, ''usd'', usd)), ''{}''::jsonb) from (select case when state = ''open'' and at < now() - interval ''10 minutes'' then ''unfinished'' else state end k, count(*) n, sum(cost_usd) usd from public.assistant_usage where at >= date_trunc(''month'', now()) group by 1) z),
    ''again'', (select jsonb_build_object(''n'', count(*), ''usd'', coalesce(sum(cost_usd), 0)) from public.assistant_usage where again and at >= date_trunc(''month'', now())),
    ''promised'', (select coalesce(sum((public.assistant_left(t.id) ->> ''month'')::int), 0) from public.teachers t where t.status = ''approved'' and public.market_on(t.id)),
    ''states'', (select');
