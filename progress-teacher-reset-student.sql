-- =====================================================================
-- Digital Design Explorer – Teacher Dashboard: reset a student's password
-- ---------------------------------------------------------------------
-- Run ONCE in Supabase → SQL Editor (safe to run again).
-- Contains NO passwords. Needs progress-setup.sql and
-- progress-teacher-auth.sql to have been run before (they were).
--
-- Adds two functions the Teacher Dashboard calls. Both check that the
-- caller is a logged-in, active teacher (dde_session_is_teacher).
--   dde_teacher_find_student(token, usn)          → name, e-mail, section, last login
--   dde_teacher_reset_student(token, usn, newpw)  → new password, old logins signed out
-- The student's registration, progress and certificates are kept.
-- =====================================================================

alter table public."STUDENTS" add column if not exists password_reset_at timestamptz;
alter table public."STUDENTS" add column if not exists password_reset_by text;

create or replace function public.dde_teacher_find_student(p_token text, p_usn text)
returns json language plpgsql stable security definer set search_path = public, extensions as $$
declare s public."STUDENTS"%rowtype;
begin
  if not public.dde_session_is_teacher(p_token) then return json_build_object('ok', false, 'error', 'not_teacher'); end if;
  select * into s from public."STUDENTS" where upper(student_id) = upper(trim(coalesce(p_usn, '')));
  if not found then return json_build_object('ok', false, 'error', 'not_registered'); end if;
  return json_build_object('ok', true, 'student', json_build_object(
    'usn', s.student_id, 'name', s.student_name, 'email', s.email, 'section', s.section,
    'semester', s.semester, 'registered', s.created_at, 'last_login', s.last_login,
    'password_reset_at', s.password_reset_at, 'password_reset_by', s.password_reset_by));
end $$;

create or replace function public.dde_teacher_reset_student(p_token text, p_usn text, p_new_password text)
returns json language plpgsql security definer set search_path = public, extensions as $$
declare
  s public."STUDENTS"%rowtype;
  v_by text;
begin
  if not public.dde_session_is_teacher(p_token) then return json_build_object('ok', false, 'error', 'not_teacher'); end if;
  if length(coalesce(p_new_password, '')) < 6 then return json_build_object('ok', false, 'error', 'weak_password'); end if;
  select * into s from public."STUDENTS" where upper(student_id) = upper(trim(coalesce(p_usn, '')));
  if not found then return json_build_object('ok', false, 'error', 'not_registered'); end if;
  select t.name into v_by
    from public.dde_sessions x join public.dde_teachers t on t.id = x.teacher_id
   where x.token_hash = encode(digest(coalesce(p_token, ''), 'sha256'), 'hex');
  update public."STUDENTS"
     set password_hash = crypt(p_new_password, gen_salt('bf')),
         password_reset_at = now(), password_reset_by = v_by
   where id = s.id;
  delete from public.dde_sessions where student_id = s.id;      -- old logins on other devices end
  return json_build_object('ok', true, 'student', json_build_object(
    'usn', s.student_id, 'name', s.student_name, 'email', s.email, 'section', s.section));
end $$;

revoke all on function public.dde_teacher_find_student(text, text)        from public;
revoke all on function public.dde_teacher_reset_student(text, text, text) from public;
grant execute on function public.dde_teacher_find_student(text, text)        to anon, authenticated;
grant execute on function public.dde_teacher_reset_student(text, text, text) to anon, authenticated;

notify pgrst, 'reload schema';

select 'Reset-password functions ready' as status;
