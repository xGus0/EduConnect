-- Migration: 20261004220100_student_notifications.sql
-- Direct notifications for students sent by teachers, leaders, vice-leaders, administrators, or developers.

set search_path = pg_catalog, extensions, pg_temp;

create table if not exists app_private.student_notifications (
  id uuid primary key default gen_random_uuid(),
  room_id uuid references app_private.rooms(id) on delete cascade,
  sender_id uuid not null references app_private.accounts(id) on delete cascade,
  target_account_id uuid not null references app_private.accounts(id) on delete cascade,
  title text not null check (char_length(btrim(title)) between 1 and 160),
  body text not null check (char_length(btrim(body)) between 1 and 2000),
  urgency text not null default 'normal' check (urgency in ('normal', 'important', 'urgent')),
  is_read boolean not null default false,
  created_at timestamptz not null default now()
);

create index if not exists student_notifications_target_idx
  on app_private.student_notifications(target_account_id, is_read, created_at desc);

alter table app_private.student_notifications enable row level security;
revoke all on app_private.student_notifications from public, anon, authenticated;

-- RPC: send_student_notification
create or replace function public.send_student_notification(
  p_session_token text,
  p_room_id uuid,
  p_target_student_id text,
  p_title text,
  p_body text,
  p_urgency text default 'normal'
)
returns jsonb language plpgsql security definer
set search_path = pg_catalog, extensions, pg_temp as $$
declare
  v_sender app_private.accounts;
  v_target app_private.accounts;
  v_notif_id uuid;
  v_urgency text;
begin
  v_sender := app_private.session_account(p_session_token);
  if v_sender.id is null or p_room_id is null or p_target_student_id is null
     or p_title is null or p_body is null then
    return null;
  end if;

  -- Validate sender role: developer, or admin/teacher/leader/vice_leader in the room
  if v_sender.is_developer is not true and not exists (
    select 1 from app_private.room_members m
     where m.room_id = p_room_id and m.account_id = v_sender.id
       and m.role in ('admin', 'teacher', 'leader', 'vice_leader')
  ) then
    return null;
  end if;

  -- Resolve target student
  select * into v_target from app_private.accounts
   where student_id = p_target_student_id
      or username_key = lower(p_target_student_id)
      or lower(delivery_email) = lower(p_target_student_id)
      or id::text = p_target_student_id;

  if v_target.id is null then return null; end if;

  v_urgency := coalesce(p_urgency, 'normal');
  if v_urgency not in ('normal', 'important', 'urgent') then
    v_urgency := 'normal';
  end if;

  insert into app_private.student_notifications
    (room_id, sender_id, target_account_id, title, body, urgency)
  values
    (p_room_id, v_sender.id, v_target.id, btrim(p_title), btrim(p_body), v_urgency)
  returning id into v_notif_id;

  return jsonb_build_object(
    'id', v_notif_id,
    'room_id', p_room_id,
    'target_student_id', v_target.student_id,
    'target_name', v_target.full_name,
    'title', btrim(p_title),
    'urgency', v_urgency,
    'created_at', clock_timestamp()
  );
end;
$$;

-- RPC: list_student_notifications
create or replace function public.list_student_notifications(
  p_session_token text,
  p_unread_only boolean default false
)
returns jsonb language plpgsql security definer
set search_path = pg_catalog, extensions, pg_temp as $$
declare
  v_actor app_private.accounts;
begin
  v_actor := app_private.session_account(p_session_token);
  if v_actor.id is null then return null; end if;

  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', n.id,
      'room_id', n.room_id,
      'title', n.title,
      'body', n.body,
      'urgency', n.urgency,
      'is_read', n.is_read,
      'created_at', n.created_at,
      'sender_name', s.full_name
    ) order by n.created_at desc)
    from app_private.student_notifications n
    join app_private.accounts s on s.id = n.sender_id
    where n.target_account_id = v_actor.id
      and (p_unread_only is not true or n.is_read is false)
  ), '[]'::jsonb);
end;
$$;

revoke all on function public.send_student_notification(text, uuid, text, text, text, text) from public, anon, authenticated;
grant execute on function public.send_student_notification(text, uuid, text, text, text, text) to service_role;

revoke all on function public.list_student_notifications(text, boolean) from public, anon, authenticated;
grant execute on function public.list_student_notifications(text, boolean) to service_role;
