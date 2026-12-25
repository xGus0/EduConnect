-- ============================================================================
-- EDUCONNECT ACADEMIC PREREQUISITES UNIFIED BUNDLE
-- Generated at: 2026-10-23T05:22:42.776987+00:00
--
-- Constituent Migrations (Applied in single atomic transaction):
--   1. 20261001220200_academic_content.sql
--   2. 20261001220300_academic_documents.sql
--   3. 20261013122000_add_material_file.sql
--   4. 20261023000000_academic_capabilities_reconcile.sql
--
-- Guarantees:
--   * Zero account or session resets
--   * Preserves developer admin rights without mutating room_members
--   * Strict room-scoped boundaries (non-members denied)
--   * Reconciles academic capabilities to prevent intermediate exposure
-- ============================================================================

begin;

-- >>>>> BEGIN CONSTITUENT: 20261001220200_academic_content.sql (sha256: e3dfede106b61a1ea68bfd0ac62d349c6a3911acf4ab5791f1ad2142d5d62910) >>>>>
-- Migration 20261001220200_academic_content.sql
-- Academic content schema and RPCs backing educonnect-academic Edge Function.
-- Completely preserves existing rooms, subjects, sessions and account models.
-- [prepare_academic_prerequisites] Stripped standalone BEGIN from 20261001220200_academic_content.sql

-- ============================================================================
-- 1. Extend app_private.subjects for academic metadata & versioning
-- ============================================================================
alter table app_private.subjects
  add column if not exists external_code text check (char_length(external_code) <= 80),
  add column if not exists abbreviation text check (char_length(abbreviation) <= 40),
  add column if not exists teacher_name text check (char_length(teacher_name) <= 160),
  add column if not exists description text not null default '' check (char_length(description) <= 8000),
  add column if not exists archived boolean not null default false,
  add column if not exists version int not null default 1 check (version >= 1),
  add column if not exists source_key text,
  add column if not exists updated_at timestamptz not null default now();

create unique index if not exists subjects_room_source_key_idx
  on app_private.subjects(room_id, source_key) where source_key is not null;

-- ============================================================================
-- 2. Create app_private tables
-- ============================================================================

-- 2.1 Calendar events
create table if not exists app_private.calendar_events (
  id uuid primary key default gen_random_uuid(),
  room_id uuid not null references app_private.rooms(id) on delete cascade,
  subject_id uuid references app_private.subjects(id) on delete set null,
  title text not null check (char_length(btrim(title)) between 1 and 160),
  description text not null default '' check (char_length(description) <= 8000),
  kind text not null check (kind in ('aula','atividade','avaliacao','academico','feriado','sabado_letivo','ferias','recesso','reuniao','evento')),
  all_day boolean not null,
  start_date date,
  end_date_exclusive date,
  starts_at timestamptz,
  ends_at timestamptz,
  timezone text not null check (char_length(timezone) <= 100),
  location text not null default '' check (char_length(location) <= 500),
  status text not null default 'draft' check (status in ('draft','published','cancelled')),
  version int not null default 1 check (version >= 1),
  source_key text,
  source_meta jsonb,
  created_by uuid references app_private.accounts(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (
    (all_day = true and start_date is not null and end_date_exclusive is not null and start_date < end_date_exclusive and starts_at is null and ends_at is null)
    or
    (all_day = false and starts_at is not null and ends_at is not null and starts_at < ends_at and start_date is null and end_date_exclusive is null)
  )
);

create unique index if not exists calendar_events_room_source_key_idx
  on app_private.calendar_events(room_id, source_key) where source_key is not null;

create index if not exists calendar_events_room_dates_idx
  on app_private.calendar_events(room_id, start_date, starts_at);

create index if not exists calendar_events_room_subject_idx
  on app_private.calendar_events(room_id, subject_id);

-- 2.2 Weekly schedule slots
create table if not exists app_private.weekly_schedule_slots (
  id uuid primary key default gen_random_uuid(),
  room_id uuid not null references app_private.rooms(id) on delete cascade,
  subject_id uuid not null references app_private.subjects(id) on delete cascade,
  weekday int not null check (weekday between 1 and 7),
  start_time text not null check (start_time ~ '^(?:[01]\d|2[0-3]):[0-5]\d(?::[0-5]\d)?$'),
  end_time text not null check (end_time ~ '^(?:[01]\d|2[0-3]):[0-5]\d(?::[0-5]\d)?$'),
  location text not null default '' check (char_length(location) <= 500),
  valid_from date,
  valid_to date,
  active boolean not null default true,
  version int not null default 1 check (version >= 1),
  source_key text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (start_time < end_time),
  check (valid_from is null or valid_to is null or valid_from <= valid_to)
);

create unique index if not exists weekly_schedule_slots_room_source_key_idx
  on app_private.weekly_schedule_slots(room_id, source_key) where source_key is not null;

create index if not exists weekly_schedule_slots_room_weekday_idx
  on app_private.weekly_schedule_slots(room_id, weekday, start_time);

-- 2.3 Notices
create table if not exists app_private.notices (
  id uuid primary key default gen_random_uuid(),
  room_id uuid not null references app_private.rooms(id) on delete cascade,
  subject_id uuid references app_private.subjects(id) on delete set null,
  title text not null check (char_length(btrim(title)) between 1 and 160),
  body text not null check (char_length(btrim(body)) between 1 and 8000),
  pinned boolean not null default false,
  publish_at timestamptz,
  expires_at timestamptz,
  audience text not null default 'room',
  status text not null default 'published' check (status in ('draft','published','archived')),
  created_by uuid references app_private.accounts(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  version int not null default 1 check (version >= 1),
  archived boolean not null default false,
  check (publish_at is null or expires_at is null or expires_at > publish_at)
);

create index if not exists notices_room_pinned_idx
  on app_private.notices(room_id, pinned desc, created_at desc);

create index if not exists notices_room_subject_idx
  on app_private.notices(room_id, subject_id);

-- 2.4 Materials
create table if not exists app_private.materials (
  id uuid primary key default gen_random_uuid(),
  room_id uuid not null references app_private.rooms(id) on delete cascade,
  subject_id uuid not null references app_private.subjects(id) on delete cascade,
  title text not null check (char_length(btrim(title)) between 1 and 160),
  kind text not null check (kind in ('text','link','image')),
  description text not null default '' check (char_length(description) <= 8000),
  content_text text check (char_length(content_text) <= 16000),
  url text check (char_length(url) <= 2048),
  attachment_id uuid,
  status text not null default 'published' check (status in ('draft','published','archived')),
  version int not null default 1 check (version >= 1),
  archived boolean not null default false,
  created_by uuid references app_private.accounts(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (
    (kind = 'text' and content_text is not null and char_length(btrim(content_text)) > 0 and url is null)
    or
    (kind in ('link','image') and url is not null and char_length(btrim(url)) > 0 and content_text is null)
  )
);

create index if not exists materials_room_created_idx
  on app_private.materials(room_id, created_at desc);

create index if not exists materials_room_subject_idx
  on app_private.materials(room_id, subject_id);

-- 2.5 Room role grants (leader, vice, committee)
create table if not exists app_private.room_role_grants (
  id uuid primary key default gen_random_uuid(),
  room_id uuid not null references app_private.rooms(id) on delete cascade,
  account_id uuid not null references app_private.accounts(id) on delete cascade,
  role text not null check (role in ('leader','vice_leader','committee_member','vice','committee')),
  granted_by uuid references app_private.accounts(id),
  granted_at timestamptz not null default now(),
  unique (room_id, account_id, role)
);

-- 2.6 Subject teachers (teacher-to-subject assignment)
create table if not exists app_private.subject_teachers (
  id uuid primary key default gen_random_uuid(),
  subject_id uuid not null references app_private.subjects(id) on delete cascade,
  teacher_id uuid not null references app_private.accounts(id) on delete cascade,
  assigned_by uuid references app_private.accounts(id),
  assigned_at timestamptz not null default now(),
  unique (subject_id, teacher_id)
);

-- 2.7 Room educators (educator provisioning per room)
create table if not exists app_private.room_educators (
  id uuid primary key default gen_random_uuid(),
  room_id uuid not null references app_private.rooms(id) on delete cascade,
  account_id uuid not null references app_private.accounts(id) on delete cascade,
  assigned_by uuid references app_private.accounts(id),
  assigned_at timestamptz not null default now(),
  unique (room_id, account_id)
);

-- 2.8 Idempotency tracking table for academic mutations
create table if not exists app_private.academic_mutations (
  id uuid primary key default gen_random_uuid(),
  room_id uuid not null references app_private.rooms(id) on delete cascade,
  request_id text not null check (char_length(request_id) between 8 and 128),
  action text not null,
  account_id uuid not null references app_private.accounts(id) on delete cascade,
  payload_hash bytea not null check (octet_length(payload_hash) = 32),
  response jsonb not null,
  created_at timestamptz not null default now(),
  unique (room_id, request_id)
);

-- Enable RLS and revoke access from public roles
alter table app_private.calendar_events enable row level security;
alter table app_private.weekly_schedule_slots enable row level security;
alter table app_private.notices enable row level security;
alter table app_private.materials enable row level security;
alter table app_private.room_role_grants enable row level security;
alter table app_private.subject_teachers enable row level security;
alter table app_private.room_educators enable row level security;
alter table app_private.academic_mutations enable row level security;

revoke all on app_private.calendar_events,
               app_private.weekly_schedule_slots,
               app_private.notices,
               app_private.materials,
               app_private.room_role_grants,
               app_private.subject_teachers,
               app_private.room_educators,
               app_private.academic_mutations
  from public, anon, authenticated, service_role;

-- ============================================================================
-- 3. Serialization Helpers in app_private
-- ============================================================================

create or replace function app_private.format_instant(p_ts timestamptz)
returns text language sql immutable as $$
  select case
    when p_ts is null then null
    when date_part('microsecond', p_ts) = 0 then to_char(p_ts at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"')
    else to_char(p_ts at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.US"Z"')
  end;
$$;

create or replace function app_private.event_json(e app_private.calendar_events)
returns jsonb language sql stable as $$
  select jsonb_build_object(
    'id', e.id,
    'room_id', e.room_id,
    'subject_id', e.subject_id,
    'title', e.title,
    'description', e.description,
    'kind', e.kind,
    'all_day', e.all_day,
    'start_date', e.start_date,
    'end_date_exclusive', e.end_date_exclusive,
    'starts_at', app_private.format_instant(e.starts_at),
    'ends_at', app_private.format_instant(e.ends_at),
    'timezone', e.timezone,
    'location', e.location,
    'status', e.status,
    'version', e.version,
    'source_key', e.source_key,
    'source_meta', e.source_meta
  );
$$;

create or replace function app_private.slot_json(s app_private.weekly_schedule_slots)
returns jsonb language sql stable as $$
  select jsonb_build_object(
    'id', s.id,
    'room_id', s.room_id,
    'subject_id', s.subject_id,
    'weekday', s.weekday,
    'start_time', s.start_time,
    'end_time', s.end_time,
    'location', s.location,
    'valid_from', s.valid_from,
    'valid_to', s.valid_to,
    'active', s.active,
    'version', s.version
  );
$$;

create or replace function app_private.notice_json(n app_private.notices)
returns jsonb language sql stable as $$
  select jsonb_build_object(
    'id', n.id,
    'room_id', n.room_id,
    'subject_id', n.subject_id,
    'title', n.title,
    'body', n.body,
    'pinned', n.pinned,
    'status', n.status,
    'publish_at', app_private.format_instant(n.publish_at),
    'expires_at', app_private.format_instant(n.expires_at),
    'version', n.version
  );
$$;

create or replace function app_private.material_json(m app_private.materials)
returns jsonb language sql stable as $$
  select jsonb_build_object(
    'id', m.id,
    'room_id', m.room_id,
    'subject_id', m.subject_id,
    'title', m.title,
    'description', m.description,
    'kind', m.kind,
    'text', m.content_text,
    'url', m.url,
    'status', m.status,
    'version', m.version
  );
$$;

create or replace function app_private.subject_json(s app_private.subjects)
returns jsonb language sql stable as $$
  select jsonb_build_object(
    'id', s.id,
    'room_id', s.room_id,
    'name', s.name,
    'external_code', s.external_code,
    'abbreviation', s.abbreviation,
    'teacher_name', s.teacher_name,
    'description', s.description,
    'archived', s.archived,
    'version', s.version
  );
$$;

revoke all on function app_private.format_instant(timestamptz),
                       app_private.event_json(app_private.calendar_events),
                       app_private.slot_json(app_private.weekly_schedule_slots),
                       app_private.notice_json(app_private.notices),
                       app_private.material_json(app_private.materials),
                       app_private.subject_json(app_private.subjects)
  from public, anon, authenticated, service_role;

-- ============================================================================
-- 4. Public RPC: room_capabilities
-- ============================================================================
create or replace function public.room_capabilities(
  p_session_token text,
  p_room_id uuid,
  p_subject_id uuid default null
) returns jsonb language plpgsql security definer
set search_path = pg_catalog, extensions, pg_temp as $$
declare
  v_actor app_private.accounts;
  v_room_role text;
  v_can_read boolean := false;
  v_can_admin boolean := false;
  v_can_publish_events boolean := false;
  v_can_publish_notices boolean := false;
  v_can_upload_documents boolean := false;
  v_allowed_subject_ids jsonb := '[]'::jsonb;
begin
  if p_session_token is null or p_room_id is null then return null; end if;
  v_actor := app_private.session_account(p_session_token);
  if v_actor.id is null then return null; end if;
  if not exists (select 1 from app_private.rooms where id = p_room_id) then return null; end if;

  -- 1. Classroom admin: must have role 'admin' in room_members for this room.
  -- Global admin/developer does NOT bypass this room-scoped administrative boundary.
  if exists (
    select 1 from app_private.room_members
    where room_id = p_room_id and account_id = v_actor.id and role = 'admin'
  ) then
    v_room_role := 'admin';
    v_can_read := true;
    v_can_admin := true;
    v_can_publish_events := true;
    v_can_publish_notices := true;
    v_can_upload_documents := true;
    select coalesce(jsonb_agg(distinct id::text order by id::text), '[]'::jsonb)
      into v_allowed_subject_ids
      from app_private.subjects where room_id = p_room_id and not archived;

  -- 2. Leader: in room_role_grants where role='leader' OR in room_members where role='leader'
  elsif exists (
    select 1 from app_private.room_role_grants
    where room_id = p_room_id and account_id = v_actor.id and role = 'leader'
  ) or exists (
    select 1 from app_private.room_members
    where room_id = p_room_id and account_id = v_actor.id and role = 'leader'
  ) then
    v_room_role := 'leader';
    v_can_read := true;
    v_can_publish_events := true;

  -- 3. Vice: in room_role_grants where role in ('vice', 'vice_leader')
  elsif exists (
    select 1 from app_private.room_role_grants
    where room_id = p_room_id and account_id = v_actor.id and role in ('vice', 'vice_leader')
  ) then
    v_room_role := 'vice';
    v_can_read := true;
    v_can_publish_events := true;

  -- 4. Committee: in room_role_grants where role in ('committee', 'committee_member')
  elsif exists (
    select 1 from app_private.room_role_grants
    where room_id = p_room_id and account_id = v_actor.id and role in ('committee', 'committee_member')
  ) then
    v_room_role := 'committee';
    v_can_read := true;
    v_can_publish_events := true;

  -- 5. Teacher: teaches subjects in this room or is educator in this room
  elsif exists (
    select 1 from app_private.subject_teachers st
    join app_private.subjects s on s.id = st.subject_id
    where s.room_id = p_room_id and st.teacher_id = v_actor.id and not s.archived
  ) or exists (
    select 1 from app_private.room_educators
    where room_id = p_room_id and account_id = v_actor.id
  ) then
    v_room_role := 'teacher';
    v_can_read := true;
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

  -- 6. Student: in room_members where role='student'
  elsif exists (
    select 1 from app_private.room_members
    where room_id = p_room_id and account_id = v_actor.id and role = 'student'
  ) then
    v_room_role := 'student';
    v_can_read := true;

  else
    return null;
  end if;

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

-- ============================================================================
-- 5. Calendar Events RPCs
-- ============================================================================

create or replace function public.academic_list_events(
  p_session_token text,
  p_room_id uuid,
  p_subject_id uuid default null,
  p_start_date date default null,
  p_end_date date default null,
  p_limit int default 50,
  p_cursor text default null,
  p_include_cancelled boolean default false
) returns jsonb language plpgsql security definer
set search_path = pg_catalog, extensions, pg_temp as $$
declare
  v_caps jsonb;
  v_limit int := coalesce(p_limit, 50);
  v_offset int := 0;
  v_total_count int;
  v_rows jsonb;
  v_next_cursor text := null;
begin
  v_caps := public.room_capabilities(p_session_token, p_room_id, p_subject_id);
  if v_caps is null or (v_caps->>'can_read')::boolean is not true then return null; end if;
  if p_start_date is null or p_end_date is null or p_end_date <= p_start_date then
    return jsonb_build_object('error_code', 'invalid_arguments');
  end if;
  if v_limit < 1 or v_limit > 50 then v_limit := 50; end if;
  if p_cursor is not null and p_cursor ~ '^offset:[0-9]+$' then
    v_offset := substring(p_cursor from 8)::int;
  end if;

  select count(*) into v_total_count
    from app_private.calendar_events e
    where e.room_id = p_room_id
      and (p_subject_id is null or e.subject_id = p_subject_id)
      and (coalesce(p_include_cancelled, false) or e.status <> 'cancelled')
      and (
        (e.all_day = true and e.start_date < p_end_date and e.end_date_exclusive > p_start_date)
        or
        (e.all_day = false and e.starts_at < (p_end_date::text || 'T00:00:00Z')::timestamptz and e.ends_at > (p_start_date::text || 'T00:00:00Z')::timestamptz)
      );

  select coalesce(jsonb_agg(app_private.event_json(q)), '[]'::jsonb)
    into v_rows
    from (
      select e.*
      from app_private.calendar_events e
      where e.room_id = p_room_id
        and (p_subject_id is null or e.subject_id = p_subject_id)
        and (coalesce(p_include_cancelled, false) or e.status <> 'cancelled')
        and (
          (e.all_day = true and e.start_date < p_end_date and e.end_date_exclusive > p_start_date)
          or
          (e.all_day = false and e.starts_at < (p_end_date::text || 'T00:00:00Z')::timestamptz and e.ends_at > (p_start_date::text || 'T00:00:00Z')::timestamptz)
        )
      order by coalesce(e.starts_at, (e.start_date::text || 'T00:00:00Z')::timestamptz) asc, e.id asc
      limit v_limit offset v_offset
    ) q;

  if v_offset + v_limit < v_total_count then
    v_next_cursor := 'offset:' || (v_offset + v_limit)::text;
  end if;

  return jsonb_build_object(
    'events', v_rows,
    'next_cursor', v_next_cursor,
    'total_count', v_total_count,
    'capabilities', v_caps
  );
end;
$$;

create or replace function public.academic_get_event(
  p_session_token text,
  p_room_id uuid,
  p_event_id uuid
) returns jsonb language plpgsql security definer
set search_path = pg_catalog, extensions, pg_temp as $$
declare
  v_caps jsonb;
  v_event app_private.calendar_events;
begin
  v_caps := public.room_capabilities(p_session_token, p_room_id, null);
  if v_caps is null or (v_caps->>'can_read')::boolean is not true then return null; end if;

  select * into v_event
    from app_private.calendar_events
    where id = p_event_id and room_id = p_room_id;
  if v_event.id is null then
    return jsonb_build_object('error_code', 'not_found');
  end if;

  return jsonb_build_object('event', app_private.event_json(v_event));
end;
$$;

create or replace function public.academic_upsert_event(
  p_session_token text,
  p_room_id uuid,
  p_event jsonb,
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
  v_id uuid;
  v_subject_id uuid;
  v_result jsonb;
begin
  if p_session_token is null or p_room_id is null or p_event is null or p_request_id is null then
    return jsonb_build_object('error_code', 'invalid_arguments');
  end if;
  v_actor := app_private.session_account(p_session_token);
  if v_actor.id is null then return null; end if;

  -- Idempotency check
  v_payload_hash := extensions.digest(p_event::text || ':' || coalesce(p_expected_version::text, 'null'), 'sha256');
  select * into v_mutation
    from app_private.academic_mutations
    where room_id = p_room_id and request_id = p_request_id for update;
  if v_mutation.id is not null then
    if v_mutation.payload_hash = v_payload_hash and v_mutation.action = 'upsert_event' then
      return v_mutation.response;
    else
      return jsonb_build_object('error_code', 'idempotency_conflict');
    end if;
  end if;

  v_id := (p_event->>'id')::uuid;
  v_subject_id := (p_event->>'subject_id')::uuid;

  v_caps := public.room_capabilities(p_session_token, p_room_id, v_subject_id);
  if v_caps is null or (v_caps->>'can_publish_events')::boolean is not true then
    return jsonb_build_object('error_code', 'denied');
  end if;
  if (v_caps->>'room_role') = 'teacher' then
    if v_subject_id is null or not exists (
      select 1 from jsonb_array_elements_text(v_caps->'allowed_subject_ids') as s
      where s = v_subject_id::text
    ) then
      return jsonb_build_object('error_code', 'denied');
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
    if (v_caps->>'room_role') = 'teacher' then
      if v_event.subject_id is not null and not exists (
        select 1 from jsonb_array_elements_text(v_caps->'allowed_subject_ids') as s
        where s = v_event.subject_id::text
      ) then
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

  v_payload_hash := extensions.digest(p_event_id::text || ':' || p_expected_version::text, 'sha256');
  select * into v_mutation
    from app_private.academic_mutations
    where room_id = p_room_id and request_id = p_request_id for update;
  if v_mutation.id is not null then
    if v_mutation.payload_hash = v_payload_hash and v_mutation.action = 'cancel_event' then
      return v_mutation.response;
    else
      return jsonb_build_object('error_code', 'idempotency_conflict');
    end if;
  end if;

  select * into v_event
    from app_private.calendar_events
    where id = p_event_id and room_id = p_room_id for update;
  if v_event.id is null then
    return jsonb_build_object('error_code', 'not_found');
  end if;
  if v_event.version <> p_expected_version then
    return jsonb_build_object('error_code', 'version_conflict');
  end if;

  v_caps := public.room_capabilities(p_session_token, p_room_id, v_event.subject_id);
  if v_caps is null or (v_caps->>'can_publish_events')::boolean is not true then
    return jsonb_build_object('error_code', 'denied');
  end if;
  if (v_caps->>'room_role') = 'teacher' then
    if v_event.subject_id is null or not exists (
      select 1 from jsonb_array_elements_text(v_caps->'allowed_subject_ids') as s
      where s = v_event.subject_id::text
    ) then
      return jsonb_build_object('error_code', 'denied');
    end if;
  end if;

  update app_private.calendar_events set
    status = 'cancelled',
    version = version + 1,
    updated_at = now()
  where id = p_event_id returning * into v_event;

  v_result := jsonb_build_object('event', app_private.event_json(v_event));
  insert into app_private.academic_mutations (
    room_id, request_id, action, account_id, payload_hash, response
  ) values (
    p_room_id, p_request_id, 'cancel_event', v_actor.id, v_payload_hash, v_result
  );
  return v_result;
end;
$$;

-- ============================================================================
-- 6. Weekly Schedule Slots RPCs
-- ============================================================================

create or replace function public.academic_list_schedule(
  p_session_token text,
  p_room_id uuid,
  p_subject_id uuid default null
) returns jsonb language plpgsql security definer
set search_path = pg_catalog, extensions, pg_temp as $$
declare
  v_caps jsonb;
  v_slots jsonb;
begin
  v_caps := public.room_capabilities(p_session_token, p_room_id, p_subject_id);
  if v_caps is null or (v_caps->>'can_read')::boolean is not true then return null; end if;

  select coalesce(jsonb_agg(app_private.slot_json(s) order by s.weekday asc, s.start_time asc, s.id asc), '[]'::jsonb)
    into v_slots
    from app_private.weekly_schedule_slots s
    where s.room_id = p_room_id
      and (p_subject_id is null or s.subject_id = p_subject_id);

  return jsonb_build_object(
    'slots', v_slots,
    'template_only', true,
    'capabilities', v_caps
  );
end;
$$;

create or replace function public.academic_upsert_schedule(
  p_session_token text,
  p_room_id uuid,
  p_slot jsonb,
  p_expected_version int,
  p_request_id text
) returns jsonb language plpgsql security definer
set search_path = pg_catalog, extensions, pg_temp as $$
declare
  v_actor app_private.accounts;
  v_caps jsonb;
  v_mutation app_private.academic_mutations;
  v_payload_hash bytea;
  v_slot app_private.weekly_schedule_slots;
  v_id uuid;
  v_subject_id uuid;
  v_result jsonb;
begin
  if p_session_token is null or p_room_id is null or p_slot is null or p_request_id is null then
    return jsonb_build_object('error_code', 'invalid_arguments');
  end if;
  v_actor := app_private.session_account(p_session_token);
  if v_actor.id is null then return null; end if;

  v_caps := public.room_capabilities(p_session_token, p_room_id, null);
  if v_caps is null or (v_caps->>'can_admin')::boolean is not true or (v_caps->>'room_role') <> 'admin' then
    return jsonb_build_object('error_code', 'denied');
  end if;

  v_payload_hash := extensions.digest(p_slot::text || ':' || coalesce(p_expected_version::text, 'null'), 'sha256');
  select * into v_mutation
    from app_private.academic_mutations
    where room_id = p_room_id and request_id = p_request_id for update;
  if v_mutation.id is not null then
    if v_mutation.payload_hash = v_payload_hash and v_mutation.action = 'upsert_schedule' then
      return v_mutation.response;
    else
      return jsonb_build_object('error_code', 'idempotency_conflict');
    end if;
  end if;

  v_id := (p_slot->>'id')::uuid;
  v_subject_id := (p_slot->>'subject_id')::uuid;
  if v_subject_id is null or not exists (select 1 from app_private.subjects where id = v_subject_id and room_id = p_room_id) then
    return jsonb_build_object('error_code', 'invalid_arguments');
  end if;

  if p_expected_version is null then
    if v_id is not null and exists (select 1 from app_private.weekly_schedule_slots where id = v_id) then
      return jsonb_build_object('error_code', 'version_conflict');
    end if;
    v_id := coalesce(v_id, gen_random_uuid());

    insert into app_private.weekly_schedule_slots (
      id, room_id, subject_id, weekday, start_time, end_time,
      location, valid_from, valid_to, active, version, created_at, updated_at
    ) values (
      v_id, p_room_id, v_subject_id,
      (p_slot->>'weekday')::int,
      p_slot->>'start_time',
      p_slot->>'end_time',
      coalesce(p_slot->>'location', ''),
      (p_slot->>'valid_from')::date,
      (p_slot->>'valid_to')::date,
      (p_slot->>'active')::boolean,
      1, now(), now()
    ) returning * into v_slot;
  else
    if v_id is null then return jsonb_build_object('error_code', 'invalid_arguments'); end if;
    select * into v_slot
      from app_private.weekly_schedule_slots
      where id = v_id and room_id = p_room_id for update;
    if v_slot.id is null then
      return jsonb_build_object('error_code', 'not_found');
    end if;
    if v_slot.version <> p_expected_version then
      return jsonb_build_object('error_code', 'version_conflict');
    end if;

    update app_private.weekly_schedule_slots set
      subject_id = v_subject_id,
      weekday = (p_slot->>'weekday')::int,
      start_time = p_slot->>'start_time',
      end_time = p_slot->>'end_time',
      location = coalesce(p_slot->>'location', ''),
      valid_from = (p_slot->>'valid_from')::date,
      valid_to = (p_slot->>'valid_to')::date,
      active = (p_slot->>'active')::boolean,
      version = version + 1,
      updated_at = now()
    where id = v_id returning * into v_slot;
  end if;

  v_result := jsonb_build_object('slot', app_private.slot_json(v_slot));
  insert into app_private.academic_mutations (
    room_id, request_id, action, account_id, payload_hash, response
  ) values (
    p_room_id, p_request_id, 'upsert_schedule', v_actor.id, v_payload_hash, v_result
  );
  return v_result;
end;
$$;

-- Alias for backwards compatibility / exact matching
create or replace function public.academic_upsert_schedule_slot(
  p_session_token text,
  p_room_id uuid,
  p_slot jsonb,
  p_expected_version int,
  p_request_id text
) returns jsonb language plpgsql security definer
set search_path = pg_catalog, extensions, pg_temp as $$
begin
  return public.academic_upsert_schedule(p_session_token, p_room_id, p_slot, p_expected_version, p_request_id);
end;
$$;

-- ============================================================================
-- 7. Subjects RPC
-- ============================================================================

create or replace function public.academic_upsert_subject(
  p_session_token text,
  p_room_id uuid,
  p_subject jsonb,
  p_expected_version int,
  p_request_id text
) returns jsonb language plpgsql security definer
set search_path = pg_catalog, extensions, pg_temp as $$
declare
  v_actor app_private.accounts;
  v_caps jsonb;
  v_mutation app_private.academic_mutations;
  v_payload_hash bytea;
  v_subject app_private.subjects;
  v_id uuid;
  v_result jsonb;
begin
  if p_session_token is null or p_room_id is null or p_subject is null or p_request_id is null then
    return jsonb_build_object('error_code', 'invalid_arguments');
  end if;
  v_actor := app_private.session_account(p_session_token);
  if v_actor.id is null then return null; end if;

  v_caps := public.room_capabilities(p_session_token, p_room_id, null);
  if v_caps is null or (v_caps->>'can_admin')::boolean is not true or (v_caps->>'room_role') <> 'admin' then
    return jsonb_build_object('error_code', 'denied');
  end if;

  v_payload_hash := extensions.digest(p_subject::text || ':' || coalesce(p_expected_version::text, 'null'), 'sha256');
  select * into v_mutation
    from app_private.academic_mutations
    where room_id = p_room_id and request_id = p_request_id for update;
  if v_mutation.id is not null then
    if v_mutation.payload_hash = v_payload_hash and v_mutation.action = 'upsert_subject' then
      return v_mutation.response;
    else
      return jsonb_build_object('error_code', 'idempotency_conflict');
    end if;
  end if;

  v_id := (p_subject->>'id')::uuid;

  if p_expected_version is null then
    if v_id is not null and exists (select 1 from app_private.subjects where id = v_id) then
      return jsonb_build_object('error_code', 'version_conflict');
    end if;
    v_id := coalesce(v_id, gen_random_uuid());

    insert into app_private.subjects (
      id, room_id, name, external_code, abbreviation, teacher_name,
      description, archived, version, created_at, updated_at
    ) values (
      v_id, p_room_id, btrim(p_subject->>'name'),
      p_subject->>'external_code',
      p_subject->>'abbreviation',
      p_subject->>'teacher_name',
      coalesce(p_subject->>'description', ''),
      coalesce((p_subject->>'archived')::boolean, false),
      1, now(), now()
    ) returning * into v_subject;
  else
    if v_id is null then return jsonb_build_object('error_code', 'invalid_arguments'); end if;
    select * into v_subject
      from app_private.subjects
      where id = v_id and room_id = p_room_id for update;
    if v_subject.id is null then
      return jsonb_build_object('error_code', 'not_found');
    end if;
    if v_subject.version <> p_expected_version then
      return jsonb_build_object('error_code', 'version_conflict');
    end if;

    update app_private.subjects set
      name = coalesce(btrim(p_subject->>'name'), name),
      external_code = case when p_subject ? 'external_code' then p_subject->>'external_code' else external_code end,
      abbreviation = case when p_subject ? 'abbreviation' then p_subject->>'abbreviation' else abbreviation end,
      teacher_name = case when p_subject ? 'teacher_name' then p_subject->>'teacher_name' else teacher_name end,
      description = case when p_subject ? 'description' then coalesce(p_subject->>'description', '') else description end,
      archived = case when p_subject ? 'archived' then (p_subject->>'archived')::boolean else archived end,
      version = version + 1,
      updated_at = now()
    where id = v_id returning * into v_subject;
  end if;

  v_result := jsonb_build_object('subject', app_private.subject_json(v_subject));
  insert into app_private.academic_mutations (
    room_id, request_id, action, account_id, payload_hash, response
  ) values (
    p_room_id, p_request_id, 'upsert_subject', v_actor.id, v_payload_hash, v_result
  );
  return v_result;
end;
$$;

-- ============================================================================
-- 8. Notices RPCs
-- ============================================================================

create or replace function public.academic_list_notices(
  p_session_token text,
  p_room_id uuid,
  p_subject_id uuid default null,
  p_limit int default 50,
  p_cursor text default null,
  p_include_archived boolean default false
) returns jsonb language plpgsql security definer
set search_path = pg_catalog, extensions, pg_temp as $$
declare
  v_caps jsonb;
  v_limit int := coalesce(p_limit, 50);
  v_offset int := 0;
  v_total_count int;
  v_rows jsonb;
  v_next_cursor text := null;
begin
  v_caps := public.room_capabilities(p_session_token, p_room_id, p_subject_id);
  if v_caps is null or (v_caps->>'can_read')::boolean is not true then return null; end if;
  if v_limit < 1 or v_limit > 50 then v_limit := 50; end if;
  if p_cursor is not null and p_cursor ~ '^offset:[0-9]+$' then
    v_offset := substring(p_cursor from 8)::int;
  end if;

  select count(*) into v_total_count
    from app_private.notices n
    where n.room_id = p_room_id
      and (p_subject_id is null or n.subject_id = p_subject_id)
      and (coalesce(p_include_archived, false) or (n.status <> 'archived' and not n.archived));

  select coalesce(jsonb_agg(app_private.notice_json(q)), '[]'::jsonb)
    into v_rows
    from (
      select n.*
      from app_private.notices n
      where n.room_id = p_room_id
        and (p_subject_id is null or n.subject_id = p_subject_id)
        and (coalesce(p_include_archived, false) or (n.status <> 'archived' and not n.archived))
      order by n.pinned desc, n.created_at desc, n.id desc
      limit v_limit offset v_offset
    ) q;

  if v_offset + v_limit < v_total_count then
    v_next_cursor := 'offset:' || (v_offset + v_limit)::text;
  end if;

  return jsonb_build_object(
    'notices', v_rows,
    'next_cursor', v_next_cursor,
    'total_count', v_total_count,
    'capabilities', v_caps
  );
end;
$$;

create or replace function public.academic_get_notice(
  p_session_token text,
  p_room_id uuid,
  p_notice_id uuid
) returns jsonb language plpgsql security definer
set search_path = pg_catalog, extensions, pg_temp as $$
declare
  v_caps jsonb;
  v_notice app_private.notices;
begin
  v_caps := public.room_capabilities(p_session_token, p_room_id, null);
  if v_caps is null or (v_caps->>'can_read')::boolean is not true then return null; end if;

  select * into v_notice
    from app_private.notices
    where id = p_notice_id and room_id = p_room_id;
  if v_notice.id is null then
    return jsonb_build_object('error_code', 'not_found');
  end if;

  return jsonb_build_object('notice', app_private.notice_json(v_notice));
end;
$$;

create or replace function public.academic_upsert_notice(
  p_session_token text,
  p_room_id uuid,
  p_notice jsonb,
  p_expected_version int,
  p_request_id text
) returns jsonb language plpgsql security definer
set search_path = pg_catalog, extensions, pg_temp as $$
declare
  v_actor app_private.accounts;
  v_caps jsonb;
  v_mutation app_private.academic_mutations;
  v_payload_hash bytea;
  v_notice app_private.notices;
  v_id uuid;
  v_subject_id uuid;
  v_result jsonb;
begin
  if p_session_token is null or p_room_id is null or p_notice is null or p_request_id is null then
    return jsonb_build_object('error_code', 'invalid_arguments');
  end if;
  v_actor := app_private.session_account(p_session_token);
  if v_actor.id is null then return null; end if;

  v_payload_hash := extensions.digest(p_notice::text || ':' || coalesce(p_expected_version::text, 'null'), 'sha256');
  select * into v_mutation
    from app_private.academic_mutations
    where room_id = p_room_id and request_id = p_request_id for update;
  if v_mutation.id is not null then
    if v_mutation.payload_hash = v_payload_hash and v_mutation.action = 'upsert_notice' then
      return v_mutation.response;
    else
      return jsonb_build_object('error_code', 'idempotency_conflict');
    end if;
  end if;

  v_id := (p_notice->>'id')::uuid;
  v_subject_id := (p_notice->>'subject_id')::uuid;

  v_caps := public.room_capabilities(p_session_token, p_room_id, v_subject_id);
  if v_caps is null or (v_caps->>'can_publish_notices')::boolean is not true then
    return jsonb_build_object('error_code', 'denied');
  end if;
  if (v_caps->>'room_role') = 'teacher' then
    if v_subject_id is null or not exists (
      select 1 from jsonb_array_elements_text(v_caps->'allowed_subject_ids') as s
      where s = v_subject_id::text
    ) then
      return jsonb_build_object('error_code', 'denied');
    end if;
  end if;

  if p_expected_version is null then
    if v_id is not null and exists (select 1 from app_private.notices where id = v_id) then
      return jsonb_build_object('error_code', 'version_conflict');
    end if;
    v_id := coalesce(v_id, gen_random_uuid());

    insert into app_private.notices (
      id, room_id, subject_id, title, body, pinned, status,
      publish_at, expires_at, created_by, created_at, updated_at,
      version, archived
    ) values (
      v_id, p_room_id, v_subject_id,
      btrim(p_notice->>'title'),
      btrim(p_notice->>'body'),
      (p_notice->>'pinned')::boolean,
      p_notice->>'status',
      (p_notice->>'publish_at')::timestamptz,
      (p_notice->>'expires_at')::timestamptz,
      v_actor.id, now(), now(), 1,
      (p_notice->>'status' = 'archived')
    ) returning * into v_notice;
  else
    if v_id is null then return jsonb_build_object('error_code', 'invalid_arguments'); end if;
    select * into v_notice
      from app_private.notices
      where id = v_id and room_id = p_room_id for update;
    if v_notice.id is null then
      return jsonb_build_object('error_code', 'not_found');
    end if;
    if v_notice.version <> p_expected_version then
      return jsonb_build_object('error_code', 'version_conflict');
    end if;
    if (v_caps->>'room_role') = 'teacher' then
      if v_notice.subject_id is not null and not exists (
        select 1 from jsonb_array_elements_text(v_caps->'allowed_subject_ids') as s
        where s = v_notice.subject_id::text
      ) then
        return jsonb_build_object('error_code', 'denied');
      end if;
    end if;

    update app_private.notices set
      subject_id = v_subject_id,
      title = btrim(p_notice->>'title'),
      body = btrim(p_notice->>'body'),
      pinned = (p_notice->>'pinned')::boolean,
      status = p_notice->>'status',
      publish_at = (p_notice->>'publish_at')::timestamptz,
      expires_at = (p_notice->>'expires_at')::timestamptz,
      archived = (p_notice->>'status' = 'archived'),
      version = version + 1,
      updated_at = now()
    where id = v_id returning * into v_notice;
  end if;

  v_result := jsonb_build_object('notice', app_private.notice_json(v_notice));
  insert into app_private.academic_mutations (
    room_id, request_id, action, account_id, payload_hash, response
  ) values (
    p_room_id, p_request_id, 'upsert_notice', v_actor.id, v_payload_hash, v_result
  );
  return v_result;
end;
$$;

create or replace function public.academic_archive_notice(
  p_session_token text,
  p_room_id uuid,
  p_notice_id uuid,
  p_expected_version int,
  p_request_id text
) returns jsonb language plpgsql security definer
set search_path = pg_catalog, extensions, pg_temp as $$
declare
  v_actor app_private.accounts;
  v_caps jsonb;
  v_mutation app_private.academic_mutations;
  v_payload_hash bytea;
  v_notice app_private.notices;
  v_result jsonb;
begin
  if p_session_token is null or p_room_id is null or p_notice_id is null or p_request_id is null or p_expected_version is null then
    return jsonb_build_object('error_code', 'invalid_arguments');
  end if;
  v_actor := app_private.session_account(p_session_token);
  if v_actor.id is null then return null; end if;

  v_payload_hash := extensions.digest(p_notice_id::text || ':' || p_expected_version::text, 'sha256');
  select * into v_mutation
    from app_private.academic_mutations
    where room_id = p_room_id and request_id = p_request_id for update;
  if v_mutation.id is not null then
    if v_mutation.payload_hash = v_payload_hash and v_mutation.action = 'archive_notice' then
      return v_mutation.response;
    else
      return jsonb_build_object('error_code', 'idempotency_conflict');
    end if;
  end if;

  select * into v_notice
    from app_private.notices
    where id = p_notice_id and room_id = p_room_id for update;
  if v_notice.id is null then
    return jsonb_build_object('error_code', 'not_found');
  end if;
  if v_notice.version <> p_expected_version then
    return jsonb_build_object('error_code', 'version_conflict');
  end if;

  v_caps := public.room_capabilities(p_session_token, p_room_id, v_notice.subject_id);
  if v_caps is null or (v_caps->>'can_publish_notices')::boolean is not true then
    return jsonb_build_object('error_code', 'denied');
  end if;
  if (v_caps->>'room_role') = 'teacher' then
    if v_notice.subject_id is null or not exists (
      select 1 from jsonb_array_elements_text(v_caps->'allowed_subject_ids') as s
      where s = v_notice.subject_id::text
    ) then
      return jsonb_build_object('error_code', 'denied');
    end if;
  end if;

  update app_private.notices set
    status = 'archived',
    archived = true,
    version = version + 1,
    updated_at = now()
  where id = p_notice_id returning * into v_notice;

  v_result := jsonb_build_object('notice', app_private.notice_json(v_notice));
  insert into app_private.academic_mutations (
    room_id, request_id, action, account_id, payload_hash, response
  ) values (
    p_room_id, p_request_id, 'archive_notice', v_actor.id, v_payload_hash, v_result
  );
  return v_result;
end;
$$;

-- ============================================================================
-- 9. Materials RPCs
-- ============================================================================

create or replace function public.academic_list_materials(
  p_session_token text,
  p_room_id uuid,
  p_subject_id uuid default null,
  p_query text default '',
  p_limit int default 50,
  p_cursor text default null,
  p_include_archived boolean default false
) returns jsonb language plpgsql security definer
set search_path = pg_catalog, extensions, pg_temp as $$
declare
  v_caps jsonb;
  v_limit int := coalesce(p_limit, 50);
  v_offset int := 0;
  v_total_count int;
  v_rows jsonb;
  v_next_cursor text := null;
  v_q text := btrim(coalesce(p_query, ''));
begin
  v_caps := public.room_capabilities(p_session_token, p_room_id, p_subject_id);
  if v_caps is null or (v_caps->>'can_read')::boolean is not true then return null; end if;
  if v_limit < 1 or v_limit > 50 then v_limit := 50; end if;
  if p_cursor is not null and p_cursor ~ '^offset:[0-9]+$' then
    v_offset := substring(p_cursor from 8)::int;
  end if;

  select count(*) into v_total_count
    from app_private.materials m
    where m.room_id = p_room_id
      and (p_subject_id is null or m.subject_id = p_subject_id)
      and (coalesce(p_include_archived, false) or (m.status <> 'archived' and not m.archived))
      and (v_q = '' or m.title ilike '%' || v_q || '%' or m.description ilike '%' || v_q || '%' or coalesce(m.content_text, '') ilike '%' || v_q || '%');

  select coalesce(jsonb_agg(app_private.material_json(q)), '[]'::jsonb)
    into v_rows
    from (
      select m.*
      from app_private.materials m
      where m.room_id = p_room_id
        and (p_subject_id is null or m.subject_id = p_subject_id)
        and (coalesce(p_include_archived, false) or (m.status <> 'archived' and not m.archived))
        and (v_q = '' or m.title ilike '%' || v_q || '%' or m.description ilike '%' || v_q || '%' or coalesce(m.content_text, '') ilike '%' || v_q || '%')
      order by m.created_at desc, m.id desc
      limit v_limit offset v_offset
    ) q;

  if v_offset + v_limit < v_total_count then
    v_next_cursor := 'offset:' || (v_offset + v_limit)::text;
  end if;

  return jsonb_build_object(
    'materials', v_rows,
    'next_cursor', v_next_cursor,
    'total_count', v_total_count,
    'capabilities', v_caps
  );
end;
$$;

create or replace function public.academic_get_material(
  p_session_token text,
  p_room_id uuid,
  p_material_id uuid
) returns jsonb language plpgsql security definer
set search_path = pg_catalog, extensions, pg_temp as $$
declare
  v_caps jsonb;
  v_material app_private.materials;
begin
  v_caps := public.room_capabilities(p_session_token, p_room_id, null);
  if v_caps is null or (v_caps->>'can_read')::boolean is not true then return null; end if;

  select * into v_material
    from app_private.materials
    where id = p_material_id and room_id = p_room_id;
  if v_material.id is null then
    return jsonb_build_object('error_code', 'not_found');
  end if;

  return jsonb_build_object('material', app_private.material_json(v_material));
end;
$$;

create or replace function public.academic_upsert_material(
  p_session_token text,
  p_room_id uuid,
  p_material jsonb,
  p_expected_version int,
  p_request_id text
) returns jsonb language plpgsql security definer
set search_path = pg_catalog, extensions, pg_temp as $$
declare
  v_actor app_private.accounts;
  v_caps jsonb;
  v_mutation app_private.academic_mutations;
  v_payload_hash bytea;
  v_material app_private.materials;
  v_id uuid;
  v_subject_id uuid;
  v_result jsonb;
begin
  if p_session_token is null or p_room_id is null or p_material is null or p_request_id is null then
    return jsonb_build_object('error_code', 'invalid_arguments');
  end if;
  v_actor := app_private.session_account(p_session_token);
  if v_actor.id is null then return null; end if;

  v_id := (p_material->>'id')::uuid;
  v_subject_id := (p_material->>'subject_id')::uuid;
  if v_subject_id is null or not exists (select 1 from app_private.subjects where id = v_subject_id and room_id = p_room_id) then
    return jsonb_build_object('error_code', 'invalid_arguments');
  end if;

  v_caps := public.room_capabilities(p_session_token, p_room_id, v_subject_id);
  if v_caps is null or (v_caps->>'can_upload_documents')::boolean is not true then
    return jsonb_build_object('error_code', 'denied');
  end if;
  if (v_caps->>'room_role') = 'teacher' then
    if not exists (
      select 1 from jsonb_array_elements_text(v_caps->'allowed_subject_ids') as s
      where s = v_subject_id::text
    ) then
      return jsonb_build_object('error_code', 'denied');
    end if;
  end if;

  v_payload_hash := extensions.digest(p_material::text || ':' || coalesce(p_expected_version::text, 'null'), 'sha256');
  select * into v_mutation
    from app_private.academic_mutations
    where room_id = p_room_id and request_id = p_request_id for update;
  if v_mutation.id is not null then
    if v_mutation.payload_hash = v_payload_hash and v_mutation.action = 'upsert_material' then
      return v_mutation.response;
    else
      return jsonb_build_object('error_code', 'idempotency_conflict');
    end if;
  end if;

  if p_expected_version is null then
    if v_id is not null and exists (select 1 from app_private.materials where id = v_id) then
      return jsonb_build_object('error_code', 'version_conflict');
    end if;
    v_id := coalesce(v_id, gen_random_uuid());

    insert into app_private.materials (
      id, room_id, subject_id, title, description, kind,
      content_text, url, status, created_by, created_at, updated_at,
      version, archived
    ) values (
      v_id, p_room_id, v_subject_id,
      btrim(p_material->>'title'),
      coalesce(p_material->>'description', ''),
      p_material->>'kind',
      p_material->>'text',
      p_material->>'url',
      p_material->>'status',
      v_actor.id, now(), now(), 1,
      (p_material->>'status' = 'archived')
    ) returning * into v_material;
  else
    if v_id is null then return jsonb_build_object('error_code', 'invalid_arguments'); end if;
    select * into v_material
      from app_private.materials
      where id = v_id and room_id = p_room_id for update;
    if v_material.id is null then
      return jsonb_build_object('error_code', 'not_found');
    end if;
    if v_material.version <> p_expected_version then
      return jsonb_build_object('error_code', 'version_conflict');
    end if;
    if (v_caps->>'room_role') = 'teacher' then
      if not exists (
        select 1 from jsonb_array_elements_text(v_caps->'allowed_subject_ids') as s
        where s = v_material.subject_id::text
      ) then
        return jsonb_build_object('error_code', 'denied');
      end if;
    end if;

    update app_private.materials set
      subject_id = v_subject_id,
      title = btrim(p_material->>'title'),
      description = coalesce(p_material->>'description', ''),
      kind = p_material->>'kind',
      content_text = p_material->>'text',
      url = p_material->>'url',
      status = p_material->>'status',
      archived = (p_material->>'status' = 'archived'),
      version = version + 1,
      updated_at = now()
    where id = v_id returning * into v_material;
  end if;

  v_result := jsonb_build_object('material', app_private.material_json(v_material));
  insert into app_private.academic_mutations (
    room_id, request_id, action, account_id, payload_hash, response
  ) values (
    p_room_id, p_request_id, 'upsert_material', v_actor.id, v_payload_hash, v_result
  );
  return v_result;
end;
$$;

create or replace function public.academic_archive_material(
  p_session_token text,
  p_room_id uuid,
  p_material_id uuid,
  p_expected_version int,
  p_request_id text
) returns jsonb language plpgsql security definer
set search_path = pg_catalog, extensions, pg_temp as $$
declare
  v_actor app_private.accounts;
  v_caps jsonb;
  v_mutation app_private.academic_mutations;
  v_payload_hash bytea;
  v_material app_private.materials;
  v_result jsonb;
begin
  if p_session_token is null or p_room_id is null or p_material_id is null or p_request_id is null or p_expected_version is null then
    return jsonb_build_object('error_code', 'invalid_arguments');
  end if;
  v_actor := app_private.session_account(p_session_token);
  if v_actor.id is null then return null; end if;

  v_payload_hash := extensions.digest(p_material_id::text || ':' || p_expected_version::text, 'sha256');
  select * into v_mutation
    from app_private.academic_mutations
    where room_id = p_room_id and request_id = p_request_id for update;
  if v_mutation.id is not null then
    if v_mutation.payload_hash = v_payload_hash and v_mutation.action = 'archive_material' then
      return v_mutation.response;
    else
      return jsonb_build_object('error_code', 'idempotency_conflict');
    end if;
  end if;

  select * into v_material
    from app_private.materials
    where id = p_material_id and room_id = p_room_id for update;
  if v_material.id is null then
    return jsonb_build_object('error_code', 'not_found');
  end if;
  if v_material.version <> p_expected_version then
    return jsonb_build_object('error_code', 'version_conflict');
  end if;

  v_caps := public.room_capabilities(p_session_token, p_room_id, v_material.subject_id);
  if v_caps is null or (v_caps->>'can_upload_documents')::boolean is not true then
    return jsonb_build_object('error_code', 'denied');
  end if;
  if (v_caps->>'room_role') = 'teacher' then
    if not exists (
      select 1 from jsonb_array_elements_text(v_caps->'allowed_subject_ids') as s
      where s = v_material.subject_id::text
    ) then
      return jsonb_build_object('error_code', 'denied');
    end if;
  end if;

  update app_private.materials set
    status = 'archived',
    archived = true,
    version = version + 1,
    updated_at = now()
  where id = p_material_id returning * into v_material;

  v_result := jsonb_build_object('material', app_private.material_json(v_material));
  insert into app_private.academic_mutations (
    room_id, request_id, action, account_id, payload_hash, response
  ) values (
    p_room_id, p_request_id, 'archive_material', v_actor.id, v_payload_hash, v_result
  );
  return v_result;
end;
$$;

-- ============================================================================
-- 10. Role Grants & Educators RPCs
-- ============================================================================

create or replace function public.academic_list_role_grants(
  p_session_token text,
  p_room_id uuid
) returns jsonb language plpgsql security definer
set search_path = pg_catalog, extensions, pg_temp as $$
declare
  v_caps jsonb;
  v_grants jsonb;
  v_educators jsonb;
begin
  v_caps := public.room_capabilities(p_session_token, p_room_id, null);
  if v_caps is null or (v_caps->>'can_admin')::boolean is not true or (v_caps->>'room_role') <> 'admin' then
    return null;
  end if;

  select coalesce(jsonb_agg(jsonb_build_object(
    'room_id', q.room_id,
    'account_id', q.account_id,
    'role', q.role,
    'subject_id', q.subject_id,
    'enabled', true
  ) order by q.role, q.account_id, q.subject_id), '[]'::jsonb)
  into v_grants
  from (
    select g.room_id, a.student_id as account_id,
           case g.role when 'vice_leader' then 'vice' when 'committee_member' then 'committee' else g.role end as role,
           null::uuid as subject_id
      from app_private.room_role_grants g
      join app_private.accounts a on a.id = g.account_id
      where g.room_id = p_room_id
    union
    select s.room_id, a.student_id as account_id, 'teacher' as role, st.subject_id
      from app_private.subject_teachers st
      join app_private.subjects s on s.id = st.subject_id
      join app_private.accounts a on a.id = st.teacher_id
      where s.room_id = p_room_id and not s.archived
    union
    select m.room_id, a.student_id as account_id, 'leader' as role, null::uuid as subject_id
      from app_private.room_members m
      join app_private.accounts a on a.id = m.account_id
      where m.room_id = p_room_id and m.role = 'leader'
  ) q;

  select coalesce(jsonb_agg(jsonb_build_object(
    'room_id', e.room_id,
    'account_id', a.student_id,
    'enabled', true
  ) order by a.student_id), '[]'::jsonb)
  into v_educators
  from app_private.room_educators e
  join app_private.accounts a on a.id = e.account_id
  where e.room_id = p_room_id;

  return jsonb_build_object(
    'grants', v_grants,
    'educators', v_educators
  );
end;
$$;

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
  v_normalized_role text;
begin
  if p_session_token is null or p_room_id is null or p_account_id is null or p_role is null or p_enabled is null then
    return jsonb_build_object('error_code', 'invalid_arguments');
  end if;
  v_actor := app_private.session_account(p_session_token);
  if v_actor.id is null then return null; end if;

  v_caps := public.room_capabilities(p_session_token, p_room_id, null);
  if v_caps is null or (v_caps->>'can_admin')::boolean is not true or (v_caps->>'room_role') <> 'admin' then
    return jsonb_build_object('error_code', 'denied');
  end if;

  if p_role not in ('leader', 'vice', 'committee', 'teacher') then
    return jsonb_build_object('error_code', 'invalid_arguments');
  end if;

  select * into v_target from app_private.accounts where student_id = p_account_id;
  if v_target.id is null then
    return jsonb_build_object('error_code', 'not_found');
  end if;

  if p_role = 'teacher' then
    if p_subject_id is null then return jsonb_build_object('error_code', 'invalid_arguments'); end if;
    if not exists (select 1 from app_private.subjects where id = p_subject_id and room_id = p_room_id) then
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
    if p_subject_id is not null then return jsonb_build_object('error_code', 'invalid_arguments'); end if;
    v_normalized_role := case p_role when 'vice' then 'vice' when 'committee' then 'committee' else 'leader' end;

    if p_enabled then
      if p_role = 'leader' then
        delete from app_private.room_role_grants where room_id = p_room_id and role = 'leader';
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
        delete from app_private.room_role_grants where room_id = p_room_id and account_id = v_target.id and role = 'leader';
        update app_private.room_members set role = 'student'
          where room_id = p_room_id and account_id = v_target.id and role = 'leader';
      else
        delete from app_private.room_role_grants
          where room_id = p_room_id and account_id = v_target.id
            and role in (v_normalized_role, case v_normalized_role when 'vice' then 'vice_leader' when 'committee' then 'committee_member' end);
      end if;
    end if;
  end if;

  return jsonb_build_object('grant', jsonb_build_object(
    'room_id', p_room_id,
    'account_id', p_account_id,
    'role', p_role,
    'subject_id', p_subject_id,
    'enabled', p_enabled
  ));
end;
$$;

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
begin
  if p_session_token is null or p_room_id is null or p_account_id is null or p_enabled is null then
    return jsonb_build_object('error_code', 'invalid_arguments');
  end if;
  v_actor := app_private.session_account(p_session_token);
  if v_actor.id is null then return null; end if;

  v_caps := public.room_capabilities(p_session_token, p_room_id, null);
  if v_caps is null or (v_caps->>'can_admin')::boolean is not true or (v_caps->>'room_role') <> 'admin' then
    return jsonb_build_object('error_code', 'denied');
  end if;

  select * into v_target from app_private.accounts where student_id = p_account_id;
  if v_target.id is null then
    return jsonb_build_object('error_code', 'not_found');
  end if;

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
    'account_id', p_account_id,
    'enabled', p_enabled
  ));
end;
$$;

-- ============================================================================
-- 11. Security grants on public RPCs
-- ============================================================================

revoke all on function public.room_capabilities(text, uuid, uuid) from public, anon, authenticated;
grant execute on function public.room_capabilities(text, uuid, uuid) to service_role;

revoke all on function public.academic_list_events(text, uuid, uuid, date, date, int, text, boolean) from public, anon, authenticated;
grant execute on function public.academic_list_events(text, uuid, uuid, date, date, int, text, boolean) to service_role;

revoke all on function public.academic_get_event(text, uuid, uuid) from public, anon, authenticated;
grant execute on function public.academic_get_event(text, uuid, uuid) to service_role;

revoke all on function public.academic_upsert_event(text, uuid, jsonb, int, text) from public, anon, authenticated;
grant execute on function public.academic_upsert_event(text, uuid, jsonb, int, text) to service_role;

revoke all on function public.academic_cancel_event(text, uuid, uuid, int, text) from public, anon, authenticated;
grant execute on function public.academic_cancel_event(text, uuid, uuid, int, text) to service_role;

revoke all on function public.academic_list_schedule(text, uuid, uuid) from public, anon, authenticated;
grant execute on function public.academic_list_schedule(text, uuid, uuid) to service_role;

revoke all on function public.academic_upsert_schedule(text, uuid, jsonb, int, text) from public, anon, authenticated;
grant execute on function public.academic_upsert_schedule(text, uuid, jsonb, int, text) to service_role;

revoke all on function public.academic_upsert_schedule_slot(text, uuid, jsonb, int, text) from public, anon, authenticated;
grant execute on function public.academic_upsert_schedule_slot(text, uuid, jsonb, int, text) to service_role;

revoke all on function public.academic_upsert_subject(text, uuid, jsonb, int, text) from public, anon, authenticated;
grant execute on function public.academic_upsert_subject(text, uuid, jsonb, int, text) to service_role;

revoke all on function public.academic_list_notices(text, uuid, uuid, int, text, boolean) from public, anon, authenticated;
grant execute on function public.academic_list_notices(text, uuid, uuid, int, text, boolean) to service_role;

revoke all on function public.academic_get_notice(text, uuid, uuid) from public, anon, authenticated;
grant execute on function public.academic_get_notice(text, uuid, uuid) to service_role;

revoke all on function public.academic_upsert_notice(text, uuid, jsonb, int, text) from public, anon, authenticated;
grant execute on function public.academic_upsert_notice(text, uuid, jsonb, int, text) to service_role;

revoke all on function public.academic_archive_notice(text, uuid, uuid, int, text) from public, anon, authenticated;
grant execute on function public.academic_archive_notice(text, uuid, uuid, int, text) to service_role;

revoke all on function public.academic_list_materials(text, uuid, uuid, text, int, text, boolean) from public, anon, authenticated;
grant execute on function public.academic_list_materials(text, uuid, uuid, text, int, text, boolean) to service_role;

revoke all on function public.academic_get_material(text, uuid, uuid) from public, anon, authenticated;
grant execute on function public.academic_get_material(text, uuid, uuid) to service_role;

revoke all on function public.academic_upsert_material(text, uuid, jsonb, int, text) from public, anon, authenticated;
grant execute on function public.academic_upsert_material(text, uuid, jsonb, int, text) to service_role;

revoke all on function public.academic_archive_material(text, uuid, uuid, int, text) from public, anon, authenticated;
grant execute on function public.academic_archive_material(text, uuid, uuid, int, text) to service_role;

revoke all on function public.academic_list_role_grants(text, uuid) from public, anon, authenticated;
grant execute on function public.academic_list_role_grants(text, uuid) to service_role;

revoke all on function public.academic_set_role_grant(text, uuid, text, text, uuid, boolean) from public, anon, authenticated;
grant execute on function public.academic_set_role_grant(text, uuid, text, text, uuid, boolean) to service_role;

revoke all on function public.academic_set_educator(text, uuid, text, boolean) from public, anon, authenticated;
grant execute on function public.academic_set_educator(text, uuid, text, boolean) to service_role;

-- [prepare_academic_prerequisites] Stripped standalone COMMIT from 20261001220200_academic_content.sql
-- <<<<< END CONSTITUENT: 20261001220200_academic_content.sql <<<<<

-- >>>>> BEGIN CONSTITUENT: 20261001220300_academic_documents.sql (sha256: 5ecbf50a40c7dfdaecc0b312263b3a107cab774d7562fb095620aba4124d2c85) >>>>>
-- Academic documents storage and metadata migration.
-- Private buckets, immutable document records, quarantine isolation, scanner queue and restricted RPCs.
-- [prepare_academic_prerequisites] Stripped standalone BEGIN from 20261001220300_academic_documents.sql

-- 1. Storage Buckets
do $$
begin
  if exists (select 1 from pg_namespace where nspname = 'storage') then
    insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
    values
      ('educonnect-documents-quarantine', 'educonnect-documents-quarantine', false, 20971520, array['application/pdf', 'text/plain']),
      ('educonnect-documents', 'educonnect-documents', false, 20971520, array['application/pdf', 'text/plain'])
    on conflict (id) do update set
      public = false,
      file_size_limit = 20971520,
      allowed_mime_types = array['application/pdf', 'text/plain'];
  end if;
end;
$$;

-- 2. Metadata Tables in app_private
create table if not exists app_private.academic_documents (
  id uuid primary key default gen_random_uuid(),
  room_id uuid not null references app_private.rooms(id) on delete cascade,
  subject_id uuid references app_private.subjects(id) on delete set null,
  title text not null check (char_length(btrim(title)) between 1 and 160),
  description text not null default '' check (char_length(description) <= 8000),
  file_name text not null check (char_length(btrim(file_name)) between 1 and 255 and file_name !~ '[\r\n\x00/\\\\]'),
  mime_type text not null check (mime_type in ('application/pdf', 'text/plain')),
  size_bytes bigint not null check (size_bytes between 1 and 20971520),
  sha256 text not null check (sha256 ~ '^[a-f0-9]{64}$'),
  storage_bucket text not null default 'educonnect-documents-quarantine' check (storage_bucket in ('educonnect-documents-quarantine', 'educonnect-documents')),
  storage_path text not null,
  ingestion_status text not null default 'uploading' check (ingestion_status in ('uploading', 'quarantined', 'scanning', 'clean', 'rejected', 'failed')),
  status text not null default 'draft' check (status in ('draft', 'published', 'archived', 'deleted')),
  scan_reason_code text check (scan_reason_code is null or scan_reason_code ~ '^[a-z0-9_]{1,80}$'),
  scanner_info jsonb check (scanner_info is null or jsonb_typeof(scanner_info) = 'object'),
  version integer not null default 1 check (version >= 1),
  created_by uuid not null references app_private.accounts(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz
);

create index if not exists academic_documents_room_idx on app_private.academic_documents(room_id, status) where status <> 'deleted';
create index if not exists academic_documents_subject_idx on app_private.academic_documents(room_id, subject_id, status) where status <> 'deleted';
create index if not exists academic_documents_sha256_idx on app_private.academic_documents(sha256);

create table if not exists app_private.document_uploads (
  id uuid primary key default gen_random_uuid(),
  document_id uuid not null references app_private.academic_documents(id) on delete cascade,
  account_id uuid not null references app_private.accounts(id) on delete cascade,
  room_id uuid not null references app_private.rooms(id) on delete cascade,
  upload_token text not null unique check (octet_length(upload_token) >= 32),
  expected_size bigint not null check (expected_size between 1 and 20971520),
  expected_sha256 text not null check (expected_sha256 ~ '^[a-f0-9]{64}$'),
  mime_type text not null check (mime_type in ('application/pdf', 'text/plain')),
  storage_path text not null,
  status text not null default 'pending' check (status in ('pending', 'completed', 'expired', 'failed')),
  expires_at timestamptz not null,
  created_at timestamptz not null default now(),
  completed_at timestamptz
);

create index if not exists document_uploads_token_idx on app_private.document_uploads(upload_token);
create index if not exists document_uploads_account_pending_idx on app_private.document_uploads(account_id, status) where status = 'pending';

create table if not exists app_private.document_scan_jobs (
  id uuid primary key default gen_random_uuid(),
  document_id uuid not null references app_private.academic_documents(id) on delete cascade,
  lease_token text not null unique check (octet_length(lease_token) >= 32),
  kind text not null default 'scan' check (kind in ('scan', 'cleanup')),
  status text not null default 'pending' check (status in ('pending', 'claimed', 'completed', 'failed', 'expired')),
  worker_id text check (worker_id is null or worker_id ~ '^[A-Za-z0-9_.-]{1,64}$'),
  lease_expires_at timestamptz,
  attempts integer not null default 0 check (attempts >= 0),
  outcome text check (outcome is null or outcome in ('clean', 'rejected', 'failed')),
  reason_code text check (reason_code is null or reason_code ~ '^[a-z0-9_]{1,80}$'),
  scanner_info jsonb check (scanner_info is null or jsonb_typeof(scanner_info) = 'object'),
  created_at timestamptz not null default now(),
  claimed_at timestamptz,
  completed_at timestamptz
);

create index if not exists document_scan_jobs_pending_idx on app_private.document_scan_jobs(status, created_at) where status in ('pending', 'claimed');
create index if not exists document_scan_jobs_doc_idx on app_private.document_scan_jobs(document_id);

alter table app_private.academic_documents enable row level security;
alter table app_private.document_uploads enable row level security;
alter table app_private.document_scan_jobs enable row level security;

revoke all on schema app_private from public, anon, authenticated;
revoke all on app_private.academic_documents, app_private.document_uploads, app_private.document_scan_jobs from public, anon, authenticated, service_role;

-- 3. Room Capabilities Seam (contract matching public.room_capabilities)
create or replace function public.room_capabilities(
  p_session_token text,
  p_room_id uuid,
  p_subject_id uuid default null
) returns jsonb language plpgsql security definer
set search_path = pg_catalog, extensions, pg_temp as $$
declare
  v_actor app_private.accounts;
  v_member app_private.room_members;
  v_role text;
  v_can_read boolean := false;
  v_can_admin boolean := false;
  v_can_publish_events boolean := false;
  v_can_publish_notices boolean := false;
  v_can_upload_documents boolean := false;
  v_allowed_subject_ids jsonb := '[]'::jsonb;
begin
  v_actor := app_private.session_account(p_session_token);
  if v_actor.id is null or p_room_id is null then return null; end if;
  if not exists (select 1 from app_private.rooms where id = p_room_id) then return null; end if;

  select * into v_member from app_private.room_members
    where room_id = p_room_id and account_id = v_actor.id;

  if v_actor.is_developer is true then
    v_role := coalesce(v_member.role, 'admin');
    v_can_read := true;
    v_can_admin := true;
    v_can_publish_events := true;
    v_can_publish_notices := true;
    v_can_upload_documents := true;
    select coalesce(jsonb_agg(id), '[]'::jsonb) into v_allowed_subject_ids
      from app_private.subjects where room_id = p_room_id;
  elsif v_member.room_id is not null then
    v_role := v_member.role;
    v_can_read := true;
    if v_role = 'admin' then
      v_can_admin := true;
      v_can_publish_events := true;
      v_can_publish_notices := true;
      v_can_upload_documents := true;
      select coalesce(jsonb_agg(id), '[]'::jsonb) into v_allowed_subject_ids
        from app_private.subjects where room_id = p_room_id;
    elsif v_role = 'leader' then
      v_can_publish_events := true;
      v_can_publish_notices := true;
      v_can_upload_documents := true;
    elsif v_role = 'teacher' then
      v_can_publish_events := true;
      v_can_upload_documents := true;
      select coalesce(jsonb_agg(id), '[]'::jsonb) into v_allowed_subject_ids
        from app_private.subjects where room_id = p_room_id;
    elsif v_role = 'student' then
      v_can_read := true;
    end if;
  else
    return null;
  end if;

  return jsonb_build_object(
    'can_read', v_can_read,
    'can_admin', v_can_admin,
    'can_publish_events', v_can_publish_events,
    'can_publish_notices', v_can_publish_notices,
    'can_upload_documents', v_can_upload_documents,
    'room_role', v_role,
    'allowed_subject_ids', v_allowed_subject_ids
  );
end;
$$;

-- 4. RPC: documents_init_upload
create or replace function public.documents_init_upload(
  p_session_token text,
  p_room_id uuid,
  p_subject_id uuid,
  p_title text,
  p_description text,
  p_file_name text,
  p_mime_type text,
  p_size_bytes bigint,
  p_sha256 text,
  p_request_id text
) returns jsonb language plpgsql security definer
set search_path = pg_catalog, extensions, pg_temp as $$
declare
  v_actor app_private.accounts;
  v_caps jsonb;
  v_pending integer;
  v_doc_id uuid := gen_random_uuid();
  v_upload_token text := encode(extensions.gen_random_bytes(32), 'hex');
  v_storage_path text;
  v_doc app_private.academic_documents;
begin
  v_actor := app_private.session_account(p_session_token);
  if v_actor.id is null or p_room_id is null then return null; end if;

  v_caps := public.room_capabilities(p_session_token, p_room_id, p_subject_id);
  if v_caps is null or (v_caps->>'can_upload_documents')::boolean is not true then
    return jsonb_build_object('error_code', 'denied');
  end if;

  if (v_caps->>'room_role') = 'teacher' then
    if p_subject_id is null or not exists (
      select 1 from jsonb_array_elements_text(v_caps->'allowed_subject_ids') as s(id)
      where s.id::uuid = p_subject_id
    ) then
      return jsonb_build_object('error_code', 'denied');
    end if;
  end if;

  if p_title is null or char_length(btrim(p_title)) not between 1 and 160 or p_title ~ '[\x00]' then
    return jsonb_build_object('error_code', 'invalid_arguments');
  end if;
  if p_description is not null and (char_length(p_description) > 8000 or p_description ~ '[\x00]') then
    return jsonb_build_object('error_code', 'invalid_arguments');
  end if;
  if p_file_name is null or char_length(btrim(p_file_name)) not between 1 and 255 or p_file_name ~ '[\r\n\x00/\\\\]|\.\.' then
    return jsonb_build_object('error_code', 'invalid_arguments');
  end if;
  if p_mime_type not in ('application/pdf', 'text/plain') then
    return jsonb_build_object('error_code', 'invalid_arguments');
  end if;
  if p_size_bytes is null or p_size_bytes not between 1 and 20971520 then
    return jsonb_build_object('error_code', 'invalid_arguments');
  end if;
  if p_sha256 is null or p_sha256 !~ '^[a-f0-9]{64}$' then
    return jsonb_build_object('error_code', 'invalid_arguments');
  end if;
  if p_request_id is null or p_request_id !~ '^[A-Za-z0-9._:-]{8,128}$' then
    return jsonb_build_object('error_code', 'invalid_arguments');
  end if;
  if p_subject_id is not null and not exists (select 1 from app_private.subjects where id = p_subject_id and room_id = p_room_id) then
    return jsonb_build_object('error_code', 'invalid_arguments');
  end if;

  -- Bounded concurrency quota: max 2 pending uploads per account
  select count(*) into v_pending from app_private.document_uploads
    where account_id = v_actor.id and status = 'pending' and expires_at > clock_timestamp();
  if v_pending >= 2 then
    return jsonb_build_object('error_code', 'quota_exceeded');
  end if;

  v_storage_path := p_room_id::text || '/' || v_doc_id::text || '/' || lower(p_sha256);

  insert into app_private.academic_documents(
    id, room_id, subject_id, title, description, file_name,
    mime_type, size_bytes, sha256, storage_bucket, storage_path,
    ingestion_status, status, created_by
  ) values (
    v_doc_id, p_room_id, p_subject_id, btrim(p_title), coalesce(p_description, ''), btrim(p_file_name),
    p_mime_type, p_size_bytes, lower(p_sha256), 'educonnect-documents-quarantine', v_storage_path,
    'uploading', 'draft', v_actor.id
  ) returning * into v_doc;

  insert into app_private.document_uploads(
    document_id, account_id, room_id, upload_token,
    expected_size, expected_sha256, mime_type, storage_path,
    status, expires_at
  ) values (
    v_doc_id, v_actor.id, p_room_id, v_upload_token,
    p_size_bytes, lower(p_sha256), p_mime_type, v_storage_path,
    'pending', clock_timestamp() + interval '1 hour'
  );

  return jsonb_build_object(
    'document', jsonb_build_object(
      'id', v_doc.id, 'room_id', v_doc.room_id, 'subject_id', v_doc.subject_id,
      'title', v_doc.title, 'description', v_doc.description, 'file_name', v_doc.file_name,
      'mime_type', v_doc.mime_type, 'size_bytes', v_doc.size_bytes, 'sha256', v_doc.sha256,
      'storage_bucket', v_doc.storage_bucket, 'storage_path', v_doc.storage_path,
      'ingestion_status', v_doc.ingestion_status, 'status', v_doc.status,
      'version', v_doc.version, 'created_at', v_doc.created_at, 'updated_at', v_doc.updated_at
    ),
    'upload', jsonb_build_object(
      'upload_token', v_upload_token,
      'storage_bucket', 'educonnect-documents-quarantine',
      'storage_path', v_storage_path,
      'expires_at', clock_timestamp() + interval '1 hour'
    )
  );
end;
$$;

-- 5. RPC: documents_complete_upload
create or replace function public.documents_complete_upload(
  p_session_token text,
  p_room_id uuid,
  p_document_id uuid,
  p_upload_token text,
  p_sha256 text,
  p_size_bytes bigint
) returns jsonb language plpgsql security definer
set search_path = pg_catalog, extensions, pg_temp as $$
declare
  v_actor app_private.accounts;
  v_upload app_private.document_uploads;
  v_doc app_private.academic_documents;
  v_job_id uuid := gen_random_uuid();
  v_lease_token text := encode(extensions.gen_random_bytes(32), 'hex');
begin
  v_actor := app_private.session_account(p_session_token);
  if v_actor.id is null or p_room_id is null or p_document_id is null or p_upload_token is null then
    return null;
  end if;

  select * into v_upload from app_private.document_uploads
    where upload_token = p_upload_token and document_id = p_document_id for update;

  if v_upload.id is null or v_upload.account_id <> v_actor.id or v_upload.room_id <> p_room_id then
    return jsonb_build_object('error_code', 'not_found');
  end if;

  if v_upload.status <> 'pending' or v_upload.expires_at <= clock_timestamp() then
    return jsonb_build_object('error_code', 'invalid_arguments');
  end if;

  if v_upload.expected_sha256 <> lower(p_sha256) or v_upload.expected_size <> p_size_bytes then
    return jsonb_build_object('error_code', 'invalid_arguments');
  end if;

  update app_private.document_uploads
    set status = 'completed', completed_at = clock_timestamp()
    where id = v_upload.id;

  update app_private.academic_documents
    set ingestion_status = 'quarantined', updated_at = clock_timestamp()
    where id = p_document_id
    returning * into v_doc;

  insert into app_private.document_scan_jobs(
    id, document_id, lease_token, kind, status
  ) values (
    v_job_id, p_document_id, v_lease_token, 'scan', 'pending'
  );

  return jsonb_build_object(
    'document', jsonb_build_object(
      'id', v_doc.id, 'room_id', v_doc.room_id, 'subject_id', v_doc.subject_id,
      'title', v_doc.title, 'description', v_doc.description, 'file_name', v_doc.file_name,
      'mime_type', v_doc.mime_type, 'size_bytes', v_doc.size_bytes, 'sha256', v_doc.sha256,
      'storage_bucket', v_doc.storage_bucket, 'storage_path', v_doc.storage_path,
      'ingestion_status', v_doc.ingestion_status, 'status', v_doc.status,
      'version', v_doc.version, 'created_at', v_doc.created_at, 'updated_at', v_doc.updated_at
    ),
    'job_id', v_job_id
  );
end;
$$;

-- 6. RPC: documents_publish
create or replace function public.documents_publish(
  p_session_token text,
  p_room_id uuid,
  p_document_id uuid,
  p_expected_version int,
  p_request_id text
) returns jsonb language plpgsql security definer
set search_path = pg_catalog, extensions, pg_temp as $$
declare
  v_actor app_private.accounts;
  v_caps jsonb;
  v_doc app_private.academic_documents;
begin
  v_actor := app_private.session_account(p_session_token);
  if v_actor.id is null or p_room_id is null or p_document_id is null then return null; end if;
  if p_expected_version is null or p_expected_version < 1 then return jsonb_build_object('error_code', 'invalid_arguments'); end if;
  if p_request_id is null or p_request_id !~ '^[A-Za-z0-9._:-]{8,128}$' then return jsonb_build_object('error_code', 'invalid_arguments'); end if;

  select * into v_doc from app_private.academic_documents
    where id = p_document_id and room_id = p_room_id for update;

  if v_doc.id is null or v_doc.status = 'deleted' then
    return jsonb_build_object('error_code', 'not_found');
  end if;

  v_caps := public.room_capabilities(p_session_token, p_room_id, v_doc.subject_id);
  if v_caps is null or (v_caps->>'can_upload_documents')::boolean is not true then
    return jsonb_build_object('error_code', 'denied');
  end if;

  if v_doc.ingestion_status <> 'clean' then
    return jsonb_build_object('error_code', 'document_quarantined');
  end if;

  if v_doc.version <> p_expected_version then
    return jsonb_build_object('error_code', 'version_conflict');
  end if;

  update app_private.academic_documents
    set status = 'published', version = version + 1, updated_at = clock_timestamp()
    where id = v_doc.id
    returning * into v_doc;

  return jsonb_build_object(
    'document', jsonb_build_object(
      'id', v_doc.id, 'room_id', v_doc.room_id, 'subject_id', v_doc.subject_id,
      'title', v_doc.title, 'description', v_doc.description, 'file_name', v_doc.file_name,
      'mime_type', v_doc.mime_type, 'size_bytes', v_doc.size_bytes, 'sha256', v_doc.sha256,
      'storage_bucket', v_doc.storage_bucket, 'storage_path', v_doc.storage_path,
      'ingestion_status', v_doc.ingestion_status, 'status', v_doc.status,
      'version', v_doc.version, 'created_at', v_doc.created_at, 'updated_at', v_doc.updated_at
    )
  );
end;
$$;

-- 7. RPC: documents_remove (logical removal + enqueue cleanup job)
create or replace function public.documents_remove(
  p_session_token text,
  p_room_id uuid,
  p_document_id uuid,
  p_expected_version int,
  p_request_id text
) returns jsonb language plpgsql security definer
set search_path = pg_catalog, extensions, pg_temp as $$
declare
  v_actor app_private.accounts;
  v_caps jsonb;
  v_doc app_private.academic_documents;
  v_job_id uuid := gen_random_uuid();
  v_lease_token text := encode(extensions.gen_random_bytes(32), 'hex');
begin
  v_actor := app_private.session_account(p_session_token);
  if v_actor.id is null or p_room_id is null or p_document_id is null then return null; end if;
  if p_expected_version is null or p_expected_version < 1 then return jsonb_build_object('error_code', 'invalid_arguments'); end if;
  if p_request_id is null or p_request_id !~ '^[A-Za-z0-9._:-]{8,128}$' then return jsonb_build_object('error_code', 'invalid_arguments'); end if;

  select * into v_doc from app_private.academic_documents
    where id = p_document_id and room_id = p_room_id for update;

  if v_doc.id is null or v_doc.status = 'deleted' then
    return jsonb_build_object('error_code', 'not_found');
  end if;

  v_caps := public.room_capabilities(p_session_token, p_room_id, v_doc.subject_id);
  if v_caps is null then return jsonb_build_object('error_code', 'denied'); end if;

  -- Only document creator, class admin, or leader may delete
  if v_doc.created_by <> v_actor.id and (v_caps->>'can_admin')::boolean is not true and (v_caps->>'room_role') <> 'leader' then
    return jsonb_build_object('error_code', 'denied');
  end if;

  if v_doc.version <> p_expected_version then
    return jsonb_build_object('error_code', 'version_conflict');
  end if;

  update app_private.academic_documents
    set status = 'deleted', deleted_at = clock_timestamp(),
        version = version + 1, updated_at = clock_timestamp()
    where id = v_doc.id
    returning * into v_doc;

  -- Queue cleanup job for physical storage removal
  insert into app_private.document_scan_jobs(
    id, document_id, lease_token, kind, status
  ) values (
    v_job_id, v_doc.id, v_lease_token, 'cleanup', 'pending'
  );

  return jsonb_build_object(
    'document', jsonb_build_object(
      'id', v_doc.id, 'room_id', v_doc.room_id, 'subject_id', v_doc.subject_id,
      'title', v_doc.title, 'description', v_doc.description, 'file_name', v_doc.file_name,
      'mime_type', v_doc.mime_type, 'size_bytes', v_doc.size_bytes, 'sha256', v_doc.sha256,
      'storage_bucket', v_doc.storage_bucket, 'storage_path', v_doc.storage_path,
      'ingestion_status', v_doc.ingestion_status, 'status', v_doc.status,
      'version', v_doc.version, 'created_at', v_doc.created_at, 'updated_at', v_doc.updated_at,
      'deleted_at', v_doc.deleted_at
    )
  );
end;
$$;

-- 8. RPC: documents_get
create or replace function public.documents_get(
  p_session_token text,
  p_room_id uuid,
  p_document_id uuid
) returns jsonb language plpgsql security definer
set search_path = pg_catalog, extensions, pg_temp as $$
declare
  v_actor app_private.accounts;
  v_caps jsonb;
  v_doc app_private.academic_documents;
begin
  v_actor := app_private.session_account(p_session_token);
  if v_actor.id is null or p_room_id is null or p_document_id is null then return null; end if;

  select * into v_doc from app_private.academic_documents
    where id = p_document_id and room_id = p_room_id;

  if v_doc.id is null or v_doc.status = 'deleted' then return null; end if;

  v_caps := public.room_capabilities(p_session_token, p_room_id, v_doc.subject_id);
  if v_caps is null or (v_caps->>'can_read')::boolean is not true then return null; end if;

  -- Students can only read clean + published documents
  if (v_caps->>'room_role') = 'student' and (v_doc.status <> 'published' or v_doc.ingestion_status <> 'clean') then
    return null;
  end if;

  return jsonb_build_object(
    'document', jsonb_build_object(
      'id', v_doc.id, 'room_id', v_doc.room_id, 'subject_id', v_doc.subject_id,
      'title', v_doc.title, 'description', v_doc.description, 'file_name', v_doc.file_name,
      'mime_type', v_doc.mime_type, 'size_bytes', v_doc.size_bytes, 'sha256', v_doc.sha256,
      'storage_bucket', v_doc.storage_bucket, 'storage_path', v_doc.storage_path,
      'ingestion_status', v_doc.ingestion_status, 'status', v_doc.status,
      'version', v_doc.version, 'created_at', v_doc.created_at, 'updated_at', v_doc.updated_at
    )
  );
end;
$$;

-- 9. RPC: documents_list
create or replace function public.documents_list(
  p_session_token text,
  p_room_id uuid,
  p_subject_id uuid default null,
  p_limit int default 50,
  p_cursor text default null,
  p_include_archived bool default false
) returns jsonb language plpgsql security definer
set search_path = pg_catalog, extensions, pg_temp as $$
declare
  v_actor app_private.accounts;
  v_caps jsonb;
  v_limit int := least(greatest(coalesce(p_limit, 50), 1), 50);
  v_total int;
  v_rows jsonb;
  v_next_cursor text := null;
  v_is_student boolean;
begin
  v_actor := app_private.session_account(p_session_token);
  if v_actor.id is null or p_room_id is null then return null; end if;

  v_caps := public.room_capabilities(p_session_token, p_room_id, p_subject_id);
  if v_caps is null or (v_caps->>'can_read')::boolean is not true then return null; end if;

  v_is_student := (v_caps->>'room_role') = 'student';

  select count(*) into v_total from app_private.academic_documents d
    where d.room_id = p_room_id and d.status <> 'deleted'
      and (p_subject_id is null or d.subject_id = p_subject_id)
      and (coalesce(p_include_archived, false) is true or d.status <> 'archived')
      and (not v_is_student or (d.status = 'published' and d.ingestion_status = 'clean'));

  select coalesce(jsonb_agg(row_data), '[]'::jsonb) into v_rows
    from (
      select jsonb_build_object(
        'id', d.id, 'room_id', d.room_id, 'subject_id', d.subject_id,
        'title', d.title, 'description', d.description, 'file_name', d.file_name,
        'mime_type', d.mime_type, 'size_bytes', d.size_bytes, 'sha256', d.sha256,
        'storage_bucket', d.storage_bucket, 'storage_path', d.storage_path,
        'ingestion_status', d.ingestion_status, 'status', d.status,
        'version', d.version, 'created_at', d.created_at, 'updated_at', d.updated_at
      ) as row_data, d.id as doc_id
      from app_private.academic_documents d
      where d.room_id = p_room_id and d.status <> 'deleted'
        and (p_subject_id is null or d.subject_id = p_subject_id)
        and (coalesce(p_include_archived, false) is true or d.status <> 'archived')
        and (not v_is_student or (d.status = 'published' and d.ingestion_status = 'clean'))
        and (p_cursor is null or d.id::text > p_cursor)
      order by d.created_at desc, d.id asc
      limit v_limit
    ) sub;

  if jsonb_array_length(v_rows) = v_limit then
    v_next_cursor := (v_rows->(v_limit - 1)->>'id');
  end if;

  return jsonb_build_object(
    'documents', v_rows,
    'next_cursor', v_next_cursor,
    'total_count', v_total,
    'capabilities', v_caps
  );
end;
$$;

-- 10. RPC: documents_record_scan_result (called by worker gateway callback)
create or replace function public.documents_record_scan_result(
  p_job_id uuid,
  p_lease_token text,
  p_outcome text,
  p_sha256 text,
  p_size_bytes bigint,
  p_mime_type text,
  p_scanner jsonb,
  p_reason_code text default null
) returns jsonb language plpgsql security definer
set search_path = pg_catalog, extensions, pg_temp as $$
declare
  v_job app_private.document_scan_jobs;
  v_cleanup_id uuid := gen_random_uuid();
  v_cleanup_lease text := encode(extensions.gen_random_bytes(32), 'hex');
begin
  if p_job_id is null or p_lease_token is null or p_outcome not in ('clean', 'rejected', 'failed') then
    return jsonb_build_object('accepted', false);
  end if;

  select * into v_job from app_private.document_scan_jobs
    where id = p_job_id and lease_token = p_lease_token for update;

  if v_job.id is null or v_job.status not in ('pending', 'claimed') then
    return jsonb_build_object('accepted', false);
  end if;

  update app_private.document_scan_jobs
    set status = 'completed', outcome = p_outcome,
        reason_code = p_reason_code, scanner_info = p_scanner,
        completed_at = clock_timestamp()
    where id = v_job.id;

  if p_outcome = 'clean' then
    update app_private.academic_documents
      set ingestion_status = 'clean',
          storage_bucket = 'educonnect-documents',
          scanner_info = p_scanner,
          scan_reason_code = null,
          updated_at = clock_timestamp()
      where id = v_job.document_id;
  else
    update app_private.academic_documents
      set ingestion_status = p_outcome,
          scan_reason_code = p_reason_code,
          scanner_info = p_scanner,
          updated_at = clock_timestamp()
      where id = v_job.document_id;

    -- Enqueue cleanup to purge the rejected/failed quarantine file
    insert into app_private.document_scan_jobs(
      id, document_id, lease_token, kind, status
    ) values (
      v_cleanup_id, v_job.document_id, v_cleanup_lease, 'cleanup', 'pending'
    );
  end if;

  return jsonb_build_object('accepted', true);
end;
$$;

-- 11. RPC: documents_claim_job (worker durable claim)
create or replace function public.documents_claim_job(p_worker_id text)
returns jsonb language plpgsql security definer
set search_path = pg_catalog, extensions, pg_temp as $$
declare
  v_job app_private.document_scan_jobs;
  v_doc app_private.academic_documents;
begin
  if p_worker_id is null or p_worker_id !~ '^[A-Za-z0-9_.-]{1,64}$' then
    return jsonb_build_object('job', null);
  end if;

  select * into v_job from app_private.document_scan_jobs
    where status = 'pending' or (status = 'claimed' and lease_expires_at < clock_timestamp())
    order by created_at asc
    limit 1
    for update skip locked;

  if v_job.id is null then
    return jsonb_build_object('job', null);
  end if;

  update app_private.document_scan_jobs
    set status = 'claimed',
        worker_id = p_worker_id,
        claimed_at = clock_timestamp(),
        lease_expires_at = clock_timestamp() + interval '5 minutes',
        attempts = attempts + 1
    where id = v_job.id;

  select * into v_doc from app_private.academic_documents where id = v_job.document_id;

  return jsonb_build_object(
    'job', jsonb_build_object(
      'id', v_job.id,
      'lease_token', v_job.lease_token,
      'kind', v_job.kind,
      'document_id', v_job.document_id,
      'original_name', v_doc.file_name,
      'mime_type', v_doc.mime_type,
      'size_bytes', v_doc.size_bytes,
      'sha256', v_doc.sha256
    )
  );
end;
$$;

-- 12. RPC: documents_worker_cleanup_complete
create or replace function public.documents_worker_cleanup_complete(
  p_job_id uuid,
  p_lease_token text
) returns jsonb language plpgsql security definer
set search_path = pg_catalog, extensions, pg_temp as $$
declare
  v_job app_private.document_scan_jobs;
begin
  if p_job_id is null or p_lease_token is null then return jsonb_build_object('accepted', false); end if;

  select * into v_job from app_private.document_scan_jobs
    where id = p_job_id and lease_token = p_lease_token and kind = 'cleanup' for update;

  if v_job.id is null then return jsonb_build_object('accepted', false); end if;

  update app_private.document_scan_jobs
    set status = 'completed', completed_at = clock_timestamp()
    where id = v_job.id;

  return jsonb_build_object('accepted', true);
end;
$$;

-- 13. RPC: documents_worker_get_job
create or replace function public.documents_worker_get_job(
  p_job_id uuid,
  p_lease_token text
) returns jsonb language plpgsql security definer
set search_path = pg_catalog, extensions, pg_temp as $$
declare
  v_job app_private.document_scan_jobs;
  v_doc app_private.academic_documents;
begin
  if p_job_id is null or p_lease_token is null then return null; end if;

  select * into v_job from app_private.document_scan_jobs
    where id = p_job_id and lease_token = p_lease_token;

  if v_job.id is null or v_job.status <> 'claimed' then return null; end if;

  select * into v_doc from app_private.academic_documents where id = v_job.document_id;
  if v_doc.id is null then return null; end if;

  return jsonb_build_object(
    'job', jsonb_build_object(
      'id', v_job.id, 'lease_token', v_job.lease_token, 'kind', v_job.kind,
      'document_id', v_job.document_id, 'storage_bucket', v_doc.storage_bucket,
      'storage_path', v_doc.storage_path, 'mime_type', v_doc.mime_type,
      'size_bytes', v_doc.size_bytes, 'sha256', v_doc.sha256
    )
  );
end;
$$;

-- 14. Access Control / Grants: Restrict execution strictly to service_role
revoke all on function public.documents_init_upload(text,uuid,uuid,text,text,text,text,bigint,text,text) from public, anon, authenticated;
revoke all on function public.documents_complete_upload(text,uuid,uuid,text,text,bigint) from public, anon, authenticated;
revoke all on function public.documents_publish(text,uuid,uuid,int,text) from public, anon, authenticated;
revoke all on function public.documents_remove(text,uuid,uuid,int,text) from public, anon, authenticated;
revoke all on function public.documents_get(text,uuid,uuid) from public, anon, authenticated;
revoke all on function public.documents_list(text,uuid,uuid,int,text,bool) from public, anon, authenticated;
revoke all on function public.documents_record_scan_result(uuid,text,text,text,bigint,text,jsonb,text) from public, anon, authenticated;
revoke all on function public.documents_claim_job(text) from public, anon, authenticated;
revoke all on function public.documents_worker_cleanup_complete(uuid,text) from public, anon, authenticated;
revoke all on function public.documents_worker_get_job(uuid,text) from public, anon, authenticated;
revoke all on function public.room_capabilities(text,uuid,uuid) from public, anon, authenticated;

grant execute on function public.documents_init_upload(text,uuid,uuid,text,text,text,text,bigint,text,text) to service_role;
grant execute on function public.documents_complete_upload(text,uuid,uuid,text,text,bigint) to service_role;
grant execute on function public.documents_publish(text,uuid,uuid,int,text) to service_role;
grant execute on function public.documents_remove(text,uuid,uuid,int,text) to service_role;
grant execute on function public.documents_get(text,uuid,uuid) to service_role;
grant execute on function public.documents_list(text,uuid,uuid,int,text,bool) to service_role;
grant execute on function public.documents_record_scan_result(uuid,text,text,text,bigint,text,jsonb,text) to service_role;
grant execute on function public.documents_claim_job(text) to service_role;
grant execute on function public.documents_worker_cleanup_complete(uuid,text) to service_role;
grant execute on function public.documents_worker_get_job(uuid,text) to service_role;
grant execute on function public.room_capabilities(text,uuid,uuid) to service_role;

-- [prepare_academic_prerequisites] Stripped standalone COMMIT from 20261001220300_academic_documents.sql
-- <<<<< END CONSTITUENT: 20261001220300_academic_documents.sql <<<<<

-- >>>>> BEGIN CONSTITUENT: 20261013122000_add_material_file.sql (sha256: 88b4b88a38834b731876b571d337261ddb4e59f46ba42813e3e4244308330367) >>>>>
-- [prepare_academic_prerequisites] Stripped standalone BEGIN from 20261013122000_add_material_file.sql

-- The academic API uses app_private.materials, not public.subject_materials.
alter table app_private.materials
  add column file_name text,
  add column file_size_bytes bigint,
  add column mime_type text,
  add column storage_path text,
  add column category text;
alter table app_private.materials add constraint material_category_valid
  check (category is null or category in ('pdf','slide','exercise','handout','other'));
alter table app_private.materials add constraint material_file_valid check (
  (storage_path is null and file_name is null and file_size_bytes is null and mime_type is null)
  or (storage_path is not null and file_name is not null and file_size_bytes is not null and mime_type is not null
    and char_length(file_name) between 1 and 180 and file_name !~ '[/\\[:cntrl:]]'
    and file_size_bytes between 1 and 10485760
    and storage_path ~ '^[0-9a-f-]{36}/[0-9a-f-]{36}/original\.(pdf|png|jpg|jpeg|webp)$'
    and split_part(storage_path,'/',1) = room_id::text
    and content_text is null and url is not null
    and ((mime_type = 'application/pdf' and kind = 'link' and storage_path like '%.pdf')
      or (mime_type = 'image/png' and kind = 'image' and storage_path like '%.png')
      or (mime_type = 'image/jpeg' and kind = 'image' and (storage_path like '%.jpg' or storage_path like '%.jpeg'))
      or (mime_type = 'image/webp' and kind = 'image' and storage_path like '%.webp')))
);
create unique index materials_storage_path_uq on app_private.materials(storage_path) where storage_path is not null;

create table app_private.material_uploads (
  id uuid primary key default gen_random_uuid(),
  room_id uuid not null references app_private.rooms(id),
  subject_id uuid not null references app_private.subjects(id),
  account_id uuid not null references app_private.accounts(id),
  request_id text not null check (char_length(request_id) between 8 and 128),
  payload_hash bytea not null check (octet_length(payload_hash) = 32),
  storage_path text not null unique,
  file_name text not null,
  file_size_bytes bigint not null check (file_size_bytes between 1 and 10485760),
  mime_type text not null check (mime_type in ('application/pdf','image/png','image/jpeg','image/webp')),
  state text not null default 'pending' check (state in ('pending','committed','aborted')),
  material_id uuid references app_private.materials(id),
  created_at timestamptz not null default now(),
  expires_at timestamptz not null default (now() + interval '15 minutes'),
  unique(room_id,account_id,request_id),
  check ((state='committed') = (material_id is not null))
);
-- Tombstones also track superseded, unreferenced files; a service-side janitor
-- must recheck references and wait for signed-token lifetime before deleting.
create table app_private.material_file_cleanup (
  storage_path text primary key,
  reason text not null check (reason in ('replaced')),
  created_at timestamptz not null default now()
);
alter table app_private.material_file_cleanup enable row level security;
revoke all on app_private.material_file_cleanup from public, anon, authenticated, service_role;
alter table app_private.material_uploads enable row level security;
revoke all on app_private.material_uploads from public, anon, authenticated, service_role;
-- Fail on collision; an existing bucket/policy needs manual audit, never silently adopt it.
insert into storage.buckets (id,name,public,file_size_limit,allowed_mime_types)
values ('materiais','materiais',false,10485760,array['application/pdf','image/png','image/jpeg','image/webp']);
-- No direct access to private upload intents or objects is granted to application roles.

create or replace function app_private.material_json(m app_private.materials)
returns jsonb language sql stable as $$
  select jsonb_build_object(
    'id', m.id, 'room_id', m.room_id, 'subject_id', m.subject_id,
    'title', m.title, 'description', m.description, 'kind', m.kind,
    'category', m.category, 'text', m.content_text, 'url', m.url,
    'status', m.status, 'version', m.version,
    'created_at', app_private.format_instant(m.created_at),
    'updated_at', app_private.format_instant(m.updated_at),
    'file_name', m.file_name, 'file_size_bytes', m.file_size_bytes,
    'mime_type', m.mime_type, 'storage_path', m.storage_path,
    'storage_bucket', case when m.storage_path is not null then 'materiais' else null end
  );
$$;

create or replace function public.academic_prepare_material_upload(
  p_session_token text, p_room_id uuid, p_subject_id uuid, p_request_id text, p_file jsonb
) returns jsonb language plpgsql security definer
set search_path = pg_catalog, extensions, pg_temp as $$
declare
  v_actor app_private.accounts;
  v_caps jsonb;
  v_intent app_private.material_uploads;
  v_hash bytea;
  v_ext text;
  v_name text;
  v_mime text;
  v_size bigint;
begin
  if p_room_id is null or p_subject_id is null or p_request_id is null
    or p_request_id !~ '^[A-Za-z0-9._:-]{8,128}$'
    or p_file is null or jsonb_typeof(p_file) <> 'object'
    or (p_file - 'file_name' - 'file_size_bytes' - 'mime_type') <> '{}'::jsonb then
    return jsonb_build_object('error_code','invalid_arguments');
  end if;
  v_name := p_file->>'file_name'; v_mime := p_file->>'mime_type';
  if jsonb_typeof(p_file->'file_size_bytes') <> 'number' or p_file->>'file_size_bytes' !~ '^[0-9]+$' then
    return jsonb_build_object('error_code','invalid_arguments');
  end if;
  if char_length(p_file->>'file_size_bytes') > 8 then return jsonb_build_object('error_code','file_too_large'); end if;
  v_size := (p_file->>'file_size_bytes')::bigint;
  if v_size < 1 or v_size > 10485760 then return jsonb_build_object('error_code','file_too_large'); end if;
  v_ext := lower(substring(v_name from '\.([^.]+)$'));
  if v_name is null or v_mime is null or char_length(v_name) not between 1 and 180
    or v_name ~ '[/\\[:cntrl:]]' or v_ext is null
    or not ((v_ext='pdf' and v_mime='application/pdf')
      or (v_ext='png' and v_mime='image/png')
      or (v_ext in ('jpg','jpeg') and v_mime='image/jpeg')
      or (v_ext='webp' and v_mime='image/webp')) then
    return jsonb_build_object('error_code','unsupported_media_type');
  end if;
  v_actor := app_private.session_account(p_session_token);
  if v_actor.id is null then return null; end if;
  if not exists (select 1 from app_private.subjects where id=p_subject_id and room_id=p_room_id) then
    return jsonb_build_object('error_code','invalid_arguments');
  end if;
  v_caps := public.room_capabilities(p_session_token,p_room_id,p_subject_id);
  if v_caps is null or (v_caps->>'can_upload_documents')::boolean is not true
    or ((v_caps->>'room_role')='teacher' and not (v_caps->'allowed_subject_ids' ? p_subject_id::text)) then
    return jsonb_build_object('error_code','denied');
  end if;
  v_hash := extensions.digest((jsonb_build_object('subject_id',p_subject_id,'file',p_file))::text,'sha256');
  -- Serialize all preparations by actor/room so the five-open-intents cap cannot race.
  perform pg_advisory_xact_lock(hashtextextended('material_prepare:'||p_room_id::text||':'||v_actor.id::text,0));
  select * into v_intent from app_private.material_uploads
    where room_id=p_room_id and account_id=v_actor.id and request_id=p_request_id for update;
  if v_intent.id is not null then
    if v_intent.payload_hash <> v_hash then return jsonb_build_object('error_code','idempotency_conflict'); end if;
    if v_intent.state <> 'pending' or v_intent.expires_at <= now() then
      return jsonb_build_object('error_code','upload_expired');
    end if;
  else
    if (select count(*) from app_private.material_uploads
      where room_id=p_room_id and account_id=v_actor.id and state='pending' and expires_at>now()) >= 5 then
      return jsonb_build_object('error_code','rate_limited');
    end if;
    v_intent.id := gen_random_uuid();
    insert into app_private.material_uploads
      (id,room_id,subject_id,account_id,request_id,payload_hash,storage_path,file_name,file_size_bytes,mime_type)
    values (v_intent.id,p_room_id,p_subject_id,v_actor.id,p_request_id,v_hash,
      p_room_id::text||'/'||v_intent.id::text||'/original.'||v_ext,v_name,v_size,v_mime)
    returning * into v_intent;
  end if;
  return jsonb_build_object('upload_id',v_intent.id,'bucket','materiais',
    'storage_path',v_intent.storage_path,'expires_at',app_private.format_instant(v_intent.expires_at));
end;
$$;

create or replace function public.academic_abort_material_upload(
  p_session_token text,p_room_id uuid,p_upload_id uuid
) returns jsonb language plpgsql security definer
set search_path = pg_catalog, extensions, pg_temp as $$
declare
  v_actor app_private.accounts;
  v_intent app_private.material_uploads;
  v_caps jsonb;
begin
  v_actor := app_private.session_account(p_session_token);
  if v_actor.id is null then return null; end if;
  select * into v_intent from app_private.material_uploads
    where id=p_upload_id and room_id=p_room_id for update;
  if v_intent.id is null then return jsonb_build_object('error_code','not_found'); end if;
  if v_intent.account_id <> v_actor.id then
    v_caps := public.room_capabilities(p_session_token,p_room_id,v_intent.subject_id);
    if v_caps is null or (v_caps->>'can_admin')::boolean is not true then
      return jsonb_build_object('error_code','denied');
    end if;
  end if;
  if v_intent.state='committed' then
    return jsonb_build_object('state','committed','material_id',v_intent.material_id);
  end if;
  update app_private.material_uploads set state='aborted' where id=v_intent.id;
  return jsonb_build_object('state','aborted');
end;
$$;
revoke all on function public.academic_prepare_material_upload(text,uuid,uuid,text,jsonb),
  public.academic_abort_material_upload(text,uuid,uuid) from public,anon,authenticated;
grant execute on function public.academic_prepare_material_upload(text,uuid,uuid,text,jsonb),
  public.academic_abort_material_upload(text,uuid,uuid) to service_role;

-- SECURITY DEFINER runs as the owner; no storage.objects RLS policy is created.
create or replace function public.academic_get_material(
  p_session_token text,p_room_id uuid,p_material_id uuid
) returns jsonb language plpgsql security definer
set search_path = pg_catalog, extensions, pg_temp as $$
declare
  v_caps jsonb;
  v_material app_private.materials;
begin
  select * into v_material from app_private.materials where id=p_material_id and room_id=p_room_id;
  if v_material.id is null then return jsonb_build_object('error_code','not_found'); end if;
  v_caps := public.room_capabilities(p_session_token,p_room_id,v_material.subject_id);
  if v_caps is null or (v_caps->>'can_read')::boolean is not true
    or ((v_caps->>'room_role')='teacher' and not (v_caps->'allowed_subject_ids' ? v_material.subject_id::text)) then
    return jsonb_build_object('error_code','denied');
  end if;
  return jsonb_build_object('material',app_private.material_json(v_material));
end;
$$;

create or replace function public.academic_inspect_material_upload(
  p_session_token text,p_room_id uuid,p_upload_id uuid,p_subject_id uuid,
  p_request_id text,p_material jsonb,p_expected_version int
) returns jsonb language plpgsql security definer
set search_path = pg_catalog, extensions, pg_temp as $$
declare
  v_actor app_private.accounts;
  v_caps jsonb;
  v_intent app_private.material_uploads;
  v_mutation app_private.academic_mutations;
  v_hash bytea;
begin
  v_actor := app_private.session_account(p_session_token);
  if v_actor.id is null then return null; end if;
  v_caps := public.room_capabilities(p_session_token,p_room_id,p_subject_id);
  if v_caps is null or (v_caps->>'can_upload_documents')::boolean is not true
    or ((v_caps->>'room_role')='teacher' and not (v_caps->'allowed_subject_ids' ? p_subject_id::text)) then
    return jsonb_build_object('error_code','denied');
  end if;
  if p_expected_version is not null and exists (
    select 1 from app_private.materials where id=(p_material->>'id')::uuid and room_id=p_room_id
      and subject_id<>p_subject_id and (v_caps->>'room_role')='teacher'
      and not (v_caps->'allowed_subject_ids' ? subject_id::text)
  ) then return jsonb_build_object('error_code','denied'); end if;
  if p_material->>'upload_id' is distinct from p_upload_id::text then
    return jsonb_build_object('error_code','invalid_arguments');
  end if;
  v_hash := extensions.digest(p_material::text||':'||coalesce(p_expected_version::text,'null'),'sha256');
  select * into v_mutation from app_private.academic_mutations where room_id=p_room_id and request_id=p_request_id;
  if v_mutation.id is not null then
    if v_mutation.account_id=v_actor.id and v_mutation.action='upsert_material' and v_mutation.payload_hash=v_hash then
      return jsonb_build_object('replay',true);
    end if;
    return jsonb_build_object('error_code','idempotency_conflict');
  end if;
  select * into v_intent from app_private.material_uploads where id=p_upload_id;
  if v_intent.id is null then return jsonb_build_object('error_code','upload_missing'); end if;
  if v_intent.account_id<>v_actor.id or v_intent.room_id<>p_room_id or v_intent.subject_id<>p_subject_id then
    return jsonb_build_object('error_code','denied');
  end if;
  if v_intent.state<>'pending' or v_intent.expires_at<=now() then
    return jsonb_build_object('error_code','upload_expired');
  end if;
  return jsonb_build_object('replay',false,'storage_path',v_intent.storage_path,
    'file_size_bytes',v_intent.file_size_bytes,'mime_type',v_intent.mime_type);
end;
$$;
revoke all on function public.academic_inspect_material_upload(text,uuid,uuid,uuid,text,jsonb,int)
  from public,anon,authenticated;
grant execute on function public.academic_inspect_material_upload(text,uuid,uuid,uuid,text,jsonb,int) to service_role;

create or replace function public.academic_upsert_material(
  p_session_token text,p_room_id uuid,p_material jsonb,p_expected_version int,p_request_id text
) returns jsonb language plpgsql security definer
set search_path = pg_catalog, extensions, pg_temp as $$
declare
  v_actor app_private.accounts;
  v_caps jsonb;
  v_mutation app_private.academic_mutations;
  v_intent app_private.material_uploads;
  v_material app_private.materials;
  v_id uuid;
  v_subject_id uuid;
  v_hash bytea;
  v_result jsonb;
  v_file boolean;
  v_path text;
  v_url text;
  v_old_path text;
  v_supabase_url text;
begin
  if p_room_id is null or p_material is null or p_request_id is null
    or p_request_id !~ '^[A-Za-z0-9._:-]{8,128}$'
    or (p_material - 'id' - 'subject_id' - 'title' - 'description' - 'kind' - 'category'
       - 'text' - 'url' - 'status' - 'upload_id' - 'file_name' - 'file_size_bytes'
       - 'mime_type' - 'storage_path') <> '{}'::jsonb then
    return jsonb_build_object('error_code','invalid_arguments');
  end if;
  v_actor := app_private.session_account(p_session_token);
  if v_actor.id is null then return null; end if;
  v_id := (p_material->>'id')::uuid;
  v_subject_id := (p_material->>'subject_id')::uuid;
  if v_subject_id is null or not exists (select 1 from app_private.subjects where id=v_subject_id and room_id=p_room_id) then
    return jsonb_build_object('error_code','invalid_arguments');
  end if;
  v_caps := public.room_capabilities(p_session_token,p_room_id,v_subject_id);
  if v_caps is null or (v_caps->>'can_upload_documents')::boolean is not true
    or ((v_caps->>'room_role')='teacher' and not (v_caps->'allowed_subject_ids' ? v_subject_id::text)) then
    return jsonb_build_object('error_code','denied');
  end if;
  v_file := p_material->>'upload_id' is not null;
  if p_material->>'kind' not in ('text','link','image') or p_material->>'kind' is null
    or p_material->>'status' not in ('draft','published','archived') or p_material->>'status' is null
    or p_material->>'title' is null or char_length(btrim(p_material->>'title')) not between 1 and 160
    or char_length(coalesce(p_material->>'description','')) > 8000 then
    return jsonb_build_object('error_code','invalid_arguments');
  end if;
  if v_file and (p_material->>'storage_path' is null or p_material->>'file_name' is null
    or p_material->>'file_size_bytes' is null or p_material->>'mime_type' is null
    or p_material->>'url' is not null or p_material->>'text' is not null)
    or (not v_file and (p_material->>'storage_path' is not null or p_material->>'file_name' is not null
    or p_material->>'file_size_bytes' is not null or p_material->>'mime_type' is not null))
    or (p_material->>'category' is not null and p_material->>'category' not in ('pdf','slide','exercise','handout','other')) then
    return jsonb_build_object('error_code','invalid_arguments');
  end if;
  perform pg_advisory_xact_lock(hashtextextended(p_room_id::text||':'||p_request_id,0));
  v_hash := extensions.digest(p_material::text||':'||coalesce(p_expected_version::text,'null'),'sha256');
  select * into v_mutation from app_private.academic_mutations
    where room_id=p_room_id and request_id=p_request_id for update;
  if v_mutation.id is not null then
    if v_mutation.account_id=v_actor.id and v_mutation.action='upsert_material' and v_mutation.payload_hash=v_hash then
      return v_mutation.response;
    end if;
    return jsonb_build_object('error_code','idempotency_conflict');
  end if;
  if p_expected_version is not null then
    if v_id is null then return jsonb_build_object('error_code','invalid_arguments'); end if;
    select * into v_material from app_private.materials
      where id=v_id and room_id=p_room_id for update;
    if v_material.id is null then return jsonb_build_object('error_code','not_found'); end if;
    if v_material.version<>p_expected_version then return jsonb_build_object('error_code','version_conflict'); end if;
    if (v_caps->>'room_role')='teacher' and not (v_caps->'allowed_subject_ids' ? v_material.subject_id::text) then
      return jsonb_build_object('error_code','denied');
    end if;
    if not v_file and v_material.storage_path is not null then
      return jsonb_build_object('error_code','file_edit_requires_upload');
    end if;
    v_old_path := v_material.storage_path;
  elsif v_id is not null and exists (select 1 from app_private.materials where id=v_id) then
    return jsonb_build_object('error_code','version_conflict');
  end if;
  if v_file then
    select * into v_intent from app_private.material_uploads
      where id=(p_material->>'upload_id')::uuid for update;
    if v_intent.id is null then return jsonb_build_object('error_code','upload_missing'); end if;
    if v_intent.account_id<>v_actor.id or v_intent.room_id<>p_room_id or v_intent.subject_id<>v_subject_id then
      return jsonb_build_object('error_code','denied');
    end if;
    if v_intent.state<>'pending' or v_intent.expires_at<=now() then
      return jsonb_build_object('error_code','upload_expired');
    end if;
    if v_intent.storage_path<>p_material->>'storage_path'
      or v_intent.file_name<>p_material->>'file_name'
      or v_intent.mime_type<>p_material->>'mime_type'
      or v_intent.file_size_bytes::text<>p_material->>'file_size_bytes' then
      return jsonb_build_object('error_code','file_metadata_mismatch');
    end if;
    if not exists (select 1 from storage.objects where bucket_id='materiais' and name=v_intent.storage_path) then
      return jsonb_build_object('error_code','upload_missing');
    end if;
    if not exists (select 1 from storage.objects where bucket_id='materiais' and name=v_intent.storage_path
      and metadata->>'mimetype'=v_intent.mime_type
      and metadata->>'size' ~ '^[0-9]+$'
      and char_length(metadata->>'size') <= 8
      and (metadata->>'size')::bigint=v_intent.file_size_bytes) then
      return jsonb_build_object('error_code','file_metadata_mismatch');
    end if;
    v_path := v_intent.storage_path;
    -- Canonical, unsigned private URI: it does not grant access to the object.
    v_supabase_url := nullif(current_setting('app.supabase_url',true),'');
    if v_supabase_url is null or v_supabase_url !~ '^https://[a-z0-9][a-z0-9-]*\.supabase\.co$' then
      return jsonb_build_object('error_code','storage_unavailable');
    end if;
    v_url := v_supabase_url||'/storage/v1/object/authenticated/materiais/'||v_path;
  else
    v_path := null;
    v_url := p_material->>'url';
  end if;
  v_id := coalesce(v_id,gen_random_uuid());
  if p_expected_version is null then
    insert into app_private.materials
      (id,room_id,subject_id,title,description,kind,category,content_text,url,status,
       file_name,file_size_bytes,mime_type,storage_path,created_by,created_at,updated_at,version,archived)
    values (v_id,p_room_id,v_subject_id,btrim(p_material->>'title'),coalesce(p_material->>'description',''),
      p_material->>'kind',p_material->>'category',p_material->>'text',v_url,p_material->>'status',
      v_intent.file_name,v_intent.file_size_bytes,v_intent.mime_type,v_path,v_actor.id,now(),now(),1,
      p_material->>'status'='archived') returning * into v_material;
  else
    update app_private.materials set subject_id=v_subject_id,title=btrim(p_material->>'title'),
      description=coalesce(p_material->>'description',''),kind=p_material->>'kind',category=p_material->>'category',
      content_text=p_material->>'text',url=v_url,status=p_material->>'status',
      file_name=v_intent.file_name,file_size_bytes=v_intent.file_size_bytes,mime_type=v_intent.mime_type,
      storage_path=v_path,archived=p_material->>'status'='archived',version=version+1,updated_at=now()
    where id=v_id returning * into v_material;
  end if;
  if v_file then
    update app_private.material_uploads set state='committed',material_id=v_id where id=v_intent.id;
  end if;
  if v_old_path is not null and v_old_path is distinct from v_path then
    insert into app_private.material_file_cleanup(storage_path,reason) values (v_old_path,'replaced')
      on conflict (storage_path) do nothing;
  end if;
  v_result := jsonb_build_object('material',app_private.material_json(v_material));
  insert into app_private.academic_mutations(room_id,request_id,action,account_id,payload_hash,response)
    values (p_room_id,p_request_id,'upsert_material',v_actor.id,v_hash,v_result);
  return v_result;
end;
$$;

-- [prepare_academic_prerequisites] Stripped standalone COMMIT from 20261013122000_add_material_file.sql

-- <<<<< END CONSTITUENT: 20261013122000_add_material_file.sql <<<<<

-- >>>>> BEGIN CONSTITUENT: 20261023000000_academic_capabilities_reconcile.sql (sha256: 0cc8688b2fe9404664a80c86459df4d6354872826dfbd856308c68c3f4961bb3) >>>>>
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

-- [prepare_academic_prerequisites] Stripped standalone BEGIN from 20261023000000_academic_capabilities_reconcile.sql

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

-- [prepare_academic_prerequisites] Stripped standalone COMMIT from 20261023000000_academic_capabilities_reconcile.sql
-- <<<<< END CONSTITUENT: 20261023000000_academic_capabilities_reconcile.sql <<<<<

-- ============================================================================
-- Final commit of unified atomic prerequisite migration
-- ============================================================================
commit;
