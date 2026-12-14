-- Undo of 20270122_under18_protections.sql. Classes held for staff stay held. The history of decisions is lost: take a backup first.
drop trigger aa_minor_guard on public.bookings; drop trigger aa_minor_guard on public.messages; drop trigger zz_child_renamed on public.children;
create or replace function pg_temp.sw(f regprocedure, a text, b text) returns void language plpgsql as $$ declare d text := pg_get_functiondef(f); begin if (length(d) - length(replace(d, a, ''))) / length(a) <> 1 then raise exception 'text not found once in %', f; end if; execute replace(d, a, b); end $$;
select pg_temp.sw('public.class_flags(public.classes)', '  if c.age_min < public.class_minor_limit() then f := array_append(f, ''minors''); end if;
  return f;', '  return f;');
select pg_temp.sw('public.class_flag_words(text[])', 'when ''minors'' then ''it accepts students under 18, and staff check every such class first''
    when ''mixed_ages'' then', 'when ''mixed_ages'' then');
select pg_temp.sw('public.classes_review()', 'and new.age_min = old.age_min and new.age_max = old.age_max
       and (new.teacher_id = old.teacher_id or new.age_min >= public.class_minor_limit()) then', 'and new.age_min = old.age_min and new.age_max = old.age_max then');
select pg_temp.sw('public.staff_review_class(uuid,boolean,text)', '  if c.age_min < public.class_minor_limit() then
    if coalesce(p_approve, false) then raise exception ''This class accepts students under %. Use the checklist to approve it.'', public.class_minor_limit(); end if;
    insert into public.class_minor_reviews (class_id, teacher_id, age_min, age_max, approved, note, by_user, by_email) values (c.id, c.teacher_id, c.age_min, c.age_max, false, nt, (select auth.uid()), (select u.email from auth.users u where u.id = (select auth.uid())));
  end if;
  perform set_config(''app.class_review'', ''1'', true);', '  perform set_config(''app.class_review'', ''1'', true);');
drop function public.staff_approve_minor_class(uuid, jsonb, text), public.guardian_declare(uuid, text, boolean, boolean), public.my_guardian_checks(), public.staff_guardians(), public.staff_guardian_decide(uuid, boolean, text, text), public.boss_safeguard(boolean, boolean, text), public.staff_minor_history(uuid),
  public.minor_guard(), public.minor_message_guard(), public.child_renamed(), public.class_minor_ok(uuid), public.learner_stage(public.learners), public.class_minor_limit(), public.minor_limit(text);
drop table public.guardian_checks, public.class_minor_reviews, public.safeguard_settings;
