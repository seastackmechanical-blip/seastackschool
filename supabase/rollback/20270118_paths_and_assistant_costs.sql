-- Undo of 20270118_paths_and_assistant_costs.sql. Pathway records are lost; every draft request keeps its cost, "unknown" ones become "failed".
drop function public.pricing_path_save(text, text, jsonb, text); alter table public.course_pricing drop column path_detail;
create function pg_temp.sw(f regprocedure, a text, b text) returns void language plpgsql as $$ declare d text := pg_get_functiondef(f); begin if (length(d) - length(replace(d, a, ''))) / length(a) <> 1 then raise exception 'text not found once in %', f; end if; execute replace(d, a, b); end $$;
select pg_temp.sw('public.assistant_done(bigint,integer,integer,text)', 'cost_usd = case when p_state = ''unknown'' then u.cost_usd else round((greatest(p_in, 0) * k.price_in + greatest(p_out, 0) * k.price_out) / 1000000.0, 6) end', 'cost_usd = round((greatest(p_in, 0) * k.price_in + greatest(p_out, 0) * k.price_out) / 1000000.0, 6)');
select pg_temp.sw('public.assistant_staff()', '''plans'', (select jsonb_agg(to_jsonb(p) order by p.audience desc, p.drafts, p.code) from public.assistant_plans p),
    ''costs'', (select coalesce(jsonb_object_agg(k, jsonb_build_object(''n'', n, ''usd'', usd)), ''{}''::jsonb) from (select case when state = ''open'' and at < now() - interval ''10 minutes'' then ''unfinished'' else state end k, count(*) n, sum(cost_usd) usd from public.assistant_usage where at >= date_trunc(''month'', now()) group by 1) z),
    ''again'', (select jsonb_build_object(''n'', count(*), ''usd'', coalesce(sum(cost_usd), 0)) from public.assistant_usage where again and at >= date_trunc(''month'', now())),
    ''promised'', (select coalesce(sum((public.assistant_left(t.id) ->> ''month'')::int), 0) from public.teachers t where t.status = ''approved'' and public.market_on(t.id)),
    ''states'', (select', '''states'', (select');
drop function pg_temp.sw(regprocedure, text, text);
drop function public.assistant_plan_save(text, integer, text, text); drop table public.assistant_plans;
drop function public.assistant_begin(uuid, text, text, boolean);
create function public.assistant_begin(p_uid uuid, p_kind text, p_size text default 'standard') returns jsonb language plpgsql security definer set search_path to '' as $$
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
  insert into public.assistant_usage (user_id, kind, size, units, school_id, cost_usd) values (p_uid, p_kind, k.code, k.units, (l ->> 'school_id')::uuid, reserve) returning id into v_id;
  return jsonb_build_object('id', v_id, 'model', k.model, 'max_tokens', k.max_tokens);
end $$;
revoke all on function public.assistant_begin(uuid, text, text) from public, anon, authenticated; grant execute on function public.assistant_begin(uuid, text, text) to service_role;
alter table public.assistant_usage drop column again; alter table public.assistant_usage drop constraint assistant_usage_state_check;
update public.assistant_usage set state = 'failed' where state = 'unknown';
alter table public.assistant_usage add constraint assistant_usage_state_check check (state in ('open', 'ok', 'cut', 'refused', 'failed'));
