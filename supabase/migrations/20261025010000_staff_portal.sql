-- Migration: 20261025010000_staff_portal.sql
-- Staff Portal backend: roles, pending registrations & approval, betas, testers, suggestions, rate limits, outbox.
set search_path = pg_catalog, extensions, pg_temp;

-- 1. Institutional ID on accounts table and access ID sequence
alter table app_private.accounts add column if not exists institutional_id text;
create unique index if not exists accounts_institutional_id_unique
  on app_private.accounts (lower(btrim(institutional_id)))
  where institutional_id is not null;

create sequence if not exists app_private.access_id_serial start with 1000 minvalue 1 maxvalue 99999999;
revoke all on sequence app_private.access_id_serial from public, anon, authenticated;
grant usage on sequence app_private.access_id_serial to service_role;

-- 2. Staff Roles table
create table if not exists app_private.staff_roles (
  account_id uuid not null references app_private.accounts(id) on delete cascade,
  role text not null check (role in ('developer', 'programmer', 'tester', 'lider', 'vice_lider', 'comissao', 'aluno')),
  granted_by uuid references app_private.accounts(id),
  granted_at timestamptz not null default clock_timestamp(),
  primary key (account_id, role)
);
create index if not exists staff_roles_account_id_idx on app_private.staff_roles(account_id);

-- 3. Staff Registrations table
create table if not exists app_private.staff_registrations (
  id uuid primary key default gen_random_uuid(),
  full_name text not null check (char_length(btrim(full_name)) between 1 and 160),
  username text not null check (username ~ '^[A-Za-z][A-Za-z0-9_.]{2,39}$'),
  username_key text generated always as (lower(username)) stored,
  institutional_id text not null check (char_length(btrim(institutional_id)) between 1 and 64),
  email text not null check (email ~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$'),
  email_key text generated always as (lower(email)) stored,
  password_hash text check (password_hash is null or password_hash ~ '^\$2[abxy]\$12\$[./0-9A-Za-z]{53}$'),
  status text not null default 'pending' check (status in ('pending', 'approved', 'rejected')),
  submitted_at timestamptz not null default clock_timestamp(),
  reviewed_at timestamptz,
  reviewed_by uuid references app_private.accounts(id),
  created_account_id uuid references app_private.accounts(id)
);
create index if not exists staff_registrations_pending_idx
  on app_private.staff_registrations(submitted_at)
  where status = 'pending';
create unique index if not exists staff_registrations_pending_username_key
  on app_private.staff_registrations(username_key)
  where status = 'pending';
create unique index if not exists staff_registrations_pending_email_key
  on app_private.staff_registrations(email_key)
  where status = 'pending';
create unique index if not exists staff_registrations_pending_institutional_id
  on app_private.staff_registrations(lower(btrim(institutional_id)))
  where status = 'pending';

-- 4. Rate Limits table
create table if not exists app_private.staff_rate_limits (
  scope_hash bytea primary key check (octet_length(scope_hash) = 32),
  started_at timestamptz not null default clock_timestamp(),
  attempts int not null check (attempts > 0)
);
create index if not exists staff_rate_limits_started_at_idx on app_private.staff_rate_limits(started_at);

-- 5. Email Outbox table
create table if not exists app_private.staff_email_outbox (
  id uuid primary key default gen_random_uuid(),
  recipient text not null,
  subject text not null,
  body text not null,
  status text not null default 'pending' check (status in ('pending', 'sent', 'failed')),
  error_message text,
  created_at timestamptz not null default clock_timestamp(),
  sent_at timestamptz
);
create index if not exists staff_email_outbox_pending_idx
  on app_private.staff_email_outbox(created_at)
  where status = 'pending';

-- 6. Betas table (status strictly: draft, testing, released, archived)
create table if not exists app_private.staff_betas (
  id uuid primary key default gen_random_uuid(),
  version text not null check (char_length(btrim(version)) between 1 and 64),
  changelog text not null default '' check (char_length(changelog) <= 4000),
  status text not null default 'draft' check (status in ('draft', 'testing', 'released', 'archived')),
  created_by uuid not null references app_private.accounts(id),
  created_at timestamptz not null default clock_timestamp(),
  updated_at timestamptz not null default clock_timestamp()
);
create index if not exists staff_betas_created_at_idx on app_private.staff_betas(created_at desc);

-- Replay idempotency: ensure status and changelog check constraints on staff_betas
alter table app_private.staff_betas drop constraint if exists staff_betas_status_check;
alter table app_private.staff_betas add constraint staff_betas_status_check
  check (status in ('draft', 'testing', 'released', 'archived'));
alter table app_private.staff_betas drop constraint if exists staff_betas_changelog_check;
alter table app_private.staff_betas add constraint staff_betas_changelog_check
  check (char_length(changelog) <= 4000);

-- 7. Beta Verifications table
create table if not exists app_private.staff_beta_verifications (
  id uuid primary key default gen_random_uuid(),
  beta_id uuid not null references app_private.staff_betas(id) on delete cascade,
  tester_id uuid not null references app_private.accounts(id),
  launch boolean not null default false,
  login boolean not null default false,
  calendar boolean not null default false,
  approved boolean generated always as (launch and login and calendar) stored,
  verified_at timestamptz not null default clock_timestamp(),
  constraint staff_beta_verif_unique unique (beta_id, tester_id)
);

-- 8. Suggestions table
create table if not exists app_private.staff_suggestions (
  id uuid primary key default gen_random_uuid(),
  title text not null check (char_length(btrim(title)) between 1 and 200),
  description text not null check (char_length(btrim(description)) between 1 and 4000),
  status text not null default 'pending' check (status in ('pending', 'accepted', 'rejected', 'implemented')),
  created_by uuid not null references app_private.accounts(id),
  created_at timestamptz not null default clock_timestamp()
);
create index if not exists staff_suggestions_created_at_idx on app_private.staff_suggestions(created_at desc);

-- 9. Row Level Security: Deny all for client roles, grant service_role only
alter table app_private.staff_roles enable row level security;
alter table app_private.staff_registrations enable row level security;
alter table app_private.staff_rate_limits enable row level security;
alter table app_private.staff_email_outbox enable row level security;
alter table app_private.staff_betas enable row level security;
alter table app_private.staff_beta_verifications enable row level security;
alter table app_private.staff_suggestions enable row level security;

revoke all on app_private.staff_roles from public, anon, authenticated;
revoke all on app_private.staff_registrations from public, anon, authenticated;
revoke all on app_private.staff_rate_limits from public, anon, authenticated;
revoke all on app_private.staff_email_outbox from public, anon, authenticated;
revoke all on app_private.staff_betas from public, anon, authenticated;
revoke all on app_private.staff_beta_verifications from public, anon, authenticated;
revoke all on app_private.staff_suggestions from public, anon, authenticated;

grant all on app_private.staff_roles to service_role;
grant all on app_private.staff_registrations to service_role;
grant all on app_private.staff_rate_limits to service_role;
grant all on app_private.staff_email_outbox to service_role;
grant all on app_private.staff_betas to service_role;
grant all on app_private.staff_beta_verifications to service_role;
grant all on app_private.staff_suggestions to service_role;

-- 10. Role resolution helper
create or replace function app_private.get_staff_roles(p_account_id uuid)
returns text[] language plpgsql security definer
set search_path = pg_catalog, extensions, pg_temp as $$
declare
  v_is_dev boolean;
  v_roles text[];
begin
  if p_account_id is null then return '{}'::text[]; end if;
  select is_developer into v_is_dev from app_private.accounts where id = p_account_id;
  select coalesce(array_agg(distinct r.role order by r.role), '{}'::text[]) into v_roles
    from app_private.staff_roles r
   where r.account_id = p_account_id;
  if v_is_dev is true and not ('developer' = any(v_roles)) then
    v_roles := array_prepend('developer', v_roles);
  end if;
  return v_roles;
end;
$$;
revoke all on function app_private.get_staff_roles(uuid) from public, anon, authenticated;
grant execute on function app_private.get_staff_roles(uuid) to service_role;

-- 11. Rate limiter helper
create or replace function app_private.consume_staff_rate_limit(
  p_scope text,
  p_max_attempts int default 5,
  p_window interval default interval '15 minutes'
) returns boolean language plpgsql security definer
set search_path = pg_catalog, extensions, pg_temp as $$
declare
  v_attempts int;
  v_hash bytea;
begin
  if p_scope is null or p_scope = '' then return false; end if;
  perform pg_advisory_xact_lock(hashtextextended(p_scope, 0));
  v_hash := extensions.digest(p_scope, 'sha256');
  insert into app_private.staff_rate_limits (scope_hash, started_at, attempts)
    values (v_hash, clock_timestamp(), 1)
  on conflict (scope_hash) do update set
    attempts = case when app_private.staff_rate_limits.started_at < clock_timestamp() - p_window
      then 1 else app_private.staff_rate_limits.attempts + 1 end,
    started_at = case when app_private.staff_rate_limits.started_at < clock_timestamp() - p_window
      then clock_timestamp() else app_private.staff_rate_limits.started_at end
  returning attempts into v_attempts;
  return v_attempts <= p_max_attempts;
end;
$$;
revoke all on function app_private.consume_staff_rate_limit(text, int, interval) from public, anon, authenticated;
grant execute on function app_private.consume_staff_rate_limit(text, int, interval) to service_role;

-- 12. Public registration RPC
create or replace function public.staff_register(
  p_full_name text,
  p_username text,
  p_institutional_id text,
  p_email text,
  p_password text,
  p_client_ip text default null
) returns jsonb language plpgsql security definer
set search_path = pg_catalog, extensions, pg_temp as $$
declare
  v_canonical_inst text;
  v_ip_hash text;
  v_dev_email text;
  v_pwd_hash text;
  v_reg_id uuid;
  v_outbox_id uuid;
  v_outbox_rec text;
  v_outbox_subj text;
  v_outbox_body text;
begin
  -- Literal identifier checks: do NOT trim or alter invalid tokens to valid ones
  if p_full_name is null or char_length(btrim(p_full_name)) not between 1 and 160
     or p_username is null or p_username !~ '^[A-Za-z][A-Za-z0-9_.]{2,39}$'
     or p_institutional_id is null
     or p_email is null or char_length(btrim(p_email)) not between 3 and 254
     or btrim(p_email) !~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$'
     or p_password is null or char_length(p_password) < 12 or octet_length(p_password) > 72
  then
    return jsonb_build_object('ok', false, 'error', 'invalid_input');
  end if;

  v_canonical_inst := btrim(p_institutional_id);
  if char_length(v_canonical_inst) not between 1 and 64 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input');
  end if;

  -- Reliable rate limiting by IP (or global constant bucket), email, and institutional_id
  v_ip_hash := encode(extensions.digest(coalesce(nullif(btrim(p_client_ip), ''), 'global'), 'sha256'), 'hex');
  if not app_private.consume_staff_rate_limit('staff_reg_ip:' || v_ip_hash, 15, interval '15 minutes')
     or not app_private.consume_staff_rate_limit('staff_reg_email:' || lower(btrim(p_email)), 5, interval '15 minutes')
     or not app_private.consume_staff_rate_limit('staff_reg_inst:' || lower(v_canonical_inst), 5, interval '15 minutes')
  then
    return jsonb_build_object('ok', false, 'error', 'rate_limited');
  end if;

  -- Privacy: do not leak whether user/email/id already exists
  if exists (
    select 1 from app_private.accounts
     where username_key = lower(p_username)
        or lower(delivery_email) = lower(btrim(p_email))
        or lower(btrim(institutional_id)) = lower(v_canonical_inst)
  ) or exists (
    select 1 from app_private.staff_registrations
     where status = 'pending'
       and (username_key = lower(p_username)
            or email_key = lower(btrim(p_email))
            or lower(btrim(institutional_id)) = lower(v_canonical_inst))
  ) then
    return jsonb_build_object('ok', true, 'pending', true);
  end if;

  -- Compute Blowfish cost 12 hash immediately in DB without storing plaintext
  v_pwd_hash := extensions.crypt(p_password, extensions.gen_salt('bf', 12));

  begin
    insert into app_private.staff_registrations (
      full_name, username, institutional_id, email, password_hash, status
    ) values (
      btrim(p_full_name), p_username, v_canonical_inst, lower(btrim(p_email)), v_pwd_hash, 'pending'
    ) returning id into v_reg_id;
  exception
    when unique_violation then
      -- Concurrent check-then-insert dispute returns same pending response without 502 or leaking oracle
      return jsonb_build_object('ok', true, 'pending', true);
  end;

  -- Safe notification to developer: persisted outbox record with absolute URL
  select delivery_email into v_dev_email
    from app_private.accounts
   where is_developer is true and delivery_email is not null
   order by created_at limit 1;

  if v_dev_email is not null then
    insert into app_private.staff_email_outbox (recipient, subject, body, status)
    values (
      v_dev_email,
      'EduConnect Staff: Novo cadastro pendente (' || p_username || ')',
      'Um novo cadastro de aluno foi recebido (' || btrim(p_full_name) || ', @' || p_username || ').' ||
      E'\n\nPara revisar e autorizar com segurança, acesse o portal administrativo do Staff em https://staff.educonnect.gusdev.online/',
      'pending'
    ) returning id, recipient, subject, body into v_outbox_id, v_outbox_rec, v_outbox_subj, v_outbox_body;
  end if;

  return jsonb_build_object(
    'ok', true,
    'pending', true,
    'username', p_username,
    'dev_email', v_dev_email,
    'outbox_id', v_outbox_id,
    'email_payload', case when v_outbox_id is not null then
      jsonb_build_object(
        'id', v_outbox_id,
        'to', v_outbox_rec,
        'subject', v_outbox_subj,
        'body', v_outbox_body
      ) else null end
  );
end;
$$;

-- 13. Staff Overview RPC
create or replace function public.staff_overview(p_session_token text)
returns jsonb language plpgsql security definer
set search_path = pg_catalog, extensions, pg_temp as $$
declare
  v_account app_private.accounts;
  v_roles text[];
  v_is_dev boolean;
  v_is_prog boolean;
  v_is_staff boolean;
  v_registrations jsonb := '[]'::jsonb;
  v_betas jsonb := '[]'::jsonb;
  v_suggestions jsonb := '[]'::jsonb;
begin
  v_account := app_private.session_account(p_session_token);
  if v_account.id is null then return null; end if;

  v_roles := app_private.get_staff_roles(v_account.id);
  v_is_dev := (v_account.is_developer is true) or ('developer' = any(v_roles));
  v_is_prog := 'programmer' = any(v_roles);
  v_is_staff := v_is_dev or v_is_prog or ('tester' = any(v_roles)) or ('lider' = any(v_roles)) or
                ('vice_lider' = any(v_roles)) or ('comissao' = any(v_roles));

  if not v_is_staff then
    return jsonb_build_object('error', 'forbidden');
  end if;

  -- Pending registrations: only developer can review; never leaks password_hash
  if v_is_dev then
    select coalesce(jsonb_agg(jsonb_build_object(
      'id', id::text,
      'full_name', full_name,
      'username', username,
      'email', email,
      'submitted_at', submitted_at
    ) order by submitted_at desc), '[]'::jsonb)
      into v_registrations
      from app_private.staff_registrations
     where status = 'pending';
  end if;

  -- Betas list
  select coalesce(jsonb_agg(jsonb_build_object(
    'id', id::text,
    'version', version,
    'changelog', changelog,
    'status', status
  ) order by created_at desc), '[]'::jsonb)
    into v_betas
    from app_private.staff_betas;

  -- Suggestions list
  select coalesce(jsonb_agg(jsonb_build_object(
    'id', id::text,
    'title', title,
    'description', description,
    'status', status
  ) order by created_at desc), '[]'::jsonb)
    into v_suggestions
    from app_private.staff_suggestions;

  return jsonb_build_object(
    'roles', v_roles,
    'registrations', v_registrations,
    'betas', v_betas,
    'suggestions', v_suggestions,
    'capabilities', jsonb_build_object(
      'can_review_registrations', v_is_dev,
      'can_invite_testers', (v_is_dev or v_is_prog),
      'can_manage_betas', (v_is_dev or v_is_prog)
    )
  );
end;
$$;

-- 14. Review registration RPC
create or replace function public.staff_review_registration(
  p_session_token text,
  p_registration_id uuid,
  p_approve boolean
) returns jsonb language plpgsql security definer
set search_path = pg_catalog, extensions, pg_temp as $$
declare
  v_account app_private.accounts;
  v_roles text[];
  v_reg app_private.staff_registrations;
  v_new_account_id uuid;
  v_new_student_id text;
  v_outbox_id uuid;
  v_outbox_rec text;
  v_outbox_subj text;
  v_outbox_body text;
begin
  v_account := app_private.session_account(p_session_token);
  if v_account.id is null then return null; end if;

  -- Strictly developer only
  v_roles := app_private.get_staff_roles(v_account.id);
  if not (v_account.is_developer is true or 'developer' = any(v_roles)) then
    return jsonb_build_object('ok', false, 'error', 'forbidden');
  end if;

  if p_registration_id is null or p_approve is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input');
  end if;

  select * into v_reg from app_private.staff_registrations where id = p_registration_id for update;
  if v_reg.id is null then
    return jsonb_build_object('ok', false, 'error', 'not_found');
  end if;

  -- Idempotency: already reviewed
  if v_reg.status <> 'pending' then
    return jsonb_build_object('ok', true, 'already_reviewed', true);
  end if;

  if not p_approve then
    -- Rejection discards password hash
    update app_private.staff_registrations set
      status = 'rejected',
      password_hash = null,
      reviewed_at = clock_timestamp(),
      reviewed_by = v_account.id
    where id = v_reg.id;
    return jsonb_build_object('ok', true);
  end if;

  -- Atomic approval with locks on all identifiers (username, email, institutional_id)
  perform pg_advisory_xact_lock(hashtextextended('staff_approve:user:' || v_reg.username_key, 0));
  perform pg_advisory_xact_lock(hashtextextended('staff_approve:email:' || v_reg.email_key, 0));
  perform pg_advisory_xact_lock(hashtextextended('staff_approve:inst:' || lower(btrim(v_reg.institutional_id)), 0));

  if exists (
    select 1 from app_private.accounts
     where username_key = v_reg.username_key
        or lower(delivery_email) = v_reg.email_key
        or lower(btrim(institutional_id)) = lower(btrim(v_reg.institutional_id))
  ) then
    update app_private.staff_registrations set
      status = 'rejected',
      password_hash = null,
      reviewed_at = clock_timestamp(),
      reviewed_by = v_account.id
    where id = v_reg.id;
    return jsonb_build_object('ok', false, 'error', 'account_collision');
  end if;

  v_new_account_id := gen_random_uuid();

  -- Loop to find next available student_id without discarding pending registration on conflict
  loop
    v_new_student_id := '267341' || lpad(nextval('app_private.access_id_serial')::text, 8, '0');
    exit when not exists (
      select 1 from app_private.accounts where student_id = v_new_student_id
    );
  end loop;

  insert into app_private.accounts (
    id, student_id, full_name, username, delivery_email, institutional_id,
    role, state, password_hash, activation_hash, activated_at, is_developer
  ) values (
    v_new_account_id,
    v_new_student_id,
    v_reg.full_name,
    v_reg.username,
    v_reg.email,
    btrim(v_reg.institutional_id),
    'student',
    'active',
    v_reg.password_hash,
    null,
    clock_timestamp(),
    false
  );

  -- Default role aluno
  insert into app_private.staff_roles (account_id, role, granted_by, granted_at)
  values (v_new_account_id, 'aluno', v_account.id, clock_timestamp())
  on conflict do nothing;

  -- Discard hash from pending registrations table on approval
  update app_private.staff_registrations set
    status = 'approved',
    password_hash = null,
    created_account_id = v_new_account_id,
    reviewed_at = clock_timestamp(),
    reviewed_by = v_account.id
  where id = v_reg.id;

  -- Confirmation email to the approved student enqueued safely into outbox
  insert into app_private.staff_email_outbox (recipient, subject, body, status)
  values (
    v_reg.email,
    'EduConnect: Seu cadastro foi aprovado!',
    'Olá ' || v_reg.full_name || ',' || E'\n\n' ||
    'Seu cadastro no EduConnect foi aprovado com sucesso!' || E'\n\n' ||
    'Você já pode acessar o aplicativo utilizando as credenciais cadastradas:' || E'\n' ||
    '- Nome de usuário: ' || v_reg.username || E'\n' ||
    '- Matrícula institucional: ' || btrim(v_reg.institutional_id) || E'\n' ||
    '- Identificador de acesso: ' || v_new_student_id || E'\n\n' ||
    'Equipe EduConnect',
    'pending'
  ) returning id, recipient, subject, body into v_outbox_id, v_outbox_rec, v_outbox_subj, v_outbox_body;

  return jsonb_build_object(
    'ok', true,
    'account_id', v_new_account_id,
    'student_id', v_new_student_id,
    'outbox_id', v_outbox_id,
    'email_payload', case when v_outbox_id is not null then
      jsonb_build_object(
        'id', v_outbox_id,
        'to', v_outbox_rec,
        'subject', v_outbox_subj,
        'body', v_outbox_body
      ) else null end
  );
end;
$$;

-- 15. Create Beta RPC
create or replace function public.staff_create_beta(
  p_session_token text,
  p_version text,
  p_changelog text
) returns jsonb language plpgsql security definer
set search_path = pg_catalog, extensions, pg_temp as $$
declare
  v_account app_private.accounts;
  v_roles text[];
  v_beta_id uuid;
begin
  v_account := app_private.session_account(p_session_token);
  if v_account.id is null then return null; end if;

  v_roles := app_private.get_staff_roles(v_account.id);
  if not (v_account.is_developer is true or 'developer' = any(v_roles) or 'programmer' = any(v_roles)) then
    return jsonb_build_object('ok', false, 'error', 'forbidden');
  end if;

  if p_version is null or char_length(btrim(p_version)) not between 1 and 64 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input');
  end if;

  if p_changelog is not null and char_length(p_changelog) > 4000 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input');
  end if;

  insert into app_private.staff_betas (version, changelog, status, created_by)
  values (btrim(p_version), coalesce(p_changelog, ''), 'draft', v_account.id)
  returning id into v_beta_id;

  return jsonb_build_object('ok', true, 'id', v_beta_id);
end;
$$;

-- 16. Set Beta Status RPC
create or replace function public.staff_set_beta_status(
  p_session_token text,
  p_beta_id uuid,
  p_status text
) returns jsonb language plpgsql security definer
set search_path = pg_catalog, extensions, pg_temp as $$
declare
  v_account app_private.accounts;
  v_roles text[];
  v_normalized_status text;
  v_beta app_private.staff_betas;
begin
  v_account := app_private.session_account(p_session_token);
  if v_account.id is null then return null; end if;

  v_roles := app_private.get_staff_roles(v_account.id);
  if not (v_account.is_developer is true or 'developer' = any(v_roles) or 'programmer' = any(v_roles)) then
    return jsonb_build_object('ok', false, 'error', 'forbidden');
  end if;

  v_normalized_status := lower(btrim(coalesce(p_status, '')));
  if v_normalized_status not in ('draft', 'testing', 'released', 'archived') then
    return jsonb_build_object('ok', false, 'error', 'invalid_status');
  end if;

  -- Lock beta row FOR UPDATE
  select * into v_beta from app_private.staff_betas where id = p_beta_id for update;
  if v_beta.id is null then
    return jsonb_build_object('ok', false, 'error', 'not_found');
  end if;

  -- Same-state idempotency
  if v_beta.status = v_normalized_status then
    return jsonb_build_object('ok', true);
  end if;

  -- Archived is terminal
  if v_beta.status = 'archived' then
    return jsonb_build_object('ok', false, 'error', 'beta_archived');
  end if;

  -- Enforce cycle: draft -> testing -> released -> archived
  -- (with testing -> draft allowed for returning to a new iteration round)
  if not (
    (v_beta.status = 'draft' and v_normalized_status = 'testing') or
    (v_beta.status = 'testing' and v_normalized_status in ('draft', 'released')) or
    (v_beta.status = 'released' and v_normalized_status = 'archived')
  ) then
    return jsonb_build_object('ok', false, 'error', 'invalid_transition');
  end if;

  -- Gating: release requires at least one passed verification checklist
  if v_normalized_status = 'released' then
    if not exists (
      select 1 from app_private.staff_beta_verifications
       where beta_id = p_beta_id and approved is true
    ) then
      return jsonb_build_object('ok', false, 'error', 'release_requires_approved_verification');
    end if;
  end if;

  -- When starting a new testing round (moving to testing or back to draft), clear previous checklist verifications
  if v_normalized_status in ('testing', 'draft') then
    delete from app_private.staff_beta_verifications where beta_id = p_beta_id;
  end if;

  update app_private.staff_betas set
    status = v_normalized_status,
    updated_at = clock_timestamp()
  where id = p_beta_id;

  return jsonb_build_object('ok', true);
end;
$$;

-- 17. Verify Beta RPC (allows developer, programmer, and tester)
create or replace function public.staff_verify_beta(
  p_session_token text,
  p_beta_id uuid,
  p_launch boolean,
  p_login boolean,
  p_calendar boolean
) returns jsonb language plpgsql security definer
set search_path = pg_catalog, extensions, pg_temp as $$
declare
  v_account app_private.accounts;
  v_roles text[];
  v_beta app_private.staff_betas;
  v_is_dev boolean;
  v_is_prog boolean;
  v_is_tester boolean;
begin
  v_account := app_private.session_account(p_session_token);
  if v_account.id is null then return null; end if;

  v_roles := app_private.get_staff_roles(v_account.id);
  v_is_dev := (v_account.is_developer is true) or ('developer' = any(v_roles));
  v_is_prog := 'programmer' = any(v_roles);
  v_is_tester := 'tester' = any(v_roles);

  if not (v_is_dev or v_is_prog or v_is_tester) then
    return jsonb_build_object('ok', false, 'error', 'forbidden');
  end if;

  -- Lock beta row FOR UPDATE
  select * into v_beta from app_private.staff_betas where id = p_beta_id for update;
  if v_beta.id is null then
    return jsonb_build_object('ok', false, 'error', 'not_found');
  end if;

  if v_beta.status <> 'testing' then
    return jsonb_build_object('ok', false, 'error', 'beta_not_in_testing');
  end if;

  -- Record verification
  insert into app_private.staff_beta_verifications (
    beta_id, tester_id, launch, login, calendar, verified_at
  ) values (
    p_beta_id, v_account.id, coalesce(p_launch, false), coalesce(p_login, false), coalesce(p_calendar, false), clock_timestamp()
  ) on conflict (beta_id, tester_id) do update set
    launch = excluded.launch,
    login = excluded.login,
    calendar = excluded.calendar,
    verified_at = clock_timestamp();

  return jsonb_build_object('ok', true);
end;
$$;

-- 18. Suggest RPC
create or replace function public.staff_suggest(
  p_session_token text,
  p_title text,
  p_description text
) returns jsonb language plpgsql security definer
set search_path = pg_catalog, extensions, pg_temp as $$
declare
  v_account app_private.accounts;
  v_roles text[];
  v_is_staff boolean;
  v_sug_id uuid;
begin
  v_account := app_private.session_account(p_session_token);
  if v_account.id is null then return null; end if;

  v_roles := app_private.get_staff_roles(v_account.id);
  v_is_staff := (v_account.is_developer is true) or
                ('developer' = any(v_roles)) or ('programmer' = any(v_roles)) or
                ('tester' = any(v_roles)) or ('lider' = any(v_roles)) or
                ('vice_lider' = any(v_roles)) or ('comissao' = any(v_roles));

  if not v_is_staff then
    return jsonb_build_object('ok', false, 'error', 'forbidden');
  end if;

  if p_title is null or char_length(btrim(p_title)) not between 1 and 200
     or p_description is null or char_length(btrim(p_description)) not between 1 and 4000
  then
    return jsonb_build_object('ok', false, 'error', 'invalid_input');
  end if;

  insert into app_private.staff_suggestions (title, description, created_by)
  values (btrim(p_title), btrim(p_description), v_account.id)
  returning id into v_sug_id;

  return jsonb_build_object('ok', true, 'id', v_sug_id);
end;
$$;

-- 19. Invite Tester RPC (strict literal identifier checks without modifying invalid tokens)
create or replace function public.staff_invite_tester(
  p_session_token text,
  p_account_id text
) returns jsonb language plpgsql security definer
set search_path = pg_catalog, extensions, pg_temp as $$
declare
  v_account app_private.accounts;
  v_roles text[];
  v_target_id uuid;
begin
  v_account := app_private.session_account(p_session_token);
  if v_account.id is null then return null; end if;

  v_roles := app_private.get_staff_roles(v_account.id);
  -- Only developer + programmer can invite testers
  if not (v_account.is_developer is true or 'developer' = any(v_roles) or 'programmer' = any(v_roles)) then
    return jsonb_build_object('ok', false, 'error', 'forbidden');
  end if;

  if p_account_id is null or char_length(p_account_id) = 0 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input');
  end if;

  -- Look up target by exact identifier formats: UUID, 14-digit student_id, or username
  if p_account_id ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$' then
    select id into v_target_id from app_private.accounts where id = p_account_id::uuid;
  elsif p_account_id ~ '^267341[0-9]{8}$' then
    select id into v_target_id from app_private.accounts where student_id = p_account_id;
  elsif p_account_id ~ '^[A-Za-z][A-Za-z0-9_.]{2,39}$' then
    select id into v_target_id from app_private.accounts where username_key = lower(p_account_id);
  else
    return jsonb_build_object('ok', false, 'error', 'account_not_found');
  end if;

  if v_target_id is null then
    return jsonb_build_object('ok', false, 'error', 'account_not_found');
  end if;

  insert into app_private.staff_roles (account_id, role, granted_by, granted_at)
  values (v_target_id, 'tester', v_account.id, clock_timestamp())
  on conflict (account_id, role) do nothing;

  return jsonb_build_object('ok', true);
end;
$$;

-- 20. Update Outbox Status RPC (service-role only)
create or replace function public.staff_update_outbox_status(
  p_outbox_id uuid,
  p_status text,
  p_error text default null
) returns jsonb language plpgsql security definer
set search_path = pg_catalog, extensions, pg_temp as $$
begin
  if p_outbox_id is null or p_status not in ('pending', 'sent', 'failed') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input');
  end if;

  update app_private.staff_email_outbox set
    status = p_status,
    sent_at = case when p_status = 'sent' then clock_timestamp() else sent_at end,
    error_message = case when p_status = 'failed' then left(p_error, 1000) else null end
  where id = p_outbox_id;

  return jsonb_build_object('ok', true);
end;
$$;

-- 21. Developer Outbox Retry RPC
create or replace function public.staff_retry_outbox(
  p_session_token text,
  p_outbox_id uuid
) returns jsonb language plpgsql security definer
set search_path = pg_catalog, extensions, pg_temp as $$
declare
  v_account app_private.accounts;
  v_roles text[];
  v_outbox app_private.staff_email_outbox;
begin
  v_account := app_private.session_account(p_session_token);
  if v_account.id is null then return null; end if;

  v_roles := app_private.get_staff_roles(v_account.id);
  if not (v_account.is_developer is true or 'developer' = any(v_roles)) then
    return jsonb_build_object('ok', false, 'error', 'forbidden');
  end if;

  if p_outbox_id is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input');
  end if;

  select * into v_outbox from app_private.staff_email_outbox where id = p_outbox_id;
  if v_outbox.id is null then
    return jsonb_build_object('ok', false, 'error', 'not_found');
  end if;

  return jsonb_build_object(
    'ok', true,
    'outbox', jsonb_build_object(
      'id', v_outbox.id,
      'recipient', v_outbox.recipient,
      'subject', v_outbox.subject,
      'body', v_outbox.body,
      'status', v_outbox.status
    )
  );
end;
$$;

-- 22. Revoke execution from public/anon/authenticated and grant to service_role only
revoke all on function public.staff_register(text, text, text, text, text, text) from public, anon, authenticated;
revoke all on function public.staff_overview(text) from public, anon, authenticated;
revoke all on function public.staff_review_registration(text, uuid, boolean) from public, anon, authenticated;
revoke all on function public.staff_create_beta(text, text, text) from public, anon, authenticated;
revoke all on function public.staff_set_beta_status(text, uuid, text) from public, anon, authenticated;
revoke all on function public.staff_verify_beta(text, uuid, boolean, boolean, boolean) from public, anon, authenticated;
revoke all on function public.staff_suggest(text, text, text) from public, anon, authenticated;
revoke all on function public.staff_invite_tester(text, text) from public, anon, authenticated;
revoke all on function public.staff_update_outbox_status(uuid, text, text) from public, anon, authenticated;
revoke all on function public.staff_retry_outbox(text, uuid) from public, anon, authenticated;

grant execute on function public.staff_register(text, text, text, text, text, text) to service_role;
grant execute on function public.staff_overview(text) to service_role;
grant execute on function public.staff_review_registration(text, uuid, boolean) to service_role;
grant execute on function public.staff_create_beta(text, text, text) to service_role;
grant execute on function public.staff_set_beta_status(text, uuid, text) to service_role;
grant execute on function public.staff_verify_beta(text, uuid, boolean, boolean, boolean) to service_role;
grant execute on function public.staff_suggest(text, text, text) to service_role;
grant execute on function public.staff_invite_tester(text, text) to service_role;
grant execute on function public.staff_update_outbox_status(uuid, text, text) to service_role;
grant execute on function public.staff_retry_outbox(text, uuid) to service_role;
