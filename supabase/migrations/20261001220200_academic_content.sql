-- Migration 20261001220200_academic_content.sql
-- Academic content schema and RPCs backing educonnect-academic Edge Function.
-- Completely preserves existing rooms, subjects, sessions and account models.
begin;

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

commit;
