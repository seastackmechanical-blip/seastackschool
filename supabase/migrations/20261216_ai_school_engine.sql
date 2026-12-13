-- Seastack AI School: one engine for every AI teacher (phase C). Applied 13 Dec 2026. Approved by the owner 13 Dec 2026 ("publish hidden").
-- Additive. Existing tables, chats, progress, enrolments and certificates are not moved or changed:
--   a row in public.tutors is now "a course"; ai_teachers holds who teaches it; ai_programs the learning paths;
--   tutor_lessons.steps holds the five teaching steps. An empty steps value keeps today's behaviour.
-- To undo: drop function public.school_state(); the new columns and tables can stay unused; the edits at the end list the old wording of each rule.

create table if not exists public.ai_programs (
  slug text primary key check (slug ~ '^[a-z][a-z0-9-]{1,30}$'),
  name text not null check (char_length(name) between 2 and 60),
  summary text not null default '' check (char_length(summary) <= 200),
  sort int not null default 100
);
create table if not exists public.ai_teachers (
  slug text primary key check (slug ~ '^[a-z][a-z0-9-]{1,30}$'),
  name text not null check (char_length(name) between 2 and 30),
  shape text not null default 'bubble' check (shape in ('bubble','hexagon','circle','shield','diamond')),
  color text not null default '#5b49c6' check (color ~ '^#[0-9a-fA-F]{6}$'),
  intro text not null default '' check (char_length(intro) <= 300),
  public boolean not null default false,
  sort int not null default 100,
  created_at timestamptz not null default now()
);
alter table public.ai_programs enable row level security;
alter table public.ai_teachers enable row level security;
-- no policies: both are read only through school_state()
revoke all on public.ai_programs, public.ai_teachers from anon, authenticated;

alter table public.tutors add column if not exists teacher text references public.ai_teachers(slug) on update cascade;
alter table public.tutors add column if not exists program text references public.ai_programs(slug) on update cascade;
alter table public.tutors add column if not exists page jsonb not null default '{}'::jsonb check (jsonb_typeof(page) = 'object');
alter table public.tutor_lessons add column if not exists steps jsonb not null default '{}'::jsonb check (jsonb_typeof(steps) = 'object');
create index if not exists tutors_teacher_idx on public.tutors (teacher);
create index if not exists tutors_program_idx on public.tutors (program);

insert into public.ai_programs (slug, name, summary, sort) values
  ('foundations','AI Foundations','Understand AI and communicate with it clearly.',1),
  ('engineering','AI Engineering','Program and build AI applications.',2),
  ('creative','Creative AI','Images, video, audio and digital creativity.',3),
  ('automation','AI Automation','Agents, connections and smarter workflows.',4),
  ('business','AI Business and Governance','Use AI responsibly at work.',5)
on conflict (slug) do nothing;
insert into public.ai_teachers (slug, name, shape, color, intro, public, sort) values
  ('echo','Echo','bubble','#5b49c6','Teaches AI Foundations. Patient and practical, with many short exercises.',true,1) -- teachers still in testing are added in the live database only
on conflict (slug) do nothing;
update public.tutors set teacher = 'echo', program = 'foundations',
  page = '{"minutes":45,"project":true,"groups":[{"title":"Start well","to":5},{"title":"Use it safely","to":8},{"title":"Everyday work","to":15},{"title":"Build something","to":20}],
   "example":{"title":"What makes a request clear?","say":"Cover one part with your hand. What would the AI have to guess?","parts":[["Write"],["5 tips on exercise","What"],["for"],["office workers","Who"],["as a"],["numbered list,","Format"],["one line each.","Length"]],"result":["Stand up once every hour.","Take short calls while walking.","Use the stairs when you can.","Stretch your shoulders at lunch.","Walk for ten minutes after work."]},
   "outcomes":[{"title":"Ask for exactly what you need","text":"Write requests that say what, for whom, in what format."},{"title":"Trust less, check more","text":"Spot invented facts and confirm claims elsewhere."},{"title":"Finish real tasks","text":"Summaries, emails, plans, spreadsheets and a simple web page."}]}'::jsonb
  where slug = 'echo' and teacher is null;

-- Everything the school, course page and classroom draw. Hidden teachers and courses are returned to staff only.
-- The teaching steps of a lesson are returned only to someone who may open that lesson.
create or replace function public.school_state()
returns json language plpgsql stable security definer set search_path to '' as $$
declare uid uuid := (select auth.uid()); staff boolean; base json := public.tutor_state();
begin
  staff := uid is not null and exists (select 1 from public.admins x where x.user_id = uid);
  return json_build_object('state', base,
    'programs', (select coalesce(json_agg(json_build_object('slug',p.slug,'name',p.name,'summary',p.summary,
        'course',(select t.slug from public.tutors t where t.program = p.slug and t.enabled order by t.sort limit 1)) order by p.sort), '[]') from public.ai_programs p),
    'teachers', (select coalesce(json_agg(json_build_object('slug',a.slug,'name',a.name,'shape',a.shape,'color',a.color,'intro',a.intro,'public',a.public) order by a.sort), '[]')
        from public.ai_teachers a where a.public or staff),
    'courses', (select coalesce(json_object_agg(t.slug, json_build_object('teacher',t.teacher,'program',t.program,'page',t.page)), '{}')
        from public.tutors t where t.enabled or staff),
    'steps', (select coalesce(json_object_agg(l.n, l.steps), '{}')
        from public.tutor_lessons l join public.tutors t on t.slug = l.tutor
        where uid is not null and l.steps <> '{}'::jsonb
          and (staff or (t.enabled and public.tutor_can_chat(public.tutor_gate(uid)) is null
               and (l.pos <= t.free_lessons or public.tutor_course_access(uid, t.slug)->>'version' is not null)))));
end $$;
revoke all on function public.school_state() from public;
grant execute on function public.school_state() to anon, authenticated;

-- The AI teacher can raise a concern that the word filter missed. Staff are told at once; the learner's chat carries on normally.
create or replace function public.tutor_flag(p_message uuid, p_conv uuid)
returns void language plpgsql security definer set search_path to '' as $$
declare t text;
begin
  select body into t from public.tutor_messages where id = p_message and conversation_id = p_conv and role = 'user';
  if t is null or exists (select 1 from public.tutor_reports where message_id = p_message) then return; end if;
  update public.tutor_conversations set flagged = coalesce(flagged, 'safety') where id = p_conv;
  insert into public.tutor_reports (message_id, conversation_id, kind, reason, answer_copy) values (p_message, p_conv, 'safety', 'auto', t);
  perform public.notify_admins('tutor_flag', 'AI teacher safety flag', 'An AI teacher chat needs a person to read it. Review it in Manage accounts, AI teachers.', '#/admin', null);
end $$;
revoke all on function public.tutor_flag(uuid, uuid) from public, anon, authenticated;
grant execute on function public.tutor_flag(uuid, uuid) to service_role;

-- Edits to four existing rules, made on the live text so nothing else in them can change. Stops everything if a text is not found exactly once.
do $edit$
declare r record; d text;
begin
  for r in select * from (values
    (1,'tutor_begin',$a$tl.teach, tl.exercises from$a$,$b$tl.teach, tl.exercises, tl.steps from$b$),
    (2,'tutor_begin',$a$'notice', t.notice)$a$,$b$'notice', t.notice, 'min_age', t.min_age)$b$),
    -- a pass counts only when every criterion is marked met
    (3,'tutor_finish',$a$ok := coalesce((p_check->>'passed')::boolean, false);$a$,$b$ok := coalesce((p_check->>'passed')::boolean, false)
    and not exists (select 1 from jsonb_array_elements(case when jsonb_typeof(p_check->'criteria') = 'array' then p_check->'criteria' else '[]'::jsonb end) k where not coalesce((k->>'met')::boolean, false));$b$),
    -- the "improve" exercise is saved but never needed to finish, so finished lessons stay finished
    (4,'tutor_finish',$a$e->>'id' = p_check->>'exercise') then$a$,$b$e->>'id' = p_check->>'exercise'
      union all select 1 from public.tutor_lessons t2 where t2.n = lesson and t2.steps->'improve'->>'id' = p_check->>'exercise') then$b$),
    (5,'tutor_finish','''Echo has used $''','''The AI teachers have used $'''),
    (6,'tutor_finish','It pauses itself at 100%.','They pause at 100%.'),
    (7,'tutor_finish','''Echo reached its $''','''The AI teachers reached their $'''),
    (8,'tutor_finish',' and is paused until',' and are paused until'),
    (9,'tutor_can_chat','Echo is not open yet.','The AI teachers are not open yet.'),
    (10,'tutor_can_chat','Echo is taking a short break.','The AI teachers are taking a short break.'),
    (11,'tutor_can_chat','Your access to Echo is paused.','Your access to the AI teachers is paused.'),
    (12,'tutor_can_chat','Echo is for student and parent accounts.','The AI teachers are for student and parent accounts.'),
    (13,'tutor_can_chat','Echo is for people aged 13 and over.','The AI teachers are for people aged 13 and over.'),
    -- a hidden test course gives no public certificate
    (14,'tutor_certificate_claim',$a$raise exception 'Course not found'; end if;$a$,$b$raise exception 'Course not found'; end if;
  if not t.enabled then raise exception 'This is a test course. It gives no certificate.'; end if;$b$)
  ) v(i, fn, a, b) order by i loop
    select pg_get_functiondef(p.oid) into strict d from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.proname = r.fn;
    if position(r.b in d) > 0 then continue; end if;  -- already done
    if (length(d) - length(replace(d, r.a, ''))) / length(r.a) <> 1 then raise exception 'Edit % on % does not match', r.i, r.fn; end if;
    execute replace(d, r.a, r.b);
  end loop;
end $edit$;
