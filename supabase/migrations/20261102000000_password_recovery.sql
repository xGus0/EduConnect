-- Migration: 20261102000000_password_recovery.sql
-- Password recovery with OTP 6-digits, 15min expiry, 3-attempt lockout,
-- single-use 64-hex reset token with 10min expiry, and session revocation.
-- Idempotent and replay-safe.

set search_path = pg_catalog, extensions, pg_temp;

-- 1. Table: app_private.password_recovery_codes
create table if not exists app_private.password_recovery_codes (
  id uuid primary key default gen_random_uuid(),
  account_id uuid not null references app_private.accounts(id) on delete cascade,
  code_hash text not null,
  attempts integer not null default 0 check (attempts >= 0 and attempts <= 3),
  reset_token_hash text,
  expires_at timestamptz not null,
  reset_expires_at timestamptz,
  used boolean not null default false,
  created_at timestamptz not null default clock_timestamp()
);

create index if not exists password_recovery_codes_account_id_idx
  on app_private.password_recovery_codes(account_id);

create index if not exists password_recovery_codes_reset_token_hash_idx
  on app_private.password_recovery_codes(reset_token_hash)
  where reset_token_hash is not null;

-- RLS & Security Grants
alter table app_private.password_recovery_codes enable row level security;
revoke all on app_private.password_recovery_codes from public, anon, authenticated, service_role;

-- 2. RPC: request_password_recovery
create or replace function public.request_password_recovery(
  p_identifier text,
  p_client_ip text default null
) returns jsonb
language plpgsql security definer
set search_path = pg_catalog, extensions, pg_temp as $$
declare
  v_account app_private.accounts;
  v_otp text;
  v_code_hash text;
  v_hourly_count integer;
  v_latest_created_at timestamptz;
begin
  -- Note on p_client_ip:
  -- Client IP rate-limiting cannot be safely enforced at the database level without
  -- a trusted gateway / reverse proxy validating headers (e.g. CF-Connecting-IP).
  -- In direct/untrusted networks, IPs can be spoofed or shared (NAT/campus).
  -- A defensive local throttling policy is enforced under the account row lock:
  -- 1) 60-second cooldown between recovery requests for the same account.
  -- 2) Quota ceiling of 5 recovery requests per rolling 1-hour window.
  -- Throttled requests return NULL to maintain an indistinguishable HTTP envelope,
  -- and do NOT invalidate any existing active recovery code.

  if p_identifier is null or char_length(btrim(p_identifier)) not between 3 and 254 then
    return null;
  end if;

  select * into v_account
    from app_private.accounts
   where (username_key = lower(btrim(p_identifier))
      or (username_key = 'gustavo' and lower(btrim(p_identifier)) = 'gustavohenderson')
      or lower(student_id) = lower(btrim(p_identifier))
      or lower(delivery_email) = lower(btrim(p_identifier)))
     and state = 'active'
   for update;

  if v_account.id is null or v_account.delivery_email is null then
    return null;
  end if;

  -- Defensive throttling under account lock:
  -- Check 60-second cooldown and 5-requests-per-hour quota (counting all issued codes)
  select count(*), max(created_at)
    into v_hourly_count, v_latest_created_at
    from app_private.password_recovery_codes
   where account_id = v_account.id
     and created_at >= clock_timestamp() - interval '1 hour';

  if v_latest_created_at is not null and v_latest_created_at > clock_timestamp() - interval '60 seconds' then
    return null;
  end if;

  if v_hourly_count >= 5 then
    return null;
  end if;

  -- Invalidate any pending active recovery codes for this account
  update app_private.password_recovery_codes
     set used = true
   where account_id = v_account.id
     and used = false;

  -- Generate secure 6-digit numeric OTP in Postgres and hash with salted bcrypt
  v_otp := lpad((100000 + (abs(('x' || encode(extensions.gen_random_bytes(4), 'hex'))::bit(31)::bigint) % 900000))::text, 6, '0');
  v_code_hash := extensions.crypt(v_otp, extensions.gen_salt('bf', 8));

  insert into app_private.password_recovery_codes (
    account_id,
    code_hash,
    attempts,
    expires_at,
    used
  ) values (
    v_account.id,
    v_code_hash,
    0,
    clock_timestamp() + interval '15 minutes',
    false
  );

  return jsonb_build_object(
    'ok', true,
    'email', v_account.delivery_email,
    'name', v_account.full_name,
    'otp', v_otp
  );
end;
$$;

revoke all on function public.request_password_recovery(text, text) from public, anon, authenticated;
grant execute on function public.request_password_recovery(text, text) to service_role;

-- 3. RPC: verify_recovery_code
create or replace function public.verify_recovery_code(
  p_identifier text,
  p_code text
) returns jsonb
language plpgsql security definer
set search_path = pg_catalog, extensions, pg_temp as $$
declare
  v_account app_private.accounts;
  v_rec app_private.password_recovery_codes;
  v_reset_token text;
  v_reset_hash text;
begin
  if p_identifier is null or char_length(btrim(p_identifier)) not between 3 and 254
     or p_code is null or btrim(p_code) !~ '^[0-9]{6}$' then
    return null;
  end if;

  select * into v_account
    from app_private.accounts
   where (username_key = lower(btrim(p_identifier))
      or (username_key = 'gustavo' and lower(btrim(p_identifier)) = 'gustavohenderson')
      or lower(student_id) = lower(btrim(p_identifier))
      or lower(delivery_email) = lower(btrim(p_identifier)))
     and state = 'active'
   for update;

  if v_account.id is null then
    return null;
  end if;

  select * into v_rec
    from app_private.password_recovery_codes
   where account_id = v_account.id
     and used = false
     and reset_token_hash is null
   order by created_at desc
   limit 1
   for update;

  if v_rec.id is null then
    return null;
  end if;

  if v_rec.expires_at <= clock_timestamp() then
    update app_private.password_recovery_codes set used = true where id = v_rec.id;
    return null;
  end if;

  if v_rec.attempts >= 3 then
    update app_private.password_recovery_codes set used = true where id = v_rec.id;
    return null;
  end if;

  if extensions.crypt(btrim(p_code), v_rec.code_hash) <> v_rec.code_hash then
    update app_private.password_recovery_codes
       set attempts = attempts + 1,
           used = case when attempts + 1 >= 3 then true else used end
     where id = v_rec.id;
    return null;
  end if;

  -- Success: generate single-use 64-hex reset token and store SHA-256 hash
  v_reset_token := encode(extensions.gen_random_bytes(32), 'hex');
  v_reset_hash := encode(extensions.digest(decode(v_reset_token, 'hex'), 'sha256'), 'hex');

  update app_private.password_recovery_codes
     set reset_token_hash = v_reset_hash,
         reset_expires_at = clock_timestamp() + interval '10 minutes'
   where id = v_rec.id;

  return jsonb_build_object('ok', true, 'reset_token', v_reset_token);
end;
$$;

revoke all on function public.verify_recovery_code(text, text) from public, anon, authenticated;
grant execute on function public.verify_recovery_code(text, text) to service_role;

-- 4. RPC: reset_password_with_token
create or replace function public.reset_password_with_token(
  p_reset_token text,
  p_password text
) returns jsonb
language plpgsql security definer
set search_path = pg_catalog, extensions, pg_temp as $$
declare
  v_rec app_private.password_recovery_codes;
  v_token_hash text;
  v_account_id uuid;
  v_account app_private.accounts;
begin
  if p_reset_token is null or p_reset_token !~ '^[0-9a-f]{64}$'
     or p_password is null or char_length(p_password) < 12 or octet_length(p_password) > 72 then
    return null;
  end if;

  v_token_hash := encode(extensions.digest(decode(lower(p_reset_token), 'hex'), 'sha256'), 'hex');

  -- Lock order uniformization:
  -- Find account_id first without locking, then lock app_private.accounts FOR UPDATE,
  -- and finally lock app_private.password_recovery_codes FOR UPDATE.
  -- This matches the lock acquisition order in request/verify (accounts -> recovery),
  -- preventing cross-transaction deadlocks.
  select account_id into v_account_id
    from app_private.password_recovery_codes
   where reset_token_hash = v_token_hash
     and used = false;

  if v_account_id is null then
    return null;
  end if;

  select * into v_account
    from app_private.accounts
   where id = v_account_id
     and state = 'active'
   for update;

  if v_account.id is null then
    return null;
  end if;

  -- Re-query and lock the recovery row after acquiring account lock,
  -- ensuring it was not consumed or invalidated concurrently.
  select * into v_rec
    from app_private.password_recovery_codes
   where reset_token_hash = v_token_hash
     and account_id = v_account.id
     and used = false
   for update;

  if v_rec.id is null then
    return null;
  end if;

  if v_rec.reset_expires_at is null or v_rec.reset_expires_at <= clock_timestamp() then
    update app_private.password_recovery_codes set used = true where id = v_rec.id;
    return null;
  end if;

  -- Consume token immediately to prevent replay
  update app_private.password_recovery_codes set used = true where id = v_rec.id;

  -- Update password hash (trigger accounts_revoke_sessions_v2 revokes session families)
  update app_private.accounts
     set password_hash = extensions.crypt(p_password, extensions.gen_salt('bf', 12))
   where id = v_account.id;

  -- Delete all sessions for this account
  delete from app_private.sessions where account_id = v_account.id;

  return jsonb_build_object('ok', true);
end;
$$;

revoke all on function public.reset_password_with_token(text, text) from public, anon, authenticated;
grant execute on function public.reset_password_with_token(text, text) to service_role;
