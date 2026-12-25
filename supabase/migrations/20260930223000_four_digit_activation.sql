-- Four-digit activation has only 10,000 possibilities. An invitation expires
-- after 60 minutes and three failed valid-format attempts permanently lock
-- that invitation. Recovery requires a new admin-issued code (or privileged
-- re-issue for the bootstrap admin). Do not reset failures on a timer.
alter table app_private.accounts add column activation_expires_at timestamptz;
alter table app_private.accounts add column activation_failures integer not null default 0
  check (activation_failures between 0 and 3);
-- Previous-format codes cease to work. Pending accounts must be explicitly
-- rotated to a fresh four-digit code; no old invitation gets a grace period.

create or replace function app_private.four_digit_code()
returns text language plpgsql security definer
set search_path = pg_catalog, extensions, pg_temp as $$
declare v_bytes bytea; v_number integer;
begin
  -- Rejection sampling: unbiased over 0000..9999 using CSPRNG bytes.
  loop
    v_bytes := extensions.gen_random_bytes(2);
    v_number := get_byte(v_bytes, 0) * 256 + get_byte(v_bytes, 1);
    exit when v_number < 60000;
  end loop;
  return lpad((v_number % 10000)::text, 4, '0');
end;
$$;
revoke all on function app_private.four_digit_code() from public, anon, authenticated;

create or replace function public.activate_with_identifier(
  p_identifier text, p_activation_code text, p_password text
) returns jsonb language plpgsql security definer
set search_path = pg_catalog, extensions, pg_temp as $$
declare
  v_account app_private.accounts;
  v_scope text;
  v_code text;
begin
  if p_identifier is null or
     (p_identifier !~ '^267341[0-9]{8}$' and
      p_identifier !~ '^[A-Za-z][A-Za-z0-9_.]{2,39}$') then return null; end if;
  select * into v_account from app_private.accounts
   where student_id = p_identifier or username_key = lower(p_identifier) for update;
  v_scope := case when v_account.id is not null then 'activate:' || v_account.student_id
                  else 'activate:unknown:' || lower(p_identifier) end;
  if not app_private.consume_attempt(v_scope) then return null; end if;
  v_code := btrim(p_activation_code);
  if v_account.id is null or v_account.state <> 'pending'
     or v_account.activation_expires_at is null
     or v_account.activation_expires_at <= clock_timestamp()
     or v_account.activation_failures >= 3
     or v_code is null or v_code !~ '^[0-9]{4}$'
     or p_password is null or char_length(p_password) < 12
     or octet_length(p_password) > 72 then return null; end if;
  if extensions.crypt(v_code, v_account.activation_hash) <> v_account.activation_hash then
    update app_private.accounts set activation_failures = least(3, activation_failures + 1)
      where id = v_account.id;
    return null;
  end if;
  update app_private.accounts set state = 'active', activation_hash = null,
    activation_expires_at = null, activation_failures = 0,
    password_hash = extensions.crypt(p_password, extensions.gen_salt('bf', 12)),
    activated_at = clock_timestamp() where id = v_account.id;
  delete from app_private.auth_attempts
    where scope_hash = extensions.digest(v_scope, 'sha256');
  return jsonb_build_object('id', v_account.student_id, 'username', v_account.username,
                            'name', v_account.full_name, 'role', v_account.role);
end;
$$;
revoke all on function public.activate_with_identifier(text,text,text) from public, anon, authenticated;
grant execute on function public.activate_with_identifier(text,text,text) to service_role;

create or replace function public.create_student(
  p_name text, p_username text, p_email text, p_admin_session_token text
) returns jsonb language plpgsql security definer
set search_path = pg_catalog, extensions, pg_temp as $$
declare
  v_admin app_private.accounts;
  v_student_id text;
  v_code text;
  v_email text;
begin
  v_admin := app_private.session_account(p_admin_session_token);
  if v_admin.id is null or v_admin.role <> 'admin' then return null; end if;
  v_email := lower(btrim(p_email));
  if p_name is null or char_length(btrim(p_name)) not between 1 and 160
     or p_username is null or p_username !~ '^[A-Za-z][A-Za-z0-9_.]{2,39}$'
     or v_email is null or char_length(v_email) not between 3 and 254
     or v_email !~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$' then
    return null;
  end if;
  v_student_id := '267341' || lpad(nextval('app_private.access_id_serial'::regclass)::text, 8, '0');
  v_code := app_private.four_digit_code();
  insert into app_private.accounts
    (student_id, full_name, username, delivery_email, role, state,
     activation_hash, activation_expires_at, activation_failures)
    values (v_student_id, btrim(p_name), p_username, v_email, 'student', 'pending',
            extensions.crypt(v_code, extensions.gen_salt('bf', 12)),
            clock_timestamp() + interval '60 minutes', 0);
  return jsonb_build_object('id', v_student_id, 'username', p_username,
                            'name', btrim(p_name), 'email', v_email,
                            'activation_code', v_code);
end;
$$;
revoke all on function public.create_student(text,text,text,text) from public, anon, authenticated;
grant execute on function public.create_student(text,text,text,text) to service_role;
