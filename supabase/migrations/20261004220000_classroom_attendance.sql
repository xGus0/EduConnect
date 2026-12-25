-- Migration: 20261004220000_classroom_attendance.sql
-- Real classroom attendance schema, RLS policies, and RPCs for recording and querying attendance.

set search_path = pg_catalog, extensions, pg_temp;

-- 1. Attendance sessions table
create table if not exists app_private.attendance_sessions (
  id uuid primary key default gen_random_uuid(),
  room_id uuid not null references app_private.rooms(id) on delete cascade,
  subject_id uuid references app_private.subjects(id) on delete set null,
  session_date date not null,
  recorded_by uuid not null references app_private.accounts(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint attendance_session_unique unique (room_id, subject_id, session_date)
);

create index if not exists attendance_sessions_room_date_idx
  on app_private.attendance_sessions(room_id, session_date);

-- 2. Individual student attendance records table
create table if not exists app_private.attendance_records (
  session_id uuid not null references app_private.attendance_sessions(id) on delete cascade,
  account_id uuid not null references app_private.accounts(id) on delete cascade,
  status text not null check (status in ('present', 'absent', 'justified')),
  notes text check (notes is null or char_length(btrim(notes)) <= 240),
  created_at timestamptz not null default now(),
  primary key (session_id, account_id)
);

create index if not exists attendance_records_account_idx
  on app_private.attendance_records(account_id);

-- RLS security: defense in depth
alter table app_private.attendance_sessions enable row level security;
alter table app_private.attendance_records enable row level security;
revoke all on app_private.attendance_sessions, app_private.attendance_records from public, anon, authenticated;

-- 3. RPC: save_attendance
create or replace function public.save_attendance(
  p_session_token text,
  p_room_id uuid,
  p_subject_id uuid,
  p_date date,
  p_records jsonb
)
returns jsonb language plpgsql security definer
set search_path = pg_catalog, extensions, pg_temp as $$
declare
  v_actor app_private.accounts;
  v_session_id uuid;
  v_rec jsonb;
  v_target_account app_private.accounts;
  v_status text;
  v_notes text;
  v_present integer := 0;
  v_absent integer := 0;
  v_justified integer := 0;
begin
  v_actor := app_private.session_account(p_session_token);
  if v_actor.id is null then return null; end if;
  if p_room_id is null or p_date is null or p_records is null or jsonb_typeof(p_records) <> 'array' then
    return null;
  end if;

  -- Authorization check: must be developer or teacher/admin/leader/vice_leader in the room
  if v_actor.is_developer is not true and not exists (
    select 1 from app_private.room_members m
     where m.room_id = p_room_id and m.account_id = v_actor.id
       and m.role in ('admin', 'teacher', 'leader', 'vice_leader')
  ) then
    return null;
  end if;

  -- Upsert session
  insert into app_private.attendance_sessions
    (room_id, subject_id, session_date, recorded_by, updated_at)
  values
    (p_room_id, p_subject_id, p_date, v_actor.id, clock_timestamp())
  on conflict (room_id, subject_id, session_date)
  do update set
    recorded_by = v_actor.id,
    updated_at = clock_timestamp()
  returning id into v_session_id;

  -- Upsert records
  for v_rec in select * from jsonb_array_elements(p_records) loop
    select * into v_target_account from app_private.accounts
     where student_id = (v_rec->>'account_id')
        or id::text = (v_rec->>'account_id');

    if v_target_account.id is not null then
      v_status := coalesce(v_rec->>'status', 'absent');
      if v_status not in ('present', 'absent', 'justified') then
        v_status := 'absent';
      end if;
      v_notes := nullif(btrim(coalesce(v_rec->>'notes', '')), '');

      insert into app_private.attendance_records
        (session_id, account_id, status, notes)
      values
        (v_session_id, v_target_account.id, v_status, v_notes)
      on conflict (session_id, account_id)
      do update set
        status = excluded.status,
        notes = excluded.notes;

      if v_status = 'present' then v_present := v_present + 1;
      elsif v_status = 'absent' then v_absent := v_absent + 1;
      elsif v_status = 'justified' then v_justified := v_justified + 1;
      end if;
    end if;
  end loop;

  return jsonb_build_object(
    'session_id', v_session_id,
    'room_id', p_room_id,
    'subject_id', p_subject_id,
    'date', p_date,
    'present_count', v_present,
    'absent_count', v_absent,
    'justified_count', v_justified,
    'total_recorded', (v_present + v_absent + v_justified)
  );
end;
$$;

-- 4. RPC: get_room_attendance
create or replace function public.get_room_attendance(
  p_session_token text,
  p_room_id uuid,
  p_date date,
  p_subject_id uuid default null
)
returns jsonb language plpgsql security definer
set search_path = pg_catalog, extensions, pg_temp as $$
declare
  v_actor app_private.accounts;
  v_session_id uuid;
begin
  v_actor := app_private.session_account(p_session_token);
  if v_actor.id is null or p_room_id is null or p_date is null then return null; end if;

  -- Validate room membership or developer
  if v_actor.is_developer is not true and not exists (
    select 1 from app_private.room_members m
     where m.room_id = p_room_id and m.account_id = v_actor.id
  ) then
    return null;
  end if;

  select id into v_session_id from app_private.attendance_sessions
   where room_id = p_room_id
     and ((subject_id is null and p_subject_id is null) or subject_id = p_subject_id)
     and session_date = p_date;

  return jsonb_build_object(
    'room_id', p_room_id,
    'date', p_date,
    'session_id', v_session_id,
    'students', coalesce((
      select jsonb_agg(jsonb_build_object(
        'account_id', a.student_id,
        'name', a.full_name,
        'username', a.username,
        'email', a.delivery_email,
        'role', m.role,
        'status', r.status,
        'notes', r.notes
      ) order by a.full_name, a.student_id)
      from app_private.room_members m
      join app_private.accounts a on a.id = m.account_id
      left join app_private.attendance_records r
        on r.session_id = v_session_id and r.account_id = a.id
      where m.room_id = p_room_id
    ), '[]'::jsonb)
  );
end;
$$;

revoke all on function public.save_attendance(text, uuid, uuid, date, jsonb) from public, anon, authenticated;
grant execute on function public.save_attendance(text, uuid, uuid, date, jsonb) to service_role;

revoke all on function public.get_room_attendance(text, uuid, date, uuid) from public, anon, authenticated;
grant execute on function public.get_room_attendance(text, uuid, date, uuid) to service_role;
