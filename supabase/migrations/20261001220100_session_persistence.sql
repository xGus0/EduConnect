-- Persistent opaque sessions. Apply only through a reviewed privileged migration.
-- No remote apply/deploy is performed by the local behavioral test runner.
-- Legacy login/activation/identity/classroom RPCs are intentionally not recreated.
-- pgcrypto must already be installed in extensions by new_auth.sql.
begin;

create table app_private.session_families (
  id uuid primary key default gen_random_uuid(),
  account_id uuid not null references app_private.accounts(id) on delete cascade,
  issued_at timestamptz not null,
  idle_expires_at timestamptz not null,
  absolute_expires_at timestamptz not null,
  revoked_at timestamptz,
  revocation_reason text,
  check (issued_at < idle_expires_at and idle_expires_at <= absolute_expires_at)
);
create index session_families_account_id_idx on app_private.session_families(account_id);

create table app_private.session_refresh_tokens (
  token_hash bytea primary key check (octet_length(token_hash)=32),
  family_id uuid not null references app_private.session_families(id) on delete cascade,
  issued_at timestamptz not null,
  expires_at timestamptz not null,
  used_at timestamptz,
  request_id_hash bytea check (request_id_hash is null or octet_length(request_id_hash)=32),
  response_ciphertext bytea,
  retry_until timestamptz
);
create index session_refresh_tokens_family_id_idx on app_private.session_refresh_tokens(family_id);
create index session_refresh_tokens_retry_until_idx on app_private.session_refresh_tokens(retry_until)
  where response_ciphertext is not null;
alter table app_private.sessions add column family_id uuid
  references app_private.session_families(id) on delete cascade;
create index app_sessions_family_id_idx on app_private.sessions(family_id) where family_id is not null;

alter table app_private.session_families enable row level security;
alter table app_private.session_refresh_tokens enable row level security;
revoke all on schema app_private from public, anon, authenticated, service_role;
revoke all on app_private.session_families, app_private.session_refresh_tokens, app_private.sessions
  from public, anon, authenticated, service_role;

-- Every legacy privileged RPC continues to use this one authorization seam.
create or replace function app_private.session_account(p_token text)
returns app_private.accounts language plpgsql security definer
set search_path = pg_catalog, extensions, pg_temp as $$
declare v_account app_private.accounts; v_now timestamptz := clock_timestamp();
begin
  if p_token is null or p_token !~ '^[0-9a-f]{64}$' then return null; end if;
  select a.* into v_account
    from app_private.sessions s join app_private.accounts a on a.id=s.account_id
      left join app_private.session_families f on f.id=s.family_id
    where s.token_hash=extensions.digest(decode(p_token,'hex'),'sha256')
      and s.expires_at > v_now and a.state='active'
      and (s.family_id is null or
        (f.account_id=a.id and f.revoked_at is null
         and f.idle_expires_at > v_now and f.absolute_expires_at > v_now));
  return v_account;
end;
$$;

-- Bounded, nonblocking cleanup also covers devices that never retry/refresh again.
-- Keep the used-token and request hashes as replay evidence, not their encrypted payload.
create function app_private.cleanup_session_retry_v2()
returns void language sql security definer
set search_path = pg_catalog, extensions, pg_temp as $$
  with expired as materialized (
    select token_hash from app_private.session_refresh_tokens
      where response_ciphertext is not null and retry_until <= clock_timestamp()
      order by retry_until limit 100 for update skip locked
  )
  update app_private.session_refresh_tokens r set response_ciphertext=null,retry_until=null
    from expired e where r.token_hash=e.token_hash;
$$;
revoke all on function app_private.cleanup_session_retry_v2() from public, anon, authenticated, service_role;

-- Called with the account locked by the wrapper; never expose internal minting.
create function app_private.issue_session_family_v2(p_account_id uuid)
returns jsonb language plpgsql security definer
set search_path = pg_catalog, extensions, pg_temp as $$
declare
  v_account app_private.accounts;
  v_family uuid := gen_random_uuid();
  v_now timestamptz := clock_timestamp();
  v_access text := encode(extensions.gen_random_bytes(32),'hex');
  v_refresh text := encode(extensions.gen_random_bytes(32),'hex');
begin
  select * into v_account from app_private.accounts where id=p_account_id for update;
  if v_account.id is null or v_account.state <> 'active' then return null; end if;
  insert into app_private.session_families(id,account_id,issued_at,idle_expires_at,absolute_expires_at)
    values(v_family,v_account.id,v_now,v_now+interval '30 days',v_now+interval '90 days');
  insert into app_private.sessions(token_hash,account_id,issued_at,expires_at,family_id)
    values(extensions.digest(decode(v_access,'hex'),'sha256'),v_account.id,v_now,v_now+interval '15 minutes',v_family);
  insert into app_private.session_refresh_tokens(token_hash,family_id,issued_at,expires_at)
    values(extensions.digest(decode(v_refresh,'hex'),'sha256'),v_family,v_now,v_now+interval '30 days');
  -- Cleanup is last: do not hold unrelated refresh locks while later waiting on account/family locks.
  perform app_private.cleanup_session_retry_v2();
  return jsonb_build_object('session_token',v_access,'expires_at',v_now+interval '15 minutes',
    'refresh_token',v_refresh,'refresh_expires_at',v_now+interval '30 days',
    'session_expires_at',v_now+interval '90 days',
    'account',jsonb_build_object('id',v_account.student_id,'username',v_account.username,
      'name',v_account.full_name,'role',v_account.role,'is_developer',v_account.is_developer));
end;
$$;

create function public.login_session_v2(p_identifier text,p_password text)
returns jsonb language plpgsql security definer
set search_path = pg_catalog, extensions, pg_temp as $$
declare v_legacy jsonb; v_account_id uuid; v_account app_private.accounts; v_scope text;
begin
  if p_identifier is null or char_length(p_identifier) not between 3 and 40 or p_password is null then return null; end if;
  select id into v_account_id from app_private.accounts
    where username_key=lower(p_identifier) or lower(student_id)=lower(p_identifier);
  -- Legacy consume_attempt takes the advisory scope lock BEFORE its session FK
  -- takes an account lock. Preserve that order to avoid legacy/v2 login deadlocks.
  v_scope := case when v_account_id is not null then 'login:account:'||v_account_id::text
                  else 'login:unknown:'||lower(p_identifier) end;
  perform pg_advisory_xact_lock(hashtextextended(v_scope,0));
  if v_account_id is not null then
    select * into v_account from app_private.accounts where id=v_account_id for update;
    if v_account.id is null then return null; end if;
    -- Use the same canonical account even if a username changes while waiting.
    v_legacy := public.login(v_account.student_id,p_password);
  else
    v_legacy := public.login(p_identifier,p_password);
  end if;
  if v_legacy is null then return null; end if;
  delete from app_private.sessions
    where token_hash=extensions.digest(decode(v_legacy->>'session_token','hex'),'sha256')
    returning account_id into v_account_id;
  return app_private.issue_session_family_v2(v_account_id);
end;
$$;

revoke all on function app_private.session_account(text), app_private.issue_session_family_v2(uuid)
  from public, anon, authenticated, service_role;
revoke all on function public.login_session_v2(text,text) from public, anon, authenticated;
grant execute on function public.login_session_v2(text,text) to service_role;

create function public.exchange_session_v2(p_session_token text)
returns jsonb language plpgsql security definer
set search_path = pg_catalog, extensions, pg_temp as $$
declare v_hash bytea; v_session app_private.sessions; v_account app_private.accounts;
begin
  if p_session_token is null or p_session_token !~ '^[0-9a-f]{64}$' then
    return jsonb_build_object('error_code','session_invalid');
  end if;
  v_hash := extensions.digest(decode(p_session_token,'hex'),'sha256');
  select a.* into v_account from app_private.accounts a
    join app_private.sessions s on s.account_id=a.id where s.token_hash=v_hash for update of a;
  select * into v_session from app_private.sessions where token_hash=v_hash for update;
  if v_session.account_id is null or v_session.family_id is not null then
    return jsonb_build_object('error_code','session_invalid');
  end if;
  if v_account.state <> 'active' then return jsonb_build_object('error_code','session_revoked'); end if;
  if v_session.expires_at <= clock_timestamp() then return jsonb_build_object('error_code','session_expired'); end if;
  delete from app_private.sessions where token_hash=v_hash;
  return app_private.issue_session_family_v2(v_account.id);
end;
$$;
revoke all on function public.exchange_session_v2(text) from public, anon, authenticated;
grant execute on function public.exchange_session_v2(text) to service_role;

create function public.refresh_session_v2(p_refresh_token text,p_request_id text)
returns jsonb language plpgsql security definer
set search_path = pg_catalog, extensions, pg_temp as $$
declare
  v_hash bytea; v_request_hash bytea; v_family_id uuid; v_account_id uuid;
  v_account app_private.accounts; v_family app_private.session_families;
  v_refresh_row app_private.session_refresh_tokens;
  v_now timestamptz; v_idle timestamptz; v_access_expires timestamptz;
  v_access text; v_refresh text; v_response jsonb;
begin
  if p_refresh_token is null or p_refresh_token !~ '^[0-9a-f]{64}$'
    or p_request_id is null or p_request_id !~ '^[0-9a-f]{64}$' then
    return jsonb_build_object('error_code','session_invalid');
  end if;
  v_hash := extensions.digest(decode(p_refresh_token,'hex'),'sha256');
  v_request_hash := extensions.digest(decode(p_request_id,'hex'),'sha256');
  select r.family_id,f.account_id into v_family_id,v_account_id
    from app_private.session_refresh_tokens r join app_private.session_families f on f.id=r.family_id
    where r.token_hash=v_hash;
  if v_family_id is null then return jsonb_build_object('error_code','session_invalid'); end if;
  -- Uniform lock order: account -> family -> refresh. The timestamp is taken AFTER waiting.
  select * into v_account from app_private.accounts where id=v_account_id for update;
  select * into v_family from app_private.session_families where id=v_family_id for update;
  select * into v_refresh_row from app_private.session_refresh_tokens where token_hash=v_hash for update;
  v_now := clock_timestamp();
  if v_account.id is null or v_family.id is null or v_refresh_row.family_id is null then
    return jsonb_build_object('error_code','session_invalid');
  end if;
  update app_private.session_refresh_tokens set response_ciphertext=null, retry_until=null
    where family_id=v_family_id and response_ciphertext is not null and retry_until <= v_now;
  if v_account.state <> 'active' or v_family.revoked_at is not null then
    return jsonb_build_object('error_code','session_revoked');
  end if;
  if v_refresh_row.used_at is not null then
    if v_refresh_row.request_id_hash=v_request_hash and v_refresh_row.retry_until > v_now
      and v_refresh_row.response_ciphertext is not null then
      if v_family.idle_expires_at <= v_now or v_family.absolute_expires_at <= v_now then
        return jsonb_build_object('error_code','session_expired');
      end if;
      return extensions.pgp_sym_decrypt(v_refresh_row.response_ciphertext,p_request_id)::jsonb;
    end if;
    update app_private.session_families set revoked_at=v_now,revocation_reason='refresh_reused' where id=v_family_id;
    update app_private.session_refresh_tokens set response_ciphertext=null,retry_until=null where family_id=v_family_id;
    return jsonb_build_object('error_code','refresh_reused');
  end if;
  if v_refresh_row.expires_at <= v_now or v_family.idle_expires_at <= v_now or v_family.absolute_expires_at <= v_now then
    return jsonb_build_object('error_code','session_expired');
  end if;
  v_idle := least(v_now+interval '30 days',v_family.absolute_expires_at);
  v_access_expires := least(v_now+interval '15 minutes',v_idle,v_family.absolute_expires_at);
  v_access := encode(extensions.gen_random_bytes(32),'hex');
  v_refresh := encode(extensions.gen_random_bytes(32),'hex');
  update app_private.session_families set idle_expires_at=v_idle where id=v_family_id;
  insert into app_private.sessions(token_hash,account_id,issued_at,expires_at,family_id)
    values(extensions.digest(decode(v_access,'hex'),'sha256'),v_account.id,v_now,v_access_expires,v_family_id);
  insert into app_private.session_refresh_tokens(token_hash,family_id,issued_at,expires_at)
    values(extensions.digest(decode(v_refresh,'hex'),'sha256'),v_family_id,v_now,v_idle);
  v_response := jsonb_build_object('session_token',v_access,'expires_at',v_access_expires,
    'refresh_token',v_refresh,'refresh_expires_at',v_idle,'session_expires_at',v_family.absolute_expires_at,
    'account',jsonb_build_object('id',v_account.student_id,'username',v_account.username,
      'name',v_account.full_name,'role',v_account.role,'is_developer',v_account.is_developer));
  update app_private.session_refresh_tokens set used_at=v_now,request_id_hash=v_request_hash,
    response_ciphertext=extensions.pgp_sym_encrypt(v_response::text,p_request_id,'cipher-algo=aes256,compress-algo=0'),
    retry_until=v_now+interval '2 minutes' where token_hash=v_hash;
  perform app_private.cleanup_session_retry_v2();
  return v_response;
end;
$$;
revoke all on function public.refresh_session_v2(text,text) from public, anon, authenticated;
grant execute on function public.refresh_session_v2(text,text) to service_role;

create function public.session_status_v2(p_session_token text)
returns jsonb language plpgsql security definer
set search_path = pg_catalog, extensions, pg_temp as $$
declare
  v_session app_private.sessions; v_account app_private.accounts;
  v_family app_private.session_families; v_now timestamptz := clock_timestamp();
begin
  if p_session_token is null or p_session_token !~ '^[0-9a-f]{64}$' then
    return jsonb_build_object('error_code','session_invalid');
  end if;
  select * into v_session from app_private.sessions
    where token_hash=extensions.digest(decode(p_session_token,'hex'),'sha256');
  if v_session.account_id is null then return jsonb_build_object('error_code','session_invalid'); end if;
  select * into v_account from app_private.accounts where id=v_session.account_id;
  if v_session.family_id is not null then
    select * into v_family from app_private.session_families where id=v_session.family_id;
  end if;
  if v_account.id is null or v_account.state <> 'active' or
    (v_session.family_id is not null and (v_family.id is null or v_family.account_id <> v_account.id or v_family.revoked_at is not null)) then
    return jsonb_build_object('error_code','session_revoked');
  end if;
  if v_session.expires_at <= v_now or
    (v_session.family_id is not null and (v_family.idle_expires_at <= v_now or v_family.absolute_expires_at <= v_now)) then
    return jsonb_build_object('error_code','session_expired');
  end if;
  return jsonb_build_object('account',jsonb_build_object('id',v_account.student_id,'username',v_account.username,
      'name',v_account.full_name,'role',v_account.role,'is_developer',v_account.is_developer),
    'expires_at',v_session.expires_at,'refresh_expires_at',v_family.idle_expires_at,
    'session_expires_at',coalesce(v_family.absolute_expires_at,v_session.expires_at));
end;
$$;
revoke all on function public.session_status_v2(text) from public, anon, authenticated;
grant execute on function public.session_status_v2(text) to service_role;

create function public.logout_session_v2(
  p_session_token text default null,p_refresh_token text default null,p_all boolean default false
) returns jsonb language plpgsql security definer
set search_path = pg_catalog, extensions, pg_temp as $$
declare
  v_session_hash bytea; v_refresh_hash bytea; v_account_id uuid; v_family_id uuid;
  v_account app_private.accounts; v_session app_private.sessions;
  v_family app_private.session_families; v_refresh_row app_private.session_refresh_tokens;
  v_now timestamptz;
begin
  if p_all is null or (p_session_token is null and p_refresh_token is null)
    or (p_session_token is not null and p_session_token !~ '^[0-9a-f]{64}$')
    or (p_refresh_token is not null and p_refresh_token !~ '^[0-9a-f]{64}$') then
    return jsonb_build_object('error_code','session_invalid');
  end if;
  if p_session_token is not null then
    v_session_hash := extensions.digest(decode(p_session_token,'hex'),'sha256');
    select * into v_session from app_private.sessions where token_hash=v_session_hash;
    if v_session.account_id is null then return jsonb_build_object('error_code','session_invalid'); end if;
    v_account_id := v_session.account_id;
    v_family_id := v_session.family_id;
  end if;
  if p_refresh_token is not null then
    v_refresh_hash := extensions.digest(decode(p_refresh_token,'hex'),'sha256');
    select * into v_refresh_row from app_private.session_refresh_tokens where token_hash=v_refresh_hash;
    select * into v_family from app_private.session_families where id=v_refresh_row.family_id;
    if v_family.id is null or (p_session_token is not null and
      (v_session.account_id <> v_family.account_id or v_session.family_id is distinct from v_family.id)) then
      return jsonb_build_object('error_code','session_invalid');
    end if;
    v_account_id := v_family.account_id;
    v_family_id := v_family.id;
  end if;
  select * into v_account from app_private.accounts where id=v_account_id for update;
  if v_account.id is null then return jsonb_build_object('error_code','session_invalid'); end if;
  if v_family_id is not null then
    select * into v_family from app_private.session_families where id=v_family_id for update;
    if v_family.id is null then return jsonb_build_object('error_code','session_invalid'); end if;
  end if;
  if p_session_token is not null then
    select * into v_session from app_private.sessions where token_hash=v_session_hash for update;
    if v_session.account_id is null then return jsonb_build_object('error_code','session_invalid'); end if;
  end if;
  if p_refresh_token is not null then
    select * into v_refresh_row from app_private.session_refresh_tokens where token_hash=v_refresh_hash for update;
    if v_refresh_row.family_id is null then return jsonb_build_object('error_code','session_invalid'); end if;
  end if;
  v_now := clock_timestamp();
  if v_account.state <> 'active' then return jsonb_build_object('error_code','session_revoked'); end if;
  if v_family_id is not null and v_family.revoked_at is not null then
    if p_all then return jsonb_build_object('error_code','session_revoked'); end if;
    return jsonb_build_object('revoked',true);
  end if;
  if v_family_id is not null and (v_family.idle_expires_at <= v_now or v_family.absolute_expires_at <= v_now) then
    return jsonb_build_object('error_code','session_expired');
  end if;
  if p_refresh_token is not null then
    -- A lost rotation response must not prevent logout of that one proven family.
    -- Consumed tokens are never sufficient to derive account-wide logout authority.
    if p_all and v_refresh_row.used_at is not null then return jsonb_build_object('error_code','session_invalid'); end if;
    if v_refresh_row.expires_at <= v_now and (p_all or v_refresh_row.used_at is null) then
      return jsonb_build_object('error_code','session_expired');
    end if;
  elsif v_session.expires_at <= v_now then
    return jsonb_build_object('error_code','session_expired');
  end if;
  if p_all then
    update app_private.session_families set revoked_at=coalesce(revoked_at,v_now),
      revocation_reason=coalesce(revocation_reason,'logout_all') where account_id=v_account_id;
    update app_private.session_refresh_tokens r set response_ciphertext=null,retry_until=null
      from app_private.session_families f where r.family_id=f.id and f.account_id=v_account_id;
    delete from app_private.sessions where account_id=v_account_id and family_id is null;
  elsif v_family_id is not null then
    update app_private.session_families set revoked_at=v_now,revocation_reason='logout' where id=v_family_id;
    update app_private.session_refresh_tokens set response_ciphertext=null,retry_until=null where family_id=v_family_id;
  else
    delete from app_private.sessions where token_hash=v_session_hash;
  end if;
  return jsonb_build_object('revoked',true);
end;
$$;
revoke all on function public.logout_session_v2(text,text,boolean) from public, anon, authenticated;
grant execute on function public.logout_session_v2(text,text,boolean) to service_role;

-- Keep the exact legacy boolean API, including deletion of expired legacy tokens.
create or replace function public.logout(p_session_token text)
returns boolean language plpgsql security definer
set search_path = pg_catalog, extensions, pg_temp as $$
declare v_hash bytea; v_session app_private.sessions; v_family app_private.session_families;
begin
  if p_session_token is null or p_session_token !~ '^[0-9a-f]{64}$' then return false; end if;
  v_hash := extensions.digest(decode(p_session_token,'hex'),'sha256');
  select * into v_session from app_private.sessions where token_hash=v_hash;
  if v_session.account_id is null then return false; end if;
  perform 1 from app_private.accounts where id=v_session.account_id for update;
  if v_session.family_id is not null then
    select * into v_family from app_private.session_families where id=v_session.family_id for update;
  end if;
  select * into v_session from app_private.sessions where token_hash=v_hash for update;
  if v_session.account_id is null then return false; end if;
  if v_session.family_id is null then
    delete from app_private.sessions where token_hash=v_hash;
    return found;
  end if;
  if v_family.id is null or v_family.revoked_at is not null then return false; end if;
  update app_private.session_families set revoked_at=clock_timestamp(),revocation_reason='logout' where id=v_family.id;
  update app_private.session_refresh_tokens set response_ciphertext=null,retry_until=null where family_id=v_family.id;
  return true;
end;
$$;
revoke all on function public.logout(text) from public, anon, authenticated;
grant execute on function public.logout(text) to service_role;

-- The existing account schema uses state='active', not an active boolean.
-- Updating noncredential metadata (including developer/role) does not destroy sessions;
-- every authorization call already fetches the fresh account instead of trusting cache.
create function app_private.revoke_account_sessions_v2()
returns trigger language plpgsql security definer
set search_path = pg_catalog, extensions, pg_temp as $$
declare v_now timestamptz := clock_timestamp();
begin
  if new.password_hash is distinct from old.password_hash or
    (old.state='active' and new.state is distinct from 'active') then
    update app_private.session_families set revoked_at=coalesce(revoked_at,v_now),
      revocation_reason=coalesce(revocation_reason,'account_changed') where account_id=new.id;
    update app_private.session_refresh_tokens r set response_ciphertext=null,retry_until=null
      from app_private.session_families f where r.family_id=f.id and f.account_id=new.id;
    delete from app_private.sessions where account_id=new.id and family_id is null;
  end if;
  return new;
end;
$$;
revoke all on function app_private.revoke_account_sessions_v2() from public, anon, authenticated, service_role;
create trigger accounts_revoke_sessions_v2 after update of password_hash,state on app_private.accounts
  for each row execute function app_private.revoke_account_sessions_v2();

commit;
