-- Migration: 20261004215500_login_session_v2_email.sql
-- Allow login_session_v2 to accept up to 254 characters and resolve by username, ID, or delivery_email.

set search_path = pg_catalog, extensions, pg_temp;

create or replace function public.login_session_v2(p_identifier text, p_password text)
returns jsonb language plpgsql security definer
set search_path = pg_catalog, extensions, pg_temp as $$
declare
  v_legacy jsonb;
  v_account_id uuid;
  v_account app_private.accounts;
  v_scope text;
begin
  if p_identifier is null or char_length(p_identifier) not between 3 and 254 or p_password is null then
    return null;
  end if;

  select id into v_account_id from app_private.accounts
   where username_key = lower(p_identifier)
      or (username_key = 'gustavo' and lower(p_identifier) = 'gustavohenderson')
      or lower(student_id) = lower(p_identifier)
      or lower(delivery_email) = lower(p_identifier);

  v_scope := case when v_account_id is not null then 'login:account:' || v_account_id::text
                  else 'login:unknown:' || lower(p_identifier) end;
  perform pg_advisory_xact_lock(hashtextextended(v_scope, 0));

  if v_account_id is not null then
    select * into v_account from app_private.accounts where id = v_account_id for update;
    if v_account.id is null then return null; end if;
    v_legacy := public.login(v_account.student_id, p_password);
  else
    v_legacy := public.login(p_identifier, p_password);
  end if;

  if v_legacy is null then return null; end if;

  delete from app_private.sessions
   where token_hash = extensions.digest(decode(v_legacy->>'session_token', 'hex'), 'sha256')
   returning account_id into v_account_id;

  return app_private.issue_session_family_v2(v_account_id);
end;
$$;

revoke all on function public.login_session_v2(text, text) from public, anon, authenticated;
grant execute on function public.login_session_v2(text, text) to service_role;
