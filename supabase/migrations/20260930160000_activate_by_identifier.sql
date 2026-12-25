-- Allow first-time activation with either the issued ID or username.
-- The activation code, not the identifier, proves possession of the invitation.
create or replace function public.activate_with_identifier(
  p_identifier text, p_activation_code text, p_password text
) returns jsonb language plpgsql security definer
set search_path = pg_catalog, extensions, pg_temp as $$
declare
  v_account app_private.accounts;
  v_scope text;
begin
  if p_identifier is null or
     (p_identifier !~ '^EDU-[0-9A-F]{20}$' and
      p_identifier !~ '^[A-Za-z][A-Za-z0-9_.]{2,39}$') then
    return null;
  end if;

  select * into v_account from app_private.accounts
   where student_id = p_identifier or username_key = lower(p_identifier)
   for update;
  v_scope := case when v_account.id is not null
                  then 'activate:' || v_account.student_id
                  else 'activate:unknown:' || lower(p_identifier) end;
  if not app_private.consume_attempt(v_scope) then return null; end if;

  if v_account.id is null or v_account.state <> 'pending'
     or p_activation_code is null or length(p_activation_code) <> 48
     or p_password is null or char_length(p_password) < 12
     or octet_length(p_password) > 72
     or extensions.crypt(p_activation_code, v_account.activation_hash) <> v_account.activation_hash then
    return null;
  end if;

  update app_private.accounts set
    state = 'active', activation_hash = null,
    password_hash = extensions.crypt(p_password, extensions.gen_salt('bf', 12)),
    activated_at = clock_timestamp()
  where id = v_account.id;
  delete from app_private.auth_attempts
   where scope_hash = extensions.digest(v_scope, 'sha256');
  return jsonb_build_object('id', v_account.student_id, 'username', v_account.username,
                            'name', v_account.full_name, 'role', v_account.role);
end;
$$;
revoke all on function public.activate_with_identifier(text,text,text) from public, anon, authenticated;
grant execute on function public.activate_with_identifier(text,text,text) to service_role;
