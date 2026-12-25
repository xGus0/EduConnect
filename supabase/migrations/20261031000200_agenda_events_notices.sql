-- Migration: 20261031000200_agenda_events_notices.sql
-- Unified Agenda: transactional event + notice linkage, imported event protection, teacher subject isolation.

begin;

-- 1. Link between notices and calendar_events
alter table app_private.notices
  add column if not exists event_id uuid references app_private.calendar_events(id) on delete cascade;

drop index if exists app_private.notices_room_event_id_idx;
create unique index if not exists notices_room_event_id_unique_idx
  on app_private.notices(room_id, event_id) where event_id is not null;

-- 2. Drop historical 5-argument overload so default 6-arg resolves cleanly
drop function if exists public.academic_upsert_event(text, uuid, jsonb, int, text);

-- 3. Canonical academic_upsert_event with publish_notice support
create or replace function public.academic_upsert_event(
  p_session_token text,
  p_room_id uuid,
  p_event jsonb,
  p_expected_version int,
  p_request_id text,
  p_publish_notice boolean default null
) returns jsonb language plpgsql security definer
set search_path = pg_catalog, extensions, pg_temp as $$
declare
  v_actor app_private.accounts;
  v_caps jsonb;
  v_mutation app_private.academic_mutations;
  v_payload_hash bytea;
  v_event app_private.calendar_events;
  v_notice app_private.notices;
  v_id uuid;
  v_subject_id uuid;
  v_result jsonb;
  v_notice_body text;
  v_notice_status text;
begin
  if p_session_token is null or p_room_id is null or p_event is null or p_request_id is null then
    return jsonb_build_object('error_code', 'invalid_arguments');
  end if;

  v_actor := app_private.session_account(p_session_token);
  if v_actor.id is null then return null; end if;

  v_id := (p_event->>'id')::uuid;
  v_subject_id := (p_event->>'subject_id')::uuid;

  -- Verify room capabilities for event publishing
  v_caps := public.room_capabilities(p_session_token, p_room_id, v_subject_id);
  if v_caps is null or (v_caps->>'can_publish_events')::boolean is not true then
    return jsonb_build_object('error_code', 'denied');
  end if;

  -- Teacher cannot publish without subject or outside allowed subjects
  if (v_caps->>'room_role') = 'teacher' then
    if v_subject_id is null or not exists (
      select 1 from jsonb_array_elements_text(v_caps->'allowed_subject_ids') as s
      where s = v_subject_id::text
    ) then
      return jsonb_build_object('error_code', 'denied');
    end if;
  end if;

  -- Publishing notice requires can_publish_notices
  if p_publish_notice is true then
    if (v_caps->>'can_publish_notices')::boolean is not true then
      return jsonb_build_object('error_code', 'denied');
    end if;
  end if;

  -- Idempotency check: actor-scoped, hash includes publish_notice
  v_payload_hash := extensions.digest(p_event::text || ':' || coalesce(p_expected_version::text, 'null') || ':' || coalesce(p_publish_notice::text, 'null'), 'sha256');
  select * into v_mutation
    from app_private.academic_mutations
    where room_id = p_room_id and request_id = p_request_id for update;
  if v_mutation.id is not null then
    if v_mutation.account_id = v_actor.id and v_mutation.payload_hash = v_payload_hash and v_mutation.action = 'upsert_event' then
      return v_mutation.response;
    else
      return jsonb_build_object('error_code', 'idempotency_conflict');
    end if;
  end if;

  if p_expected_version is null then
    -- CREATE
    if v_id is not null and exists (select 1 from app_private.calendar_events where id = v_id) then
      return jsonb_build_object('error_code', 'version_conflict');
    end if;
    v_id := coalesce(v_id, gen_random_uuid());

    insert into app_private.calendar_events (
      id, room_id, subject_id, title, description, kind, all_day,
      start_date, end_date_exclusive, starts_at, ends_at, timezone,
      location, status, version, created_by, created_at, updated_at
    ) values (
      v_id, p_room_id, v_subject_id,
      btrim(p_event->>'title'),
      coalesce(p_event->>'description', ''),
      p_event->>'kind',
      (p_event->>'all_day')::boolean,
      (p_event->>'start_date')::date,
      (p_event->>'end_date_exclusive')::date,
      (p_event->>'starts_at')::timestamptz,
      (p_event->>'ends_at')::timestamptz,
      p_event->>'timezone',
      coalesce(p_event->>'location', ''),
      p_event->>'status',
      1, v_actor.id, now(), now()
    ) returning * into v_event;

    if p_publish_notice is true then
      v_notice_body := coalesce(nullif(btrim(p_event->>'description'), ''), btrim(p_event->>'title'));
      v_notice_status := case
        when p_event->>'status' = 'cancelled' then 'archived'
        when p_event->>'status' = 'draft' then 'draft'
        else 'published'
      end;
      insert into app_private.notices (
        room_id, subject_id, title, body, pinned, status,
        publish_at, expires_at, created_by, created_at, updated_at,
        version, archived, event_id
      ) values (
        p_room_id, v_subject_id, btrim(p_event->>'title'), v_notice_body, false,
        v_notice_status, now(), null, v_actor.id, now(), now(),
        1, (v_notice_status = 'archived'), v_event.id
      );
    end if;

  else
    -- UPDATE
    if v_id is null then return jsonb_build_object('error_code', 'invalid_arguments'); end if;
    select * into v_event
      from app_private.calendar_events
      where id = v_id and room_id = p_room_id for update;
    if v_event.id is null then
      return jsonb_build_object('error_code', 'not_found');
    end if;
    if v_event.version <> p_expected_version then
      return jsonb_build_object('error_code', 'version_conflict');
    end if;

    -- Protect imported events from manual mutation
    if v_event.source_key is not null or (v_event.source_meta is not null and v_event.source_meta <> '{}'::jsonb and v_event.source_meta <> 'null'::jsonb) then
      return jsonb_build_object('error_code', 'denied');
    end if;

    -- Teacher cannot capture general event or change another subject's event
    if (v_caps->>'room_role') = 'teacher' then
      if v_event.subject_id is null or not exists (
        select 1 from jsonb_array_elements_text(v_caps->'allowed_subject_ids') as s
        where s = v_event.subject_id::text
      ) then
        return jsonb_build_object('error_code', 'denied');
      end if;
    end if;

    -- Manage linked notice check
    select * into v_notice
      from app_private.notices
      where room_id = p_room_id and event_id = v_event.id for update;

    -- BUG3: If active linked notice exists, modifying or archiving it requires can_publish_notices!
    if v_notice.id is not null and not v_notice.archived then
      if (v_caps->>'can_publish_notices')::boolean is not true then
        return jsonb_build_object('error_code', 'denied');
      end if;
    end if;

    update app_private.calendar_events set
      subject_id = v_subject_id,
      title = btrim(p_event->>'title'),
      description = coalesce(p_event->>'description', ''),
      kind = p_event->>'kind',
      all_day = (p_event->>'all_day')::boolean,
      start_date = (p_event->>'start_date')::date,
      end_date_exclusive = (p_event->>'end_date_exclusive')::date,
      starts_at = (p_event->>'starts_at')::timestamptz,
      ends_at = (p_event->>'ends_at')::timestamptz,
      timezone = p_event->>'timezone',
      location = coalesce(p_event->>'location', ''),
      status = p_event->>'status',
      version = version + 1,
      updated_at = now()
    where id = v_id returning * into v_event;

    v_notice_body := coalesce(nullif(btrim(p_event->>'description'), ''), btrim(p_event->>'title'));
    v_notice_status := case
      when p_event->>'status' = 'cancelled' then 'archived'
      when p_event->>'status' = 'draft' then 'draft'
      else 'published'
    end;

    -- BUG2: When event status is cancelled, linked notice must be archived
    if p_event->>'status' = 'cancelled' then
      if v_notice.id is not null and not v_notice.archived then
        update app_private.notices set
          status = 'archived',
          archived = true,
          version = version + 1,
          updated_at = now()
        where id = v_notice.id;
      end if;
    elsif p_publish_notice is true then
      if v_notice.id is not null then
        update app_private.notices set
          subject_id = v_subject_id,
          title = btrim(p_event->>'title'),
          body = v_notice_body,
          status = v_notice_status,
          archived = (v_notice_status = 'archived'),
          version = version + 1,
          updated_at = now()
        where id = v_notice.id;
      else
        insert into app_private.notices (
          room_id, subject_id, title, body, pinned, status,
          publish_at, expires_at, created_by, created_at, updated_at,
          version, archived, event_id
        ) values (
          p_room_id, v_subject_id, btrim(p_event->>'title'), v_notice_body, false,
          v_notice_status, now(), null, v_actor.id, now(), now(),
          1, (v_notice_status = 'archived'), v_event.id
        );
      end if;
    elsif p_publish_notice is false then
      if v_notice.id is not null and not v_notice.archived then
        update app_private.notices set
          status = 'archived',
          archived = true,
          version = version + 1,
          updated_at = now()
        where id = v_notice.id;
      end if;
    else
      -- publish_notice omitted: update existing active notice without losing link
      if v_notice.id is not null and not v_notice.archived then
        update app_private.notices set
          subject_id = v_subject_id,
          title = btrim(p_event->>'title'),
          body = v_notice_body,
          status = v_notice_status,
          archived = (v_notice_status = 'archived'),
          version = version + 1,
          updated_at = now()
        where id = v_notice.id;
      end if;
    end if;

  end if;

  v_result := jsonb_build_object('event', app_private.event_json(v_event));
  insert into app_private.academic_mutations (
    room_id, request_id, action, account_id, payload_hash, response
  ) values (
    p_room_id, p_request_id, 'upsert_event', v_actor.id, v_payload_hash, v_result
  );
  return v_result;
end;
$$;

revoke all on function public.academic_upsert_event(text, uuid, jsonb, int, text, boolean) from public, anon, authenticated;
grant execute on function public.academic_upsert_event(text, uuid, jsonb, int, text, boolean) to service_role;

-- 4. Canonical academic_cancel_event with notice archival and imported event protection
create or replace function public.academic_cancel_event(
  p_session_token text,
  p_room_id uuid,
  p_event_id uuid,
  p_expected_version int,
  p_request_id text
) returns jsonb language plpgsql security definer
set search_path = pg_catalog, extensions, pg_temp as $$
declare
  v_actor app_private.accounts;
  v_caps jsonb;
  v_mutation app_private.academic_mutations;
  v_payload_hash bytea;
  v_event app_private.calendar_events;
  v_result jsonb;
begin
  if p_session_token is null or p_room_id is null or p_event_id is null or p_request_id is null or p_expected_version is null then
    return jsonb_build_object('error_code', 'invalid_arguments');
  end if;
  v_actor := app_private.session_account(p_session_token);
  if v_actor.id is null then return null; end if;

  select * into v_event
    from app_private.calendar_events
    where id = p_event_id and room_id = p_room_id for update;
  if v_event.id is null then
    return jsonb_build_object('error_code', 'not_found');
  end if;

  -- Block manual cancellation of imported events
  if v_event.source_key is not null or (v_event.source_meta is not null and v_event.source_meta <> '{}'::jsonb and v_event.source_meta <> 'null'::jsonb) then
    return jsonb_build_object('error_code', 'denied');
  end if;

  -- Verify room capabilities (BUG6: general room capabilities so archived subjects can be cancelled by room admins/leaders)
  v_caps := public.room_capabilities(p_session_token, p_room_id, null);
  if v_caps is null or (v_caps->>'can_publish_events')::boolean is not true then
    return jsonb_build_object('error_code', 'denied');
  end if;

  -- Teacher cannot cancel general events, and can only cancel events of subjects assigned to them in this room
  if (v_caps->>'room_role') = 'teacher' then
    if v_event.subject_id is null or not exists (
      select 1 from app_private.subject_teachers st
      join app_private.subjects s on s.id = st.subject_id
      where s.id = v_event.subject_id and s.room_id = p_room_id and st.teacher_id = v_actor.id
    ) then
      return jsonb_build_object('error_code', 'denied');
    end if;
  end if;

  -- BUG3: If an active linked notice exists, cancelling requires can_publish_notices!
  if exists (
    select 1 from app_private.notices
    where room_id = p_room_id and event_id = p_event_id and not archived
  ) then
    if (v_caps->>'can_publish_notices')::boolean is not true then
      return jsonb_build_object('error_code', 'denied');
    end if;
  end if;

  -- BUG1: Idempotency check BEFORE expected_version check
  v_payload_hash := extensions.digest(p_event_id::text || ':' || p_expected_version::text, 'sha256');
  select * into v_mutation
    from app_private.academic_mutations
    where room_id = p_room_id and request_id = p_request_id for update;
  if v_mutation.id is not null then
    if v_mutation.account_id = v_actor.id and v_mutation.payload_hash = v_payload_hash and v_mutation.action = 'cancel_event' then
      return v_mutation.response;
    else
      return jsonb_build_object('error_code', 'idempotency_conflict');
    end if;
  end if;

  -- Version check after idempotency
  if v_event.version <> p_expected_version then
    return jsonb_build_object('error_code', 'version_conflict');
  end if;

  update app_private.calendar_events set
    status = 'cancelled',
    version = version + 1,
    updated_at = now()
  where id = p_event_id returning * into v_event;

  -- Archive linked notice if any
  update app_private.notices set
    status = 'archived',
    archived = true,
    version = version + 1,
    updated_at = now()
  where room_id = p_room_id and event_id = p_event_id and not archived;

  v_result := jsonb_build_object('event', app_private.event_json(v_event));
  insert into app_private.academic_mutations (
    room_id, request_id, action, account_id, payload_hash, response
  ) values (
    p_room_id, p_request_id, 'cancel_event', v_actor.id, v_payload_hash, v_result
  );
  return v_result;
end;
$$;

revoke all on function public.academic_cancel_event(text, uuid, uuid, int, text) from public, anon, authenticated;
grant execute on function public.academic_cancel_event(text, uuid, uuid, int, text) to service_role;

commit;
