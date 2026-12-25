-- Migration: 20261025020000_secure_activities_feed.sql
-- Description: Enable RLS and revoke public/anon access from public.atividades legacy table.
-- Provide authenticated, strictly authorized RPC public.academic_list_activities.
--
-- ============================================================================
-- COORDINATED DEPLOYMENT NOTICE & OPERATIONAL IMPACT
-- ============================================================================
-- COORDINATED CUTOVER REQUIRED (not a deployment authorization):
-- This file both creates the RPC and revokes legacy access, so deploying the Edge
-- Function first alone cannot work. Before production, split/review the additive RPC
-- rollout separately from the access-revocation cutover. Validate authenticated
-- clients against that RPC, distribute the updated app, then revoke legacy access.
-- Unupdated APKs will lose their feed at cutover; plan that explicitly.
--
-- IMPACT ON OLDER APKS / LEGACY CLIENTS:
-- The legacy client queried public.atividades directly via Supabase PostgREST with the
-- anonymous public key. Because RLS was previously disabled and SELECT was granted to anon,
-- this exposed all 64 rows of activities globally without classroom isolation.
-- Revoking SELECT from anon and authenticated will immediately cause direct queries from
-- un-updated older APKs to fail with permission denied (HTTP 401/403).
-- Backwards compatibility for older APK versions is NOT possible without maintaining an
-- unauthenticated proxy or auth gateway. Because direct anonymous access is the exact
-- vulnerability being eliminated, older APKs must be updated to the authenticated version.
-- ============================================================================

set search_path = pg_catalog, extensions, pg_temp;

-- 1. Prerequisite verification: verify public.atividades exists
-- Production migrations must not invent synthetic mock tables; fail clearly if missing.
do $$
begin
  if not exists (
    select 1 from pg_tables where schemaname = 'public' and tablename = 'atividades'
  ) then
    raise exception 'Prerequisite table public.atividades does not exist. Cannot apply 20261025020000_secure_activities_feed.sql without base table.';
  end if;
end $$;

-- 2. Audit existing policies: abort if an uncovered permissive policy exists for public or anon
do $$
declare
  v_pol record;
begin
  for v_pol in (
    select policyname from pg_policies
    where schemaname = 'public' and tablename = 'atividades'
      and (roles @> array['anon']::name[] or roles @> array['public']::name[])
  ) loop
    raise exception 'Uncovered permissive policy found on public.atividades: %', v_pol.policyname;
  end loop;
end $$;

-- 3. Enable Row Level Security (RLS) on public.atividades (idempotent)
alter table public.atividades enable row level security;

-- 4. Revoke direct SELECT and mutation privileges from anon, authenticated, and public
revoke all on table public.atividades from anon, authenticated, public;

-- 5. Grant SELECT strictly to service_role (used by backend/Edge Functions)
grant select on table public.atividades to service_role;

-- 6. Create RPC: public.academic_list_activities
-- Strict SECURITY DEFINER function requiring valid opaque session token.
-- Validates actor room membership and capabilities.
-- Filters strictly by exact room UUID prefix in caminho and verifies subject_id belongs to the room.
-- Rejects forged and contradictory subject IDs.
-- Returns strictly whitelisted fields: id, subject_id, disciplina, titulo, data, caminho, created_at.
-- Never exposes hash, internal tokens or file secrets.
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
  -- Global developer or admin access does NOT bypass room association unless room_capabilities allows it.
  if not (
    exists (select 1 from app_private.room_members rm where rm.room_id = p_room_id and rm.account_id = v_actor.id)
    or exists (select 1 from app_private.room_educators re where re.room_id = p_room_id and re.account_id = v_actor.id)
    or exists (select 1 from app_private.room_role_grants rrg where rrg.room_id = p_room_id and rrg.account_id = v_actor.id)
  ) then
    return null;
  end if;

  -- 6. Bound limit to <= 8 (default 8, min 1, max 8)
  v_limit := least(greatest(coalesce(p_limit, 8), 1), 8);

  -- 7. Query activities strictly belonging to this room:
  -- - caminho must have exact room UUID prefix: '<room_id>/%'
  -- - subject_id must be non-null and belong to p_room_id in app_private.subjects
  -- - If second segment of caminho is a UUID, it must equal subject_id (no contradictory path)
  -- - Server-side sorted: created_at desc, id desc
  -- - Bounded limit <= 8
  -- - Output whitelist only: id, subject_id, disciplina, titulo, data, caminho, created_at
  -- - Never return hash or storage secrets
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
        when date_part('microsecond', q.created_at) = 0 then to_char(q.created_at at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"')
        else to_char(q.created_at at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.US"Z"')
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
        or split_part(a.caminho, '/', 2)::uuid = a.subject_id
      )
    order by a.created_at desc, a.id desc
    limit v_limit
  ) q;

  return jsonb_build_object('atividades', v_rows);
end;
$$;

-- 7. Grant execution privileges on RPC strictly to service_role; revoke from public/anon/authenticated
revoke all on function public.academic_list_activities(text, uuid, integer) from public, anon, authenticated;
grant execute on function public.academic_list_activities(text, uuid, integer) to service_role;
