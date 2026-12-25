-- Migration: 20261026000000_calendar_approvals.sql
-- Multi-approver calendar approval workflow for room academic calendars.
-- Roles authorized: admin, leader, vice, committee (derived via public.room_capabilities).
-- Security model: app_private tables revoked from public/anon/authenticated; access exclusively via SECURITY DEFINER RPCs.

begin;

-- ============================================================================
-- 1. Schema: app_private.calendar_candidates & app_private.calendar_approvals
-- ============================================================================

create table if not exists app_private.calendar_candidates (
  candidate_hash char(64) primary key,
  room_id uuid not null references app_private.rooms(id),
  payload jsonb not null,
  ready_count int not null default 0,
  pending_count int not null default 0,
  canonical_event_hash char(64) not null,
  status text not null default 'pending_review'
    check (status in ('pending_review','approved','expired')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists calendar_candidates_room_id_created_at_idx
  on app_private.calendar_candidates(room_id, created_at desc);

create table if not exists app_private.calendar_approvals (
  candidate_hash char(64) not null references app_private.calendar_candidates(candidate_hash) on delete cascade,
  room_id uuid not null,
  approver_account_id uuid not null references app_private.accounts(id),
  approver_name text not null,
  approver_role text not null,
  approved_at timestamptz not null default now(),
  evidence text,
  primary key (candidate_hash, approver_account_id)
);

create index if not exists calendar_approvals_candidate_hash_idx
  on app_private.calendar_approvals(candidate_hash);

create index if not exists calendar_approvals_room_id_idx
  on app_private.calendar_approvals(room_id);

-- Restrict direct access exclusively to service_role; no access from public, anon, authenticated
revoke all on table app_private.calendar_candidates, app_private.calendar_approvals from public, anon, authenticated;
grant select, insert, update, delete on table app_private.calendar_candidates, app_private.calendar_approvals to service_role;


-- ============================================================================
-- 2. RPC: public.calendar_approve_candidate
-- ============================================================================

create or replace function public.calendar_approve_candidate(
  p_session_token text,
  p_room_id uuid,
  p_candidate_hash char(64),
  p_evidence text default null
) returns jsonb language plpgsql security definer
set search_path = pg_catalog, extensions, pg_temp as $$
declare
  v_actor app_private.accounts;
  v_caps jsonb;
  v_role text;
  v_approval app_private.calendar_approvals;
  v_approvers jsonb;
  v_count int;
begin
  if p_session_token is null or p_room_id is null or p_candidate_hash is null then
    return jsonb_build_object('error', 'invalid_arguments');
  end if;

  v_actor := app_private.session_account(p_session_token);
  if v_actor.id is null then
    return null;
  end if;

  v_caps := public.room_capabilities(p_session_token, p_room_id, null);
  if v_caps is null then
    return jsonb_build_object('error', 'forbidden');
  end if;

  v_role := v_caps->>'room_role';
  if v_role is null or v_role not in ('admin', 'leader', 'vice', 'committee') then
    return jsonb_build_object('error', 'forbidden');
  end if;

  if not exists (
    select 1 from app_private.calendar_candidates
    where candidate_hash = p_candidate_hash and room_id = p_room_id
  ) then
    return jsonb_build_object('error', 'not_found');
  end if;

  insert into app_private.calendar_approvals (
    candidate_hash,
    room_id,
    approver_account_id,
    approver_name,
    approver_role,
    approved_at,
    evidence
  ) values (
    p_candidate_hash,
    p_room_id,
    v_actor.id,
    v_actor.full_name,
    v_role,
    clock_timestamp(),
    p_evidence
  )
  on conflict (candidate_hash, approver_account_id) do nothing;

  select * into v_approval
  from app_private.calendar_approvals
  where candidate_hash = p_candidate_hash and approver_account_id = v_actor.id;

  select
    coalesce(jsonb_agg(
      jsonb_build_object(
        'name', approver_name,
        'role', approver_role,
        'at', approved_at,
        'approved_at', approved_at
      ) order by approved_at asc
    ), '[]'::jsonb),
    count(*)
  into v_approvers, v_count
  from app_private.calendar_approvals
  where candidate_hash = p_candidate_hash;

  return jsonb_build_object(
    'ok', true,
    'approver', jsonb_build_object(
      'name', v_approval.approver_name,
      'role', v_approval.approver_role,
      'at', v_approval.approved_at,
      'approved_at', v_approval.approved_at
    ),
    'tally', jsonb_build_object(
      'approvers', v_approvers,
      'count', v_count,
      'authorized', true
    )
  );
end;
$$;

revoke all on function public.calendar_approve_candidate(text, uuid, char(64), text) from public, anon, authenticated;
grant execute on function public.calendar_approve_candidate(text, uuid, char(64), text) to service_role;


-- ============================================================================
-- 3. RPC: public.calendar_candidate_review
-- ============================================================================

create or replace function public.calendar_candidate_review(
  p_session_token text,
  p_room_id uuid
) returns jsonb language plpgsql security definer
set search_path = pg_catalog, extensions, pg_temp as $$
declare
  v_actor app_private.accounts;
  v_caps jsonb;
  v_role text;
  v_cand app_private.calendar_candidates;
  v_approvers jsonb := '[]'::jsonb;
  v_count int := 0;
  v_candidate_json jsonb := null;
begin
  if p_session_token is null or p_room_id is null then
    return null;
  end if;

  v_actor := app_private.session_account(p_session_token);
  if v_actor.id is null then
    return null;
  end if;

  v_caps := public.room_capabilities(p_session_token, p_room_id, null);
  if v_caps is null then
    return jsonb_build_object('error', 'forbidden');
  end if;

  v_role := v_caps->>'room_role';
  if v_role is null or v_role not in ('admin', 'leader', 'vice', 'committee') then
    return jsonb_build_object('error', 'forbidden');
  end if;

  select * into v_cand
  from app_private.calendar_candidates
  where room_id = p_room_id
  order by created_at desc
  limit 1;

  if v_cand.candidate_hash is not null then
    select
      coalesce(jsonb_agg(
        jsonb_build_object(
          'name', approver_name,
          'role', approver_role,
          'at', approved_at,
          'approved_at', approved_at
        ) order by approved_at asc
      ), '[]'::jsonb),
      count(*)
    into v_approvers, v_count
    from app_private.calendar_approvals
    where candidate_hash = v_cand.candidate_hash;

    v_candidate_json := jsonb_build_object(
      'hash', v_cand.candidate_hash,
      'candidate_hash', v_cand.candidate_hash,
      'ready_count', v_cand.ready_count,
      'pending_count', v_cand.pending_count,
      'payload', v_cand.payload,
      'canonical_event_hash', v_cand.canonical_event_hash,
      'status', v_cand.status,
      'created_at', v_cand.created_at,
      'updated_at', v_cand.updated_at
    );
  end if;

  return jsonb_build_object(
    'candidate', v_candidate_json,
    'approvers', v_approvers,
    'tally', jsonb_build_object(
      'approvers', v_approvers,
      'count', v_count,
      'authorized', true
    ),
    'authorized', true,
    'role', v_role
  );
end;
$$;

revoke all on function public.calendar_candidate_review(text, uuid) from public, anon, authenticated;
grant execute on function public.calendar_candidate_review(text, uuid) to service_role;

commit;
