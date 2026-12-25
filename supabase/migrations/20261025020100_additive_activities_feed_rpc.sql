-- Migration: 20261025020100_additive_activities_feed_rpc.sql
-- Description: Additive rollout of academic_list_activities RPC.
-- IMPORTANT: Does NOT revoke anon access or enable RLS on public.atividades yet.
-- This ensures un-updated 1.6 clients continue functioning until 1.7.0+10 is published.
set search_path = pg_catalog, extensions, pg_temp;

-- 1. Prerequisite verification
do $$
begin
  if not exists (
    select 1 from pg_tables where schemaname = 'public' and tablename = 'atividades'
  ) then
    raise exception 'Prerequisite table public.atividades does not exist.';
  end if;
end $$;

-- 2. Create RPC: public.academic_list_activities
-- Strict SECURITY DEFINER function requiring valid opaque session token.
-- Validates actor room membership and capabilities.
-- Filters strictly by exact room UUID prefix in caminho and verifies subject_id belongs to the room.
-- Safe string comparison (no dangerous UUID casts that can throw on malformed paths).
-- Returns strictly whitelisted fields: id, subject_id, disciplina, titulo, data, caminho, created_at.
create or replace function public.academic_list_activities(
  p_session_token text,
  p_room_id uuid,
  p_limit int default 8
) returns jsonb language plpgsql security definer
set search_path = pg_catalog, extensions, pg_temp as $$
declare
  v_actor app_private.accounts;
  v_caps jsonb;
  v_limit int;
  v_rows jsonb;
begin
  -- 1. Validate inputs
  if p_session_token is null or p_session_token !~ '^[0-9a-f]{64}$' then
    return null;
  end if;
  if p_room_id is null then
    return null;
  end if;

  -- 2. Authenticate session opaquely (never trust auth.uid() or client JWT)
  v_actor := app_private.session_account(p_session_token);
  if v_actor.id is null then
    return null;
  end if;

  -- 3. Verify room exists
  if not exists (select 1 from app_private.rooms where id = p_room_id) then
    return null;
  end if;

  -- 4. Evaluate room capabilities
  v_caps := public.room_capabilities(p_session_token, p_room_id, null);
  if v_caps is null or (v_caps->>'can_read')::boolean is not true then
    return null;
  end if;

  -- 5. Strict room association boundary:
  -- The actor must be a real member, educator, or role grant holder for this room.
  if not (
    exists (select 1 from app_private.room_members rm where rm.room_id = p_room_id and rm.account_id = v_actor.id)
    or exists (select 1 from app_private.room_educators re where re.room_id = p_room_id and re.account_id = v_actor.id)
    or exists (select 1 from app_private.room_role_grants rrg where rrg.room_id = p_room_id and rrg.account_id = v_actor.id)
  ) then
    return null;
  end if;

  -- 6. Bound limit to <= 8 (default 8, min 1, max 8)
  v_limit := least(greatest(coalesce(p_limit, 8), 1), 8);

  -- 7. Query activities strictly belonging to this room
  -- Safe comparison: split_part(a.caminho, '/', 2) = a.subject_id::text avoids cast errors
  select coalesce(jsonb_agg(
    jsonb_build_object(
      'id', q.id,
      'subject_id', q.subject_id,
      'disciplina', q.disciplina,
      'titulo', q.titulo,
      'data', q.data,
      'caminho', q.caminho,
      'created_at', case
        when q.created_at is null then null
        when date_part('microsecond', q.created_at) = 0 then replace(to_char(q.created_at at time zone 'UTC', 'YYYY-MM-DD HH24:MI:SS'), ' ', 'T') || 'Z'
        else replace(to_char(q.created_at at time zone 'UTC', 'YYYY-MM-DD HH24:MI:SS.US'), ' ', 'T') || 'Z'
      end
    )
  ), '[]'::jsonb)
  into v_rows
  from (
    select a.id, a.subject_id, a.disciplina, a.titulo, a.data, a.caminho, a.created_at
    from public.atividades a
    join app_private.subjects s on s.id = a.subject_id and s.room_id = p_room_id
    where a.caminho like (p_room_id::text || '/%')
      and a.subject_id is not null
      and (
        split_part(a.caminho, '/', 2) !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$'
        or split_part(a.caminho, '/', 2) = a.subject_id::text
      )
    order by a.created_at desc, a.id desc
    limit v_limit
  ) q;

  return jsonb_build_object('atividades', v_rows);
end;
$$;

-- 3. Grant execution privileges on RPC strictly to service_role; revoke from public/anon/authenticated
revoke all on function public.academic_list_activities(text, uuid, integer) from public, anon, authenticated;
grant execute on function public.academic_list_activities(text, uuid, integer) to service_role;
