-- Migration: 20261001220400_ai_gateway.sql
-- AI Gateway schema, key pooling, usage tracking, conversations, and human-in-the-loop proposals.
-- Applies server-side gate by default pending minor review and terms of service.
begin;

-- ============================================================================
-- 1. Provider Key Pool
-- ============================================================================
create table if not exists app_private.provider_key_pool (
  alias text primary key check (alias ~ '^[A-Za-z][A-Za-z0-9_-]{0,63}$'),
  owner_ref text not null check (owner_ref ~ '^[A-Za-z0-9_-]{1,128}$'),
  provider text not null default 'poe',
  active boolean not null default true,
  cooldown_until timestamptz,
  budget_exhausted boolean not null default false,
  last_used_at timestamptz,
  created_at timestamptz not null default clock_timestamp(),
  updated_at timestamptz not null default clock_timestamp()
);

-- ============================================================================
-- 2. AI Conversations
-- ============================================================================
create table if not exists app_private.ai_conversations (
  id uuid primary key default gen_random_uuid(),
  room_id uuid not null references app_private.rooms(id) on delete cascade,
  account_id uuid not null references app_private.accounts(id) on delete cascade,
  title text check (title is null or char_length(title) <= 200),
  created_at timestamptz not null default clock_timestamp(),
  updated_at timestamptz not null default clock_timestamp(),
  archived_at timestamptz
);
create index if not exists ai_conversations_account_room_idx on app_private.ai_conversations(account_id, room_id);

-- ============================================================================
-- 3. AI Messages
-- ============================================================================
create table if not exists app_private.ai_messages (
  id uuid primary key default gen_random_uuid(),
  conversation_id uuid not null references app_private.ai_conversations(id) on delete cascade,
  request_id uuid not null,
  role text not null check (role in ('system', 'user', 'assistant', 'tool')),
  content text check (content is null or char_length(content) <= 32768),
  tool_call_id text check (tool_call_id is null or char_length(tool_call_id) <= 128),
  tool_calls jsonb,
  model text not null default 'gpt-oss-20b-t',
  created_at timestamptz not null default clock_timestamp()
);
create index if not exists ai_messages_conversation_idx on app_private.ai_messages(conversation_id, created_at);
create index if not exists ai_messages_request_idx on app_private.ai_messages(request_id);

-- ============================================================================
-- 4. AI Write Proposals (Human Confirmation Required Outside Model)
-- ============================================================================
create table if not exists app_private.ai_proposals (
  id uuid primary key default gen_random_uuid(),
  room_id uuid not null references app_private.rooms(id) on delete cascade,
  account_id uuid not null references app_private.accounts(id) on delete cascade,
  request_id uuid not null,
  tool text not null check (char_length(tool) <= 64),
  arguments jsonb not null,
  confirmation_token_hash bytea not null check (octet_length(confirmation_token_hash) = 32),
  status text not null default 'pending' check (status in ('pending', 'confirmed', 'rejected', 'expired')),
  revision integer not null default 1 check (revision >= 1),
  expires_at timestamptz not null,
  confirmed_at timestamptz,
  created_at timestamptz not null default clock_timestamp()
);
create index if not exists ai_proposals_lookup_idx on app_private.ai_proposals(room_id, account_id, status);
create index if not exists ai_proposals_expires_idx on app_private.ai_proposals(expires_at) where status = 'pending';

-- ============================================================================
-- 5. AI Usage Tracking
-- ============================================================================
create table if not exists app_private.ai_usage (
  id uuid primary key default gen_random_uuid(),
  account_id uuid not null references app_private.accounts(id) on delete cascade,
  room_id uuid not null references app_private.rooms(id) on delete cascade,
  request_id uuid not null,
  model text not null default 'gpt-oss-20b-t',
  provider text not null default 'poe',
  alias text not null check (char_length(alias) <= 64),
  prompt_tokens integer not null default 0 check (prompt_tokens >= 0),
  completion_tokens integer not null default 0 check (completion_tokens >= 0),
  status integer not null default 200,
  created_at timestamptz not null default clock_timestamp()
);
create index if not exists ai_usage_account_idx on app_private.ai_usage(account_id, created_at);
create index if not exists ai_usage_room_idx on app_private.ai_usage(room_id, created_at);

-- ============================================================================
-- 6. RLS & Permissions
-- ============================================================================
alter table app_private.provider_key_pool enable row level security;
alter table app_private.ai_conversations enable row level security;
alter table app_private.ai_messages enable row level security;
alter table app_private.ai_proposals enable row level security;
alter table app_private.ai_usage enable row level security;

revoke all on app_private.provider_key_pool,
               app_private.ai_conversations,
               app_private.ai_messages,
               app_private.ai_proposals,
               app_private.ai_usage
  from public, anon, authenticated, service_role;

-- ============================================================================
-- 7. Security Definer RPCs
-- ============================================================================

-- Gate server-side: IA desabilitada globalmente por padrão enquanto pendente revisão de menores/termos
create or replace function public.ai_gate(p_session_token text, p_room_id uuid)
returns jsonb language plpgsql security definer
set search_path = pg_catalog, extensions, pg_temp as $$
declare
  v_account app_private.accounts;
begin
  v_account := app_private.session_account(p_session_token);
  if v_account.id is null then
    return null;
  end if;

  return jsonb_build_object(
    'enabled', false,
    'eligible', false,
    'tools_enabled', false,
    'images_enabled', false,
    'documents_enabled', false,
    'reason', 'ai_disabled'
  );
end;
$$;

create or replace function public.ai_pool_acquire(
  p_request_id uuid,
  p_aliases text[],
  p_reserve_units integer default 1
)
returns jsonb language plpgsql security definer
set search_path = pg_catalog, extensions, pg_temp as $$
declare
  v_alias text;
  v_owner_ref text;
  v_now timestamptz := clock_timestamp();
begin
  if p_request_id is null or p_aliases is null or array_length(p_aliases, 1) < 1 then
    return jsonb_build_object('error_code', 'invalid_request');
  end if;

  select p.alias, p.owner_ref
    into v_alias, v_owner_ref
    from app_private.provider_key_pool p
   where p.alias = any(p_aliases)
     and p.active = true
     and not p.budget_exhausted
     and (p.cooldown_until is null or p.cooldown_until <= v_now)
   order by coalesce(p.last_used_at, '1970-01-01'::timestamptz) asc
   limit 1
   for update skip locked;

  if v_alias is null then
    if exists (
      select 1 from app_private.provider_key_pool p
       where p.alias = any(p_aliases) and p.active = true and p.budget_exhausted
    ) then
      return jsonb_build_object('error_code', 'budget_exhausted');
    end if;
    if exists (
      select 1 from app_private.provider_key_pool p
       where p.alias = any(p_aliases) and p.active = true and p.cooldown_until > v_now
    ) then
      return jsonb_build_object('error_code', 'rate_limited');
    end if;
    return jsonb_build_object('error_code', 'no_eligible_key');
  end if;

  update app_private.provider_key_pool
     set last_used_at = v_now,
         updated_at = v_now
   where alias = v_alias;

  return jsonb_build_object('alias', v_alias, 'owner_ref', v_owner_ref);
end;
$$;

create or replace function public.ai_pool_report(
  p_request_id uuid,
  p_alias text,
  p_status integer,
  p_retry_after_seconds integer default null
)
returns jsonb language plpgsql security definer
set search_path = pg_catalog, extensions, pg_temp as $$
declare
  v_now timestamptz := clock_timestamp();
  v_cooldown timestamptz;
begin
  if p_request_id is null or p_alias is null or p_status is null then
    return jsonb_build_object('error_code', 'invalid_request');
  end if;

  if p_status = 429 then
    if p_retry_after_seconds is not null and p_retry_after_seconds > 0 then
      v_cooldown := v_now + (least(p_retry_after_seconds, 86400) || ' seconds')::interval;
    else
      v_cooldown := v_now + interval '60 seconds';
    end if;
  end if;

  update app_private.provider_key_pool
     set cooldown_until = case when p_status = 429 then v_cooldown else cooldown_until end,
         budget_exhausted = case when p_status = 402 then true else budget_exhausted end,
         active = case when p_status = 401 then false else active end,
         updated_at = v_now
   where alias = p_alias;

  return jsonb_build_object('ok', true);
end;
$$;

create or replace function public.ai_create_proposal(
  p_session_token text,
  p_room_id uuid,
  p_request_id uuid,
  p_proposal_id uuid,
  p_tool text,
  p_arguments jsonb,
  p_confirmation_token text
)
returns jsonb language plpgsql security definer
set search_path = pg_catalog, extensions, pg_temp as $$
declare
  v_account app_private.accounts;
  v_token_bytes bytea;
  v_hash bytea;
  v_now timestamptz := clock_timestamp();
  v_expires timestamptz := v_now + interval '15 minutes';
begin
  v_account := app_private.session_account(p_session_token);
  if v_account.id is null then return jsonb_build_object('error_code', 'invalid_session'); end if;

  if p_confirmation_token ~ '^[0-9a-fA-F]+$' and length(p_confirmation_token) % 2 = 0 then
    v_token_bytes := decode(p_confirmation_token, 'hex');
  else
    v_token_bytes := convert_to(p_confirmation_token, 'utf8');
  end if;
  v_hash := extensions.digest(v_token_bytes, 'sha256');

  insert into app_private.ai_proposals (
    id, room_id, account_id, request_id, tool, arguments, confirmation_token_hash, status, revision, expires_at, created_at
  ) values (
    p_proposal_id, p_room_id, v_account.id, p_request_id, p_tool, p_arguments, v_hash, 'pending', 1, v_expires, v_now
  );

  return jsonb_build_object('ok', true, 'proposal_id', p_proposal_id, 'expires_at', v_expires);
end;
$$;

create or replace function public.ai_confirm_proposal(
  p_session_token text,
  p_room_id uuid,
  p_proposal_id uuid,
  p_confirmation_token text
)
returns jsonb language plpgsql security definer
set search_path = pg_catalog, extensions, pg_temp as $$
declare
  v_account app_private.accounts;
  v_proposal app_private.ai_proposals;
  v_token_bytes bytea;
  v_hash bytea;
  v_now timestamptz := clock_timestamp();
begin
  v_account := app_private.session_account(p_session_token);
  if v_account.id is null then return jsonb_build_object('error_code', 'invalid_session'); end if;

  select * into v_proposal from app_private.ai_proposals
   where id = p_proposal_id and room_id = p_room_id
     for update;

  if v_proposal.id is null then
    return jsonb_build_object('error_code', 'proposal_not_found');
  end if;

  if v_proposal.status <> 'pending' then
    return jsonb_build_object('error_code', 'proposal_already_processed');
  end if;

  if v_proposal.expires_at <= v_now then
    update app_private.ai_proposals set status = 'expired' where id = v_proposal.id;
    return jsonb_build_object('error_code', 'proposal_expired');
  end if;

  if p_confirmation_token ~ '^[0-9a-fA-F]+$' and length(p_confirmation_token) % 2 = 0 then
    v_token_bytes := decode(p_confirmation_token, 'hex');
  else
    v_token_bytes := convert_to(p_confirmation_token, 'utf8');
  end if;
  v_hash := extensions.digest(v_token_bytes, 'sha256');

  if v_proposal.confirmation_token_hash <> v_hash then
    return jsonb_build_object('error_code', 'invalid_confirmation_token');
  end if;

  update app_private.ai_proposals
     set status = 'confirmed',
         confirmed_at = v_now
   where id = v_proposal.id;

  return jsonb_build_object(
    'status', 'confirmed',
    'proposal_id', v_proposal.id,
    'tool', v_proposal.tool,
    'arguments', v_proposal.arguments,
    'confirmed_at', v_now
  );
end;
$$;

grant execute on function public.ai_gate(text, uuid) to service_role;
grant execute on function public.ai_pool_acquire(uuid, text[], integer) to service_role;
grant execute on function public.ai_pool_report(uuid, text, integer, integer) to service_role;
grant execute on function public.ai_create_proposal(text, uuid, uuid, uuid, text, jsonb, text) to service_role;
grant execute on function public.ai_confirm_proposal(text, uuid, uuid, text) to service_role;

commit;
