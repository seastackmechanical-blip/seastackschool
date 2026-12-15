-- PRIVATE (part of the zf release package; not applied).
-- Expected answers kept for marking only. No student, visitor or teacher can read this table:
-- RLS on, no policies, no grants. Only the AI teacher's server code (service key) reads it.
-- The answers themselves are inserted from the private office copy, never from this public repository.
create table if not exists public.exercise_keys (
  lesson integer not null references public.tutor_lessons(n) on delete cascade,
  exercise text not null,
  answer text not null check (char_length(answer) between 1 and 500),
  created_at timestamptz not null default now(),
  primary key (lesson, exercise)
);
alter table public.exercise_keys enable row level security;
revoke all on public.exercise_keys from public, anon, authenticated;
