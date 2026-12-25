-- Four numeric digits remain short-lived, one-time, account-scoped and locked
-- permanently after three valid-format mistakes. Longer validity does not
-- remove the attempt cap. Existing expired invitations are NOT revived.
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
            clock_timestamp() + interval '24 hours', 0);
  return jsonb_build_object('id', v_student_id, 'username', p_username,
                            'name', btrim(p_name), 'email', v_email,
                            'activation_code', v_code);
end;
$$;
revoke all on function public.create_student(text,text,text,text) from public, anon, authenticated;
grant execute on function public.create_student(text,text,text,text) to service_role;