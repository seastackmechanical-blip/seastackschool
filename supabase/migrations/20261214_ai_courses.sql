-- AI tutors become COURSES (13 Dec 2026, owner: "build course").
-- One course = one tutors row + its lessons. Each course comes in two versions sold separately:
--   team    : a scheduled group (3 classes a week); the shared group room comes later
--   anytime : self-paced one-on-one with the tutor, plus open "Ask" questions
-- The first `free_lessons` lessons are free; the rest need an unlock (tutor_enrolments). Payments stay off:
-- only the boss can unlock, from the admin "AI tutors" tab. More catalog courses are added as data.

alter table public.tutors
  add column min_age int not null default 13 check (min_age between 13 and 99),
  add column level text not null default 'Beginner' check (char_length(level) <= 40),
  add column audience text not null default '' check (char_length(audience) <= 300),
  add column notice text not null default '' check (char_length(notice) <= 1000),          -- shown on the course page (e.g. "not legal advice")
  add column free_lessons int not null default 1 check (free_lessons between 0 and 20),
  add column team_enabled boolean not null default true,
  add column anytime_enabled boolean not null default true,
  add column team_per_week int not null default 3 check (team_per_week between 1 and 7),
  add column launch_pricing boolean not null default true,                                  -- show the launch prices
  add column price_team_launch numeric(10,2) check (price_team_launch >= 0),
  add column price_team numeric(10,2) check (price_team >= 0),
  add column price_anytime_launch numeric(10,2) check (price_anytime_launch >= 0),
  add column price_anytime numeric(10,2) check (price_anytime >= 0),
  add column course_cap int not null default 600 check (course_cap between 0 and 10000);   -- messages per learner per course

create table public.tutor_enrolments (
  user_id uuid not null references auth.users(id) on delete cascade,
  tutor text not null references public.tutors(slug) on update cascade on delete cascade,
  version text not null check (version in ('team','anytime')),
  source text not null default 'staff' check (source in ('staff','payment')),
  group_class uuid,                       -- the team group (a class), once team groups exist
  granted_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  primary key (user_id, tutor)
);
alter table public.tutor_enrolments enable row level security;
create policy tutor_enrol_own on public.tutor_enrolments for select to authenticated using (user_id = (select auth.uid()));
create index on public.tutor_enrolments (tutor);

create table public.tutor_certificates (
  id uuid primary key default gen_random_uuid(),
  user_id uuid references auth.users(id) on delete cascade,
  tutor text not null references public.tutors(slug) on update cascade,
  shown_name text not null check (char_length(shown_name) between 2 and 60),
  course text not null,                   -- copied, so the certificate keeps its wording
  tutor_name text not null,
  issued_at timestamptz not null default now(),
  unique (user_id, tutor)
);
alter table public.tutor_certificates enable row level security;

alter table public.tutor_conversations add column kind text not null default 'lesson' check (kind in ('lesson','question'));

-- ---------- Echo's course: 20 lessons (no chats exist yet, so the 7 draft lessons are replaced) ----------
delete from public.tutor_lessons where tutor = 'echo';
update public.tutors set
  job = 'teach people how to communicate well with AI and use it in daily work and study: writing clear requests, giving context and examples, breaking tasks into steps, checking answers, staying safe and private, learning honestly, and building simple things (prompt templates, a web page, spreadsheet formulas, simple automations) with AI. Answer open questions about the course and about using AI.',
  tagline = 'Ask clear questions, check the answers, use AI for work and study, and build simple things with it.',
  audience = 'Anyone aged 13 and over. No experience needed.', level = 'Beginner', min_age = 13,
  free_lessons = 1, team_per_week = 3, launch_pricing = true,
  price_team_launch = 450, price_team = 600, price_anytime_launch = null, price_anytime = null, course_cap = 600
where slug = 'echo';

insert into public.tutor_lessons (n, tutor, pos, title, summary, teach, exercises) values
(1,'echo',1,'What AI is and isn''t','Understand how chat AI makes answers, why it can sound sure and still be wrong, and what it doesn''t know about you.',
 'Explain simply: a chat AI predicts likely text from patterns in what it was trained on. It can be fluent and confident and still be wrong ("make things up"). It does not know the learner, today''s news, or private facts unless told, and it has no feelings or friendship. Good habit: treat it like a fast helper whose work you check. Give a short tour of what the 20-lesson course covers.',
 '[{"id":"1a","task":"In your own words, explain to a friend in 2 or 3 sentences how a chat AI comes up with its answers.","criteria":["Says the AI predicts or generates likely text from patterns or training data","Says the AI can be wrong or make things up"]},{"id":"1b","task":"Name one thing a chat AI usually cannot know about you or about today, and say why.","criteria":["Names something personal, private or very recent","Gives a sensible reason (it was not told / not in its training)"]}]'),
(2,'echo',2,'Clear instructions','Ask for exactly what you want: what, for whom, in what format and how long.',
 'Teach the four parts of a clear request: the goal (what you want), the audience (who it is for), the format (list, table, email, steps) and the length. Show a vague request next to a clear one. Encourage plain words and one main task per request.',
 '[{"id":"2a","task":"Rewrite this vague request so an AI can do it well: \"write about dogs\".","criteria":["States a clear goal or purpose","Names an audience or reader","Asks for a format","Gives a length or size"]},{"id":"2b","task":"Write a request asking an AI for a plan to study for a test, with a clear format.","criteria":["Names the subject or the test","Says how much time there is","Asks for a specific format such as a day-by-day list or table"]}]'),
(3,'echo',3,'Context and examples','Give the AI the background it needs, and show an example of a good result.',
 'Teach that the AI only knows what is in the conversation, so give useful background (the situation, what you already tried, limits). Teach showing one short example of the style or format wanted, and saying what to avoid. Remind them not to share personal details as context.',
 '[{"id":"3a","task":"Ask an AI to help you write a thank-you note to a teacher or colleague. Give useful background, but no personal details like names or places.","criteria":["Gives background about the situation","Says the tone or style wanted","Contains no real names, school or company names, or contact details"]},{"id":"3b","task":"Write a request that includes a short example of the answer style you want (for example, one sample flashcard).","criteria":["Includes an example of the wanted output","Explains what the example shows or asks the AI to follow it"]}]'),
(4,'echo',4,'Big tasks in small steps','Split a big job into a chain of small requests and build on each answer.',
 'Teach splitting a big task into steps: first ask for an outline or plan, then do one part at a time, then improve. Teach asking the AI to ask you questions first when the task is unclear.',
 '[{"id":"4a","task":"You want help organising a small event. Write the FIRST request you would send, which should only ask for a plan or outline, not everything at once.","criteria":["Asks for a plan, outline or list of steps first","Does not ask for the whole finished job in one go","Gives at least one useful detail (size, time or budget)"]},{"id":"4b","task":"Write a request that asks the AI to ask YOU questions before it starts a task.","criteria":["Names the task","Clearly asks the AI to ask questions first before answering"]}]'),
(5,'echo',5,'Asking follow-ups','Improve an answer by asking to shorten, simplify, change the tone, or try again with feedback.',
 'Teach that the first answer is a draft. Show useful follow-ups: "make it shorter", "explain like I''m new to this", "more formal", "give me 3 options", "keep part 1, change part 2 because ...". Teach giving specific feedback with a reason rather than "do it again".',
 '[{"id":"5a","task":"An AI gave you a long, complicated explanation. Write a follow-up that makes it shorter and simpler, with a clear target.","criteria":["Asks for a shorter or simpler version","Gives a clear target such as a length, a reader or a reading level"]},{"id":"5b","task":"Write a follow-up that keeps one part of an answer and changes another part, saying why.","criteria":["Says which part to keep","Says which part to change","Gives a reason or the wanted result"]}]'),
(6,'echo',6,'Checking answers','Spot made-up facts, ask for sources, and check claims somewhere else.',
 'Teach checking: ask where a fact comes from and check that source yourself; test the AI with a question you already know; ask it what it is unsure about; compare with a trusted source; watch for made-up quotes, numbers, links and references.',
 '[{"id":"6a","task":"An AI tells you a surprising fact. List two things you would do to check it.","criteria":["Mentions checking a trusted outside source","Mentions a second different checking method (asking for sources, asking what it is unsure of, testing with a known answer, asking an expert)"]},{"id":"6b","task":"Write a request that asks the AI to show how sure it is and what it might have wrong.","criteria":["Asks the AI to say how confident it is or what it is unsure about","Asks it to point out possible mistakes or things to check"]}]'),
(7,'echo',7,'Safe and private','Know what never to share with an AI, and spot scams, fakes and AI-made images.',
 'Teach what never to share: passwords, codes, addresses, phone numbers, ID or bank details, photos of yourself, other people''s private information. Teach spotting scams that use AI (urgent messages, fake voices, too-good offers) and signs of AI-made images or videos, and checking before sharing. For health, legal, money or personal crises, go to a qualified person or trusted service.',
 '[{"id":"7a","task":"List three kinds of information you should never paste into an AI chat, and say why for one of them.","criteria":["Names three kinds of private or sensitive information","Gives a sensible reason for at least one"]},{"id":"7b","task":"You get an urgent message, maybe AI-written, asking you to send money or a code. Describe what you would do.","criteria":["Does not send money or codes","Checks through another trusted way or asks a trusted person"]}]'),
(8,'echo',8,'Learning with AI, honestly','Use AI as a coach (explain, quiz me, check my work), not a ghost-writer, and follow school and work rules.',
 'Teach AI as a coach: explain a topic simply, quiz me, give hints not answers, check my own work. Work handed in must be your own unless your teacher or employer allows AI, and say when you used it. Show the difference between "write my essay" and "help me understand and plan my essay".',
 '[{"id":"8a","task":"Write a request asking an AI to quiz you on a topic you are learning, one question at a time.","criteria":["Names the topic","Asks for questions one at a time or for feedback on answers"]},{"id":"8b","task":"Turn \"write my homework answer about volcanoes\" into an honest request that helps you learn.","criteria":["Asks for explanation, hints, feedback or practice","Does not ask the AI to write the work to hand in"]}]'),
(9,'echo',9,'Summaries and notes','Turn long texts into accurate summaries and check them against the original.',
 'Teach asking for summaries with a purpose and format (key points, 5 bullets, for a revision card), asking for the main idea and the supporting points, and always comparing the summary with the original for missing or invented points. Only paste texts you are allowed to share.',
 '[{"id":"9a","task":"Write a request for a summary of a long article, with a purpose, a format and a length.","criteria":["Says what the summary is for","Asks for a format","Gives a length"]},{"id":"9b","task":"Say how you would check that an AI summary is accurate.","criteria":["Mentions comparing with the original text","Mentions looking for missing or added points"]}]'),
(10,'echo',10,'Writing better yourself','Get feedback on your own drafts (clarity, structure, grammar) while keeping your own voice.',
 'Teach asking for feedback instead of rewrites: "point out unclear sentences", "is my structure logical", "list grammar mistakes and explain them", "keep my words". The learner decides what to change. Encourage keeping their own voice.',
 '[{"id":"10a","task":"Write a request asking an AI for feedback on your own paragraph without rewriting it for you.","criteria":["Asks for feedback, comments or a list of issues","Says not to rewrite it, or to keep the learner''s own words"]},{"id":"10b","task":"Name two things you could ask the AI to check in your writing.","criteria":["Names two different things such as clarity, structure, grammar, tone or length"]}]'),
(11,'echo',11,'Research questions','Plan a research question, compare viewpoints, and keep track of sources.',
 'Teach using AI to plan research: narrow a topic into a clear question, list what to find out, list different viewpoints, suggest kinds of sources to look for. Then the learner finds and reads real sources, notes where each fact came from, and checks AI claims against them.',
 '[{"id":"11a","task":"Ask an AI to help you turn a broad topic into a clear research question.","criteria":["Names a broad topic","Asks for a narrower or clearer question"]},{"id":"11b","task":"Write a request asking for different viewpoints on a question, and say how you would check them.","criteria":["Asks for more than one viewpoint","Says how the learner would check them in real sources"]}]'),
(12,'echo',12,'Emails and messages','Draft polite, clear messages for different readers, then edit them to sound like you.',
 'Teach giving the AI the reader, the purpose, the tone and the key points, asking for a short draft, then editing it to sound like yourself and checking every fact and name before sending. Never paste other people''s private details.',
 '[{"id":"12a","task":"Write a request for a polite email asking to move a meeting or lesson, with reader, purpose, tone and length.","criteria":["Names the reader","Says the purpose","Gives the tone","Gives a length or says keep it short"]},{"id":"12b","task":"Say two things you would check or change before sending an AI-drafted message.","criteria":["Mentions checking facts, names, dates or details","Mentions making it sound like yourself or fixing the tone"]}]'),
(13,'echo',13,'Planning and organising','Make study plans, schedules, checklists and to-do lists with AI.',
 'Teach giving the AI the goal, the deadline, the time available and limits, then asking for a plan in a clear format (table, checklist, week by week). Teach adjusting the plan with follow-ups and keeping it realistic.',
 '[{"id":"13a","task":"Ask an AI for a weekly plan for a goal of your own, with your time limits and a format.","criteria":["Names the goal","Gives time available or a deadline","Asks for a format such as a table or checklist"]},{"id":"13b","task":"Write a follow-up that makes the plan more realistic.","criteria":["Refers to a problem in the plan","Says what to change"]}]'),
(14,'echo',14,'Numbers and data','Ask AI to explain a table or chart, and check its maths.',
 'Teach asking an AI to explain what a table or chart shows, to show working step by step, and to say what the numbers cannot tell us. AI can make maths mistakes: check sums with a calculator or by estimating. Do not paste private data.',
 '[{"id":"14a","task":"Write a request asking an AI to explain a small table of numbers and show its working.","criteria":["Describes or includes the data","Asks for an explanation","Asks to show working or steps"]},{"id":"14b","task":"Say how you would check a total or percentage an AI gives you.","criteria":["Mentions a calculator, redoing it or estimating","Says what to do if it does not match"]}]'),
(15,'echo',15,'Reusable prompts','Write a prompt template you can use again and again: role, task, rules, format.',
 'Teach building a reusable prompt template: role ("act as a patient tutor"), task, rules (what to do and avoid), format, and blanks to fill in each time like [TOPIC]. Test it twice with different inputs and improve it.',
 '[{"id":"15a","task":"Write a reusable prompt template with a role, a task, at least one rule, a format and a blank to fill in.","criteria":["Has a role","Has a task","Has at least one rule","Has a format","Has a blank like [TOPIC] to fill in"]},{"id":"15b","task":"Say how you would test and improve your template.","criteria":["Mentions trying it with different inputs","Mentions changing it based on the results"]}]'),
(16,'echo',16,'Making a simple web page','Describe a one-page site to an AI, read the code it gives, and change one thing yourself.',
 'Teach describing a simple one-page web page (purpose, sections, colours, text) to an AI, asking for a single HTML file with comments, opening it in a browser, finding which part of the code makes which part of the page, and changing one thing (a colour or a heading) by hand. No personal details on public pages.',
 '[{"id":"16a","task":"Write a request for a one-page web page about a hobby, with sections, style and the kind of file you want.","criteria":["Says the purpose or topic","Lists sections or content","Describes the style","Asks for a single HTML file or simple code"]},{"id":"16b","task":"Explain how you would change the main heading colour in the code yourself.","criteria":["Mentions finding the heading or its style in the code","Mentions changing the colour value and checking the result"]}]'),
(17,'echo',17,'Spreadsheets and formulas','Get AI to explain and write spreadsheet formulas, then test them.',
 'Teach describing the spreadsheet (which columns hold what) and the result wanted, asking for a formula plus a plain explanation, then testing it on a few rows where you know the answer. Common examples: SUM, AVERAGE, IF, COUNTIF.',
 '[{"id":"17a","task":"Ask an AI for a formula, describing your columns and the result you want.","criteria":["Describes the columns or data","Says the result wanted","Asks for an explanation of the formula"]},{"id":"17b","task":"Say how you would test that the formula works.","criteria":["Mentions checking rows where the answer is known","Mentions what to do if it is wrong"]}]'),
(18,'echo',18,'Simple automations','Break a repeated chore into steps an AI or tool can do, and spot where a human must check.',
 'Teach spotting a repeated chore, writing it as clear steps (input, what happens, output), asking AI which steps a tool or AI could do, and marking the steps where a person must check before anything is sent, paid or deleted.',
 '[{"id":"18a","task":"Describe a chore you repeat often as a list of clear steps.","criteria":["Names the chore","Lists the steps in order"]},{"id":"18b","task":"Mark which step in your chore must always be checked by a person, and say why.","criteria":["Names a specific step","Gives a sensible reason such as mistakes, money, privacy or sending to others"]}]'),
(19,'echo',19,'Fixing things that don''t work','Describe a problem clearly, share the error message, and test the fix.',
 'Teach describing a problem to an AI: what you tried, what you expected, what happened, the exact error message, and what you already tried. Then test the suggested fix and report back. Never paste passwords or keys.',
 '[{"id":"19a","task":"Write a request for help with a problem (a formula, web page or app), with expected result, actual result and the error message.","criteria":["Says what was expected","Says what actually happened","Includes or mentions the exact error message","Says what was already tried"]},{"id":"19b","task":"After a suggested fix, write the follow-up you would send if it did not work.","criteria":["Says the fix was tried","Describes the new result or error"]}]'),
(20,'echo',20,'Final project (graded)','Plan and build a small real project with AI, show the prompts used, check the result, and explain what you changed.',
 'Guide the learner through a small project of their own choice: a study guide, a web page, a planner or a simple tool. Steps: describe the project and plan, show the main prompts used, show or describe the result, explain how it was checked, and what the learner changed themselves. Grade it against the checklist in the exercises. Remind them not to include personal details. Passing both exercises, with all earlier lessons passed, completes the course.',
 '[{"id":"20a","task":"Describe your project: what it is, who it is for, and the main prompts you used (copy them in).","criteria":["Clear goal and audience","At least two prompts that use what the course taught (clear request, context, format or steps)","No personal details"]},{"id":"20b","task":"Describe the result, how you checked it, and what you changed yourself.","criteria":["Describes the result","Names at least two ways it was checked","Names at least one change the learner made themselves"]}]');

-- ---------- per-course status for one learner ----------
create or replace function public.tutor_course_access(p_uid uuid, p_tutor text)
returns json language sql stable security definer set search_path to '' as $$
  select json_build_object(
    'version', (select e.version from public.tutor_enrolments e where e.user_id = p_uid and e.tutor = p_tutor),
    'staff', exists (select 1 from public.admins x where x.user_id = p_uid),
    'used', (select count(*) from public.tutor_messages m join public.tutor_conversations c on c.id = m.conversation_id
              join public.tutor_lessons l on l.n = c.lesson where m.user_id = p_uid and m.role = 'user' and l.tutor = p_tutor),
    'cap', (select course_cap from public.tutors where slug = p_tutor),
    'free', (select free_lessons from public.tutors where slug = p_tutor),
    'complete', not exists (select 1 from public.tutor_lessons l, jsonb_array_elements(l.exercises) e where l.tutor = p_tutor
              and not exists (select 1 from public.tutor_progress p where p.user_id = p_uid and p.lesson = l.n and p.exercise = e->>'id')))
$$;

-- ---------- state ----------
create or replace function public.tutor_state()
returns json language plpgsql stable security definer set search_path to '' as $$
declare uid uuid := (select auth.uid()); g json; staff boolean;
begin
  staff := uid is not null and exists (select 1 from public.admins x where x.user_id = uid);
  return json_build_object('signed_in', uid is not null,
    'gate', case when uid is null then null else public.tutor_gate(uid) end,
    'blocked', case when uid is null then null else public.tutor_can_chat(public.tutor_gate(uid)) end,
    'tutors', (select coalesce(json_agg(json_build_object('slug',slug,'name',name,'subject',subject,'tagline',tagline,'color',color,'enabled',enabled,
        'min_age',min_age,'level',level,'audience',audience,'notice',notice,'free_lessons',free_lessons,'team_enabled',team_enabled,'anytime_enabled',anytime_enabled,
        'team_per_week',team_per_week,'launch_pricing',launch_pricing,'price_team_launch',price_team_launch,'price_team',price_team,
        'price_anytime_launch',price_anytime_launch,'price_anytime',price_anytime,'course_cap',course_cap,
        'lesson_count',(select count(*) from public.tutor_lessons l where l.tutor = t.slug),
        'access', case when uid is null then null else public.tutor_course_access(uid, t.slug) end,
        'certificate', (select c.id from public.tutor_certificates c where c.user_id = uid and c.tutor = t.slug)) order by sort, name), '[]')
      from public.tutors t where enabled or staff),
    'lessons', (select coalesce(json_agg(json_build_object('n',l.n,'pos',l.pos,'tutor',l.tutor,'title',l.title,'summary',l.summary,
        'exercises', case when uid is null then null else l.exercises end) order by l.tutor, l.pos), '[]')
      from public.tutor_lessons l join public.tutors t on t.slug = l.tutor and (t.enabled or staff)),
    'progress', (select coalesce(json_agg(json_build_object('lesson',lesson,'exercise',exercise)), '[]') from public.tutor_progress where user_id = uid),
    'conversations', (select coalesce(json_agg(json_build_object('id',c.id,'lesson',c.lesson,'tutor',l.tutor,'kind',c.kind,'last_at',c.last_at) order by c.last_at desc), '[]')
       from (select * from public.tutor_conversations where user_id = uid and deleted_at is null order by last_at desc limit 40) c join public.tutor_lessons l on l.n = c.lesson));
end $$;

-- ---------- begin a turn: course rules on top of the general gate ----------
drop function public.tutor_begin(uuid,uuid,int,text,boolean,text);
create function public.tutor_begin(p_uid uuid, p_conv uuid, p_lesson int, p_text text, p_redacted boolean, p_flag text, p_kind text default 'lesson')
returns json language plpgsql security definer set search_path to '' as $$
declare g json; why text; conv uuid := p_conv; s public.tutor_settings; cnt int; mid uuid; lid int; k text; t public.tutors; lpos int; acc json; staff boolean;
begin
  g := public.tutor_gate(p_uid); why := public.tutor_can_chat(g);
  if why is not null then return json_build_object('blocked', why); end if;
  staff := (g->>'staff')::boolean;
  select * into s from public.tutor_settings where id = 1;
  if char_length(coalesce(p_text,'')) = 0 or char_length(p_text) > s.max_input_chars then
    return json_build_object('blocked', 'Messages can be up to ' || s.max_input_chars || ' characters.');
  end if;
  if conv is null then lid := p_lesson; k := case when p_kind = 'question' then 'question' else 'lesson' end;
  else select c.lesson, c.kind into lid, k from public.tutor_conversations c where c.id = conv and c.user_id = p_uid and c.deleted_at is null;
    if lid is null then return json_build_object('blocked', 'Chat not found'); end if;
  end if;
  select tt.* into t from public.tutors tt join public.tutor_lessons tl on tl.tutor = tt.slug where tl.n = lid;
  select tl.pos into lpos from public.tutor_lessons tl where tl.n = lid;
  if t.slug is null or not (t.enabled or staff) then return json_build_object('blocked', 'This course is not available.'); end if;
  if not staff and (g->>'age')::int < t.min_age then
    return json_build_object('blocked', 'This course is for people aged ' || t.min_age || ' and over.');
  end if;
  acc := public.tutor_course_access(p_uid, t.slug);
  if not staff then
    if k = 'question' and coalesce(acc->>'version','') <> 'anytime' then
      return json_build_object('blocked', 'Open questions come with the any-time course. Unlock the course to ask ' || t.name || ' anything.');
    end if;
    if k = 'lesson' and lpos > t.free_lessons and acc->>'version' is null then
      return json_build_object('blocked', 'Unlock the course to continue with lesson ' || lpos || '.');
    end if;
    if (acc->>'used')::int >= t.course_cap then
      return json_build_object('blocked', 'You have used all the messages included with this course.');
    end if;
  end if;
  if conv is null then insert into public.tutor_conversations (user_id, lesson, kind) values (p_uid, lid, k) returning id into conv; end if;
  select count(*) into cnt from public.tutor_messages where conversation_id = conv and role = 'user';
  if cnt >= s.lesson_cap then return json_build_object('blocked', 'This chat is full. Start a new chat.'); end if;
  insert into public.tutor_messages (conversation_id, user_id, role, body, redacted) values (conv, p_uid, 'user', p_text, p_redacted) returning id into mid;
  update public.tutor_conversations set last_at = now(),
    flagged = case when p_flag = 'urgent' then 'urgent' when p_flag = 'safety' and flagged is null then 'safety' else flagged end where id = conv;
  if p_flag in ('urgent','safety') then
    insert into public.tutor_reports (message_id, conversation_id, kind, reason, answer_copy) values (mid, conv, p_flag, 'auto', p_text);
    perform public.notify_admins('tutor_flag', case when p_flag = 'urgent' then 'URGENT: AI tutor safety flag' else 'AI tutor safety flag' end,
      'An AI tutor chat was flagged automatically. Review it in Manage accounts, AI tutors.', '#/admin', null);
  end if;
  return json_build_object('conversation', conv, 'message', mid, 'model', s.model, 'effort', s.effort, 'max_output_tokens', s.max_output_tokens,
    'minor', (g->>'minor')::boolean, 'kind', k,
    'tutor', json_build_object('slug', t.slug, 'name', t.name, 'subject', t.subject, 'job', t.job, 'notice', t.notice),
    'course', (select coalesce(json_agg(json_build_object('pos', pos, 'title', title) order by pos), '[]') from public.tutor_lessons where tutor = t.slug),
    'lesson', (select row_to_json(x) from (select tl.n, tl.pos, tl.title, tl.teach, tl.exercises from public.tutor_lessons tl where tl.n = lid) x),
    'passed', (select coalesce(json_agg(p.exercise), '[]') from public.tutor_progress p where p.user_id = p_uid and p.lesson = lid),
    'history', (select coalesce(json_agg(json_build_object('role', role, 'body', body) order by created_at), '[]') from
       (select role, body, created_at from public.tutor_messages where conversation_id = conv and not hidden order by created_at desc limit 21) h));
end $$;
revoke execute on function public.tutor_begin(uuid,uuid,int,text,boolean,text,text) from public, anon, authenticated;
grant execute on function public.tutor_begin(uuid,uuid,int,text,boolean,text,text) to service_role;

-- ---------- certificate ----------
create or replace function public.tutor_certificate_claim(p_tutor text, p_name text)
returns uuid language plpgsql security definer set search_path to '' as $$
declare uid uuid := (select auth.uid()); nm text := btrim(coalesce(p_name,'')); t public.tutors; cid uuid;
begin
  if uid is null then raise exception 'Sign in first' using errcode = '42501'; end if;
  select * into t from public.tutors where slug = p_tutor;
  if t.slug is null then raise exception 'Course not found'; end if;
  if char_length(nm) < 2 or char_length(nm) > 60 or nm ~ '[<>@/\\]' then raise exception 'Enter the name to show: 2 to 60 letters'; end if;
  if not (public.tutor_course_access(uid, p_tutor)->>'complete')::boolean then raise exception 'Finish every lesson, including the final project, first.'; end if;
  insert into public.tutor_certificates (user_id, tutor, shown_name, course, tutor_name) values (uid, p_tutor, nm, t.subject, t.name)
  on conflict (user_id, tutor) do update set shown_name = excluded.shown_name returning id into cid;
  return cid;
end $$;

create or replace function public.tutor_certificate_view(p_id uuid)
returns json language sql stable security definer set search_path to '' as $$
  select json_build_object('found', true, 'name', shown_name, 'course', course, 'tutor', tutor_name, 'issued_at', issued_at,
    'lessons', (select count(*) from public.tutor_lessons l where l.tutor = c.tutor))
  from public.tutor_certificates c where c.id = p_id
$$;

-- ---------- boss: unlock a course for a person (payments are off) ----------
create or replace function public.boss_tutor_enrol(p_email text, p_tutor text, p_version text)
returns void language plpgsql security definer set search_path to '' as $$
declare e text := lower(btrim(coalesce(p_email,''))); u uuid;
begin
  if not public.is_boss() then raise exception 'Only the admin boss can unlock courses' using errcode = '42501'; end if;
  select id into u from auth.users where lower(email) = e;
  if u is null then raise exception 'No account with that email'; end if;
  if not exists (select 1 from public.tutors where slug = p_tutor) then raise exception 'Course not found'; end if;
  if p_version is null or p_version = '' then delete from public.tutor_enrolments where user_id = u and tutor = p_tutor;
  elsif p_version in ('team','anytime') then
    insert into public.tutor_enrolments (user_id, tutor, version, source, granted_by) values (u, p_tutor, p_version, 'staff', (select auth.uid()))
    on conflict (user_id, tutor) do update set version = excluded.version, granted_by = excluded.granted_by;
  else raise exception 'Choose team or any-time'; end if;
  perform public.audit('tutor_enrol', 'tutor_enrolment', p_tutor, e, coalesce(nullif(p_version,''),'removed'), null);
end $$;

-- ---------- boss: save a course (tutor + course settings + lessons) ----------
create or replace function public.boss_tutor_save(p jsonb)
returns void language plpgsql security definer set search_path to '' as $$
declare sl text := lower(btrim(coalesce(p->>'slug',''))); les jsonb := p->'lessons'; l jsonb; e jsonb; i int := 0; nid int; base int;
  pr text;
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
  foreach pr in array array['price_team_launch','price_team','price_anytime_launch','price_anytime'] loop
    if coalesce(p->>pr,'') <> '' and (p->>pr) !~ '^[0-9]{1,6}(\.[0-9]{1,2})?$' then raise exception 'Prices are numbers in US dollars, like 450'; end if;
  end loop;
  insert into public.tutors (slug, name, subject, tagline, job, color, enabled, sort, min_age, level, audience, notice, free_lessons,
    team_enabled, anytime_enabled, team_per_week, launch_pricing, price_team_launch, price_team, price_anytime_launch, price_anytime, course_cap)
  values (sl, btrim(p->>'name'), btrim(p->>'subject'), coalesce(btrim(p->>'tagline'),''), btrim(p->>'job'), coalesce(nullif(p->>'color',''),'#5b49c6'),
    coalesce((p->>'enabled')::boolean,false), coalesce((p->>'sort')::int,100), coalesce((p->>'min_age')::int,13), coalesce(nullif(btrim(p->>'level'),''),'Beginner'),
    coalesce(btrim(p->>'audience'),''), coalesce(btrim(p->>'notice'),''), coalesce((p->>'free_lessons')::int,1),
    coalesce((p->>'team_enabled')::boolean,true), coalesce((p->>'anytime_enabled')::boolean,true), coalesce((p->>'team_per_week')::int,3),
    coalesce((p->>'launch_pricing')::boolean,true), nullif(p->>'price_team_launch','')::numeric, nullif(p->>'price_team','')::numeric,
    nullif(p->>'price_anytime_launch','')::numeric, nullif(p->>'price_anytime','')::numeric, coalesce((p->>'course_cap')::int,600))
  on conflict (slug) do update set name = excluded.name, subject = excluded.subject, tagline = excluded.tagline, job = excluded.job,
    color = excluded.color, enabled = excluded.enabled, sort = excluded.sort, min_age = excluded.min_age, level = excluded.level,
    audience = excluded.audience, notice = excluded.notice, free_lessons = excluded.free_lessons, team_enabled = excluded.team_enabled,
    anytime_enabled = excluded.anytime_enabled, team_per_week = excluded.team_per_week, launch_pricing = excluded.launch_pricing,
    price_team_launch = excluded.price_team_launch, price_team = excluded.price_team, price_anytime_launch = excluded.price_anytime_launch,
    price_anytime = excluded.price_anytime, course_cap = excluded.course_cap;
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
    and not exists (select 1 from public.tutor_progress pr2 where pr2.lesson = tl.n);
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
    'min_age',t.min_age,'level',t.level,'audience',t.audience,'notice',t.notice,'free_lessons',t.free_lessons,'team_enabled',t.team_enabled,
    'anytime_enabled',t.anytime_enabled,'team_per_week',t.team_per_week,'launch_pricing',t.launch_pricing,'price_team_launch',t.price_team_launch,
    'price_team',t.price_team,'price_anytime_launch',t.price_anytime_launch,'price_anytime',t.price_anytime,'course_cap',t.course_cap,
    'enrolments', (select coalesce(json_agg(json_build_object('email',u.email,'version',e.version,'at',e.created_at) order by e.created_at desc), '[]')
       from public.tutor_enrolments e join auth.users u on u.id = e.user_id where e.tutor = t.slug),
    'lessons', (select coalesce(json_agg(json_build_object('title',l.title,'summary',l.summary,'teach',l.teach,'exercises',l.exercises) order by l.pos), '[]') from public.tutor_lessons l where l.tutor = t.slug))
    order by t.sort, t.name), '[]') from public.tutors t);
end $$;

revoke execute on function public.tutor_course_access(uuid,text) from public, anon, authenticated;
revoke execute on function public.tutor_certificate_claim(text,text), public.boss_tutor_enrol(text,text,text), public.boss_tutor_save(jsonb), public.staff_tutor_list() from public, anon;
grant execute on function public.tutor_certificate_view(uuid) to anon, authenticated;
