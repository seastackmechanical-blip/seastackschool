-- Country rules now control the real operations on the server (14 December 2026). Undo: supabase/rollback/20270117_country_gates.sql
-- Every check sits on the table itself, so a direct request, another page or a server function meets the same check as our own buttons.
-- Three settings for each operation: 'record' = nothing is stopped, we only count what would have been; 'test' = stopped for our internal test accounts,
-- counted for everybody else; 'everyone' = stopped for everybody. Everything starts at 'test', so no genuine account is affected. Moving to 'everyone' is
-- the admin boss's decision and shows first how many genuine accounts it would touch.
create table public.country_names (name text primary key, code text not null check (code ~ '^[A-Z]{2}$'));
insert into public.country_names (name, code) values ('andorra','AD'),('united arab emirates','AE'),('uae','AE'),('afghanistan','AF'),('antigua & barbuda','AG'),('anguilla','AI'),('albania','AL'),('armenia','AM'),('angola','AO'),('antarctica','AQ'),('argentina','AR'),('american samoa','AS'),('austria','AT'),('australia','AU'),('aruba','AW'),('åland islands','AX'),('azerbaijan','AZ'),('bosnia & herzegovina','BA'),('barbados','BB'),('bangladesh','BD'),('belgium','BE'),('burkina faso','BF'),('bulgaria','BG'),('bahrain','BH'),('burundi','BI'),('benin','BJ'),('st. barthélemy','BL'),('bermuda','BM'),('brunei','BN'),('bolivia','BO'),('caribbean netherlands','BQ'),('brazil','BR'),('bahamas','BS'),('bhutan','BT'),('bouvet island','BV'),('botswana','BW'),('belarus','BY'),('belize','BZ'),('canada','CA'),('cocos (keeling) islands','CC'),('congo - kinshasa','CD'),('dr congo','CD'),('democratic republic of the congo','CD'),('central african republic','CF'),('congo - brazzaville','CG'),('congo','CG'),('republic of the congo','CG'),('switzerland','CH'),('côte d''ivoire','CI'),('ivory coast','CI'),('cote d''ivoire','CI'),('cook islands','CK'),('chile','CL'),('cameroon','CM'),('china','CN'),('colombia','CO'),('costa rica','CR'),('cuba','CU'),('cape verde','CV'),('cabo verde','CV'),('curaçao','CW'),('christmas island','CX'),('cyprus','CY'),('czechia','CZ'),('czech republic','CZ'),('germany','DE'),('djibouti','DJ'),('denmark','DK'),('dominica','DM'),('dominican republic','DO'),('algeria','DZ'),('ecuador','EC'),('estonia','EE'),('egypt','EG'),('western sahara','EH'),('eritrea','ER'),('spain','ES'),('ethiopia','ET'),('finland','FI'),('fiji','FJ'),('falkland islands','FK'),('micronesia','FM'),('faroe islands','FO'),('france','FR'),('gabon','GA'),('united kingdom','GB'),('uk','GB'),('great britain','GB'),('england','GB'),('scotland','GB'),('wales','GB'),('northern ireland','GB'),('grenada','GD'),('georgia','GE'),('french guiana','GF'),('guernsey','GG'),('ghana','GH'),('gibraltar','GI'),('greenland','GL'),('gambia','GM'),('guinea','GN'),('guadeloupe','GP'),('equatorial guinea','GQ'),('greece','GR'),('south georgia & south sandwich islands','GS'),('guatemala','GT'),('guam','GU'),('guinea-bissau','GW'),('guyana','GY'),('hong kong sar china','HK'),('hong kong','HK'),('heard & mcdonald islands','HM'),('honduras','HN'),('croatia','HR'),('haiti','HT'),('hungary','HU'),('indonesia','ID'),('ireland','IE'),('israel','IL'),('isle of man','IM'),('india','IN'),('british indian ocean territory','IO'),('iraq','IQ'),('iran','IR'),('iceland','IS'),('italy','IT'),('jersey','JE'),('jamaica','JM'),('jordan','JO'),('japan','JP'),('kenya','KE'),('kyrgyzstan','KG'),('cambodia','KH'),('kiribati','KI'),('comoros','KM'),('st. kitts & nevis','KN'),('north korea','KP'),('south korea','KR'),('korea','KR'),('kuwait','KW'),('cayman islands','KY'),('kazakhstan','KZ'),('laos','LA'),('lebanon','LB'),('st. lucia','LC'),('liechtenstein','LI'),('sri lanka','LK'),('liberia','LR'),('lesotho','LS'),('lithuania','LT'),('luxembourg','LU'),('latvia','LV'),('libya','LY'),('morocco','MA'),('monaco','MC'),('moldova','MD'),('montenegro','ME'),('st. martin','MF'),('madagascar','MG'),('marshall islands','MH'),('north macedonia','MK'),('mali','ML'),('myanmar (burma)','MM'),('burma','MM'),('myanmar','MM'),('mongolia','MN'),('macao sar china','MO'),('macau','MO'),('northern mariana islands','MP'),('martinique','MQ'),('mauritania','MR'),('montserrat','MS'),('malta','MT'),('mauritius','MU'),('maldives','MV'),('malawi','MW'),('mexico','MX'),('malaysia','MY'),('mozambique','MZ'),('namibia','NA'),('new caledonia','NC'),('niger','NE'),('norfolk island','NF'),('nigeria','NG'),('nicaragua','NI'),('netherlands','NL'),('the netherlands','NL'),('holland','NL'),('norway','NO'),('nepal','NP'),('nauru','NR'),('niue','NU'),('new zealand','NZ'),('oman','OM'),('panama','PA'),('peru','PE'),('french polynesia','PF'),('papua new guinea','PG'),('philippines','PH'),('pakistan','PK'),('poland','PL'),('st. pierre & miquelon','PM'),('pitcairn islands','PN'),('puerto rico','PR'),('palestinian territories','PS'),('palestine','PS'),('portugal','PT'),('palau','PW'),('paraguay','PY'),('qatar','QA'),('réunion','RE'),('romania','RO'),('serbia','RS'),('russia','RU'),('russian federation','RU'),('rwanda','RW'),('saudi arabia','SA'),('solomon islands','SB'),('seychelles','SC'),('sudan','SD'),('sweden','SE'),('singapore','SG'),('st. helena','SH'),('slovenia','SI'),('svalbard & jan mayen','SJ'),('slovakia','SK'),('sierra leone','SL'),('san marino','SM'),('senegal','SN'),('somalia','SO'),('suriname','SR'),('south sudan','SS'),('são tomé & príncipe','ST'),('el salvador','SV'),('sint maarten','SX'),('syria','SY'),('eswatini','SZ'),('swaziland','SZ'),('turks & caicos islands','TC'),('chad','TD'),('french southern territories','TF'),('togo','TG'),('thailand','TH'),('tajikistan','TJ'),('tokelau','TK'),('timor-leste','TL'),('east timor','TL'),('turkmenistan','TM'),('tunisia','TN'),('tonga','TO'),('türkiye','TR'),('turkey','TR'),('trinidad & tobago','TT'),('tuvalu','TV'),('taiwan','TW'),('tanzania','TZ'),('united republic of tanzania','TZ'),('ukraine','UA'),('uganda','UG'),('u.s. outlying islands','UM'),('united states','US'),('usa','US'),('united states of america','US'),('u.s.','US'),('america','US'),('uruguay','UY'),('uzbekistan','UZ'),('vatican city','VA'),('st. vincent & grenadines','VC'),('venezuela','VE'),('british virgin islands','VG'),('u.s. virgin islands','VI'),('vietnam','VN'),('viet nam','VN'),('vanuatu','VU'),('wallis & futuna','WF'),('samoa','WS'),('yemen','YE'),('mayotte','YT'),('south africa','ZA'),('zambia','ZM'),('zimbabwe','ZW'),('kosovo','XK'),('testland','XA');
-- XA is not a country: it is "Testland", only for our test accounts. For anybody else it counts as an unknown country.
create or replace function public.country_code(p text) returns text language sql stable security definer set search_path to '' as $$
  select coalesce((select n.code from public.country_names n where n.name = replace(lower(btrim(p)), '’', '''')), (select n.code from public.country_names n where n.code = upper(btrim(p)) limit 1));
$$;
create table public.country_gates (activity text primary key, mode text not null default 'test' check (mode in ('record', 'test', 'everyone')), changed_at timestamptz not null default now());
insert into public.country_gates (activity, mode) select a, case when a = 'paid_booking' then 'everyone' else 'test' end from unnest(array['student_registration','teacher_registration','school_registration','draft_profile','public_profile','draft_listing','public_listing','messaging','free_lessons','paid_booking','ai_enrolment']) a;
-- counts only: a day, an operation and two countries. No names and no account numbers.
create table public.country_gate_log (day date not null default current_date, activity text not null, scope text not null, countries text not null, n integer not null default 1, primary key (day, activity, scope, countries));
alter table public.country_names enable row level security; alter table public.country_gates enable row level security; alter table public.country_gate_log enable row level security;
revoke all on public.country_names, public.country_gates, public.country_gate_log from public, anon, authenticated;

-- one side of an operation: its country, and which basic checks are still missing
create function public.gate_party(p_who text, p_uid uuid, p_country text, p_reg text, p_missing text[]) returns jsonb language plpgsql stable security definer set search_path to '' as $$
declare t boolean := public.is_test_account(p_uid); c text := public.country_code(p_country);
begin
  if c = 'XA' and not t then c := null; end if;
  return jsonb_build_object('who', p_who, 'test', t, 'code', c, 'reg', p_reg, 'missing', to_jsonb(array_remove(array_prepend(case when c is null then 'the country' end, p_missing), null)));
end $$;
create function public.gate_teacher(t public.teachers) returns jsonb language sql stable security definer set search_path to '' as $$
  select public.gate_party('teacher', t.id, t.country, case when t.school_id is null then 'teacher_registration' else 'school_registration' end, array[case when t.identity_checked_at is null then 'the identity check' end]);
$$;
create function public.gate_school(s public.schools) returns jsonb language sql stable security definer set search_path to '' as $$
  select public.gate_party('school', s.id, s.country, 'school_registration', array[case when btrim(coalesce(s.name, '')) = '' then 'the name of the school' end]);
$$;
create function public.gate_learner(l public.learners) returns jsonb language sql stable security definer set search_path to '' as $$
  select public.gate_party('student', l.id, l.country, 'student_registration', array[case when l.role = 'parent' then null when l.birth_year is null and l.birth_date is null then 'the date of birth'
    when public.learner_age(l.birth_date, l.birth_year) < 18 then 'a parent''s consent (under 18)' end]);
$$;
-- why an operation is closed, or null when it is open. Every side must be open, and its basic checks must be complete.
create function public.gate_reason(p_act text, p_scope text, p_sides jsonb) returns text language plpgsql stable security definer set search_path to '' as $$
declare s jsonb; r jsonb; g jsonb; miss text;
begin
  if jsonb_array_length(p_sides) = 0 then return 'The country is not known.'; end if;
  for s in select * from jsonb_array_elements(p_sides) loop
    r := public.country_rule_now(coalesce(s ->> 'code', ''), p_scope, p_act);
    if not coalesce((r ->> 'open')::boolean, false) then return 'Not open yet for the country of the ' || (s ->> 'who') || '. ' || coalesce(r ->> 'reason', ''); end if;
    if p_act not in ('student_registration', 'teacher_registration', 'school_registration', 'draft_profile') then
      g := public.country_rule_now(coalesce(s ->> 'code', ''), p_scope, s ->> 'reg');
      if not coalesce((g ->> 'open')::boolean, false) then return 'Sign-up is not open yet for the country of the ' || (s ->> 'who') || '.'; end if;
      if coalesce((r ->> 'checks')::boolean, false) or coalesce((g ->> 'checks')::boolean, false) then
        select string_agg(x, ', ') into miss from jsonb_array_elements_text(s -> 'missing') x;
        if miss is not null then return 'First needed from the ' || (s ->> 'who') || ': ' || miss || '.'; end if;
      end if;
    end if;
  end loop;
  return null;
end $$;
-- the answer for one operation: null = go on, text = stop. In 'record' mode, and for genuine people in 'test' mode, it only counts.
create function public.country_gate(p_act text, p_scope text, p_sides jsonb) returns text language plpgsql security definer set search_path to '' as $$
declare m text; stop boolean; why text;
begin
  select g.mode into m from public.country_gates g where g.activity = p_act; m := coalesce(m, 'everyone');
  stop := m = 'everyone' or (m = 'test' and exists (select 1 from jsonb_array_elements(p_sides) s where (s ->> 'test')::boolean));
  begin
    why := public.gate_reason(p_act, p_scope, p_sides);
    if why is null then return null; end if;
    if not stop then
      insert into public.country_gate_log as l (activity, scope, countries) values (p_act, p_scope, coalesce((select string_agg(coalesce(s ->> 'code', 'unknown'), ' and ') from jsonb_array_elements(p_sides) s), 'unknown'))
        on conflict (day, activity, scope, countries) do update set n = l.n + 1;
    end if;
  exception when others then why := 'The country rules could not be checked.'; end;    -- a fault closes the operation where the rules are enforced, and never disturbs anybody else
  return case when stop then why end;
end $$;
create function public.gate_sides(p_teacher uuid, p_learner uuid) returns jsonb language sql stable security definer set search_path to '' as $$
  select coalesce(jsonb_agg(x), '[]'::jsonb) from (select public.gate_teacher(t) x from public.teachers t where t.id = p_teacher
    union all select public.gate_school(s) from public.schools s join public.teachers t on t.school_id = s.id where t.id = p_teacher
    union all select public.gate_learner(l) from public.learners l where l.id = p_learner) z;
$$;

create function public.country_gate_trg() returns trigger language plpgsql security definer set search_path to '' as $$
declare why text; sc text; sides jsonb; tid uuid; meta text; was text; nt public.teachers; ns public.schools; nl public.learners; paid boolean;
begin
  if tg_table_name in ('teachers', 'schools', 'learners') then
    if tg_op = 'INSERT' and coalesce(btrim(new.country), '') = '' then
      select u.raw_user_meta_data ->> 'country' into meta from auth.users u where u.id = new.id;
      if public.country_code(meta) is not null then new.country := left(btrim(meta), 80); end if;
    end if;
    if tg_table_name = 'teachers' then nt := new; sc := case when nt.school_id is null then 'market' else 'schools' end;
      sides := jsonb_build_array(public.gate_teacher(nt)) || coalesce((select jsonb_agg(public.gate_school(s)) from public.schools s where s.id = nt.school_id), '[]'::jsonb);
    elsif tg_table_name = 'schools' then ns := new; sc := 'schools'; sides := jsonb_build_array(public.gate_school(ns));
    else nl := new; sc := 'market'; sides := jsonb_build_array(public.gate_learner(nl)); end if;
    if tg_op = 'UPDATE' then was := public.country_code(old.country); end if;
    -- sign-up, and a later change of country, which must not be a way around the sign-up rule
    if tg_op = 'INSERT' or public.country_code(new.country) is distinct from was then
      why := public.country_gate(case tg_table_name when 'teachers' then case sc when 'market' then 'teacher_registration' else 'school_registration' end when 'schools' then 'school_registration' else 'student_registration' end, sc, sides);
      if why is not null then raise exception '%', why using errcode = '42501'; end if;
    end if;
    if tg_table_name = 'learners' then return new; end if;
    if new.status = 'approved' then
      -- becoming public, or a public profile that moves to another country or another kind of provider
      if tg_op = 'INSERT' then why := public.country_gate('public_profile', sc, sides);
      elsif old.status is distinct from 'approved' or (was is not null and public.country_code(new.country) is distinct from was) or (tg_table_name = 'teachers' and (to_jsonb(new) -> 'school_id') is distinct from (to_jsonb(old) -> 'school_id')) then why := public.country_gate('public_profile', sc, sides); end if;
    elsif tg_op = 'UPDATE' and new.status is not distinct from old.status and not public.is_admin() then why := public.country_gate('draft_profile', sc, sides); end if;
    if why is not null then raise exception '%', why using errcode = '42501'; end if;
    return new;
  end if;
  if tg_table_name = 'classes' then
    sides := public.gate_sides(new.teacher_id, null); sc := case when exists (select 1 from public.teachers t where t.id = new.teacher_id and t.school_id is not null) then 'schools' else 'market' end;
    if tg_op = 'INSERT' then why := public.country_gate('draft_listing', sc, sides); if why is not null then raise exception '%', why using errcode = '42501'; end if; end if;
    if new.review_status = 'approved' and (tg_op = 'INSERT' or old.review_status is distinct from 'approved' or old.teacher_id <> new.teacher_id) then
      why := public.country_gate('public_listing', sc, sides);
      if why is not null then
        if current_setting('app.class_review', true) = '1' then raise exception '%', why using errcode = '42501'; end if;      -- staff pressed "approve"
        new.review_status := 'pending'; new.review_note := left('Saved as a draft. ' || why, 500); new.reviewed_at := null; new.reviewed_by := null;
      end if;
    end if;
    return new;
  end if;
  if tg_table_name = 'bookings' then
    if new.status <> 'booked' or (tg_op = 'UPDATE' and old.status = 'booked' and new.starts_at = old.starts_at and new.class_id = old.class_id and new.learner_id = old.learner_id) then return new; end if;
    select c.teacher_id, c.price > 0 and coalesce((select s.enabled from public.payment_settings s where s.id = 1), false) into tid, paid from public.classes c where c.id = new.class_id;
    sides := public.gate_sides(tid, new.learner_id); sc := case when exists (select 1 from public.teachers t where t.id = tid and t.school_id is not null) then 'schools' else 'market' end;
    why := public.country_gate(case when paid then 'paid_booking' else 'free_lessons' end, sc, sides);
  elsif tg_table_name = 'messages' then
    sides := public.gate_sides(new.teacher_id, new.learner_id); sc := case when exists (select 1 from public.teachers t where t.id = new.teacher_id and t.school_id is not null) then 'schools' else 'market' end;
    why := public.country_gate('messaging', sc, sides);
  elsif tg_table_name = 'tutor_enrolments' then
    why := public.country_gate('ai_enrolment', 'school', public.gate_sides(null, new.user_id));
  end if;
  if why is not null then raise exception '%', why using errcode = '42501'; end if;
  return new;
end $$;
-- the name starts with zz: PostgreSQL runs triggers in the order of their names, and this one must see the final row
create trigger zz_country_gate before insert or update of status, country, school_id, full_name, headline, intro, experience, education, subjects, teaches, languages, photo on public.teachers for each row execute function public.country_gate_trg();
create trigger zz_country_gate before insert or update of status, country, name, about, website on public.schools for each row execute function public.country_gate_trg();
create trigger zz_country_gate before insert or update of country on public.learners for each row execute function public.country_gate_trg();
create trigger zz_country_gate before insert or update on public.classes for each row execute function public.country_gate_trg();
create trigger zz_country_gate before insert or update on public.bookings for each row execute function public.country_gate_trg();
create trigger zz_country_gate before insert on public.messages for each row execute function public.country_gate_trg();
create trigger zz_country_gate before insert on public.tutor_enrolments for each row execute function public.country_gate_trg();

-- a payment now also looks at the student's own country (before: always unknown, so always closed)
create or replace function public.payment_country_check() returns trigger language plpgsql security definer set search_path to '' as $$
declare pc text; lc text; sc text := case when new.school_id is null then 'market' else 'schools' end;
begin
  if not coalesce((select s.payouts_enabled from public.payment_settings s where s.id = 1), false) then raise exception 'Payments wait until teachers can be paid out.' using errcode = '42501'; end if;
  pc := public.country_code(case when new.school_id is null then (select t.country from public.teachers t where t.id = new.teacher_id) else (select s.country from public.schools s where s.id = new.school_id) end);
  lc := public.country_code((select l.country from public.learners l where l.id = new.learner_id));
  if pc = 'XA' or lc = 'XA' or not (public.country_pair_open(pc, lc, sc, 'paid_booking') and public.country_pair_open(pc, lc, sc, 'payment_collection') and coalesce((public.country_rule_now(pc, sc, 'teacher_payout') ->> 'open')::boolean, false)) then
    raise exception 'Payments are not open for these countries yet.' using errcode = '42501'; end if;
  return new;
end $$;

-- how many GENUINE accounts would be stopped if an operation were enforced for everyone today
create function public.country_gate_impact() returns jsonb language sql stable security definer set search_path to '' as $$
  with z as (
    select 'public_profile' a, public.gate_reason('public_profile', case when t.school_id is null then 'market' else 'schools' end, public.gate_sides(t.id, null)) r from public.teachers t where t.status = 'approved' and not public.is_test_account(t.id)
    union all select 'public_profile', public.gate_reason('public_profile', 'schools', jsonb_build_array(public.gate_school(s))) from public.schools s where s.status = 'approved' and not public.is_test_account(s.id)
    union all select 'teacher_registration', public.gate_reason('teacher_registration', 'market', public.gate_sides(t.id, null)) from public.teachers t where t.school_id is null and not public.is_test_account(t.id)
    union all select 'school_registration', public.gate_reason('school_registration', 'schools', jsonb_build_array(public.gate_school(s))) from public.schools s where not public.is_test_account(s.id)
    union all select 'draft_listing', public.gate_reason('draft_listing', case when t.school_id is null then 'market' else 'schools' end, public.gate_sides(t.id, null)) from public.teachers t where t.status = 'approved' and not public.is_test_account(t.id)
    union all select 'student_registration', public.gate_reason('student_registration', 'market', public.gate_sides(null, l.id)) from public.learners l where not public.is_test_account(l.id)
    union all select 'public_listing', public.gate_reason('public_listing', case when t.school_id is null then 'market' else 'schools' end, public.gate_sides(t.id, null)) from public.classes c join public.teachers t on t.id = c.teacher_id where c.review_status = 'approved' and not public.is_test_account(t.id)
    union all select 'free_lessons', public.gate_reason('free_lessons', 'market', public.gate_sides(null, l.id)) from public.learners l where l.status = 'active' and not public.is_test_account(l.id)
    union all select 'messaging', public.gate_reason('messaging', 'market', public.gate_sides(null, l.id)) from public.learners l where l.status = 'active' and not public.is_test_account(l.id)
    union all select 'ai_enrolment', public.gate_reason('ai_enrolment', 'school', public.gate_sides(null, e.user_id)) from public.tutor_enrolments e where not public.is_test_account(e.user_id) and not exists (select 1 from public.admins a where a.user_id = e.user_id))
  select coalesce(jsonb_object_agg(y.a, jsonb_build_object('stopped', y.s, 'of', y.n, 'why', y.w)), '{}'::jsonb) from (select z.a, count(*) n, count(z.r) s, mode() within group (order by z.r) w from z group by z.a) y;
$$;
create function public.country_gate_report() returns jsonb language plpgsql stable security definer set search_path to '' as $$
begin
  if not public.is_admin() then raise exception 'Only staff can open this' using errcode = '42501'; end if;
  return jsonb_build_object('boss', public.is_boss(), 'gates', (select jsonb_object_agg(g.activity, g.mode) from public.country_gates g), 'impact', public.country_gate_impact(),
    'log', (select coalesce(jsonb_agg(to_jsonb(l) order by l.day desc, l.n desc), '[]'::jsonb) from (select * from public.country_gate_log x where x.day > current_date - 30 order by x.day desc, x.n desc limit 60) l));
end $$;
create function public.country_gate_set(p_act text, p_mode text, p_seen integer, p_reason text) returns void language plpgsql security definer set search_path to '' as $$
declare was text; n integer := coalesce((public.country_gate_impact() -> p_act ->> 'stopped')::integer, 0);
begin
  if not public.is_boss() then raise exception 'Only the admin boss changes this' using errcode = '42501'; end if;
  if char_length(btrim(coalesce(p_reason, ''))) < 3 then raise exception 'Give a reason for the change'; end if;
  select g.mode into was from public.country_gates g where g.activity = p_act for update; if was is null then raise exception 'Unknown operation'; end if;
  if coalesce(p_mode, '') not in ('record', 'test', 'everyone') then raise exception 'Choose a setting'; end if;
  if p_act = 'paid_booking' and p_mode <> 'everyone' then raise exception 'The check of paid bookings always stays on'; end if;
  if p_mode = 'everyone' and p_seen is distinct from n then raise exception 'This would stop % genuine accounts. Load the page again and read the list first.', n; end if;
  update public.country_gates set mode = p_mode, changed_at = now() where activity = p_act;
  perform public.audit('country_gate', 'country_rule', p_act, p_act, p_reason, jsonb_build_object('before', was, 'after', p_mode, 'genuine_accounts', n));
end $$;
revoke all on function public.country_code(text), public.gate_party(text,uuid,text,text,text[]), public.gate_teacher(public.teachers), public.gate_school(public.schools), public.gate_learner(public.learners), public.gate_reason(text,text,jsonb), public.country_gate(text,text,jsonb),
  public.gate_sides(uuid,uuid), public.country_gate_trg(), public.payment_country_check(), public.country_gate_impact(), public.country_gate_report(), public.country_gate_set(text,text,integer,text) from public, anon, authenticated;
grant execute on function public.country_gate_report(), public.country_gate_set(text,text,integer,text) to authenticated, service_role;
-- Testland: rules for our test accounts, so that an open country can be tested too. Nothing commercial.
insert into public.country_rules (country, scope, activity, status, reason, evidence, evidence_kind, state, decided_at, decision_reason, decision_no, proposed_email, decided_email)
select 'XA', s, a, case when a like '%registration' then 'checks' else 'allowed' end, 'Testland is not a country. It works only for the internal test accounts.', 'Internal test', 'none', 'approved', now(), 'Internal test country', nextval('public.country_rules_no'), 'internal test', 'internal test'
from unnest(array['market','schools']) s cross join unnest(array['browsing','student_registration','teacher_registration','school_registration','draft_profile','public_profile','draft_listing','public_listing','messaging','free_lessons']) a
where not (s = 'schools' and a = 'teacher_registration') and not (s = 'market' and a = 'school_registration');
