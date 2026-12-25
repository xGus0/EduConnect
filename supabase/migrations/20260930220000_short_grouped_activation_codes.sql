-- Activation codes are random 64-bit lowercase hexadecimal, displayed in
-- four groups of four characters (e.g. abcd-1234-ef56-7890). The two-group
-- example is only 32 bits and is insufficient for a long-lived invitation.
-- This migration changes validation and future provisioning. Rotate the
-- pending bootstrap credential separately and deliver it out of band.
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
  v_code := lower(btrim(p_activation_code));
  if v_account.id is null or v_account.state <> 'pending'
     or v_code is null or v_code !~ '^[0-9a-f]{4}(-[0-9a-f]{4}){3}$'
     or p_password is null or char_length(p_password) < 12 or octet_length(p_password) > 72
     or extensions.crypt(v_code, v_account.activation_hash) <> v_account.activation_hash
  then return null; end if;
  update app_private.accounts set state = 'active', activation_hash = null,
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
  v_raw_code text;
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
  v_raw_code := encode(extensions.gen_random_bytes(8), 'hex');
  v_code := substr(v_raw_code,1,4) || '-' || substr(v_raw_code,5,4) || '-'
    || substr(v_raw_code,9,4) || '-' || substr(v_raw_code,13,4);
  insert into app_private.accounts
    (student_id, full_name, username, delivery_email, role, state, activation_hash)
    values (v_student_id, btrim(p_name), p_username, v_email, 'student', 'pending',
            extensions.crypt(v_code, extensions.gen_salt('bf', 12)));
  return jsonb_build_object('id', v_student_id, 'username', p_username,
                            'name', btrim(p_name), 'email', v_email,
                            'activation_code', v_code);
end;
$$;
revoke all on function public.create_student(text,text,text,text) from public, anon, authenticated;
grant execute on function public.create_student(text,text,text,text) to service_role;
