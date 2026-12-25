-- Migration: 20261023000000_academic_capabilities_reconcile.sql
-- Canonical reconciliation of academic capabilities, role scopes, and multi-identifier management RPCs.
--
-- Security Guarantees & Invariants:
-- 1. Preserves developer administrative access (is_developer = true) across rooms without requiring room membership
--    and without modifying room_members enrollment or student status.
-- 2. Strict room-scoped authorization: global account roles ('admin', 'leader', 'vice_leader') only confer
--    capabilities if the actor holds active membership in the room (legacy compatibility fallback).
-- 3. Non-members who are not developers are unconditionally denied (returns NULL), preventing cross-room privilege leakage.
-- 4. Scope validation for subjects: if p_subject_id is provided, it must belong to p_room_id and not be archived;
--    otherwise capabilities are denied (returns NULL).
-- 5. Granular teacher permissions: teachers only receive publishing/upload rights when scoped to their assigned subjects
--    or when querying room capabilities with at least one active subject assignment.
-- 6. Preserves student roll call and attendance: no records in app_private.room_members or app_private.accounts are
--    mutated or rewritten by this migration.
-- 7. Multi-identifier resolution (UUID, student_id, username/username_key) with ambiguity strictly denied (error_code: denied)
--    and proper role alias normalization ('vice_leader' -> 'vice') without privilege expansion.

begin;

-- ============================================================================
-- 1. Canonical public.room_capabilities
-- ============================================================================
create or replace function public.room_capabilities(
  p_session_token text,
  p_room_id uuid,
  p_subject_id uuid default null
) returns jsonb language plpgsql security definer
set search_path = pg_catalog, extensions, pg_temp as $$
declare
  v_actor app_private.accounts;
  v_member app_private.room_members;
  v_room_role text;
  v_can_read boolean := false;
  v_can_admin boolean := false;
  v_can_publish_events boolean := false;
  v_can_publish_notices boolean := false;
  v_can_upload_documents boolean := false;
  v_allowed_subject_ids jsonb := '[]'::jsonb;
begin
  if p_session_token is null or p_room_id is null then
    return null;
  end if;

  v_actor := app_private.session_account(p_session_token);
  if v_actor.id is null then
    return null;
  end if;

  if not exists (select 1 from app_private.rooms where id = p_room_id) then
    return null;
  end if;

  -- Validate subject scope if specified: subject must belong to this room and not be archived
  if p_subject_id is not null and not exists (
    select 1 from app_private.subjects
    where id = p_subject_id and room_id = p_room_id and not archived
  ) then
    return null;
  end if;

  select * into v_member from app_private.room_members
   where room_id = p_room_id and account_id = v_actor.id;

  -- 1. Developer or Classroom Admin
  -- Developer bypasses room-scoped boundary and can admin any room without mutating room_members.
  -- Explicit room admin (room_members.role = 'admin') can admin.
  -- Global admin role applies ONLY if the user is an enrolled member of the room (legacy compatibility).
  if v_actor.is_developer is true
     or v_member.role = 'admin'
     or (v_member.account_id is not null and v_actor.role = 'admin') then
    v_room_role := 'admin';
    v_can_read := true;
    v_can_admin := true;
    v_can_publish_events := true;
    v_can_publish_notices := true;
    v_can_upload_documents := true;
    select coalesce(jsonb_agg(distinct id::text order by id::text), '[]'::jsonb)
      into v_allowed_subject_ids
      from app_private.subjects where room_id = p_room_id and not archived;

  -- 2. Leader
  -- Room grant 'leader', room_members.role = 'leader', or global role 'leader' WITH membership
  elsif exists (
    select 1 from app_private.room_role_grants
    where room_id = p_room_id and account_id = v_actor.id and role = 'leader'
  ) or (v_member.account_id is not null and (v_member.role = 'leader' or v_actor.role = 'leader')) then
    v_room_role := 'leader';
    v_can_read := true;
    v_can_admin := false;
    v_can_publish_events := true;
    v_can_publish_notices := true;
    v_can_upload_documents := true;

  -- 3. Vice-Leader
  -- Room grant 'vice'/'vice_leader', room_members.role in ('vice','vice_leader'), or global role in ('vice','vice_leader') WITH membership
  elsif exists (
    select 1 from app_private.room_role_grants
    where room_id = p_room_id and account_id = v_actor.id and role in ('vice', 'vice_leader')
  ) or (v_member.account_id is not null and (v_member.role in ('vice', 'vice_leader') or v_actor.role in ('vice', 'vice_leader'))) then
    v_room_role := 'vice';
    v_can_read := true;
    v_can_admin := false;
    v_can_publish_events := true;
    v_can_publish_notices := true;
    v_can_upload_documents := true;

  -- 4. Committee Member
  -- Room grant 'committee'/'committee_member' or room_members.role in ('committee', 'committee_member')
  elsif exists (
    select 1 from app_private.room_role_grants
    where room_id = p_room_id and account_id = v_actor.id and role in ('committee', 'committee_member')
  ) or (v_member.account_id is not null and v_member.role in ('committee', 'committee_member')) then
    v_room_role := 'committee';
    v_can_read := true;
    v_can_admin := false;
    v_can_publish_events := true;

  -- 5. Teacher / Educator
  -- Granular subject teacher or designated room educator
  elsif exists (
    select 1 from app_private.subject_teachers st
    join app_private.subjects s on s.id = st.subject_id
    where s.room_id = p_room_id and st.teacher_id = v_actor.id and not s.archived
  ) or exists (
    select 1 from app_private.room_educators
    where room_id = p_room_id and account_id = v_actor.id
  ) or (v_member.account_id is not null and v_member.role = 'teacher') then
    v_room_role := 'teacher';
    v_can_read := true;
    v_can_admin := false;

    select coalesce(jsonb_agg(distinct st.subject_id::text order by st.subject_id::text), '[]'::jsonb)
      into v_allowed_subject_ids
      from app_private.subject_teachers st
      join app_private.subjects s on s.id = st.subject_id
      where s.room_id = p_room_id and st.teacher_id = v_actor.id and not s.archived;

    if p_subject_id is not null then
      if exists (
        select 1 from app_private.subject_teachers
        where subject_id = p_subject_id and teacher_id = v_actor.id
      ) then
        v_can_publish_events := true;
        v_can_publish_notices := true;
        v_can_upload_documents := true;
      end if;
    else
      if jsonb_array_length(v_allowed_subject_ids) > 0 then
        v_can_publish_events := true;
        v_can_publish_notices := true;
        v_can_upload_documents := true;
      end if;
    end if;

  -- 6. Student
  elsif v_member.account_id is not null and v_member.role = 'student' then
    v_room_role := 'student';
    v_can_read := true;
    v_can_admin := false;

  -- Non-members / unknown roles are strictly denied
  else
    return null;
  end if;

  -- Strict 7-key contract matching RoomCapabilities type in capabilities.ts
  return jsonb_build_object(
    'can_read', v_can_read,
    'can_admin', v_can_admin,
    'can_publish_events', v_can_publish_events,
    'can_publish_notices', v_can_publish_notices,
    'can_upload_documents', v_can_upload_documents,
    'room_role', v_room_role,
    'allowed_subject_ids', v_allowed_subject_ids
  );
end;
$$;

revoke all on function public.room_capabilities(text, uuid, uuid) from public, anon, authenticated;
grant execute on function public.room_capabilities(text, uuid, uuid) to service_role;


-- ============================================================================
-- 2. Multi-Identifier public.academic_set_role_grant
-- ============================================================================
create or replace function public.academic_set_role_grant(
  p_session_token text,
  p_room_id uuid,
  p_account_id text,
  p_role text,
  p_subject_id uuid default null,
  p_enabled boolean default true
) returns jsonb language plpgsql security definer
set search_path = pg_catalog, extensions, pg_temp as $$
declare
  v_actor app_private.accounts;
  v_caps jsonb;
  v_target app_private.accounts;
  v_match_count int;
  v_target_id uuid;
  v_normalized_role text;
begin
  if p_session_token is null or p_room_id is null or p_account_id is null or p_role is null or p_enabled is null then
    return jsonb_build_object('error_code', 'invalid_arguments');
  end if;

  v_actor := app_private.session_account(p_session_token);
  if v_actor.id is null then
    return null;
  end if;

  v_caps := public.room_capabilities(p_session_token, p_room_id, null);
  if v_caps is null or (v_caps->>'can_admin')::boolean is not true or (v_caps->>'room_role') <> 'admin' then
    return jsonb_build_object('error_code', 'denied');
  end if;

  if p_role not in ('leader', 'vice', 'vice_leader', 'committee', 'committee_member', 'teacher') then
    return jsonb_build_object('error_code', 'invalid_arguments');
  end if;

  -- Multi-identifier resolution: uuid, student_id, username / username_key
  select count(*) into v_match_count
    from app_private.accounts
   where id::text = p_account_id
      or student_id = p_account_id
      or username_key = lower(btrim(p_account_id))
      or lower(username) = lower(btrim(p_account_id));

  if v_match_count = 0 then
    return jsonb_build_object('error_code', 'not_found');
  end if;

  -- Ambiguity denied
  if v_match_count > 1 then
    return jsonb_build_object('error_code', 'denied');
  end if;

  select * into v_target
    from app_private.accounts
   where id::text = p_account_id
      or student_id = p_account_id
      or username_key = lower(btrim(p_account_id))
      or lower(username) = lower(btrim(p_account_id));

  if p_role = 'teacher' then
    if p_subject_id is null then
      return jsonb_build_object('error_code', 'invalid_arguments');
    end if;

    if not exists (
      select 1 from app_private.subjects
      where id = p_subject_id and room_id = p_room_id and not archived
    ) then
      return jsonb_build_object('error_code', 'not_found');
    end if;

    if p_enabled then
      insert into app_private.subject_teachers (subject_id, teacher_id, assigned_by)
        values (p_subject_id, v_target.id, v_actor.id)
        on conflict (subject_id, teacher_id) do nothing;
      insert into app_private.room_educators (room_id, account_id, assigned_by)
        values (p_room_id, v_target.id, v_actor.id)
        on conflict (room_id, account_id) do nothing;
    else
      delete from app_private.subject_teachers
        where subject_id = p_subject_id and teacher_id = v_target.id;
    end if;
  else
    if p_subject_id is not null then
      return jsonb_build_object('error_code', 'invalid_arguments');
    end if;

    v_normalized_role := case p_role
      when 'vice_leader' then 'vice'
      when 'vice' then 'vice'
      when 'committee_member' then 'committee'
      when 'committee' then 'committee'
      else 'leader'
    end;

    if p_enabled then
      if p_role = 'leader' then
        delete from app_private.room_role_grants
          where room_id = p_room_id and role = 'leader';
        insert into app_private.room_role_grants (room_id, account_id, role, granted_by)
          values (p_room_id, v_target.id, 'leader', v_actor.id)
          on conflict (room_id, account_id, role) do nothing;
        update app_private.room_members set role = 'student'
          where room_id = p_room_id and role = 'leader' and account_id <> v_target.id;
        insert into app_private.room_members (room_id, account_id, role)
          values (p_room_id, v_target.id, 'leader')
          on conflict (room_id, account_id) do update set role = 'leader';
      else
        insert into app_private.room_role_grants (room_id, account_id, role, granted_by)
          values (p_room_id, v_target.id, v_normalized_role, v_actor.id)
          on conflict (room_id, account_id, role) do nothing;
      end if;
    else
      if p_role = 'leader' then
        delete from app_private.room_role_grants
          where room_id = p_room_id and account_id = v_target.id and role = 'leader';
        update app_private.room_members set role = 'student'
          where room_id = p_room_id and account_id = v_target.id and role = 'leader';
      else
        delete from app_private.room_role_grants
          where room_id = p_room_id and account_id = v_target.id
            and role in (v_normalized_role, case v_normalized_role
              when 'vice' then 'vice_leader'
              when 'committee' then 'committee_member'
            end);
      end if;
    end if;
  end if;

  return jsonb_build_object('grant', jsonb_build_object(
    'room_id', p_room_id,
    'account_id', coalesce(v_target.student_id, v_target.id::text),
    'role', p_role,
    'subject_id', p_subject_id,
    'enabled', p_enabled
  ));
end;
$$;

revoke all on function public.academic_set_role_grant(text, uuid, text, text, uuid, boolean) from public, anon, authenticated;
grant execute on function public.academic_set_role_grant(text, uuid, text, text, uuid, boolean) to service_role;


-- ============================================================================
-- 3. Multi-Identifier public.academic_set_educator
-- ============================================================================
create or replace function public.academic_set_educator(
  p_session_token text,
  p_room_id uuid,
  p_account_id text,
  p_enabled boolean
) returns jsonb language plpgsql security definer
set search_path = pg_catalog, extensions, pg_temp as $$
declare
  v_actor app_private.accounts;
  v_caps jsonb;
  v_target app_private.accounts;
  v_match_count int;
  v_target_id uuid;
begin
  if p_session_token is null or p_room_id is null or p_account_id is null or p_enabled is null then
    return jsonb_build_object('error_code', 'invalid_arguments');
  end if;

  v_actor := app_private.session_account(p_session_token);
  if v_actor.id is null then
    return null;
  end if;

  v_caps := public.room_capabilities(p_session_token, p_room_id, null);
  if v_caps is null or (v_caps->>'can_admin')::boolean is not true or (v_caps->>'room_role') <> 'admin' then
    return jsonb_build_object('error_code', 'denied');
  end if;

  -- Multi-identifier resolution: uuid, student_id, username / username_key
  select count(*) into v_match_count
    from app_private.accounts
   where id::text = p_account_id
      or student_id = p_account_id
      or username_key = lower(btrim(p_account_id))
      or lower(username) = lower(btrim(p_account_id));

  if v_match_count = 0 then
    return jsonb_build_object('error_code', 'not_found');
  end if;

  -- Ambiguity denied
  if v_match_count > 1 then
    return jsonb_build_object('error_code', 'denied');
  end if;

  select * into v_target
    from app_private.accounts
   where id::text = p_account_id
      or student_id = p_account_id
      or username_key = lower(btrim(p_account_id))
      or lower(username) = lower(btrim(p_account_id));

  if p_enabled then
    insert into app_private.room_educators (room_id, account_id, assigned_by)
      values (p_room_id, v_target.id, v_actor.id)
      on conflict (room_id, account_id) do nothing;
  else
    delete from app_private.room_educators
      where room_id = p_room_id and account_id = v_target.id;
    delete from app_private.subject_teachers st
      using app_private.subjects s
      where st.subject_id = s.id and s.room_id = p_room_id and st.teacher_id = v_target.id;
  end if;

  return jsonb_build_object('educator', jsonb_build_object(
    'room_id', p_room_id,
    'account_id', coalesce(v_target.student_id, v_target.id::text),
    'enabled', p_enabled
  ));
end;
$$;

revoke all on function public.academic_set_educator(text, uuid, text, boolean) from public, anon, authenticated;
grant execute on function public.academic_set_educator(text, uuid, text, boolean) to service_role;

commit;
