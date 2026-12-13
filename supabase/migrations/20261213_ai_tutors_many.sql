-- More AI tutors from settings (13 Dec 2026). Echo becomes the first row of `tutors`.
-- Lesson ids (tutor_lessons.n) stay globally unique; `pos` is the lesson number inside its tutor.

create table public.tutors (
  slug text primary key check (slug ~ '^[a-z][a-z0-9-]{1,30}$'),
  name text not null check (char_length(name) between 2 and 30),
  subject text not null check (char_length(subject) between 2 and 80),
  tagline text not null default '' check (char_length(tagline) <= 300),
  job text not null check (char_length(job) between 20 and 2000),   -- what this tutor teaches (sent to the model)
  color text not null default '#5b49c6' check (color ~ '^#[0-9a-fA-F]{6}$'),
  enabled boolean not null default false,                            -- false = hidden from learners
  sort int not null default 100,
  created_at timestamptz not null default now()
);
alter table public.tutors enable row level security;
create policy tutors_read on public.tutors for select to anon, authenticated using (enabled);

insert into public.tutors (slug, name, subject, tagline, job, enabled, sort) values
('echo', 'Echo', 'How to communicate with AI',
 'Learn to ask clear questions, check the answers, and use AI safely and honestly.',
 'teach people how to communicate well with AI: writing clear requests, giving context and examples, breaking tasks into steps, checking answers, and knowing when not to trust or use AI.',
 true, 1);

alter table public.tutor_lessons add column tutor text not null default 'echo' references public.tutors(slug) on update cascade;
alter table public.tutor_lessons add column pos int;
update public.tutor_lessons set pos = n;
alter table public.tutor_lessons alter column pos set not null;
create unique index tutor_lessons_tutor_pos on public.tutor_lessons (tutor, pos);
alter table public.tutor_lessons alter column tutor drop default;

drop policy tutor_lessons_read on public.tutor_lessons;
create policy tutor_lessons_read on public.tutor_lessons for select to anon, authenticated
  using (exists (select 1 from public.tutors t where t.slug = tutor and t.enabled));

-- state now lists the tutors and tags each lesson and chat with its tutor
create or replace function public.tutor_state()
returns json language plpgsql stable security definer set search_path to '' as $$
declare uid uuid := (select auth.uid()); g json; staff boolean;
begin
  staff := uid is not null and exists (select 1 from public.admins x where x.user_id = uid);
  if uid is null then
    return json_build_object('signed_in', false,
      'tutors', (select coalesce(json_agg(json_build_object('slug',slug,'name',name,'subject',subject,'tagline',tagline,'color',color) order by sort, name), '[]') from public.tutors where enabled),
      'lessons', (select coalesce(json_agg(json_build_object('n',l.n,'pos',l.pos,'tutor',l.tutor,'title',l.title,'summary',l.summary) order by l.tutor, l.pos), '[]') from public.tutor_lessons l join public.tutors t on t.slug = l.tutor and t.enabled));
  end if;
  g := public.tutor_gate(uid);
  return json_build_object('signed_in', true, 'gate', g, 'blocked', public.tutor_can_chat(g),
    'tutors', (select coalesce(json_agg(json_build_object('slug',slug,'name',name,'subject',subject,'tagline',tagline,'color',color,'enabled',enabled) order by sort, name), '[]') from public.tutors where enabled or staff),
    'lessons', (select coalesce(json_agg(json_build_object('n',l.n,'pos',l.pos,'tutor',l.tutor,'title',l.title,'summary',l.summary,'exercises',l.exercises) order by l.tutor, l.pos), '[]') from public.tutor_lessons l join public.tutors t on t.slug = l.tutor and (t.enabled or staff)),
    'progress', (select coalesce(json_agg(json_build_object('lesson',lesson,'exercise',exercise)), '[]') from public.tutor_progress where user_id = uid),
    'conversations', (select coalesce(json_agg(json_build_object('id',c.id,'lesson',c.lesson,'tutor',l.tutor,'last_at',c.last_at) order by c.last_at desc), '[]')
       from (select * from public.tutor_conversations where user_id = uid and deleted_at is null order by last_at desc limit 30) c join public.tutor_lessons l on l.n = c.lesson));
end $$;

-- tutor_begin: refuse lessons of a hidden tutor (except for staff) and hand the tutor to the edge function
create or replace function public.tutor_begin(p_uid uuid, p_conv uuid, p_lesson int, p_text text, p_redacted boolean, p_flag text)
returns json language plpgsql security definer set search_path to '' as $$
declare g json; why text; conv uuid := p_conv; s public.tutor_settings; cnt int; mid uuid; lid int;
begin
  g := public.tutor_gate(p_uid); why := public.tutor_can_chat(g);
  if why is not null then return json_build_object('blocked', why); end if;
  select * into s from public.tutor_settings where id = 1;
  if char_length(coalesce(p_text,'')) = 0 or char_length(p_text) > s.max_input_chars then
    return json_build_object('blocked', 'Messages can be up to ' || s.max_input_chars || ' characters.');
  end if;
  if conv is null then lid := p_lesson;
  else select c.lesson into lid from public.tutor_conversations c where c.id = conv and c.user_id = p_uid and c.deleted_at is null;
    if lid is null then return json_build_object('blocked', 'Chat not found'); end if;
  end if;
  if not exists (select 1 from public.tutor_lessons tl join public.tutors t on t.slug = tl.tutor where tl.n = lid and (t.enabled or (g->>'staff')::boolean)) then
    return json_build_object('blocked', 'This tutor is not available.');
  end if;
  if conv is null then insert into public.tutor_conversations (user_id, lesson) values (p_uid, lid) returning id into conv; end if;
  select count(*) into cnt from public.tutor_messages where conversation_id = conv and role = 'user';
  if cnt >= s.lesson_cap then return json_build_object('blocked', 'This chat is full. Start a new chat for this lesson.'); end if;
  insert into public.tutor_messages (conversation_id, user_id, role, body, redacted) values (conv, p_uid, 'user', p_text, p_redacted) returning id into mid;
  update public.tutor_conversations set last_at = now(),
    flagged = case when p_flag = 'urgent' then 'urgent' when p_flag = 'safety' and flagged is null then 'safety' else flagged end where id = conv;
  if p_flag in ('urgent','safety') then
    insert into public.tutor_reports (message_id, conversation_id, kind, reason, answer_copy) values (mid, conv, p_flag, 'auto', p_text);
    perform public.notify_admins('tutor_flag', case when p_flag = 'urgent' then 'URGENT: AI tutor safety flag' else 'AI tutor safety flag' end,
      'An AI tutor chat was flagged automatically. Review it in Manage accounts, AI tutors.', '#/admin', null);
  end if;
  return json_build_object('conversation', conv, 'message', mid, 'model', s.model, 'effort', s.effort, 'max_output_tokens', s.max_output_tokens,
    'minor', (g->>'minor')::boolean,
    'tutor', (select json_build_object('slug', t.slug, 'name', t.name, 'subject', t.subject, 'job', t.job) from public.tutors t join public.tutor_lessons tl on tl.tutor = t.slug where tl.n = lid),
    'lesson', (select row_to_json(x) from (select tl.n, tl.pos, tl.title, tl.teach, tl.exercises from public.tutor_lessons tl where tl.n = lid) x),
    'passed', (select coalesce(json_agg(p.exercise), '[]') from public.tutor_progress p where p.user_id = p_uid and p.lesson = lid),
    'history', (select coalesce(json_agg(json_build_object('role', role, 'body', body) order by created_at), '[]') from
       (select role, body, created_at from public.tutor_messages where conversation_id = conv and not hidden order by created_at desc limit 21) h));
end $$;
revoke execute on function public.tutor_begin(uuid,uuid,int,text,boolean,text) from public, anon, authenticated;
grant execute on function public.tutor_begin(uuid,uuid,int,text,boolean,text) to service_role;

-- boss: add or edit a tutor and its whole course from the admin page
create or replace function public.boss_tutor_save(p jsonb)
returns void language plpgsql security definer set search_path to '' as $$
declare sl text := lower(btrim(coalesce(p->>'slug',''))); les jsonb := p->'lessons'; l jsonb; e jsonb; i int := 0; nid int; base int;
begin
  if not public.is_boss() then raise exception 'Only the admin boss can add or change AI tutors' using errcode = '42501'; end if;
  if sl !~ '^[a-z][a-z0-9-]{1,30}$' then raise exception 'Short name: 2 to 31 lowercase letters, numbers or dashes, starting with a letter'; end if;
  if jsonb_typeof(les) <> 'array' or jsonb_array_length(les) < 1 or jsonb_array_length(les) > 20 then raise exception 'Give 1 to 20 lessons'; end if;
  for l in select * from jsonb_array_elements(les) loop
    if coalesce(l->>'title','') = '' or coalesce(l->>'summary','') = '' or char_length(coalesce(l->>'teach','')) < 20 then raise exception 'Every lesson needs a title, a summary and what to teach'; end if;
    if jsonb_typeof(l->'exercises') <> 'array' or jsonb_array_length(l->'exercises') < 1 then raise exception 'Every lesson needs at least one exercise'; end if;
    for e in select * from jsonb_array_elements(l->'exercises') loop
      if coalesce(e->>'id','') = '' or coalesce(e->>'task','') = '' or jsonb_typeof(e->'criteria') <> 'array' or jsonb_array_length(e->'criteria') < 1 then
        raise exception 'Every exercise needs an id, a task and at least one criterion'; end if;
    end loop;
  end loop;
  insert into public.tutors (slug, name, subject, tagline, job, color, enabled, sort)
  values (sl, btrim(p->>'name'), btrim(p->>'subject'), coalesce(btrim(p->>'tagline'),''), btrim(p->>'job'), coalesce(nullif(p->>'color',''),'#5b49c6'), coalesce((p->>'enabled')::boolean,false), coalesce((p->>'sort')::int,100))
  on conflict (slug) do update set name = excluded.name, subject = excluded.subject, tagline = excluded.tagline, job = excluded.job,
    color = excluded.color, enabled = excluded.enabled, sort = excluded.sort;
  -- lessons: update by position, add new ones, remove extra ones that no chat uses
  select coalesce(max(n), 0) into base from public.tutor_lessons;
  for l in select * from jsonb_array_elements(les) loop
    i := i + 1;
    select n into nid from public.tutor_lessons where tutor = sl and pos = i;
    if nid is null then
      base := base + 1;
      insert into public.tutor_lessons (n, tutor, pos, title, summary, teach, exercises) values (base, sl, i, l->>'title', l->>'summary', l->>'teach', l->'exercises');
    else
      update public.tutor_lessons set title = l->>'title', summary = l->>'summary', teach = l->>'teach', exercises = l->'exercises' where n = nid;
    end if;
  end loop;
  delete from public.tutor_lessons tl where tl.tutor = sl and tl.pos > i
    and not exists (select 1 from public.tutor_conversations c where c.lesson = tl.n)
    and not exists (select 1 from public.tutor_progress pr where pr.lesson = tl.n);
  if exists (select 1 from public.tutor_lessons tl where tl.tutor = sl and tl.pos > i) then
    raise exception 'Some removed lessons already have chats, so they cannot be deleted. Keep them and change their text instead.';
  end if;
  perform public.audit('tutor_save', 'tutor', sl, btrim(p->>'name'), null, jsonb_build_object('lessons', i, 'enabled', p->'enabled'));
end $$;

create or replace function public.staff_tutor_list()
returns json language plpgsql stable security definer set search_path to '' as $$
begin
  if not public.is_admin() then raise exception 'Staff only' using errcode = '42501'; end if;
  return (select coalesce(json_agg(json_build_object('slug',t.slug,'name',t.name,'subject',t.subject,'tagline',t.tagline,'job',t.job,'color',t.color,'enabled',t.enabled,'sort',t.sort,
    'lessons', (select coalesce(json_agg(json_build_object('title',l.title,'summary',l.summary,'teach',l.teach,'exercises',l.exercises) order by l.pos), '[]') from public.tutor_lessons l where l.tutor = t.slug))
    order by t.sort, t.name), '[]') from public.tutors t);
end $$;
revoke execute on function public.boss_tutor_save(jsonb), public.staff_tutor_list() from public, anon;
