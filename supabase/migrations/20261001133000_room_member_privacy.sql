-- Students see their own membership only. Room administrators and developers
-- may inspect the roster for role assignment. Never expose classmates to every student.
create or replace function public.list_rooms(p_session_token text)
returns jsonb language plpgsql security definer
set search_path = pg_catalog, extensions, pg_temp as $$
declare v_actor app_private.accounts;
begin
  v_actor := app_private.session_account(p_session_token);
  if v_actor.id is null then return null; end if;
  return coalesce((select jsonb_agg(jsonb_build_object(
      'id',r.id, 'name',r.name, 'created_at',r.created_at,
      'members',coalesce((select jsonb_agg(jsonb_build_object(
        'account_id',a.student_id,'name',a.full_name,'role',m.role) order by a.full_name,a.student_id)
        from app_private.room_members m join app_private.accounts a on a.id=m.account_id
        where m.room_id=r.id and (m.account_id=v_actor.id or v_actor.is_developer is true or
          (v_actor.role='admin' and exists(select 1 from app_private.room_members own
            where own.room_id=r.id and own.account_id=v_actor.id and own.role='admin')))),'[]'::jsonb),
      'subjects',coalesce((select jsonb_agg(jsonb_build_object(
        'id',s.id,'room_id',s.room_id,'name',s.name) order by s.name,s.id)
        from app_private.subjects s where s.room_id=r.id),'[]'::jsonb)) order by r.name,r.id)
    from app_private.rooms r
    where v_actor.is_developer is true or exists (
      select 1 from app_private.room_members own
      where own.room_id=r.id and own.account_id=v_actor.id)), '[]'::jsonb);
end;
$$;

-- Leadership is a promotion of an already enrolled student, never an implicit
-- enrollment via a forged assignment request. Unique index enforces one leader.
create or replace function public.upsert_member(
  p_session_token text, p_room_id uuid, p_account_id text, p_role text
) returns jsonb language plpgsql security definer
set search_path = pg_catalog, extensions, pg_temp as $$
declare v_actor app_private.accounts; v_target app_private.accounts;
begin
  v_actor := app_private.session_account(p_session_token);
  if v_actor.id is null or p_room_id is null or p_account_id is null
     or p_account_id !~ '^267341[0-9]{8}$'
     or p_role is null or p_role not in ('student','leader','admin') then return null; end if;
  if not exists (select 1 from app_private.rooms where id=p_room_id) then return null; end if;
  if v_actor.is_developer is not true and
     (v_actor.role <> 'admin' or p_role = 'admin' or not exists (
       select 1 from app_private.room_members m
       where m.room_id=p_room_id and m.account_id=v_actor.id and m.role='admin'))
  then return null; end if;
  select * into v_target from app_private.accounts where student_id=p_account_id;
  if v_target.id is null or (p_role='admin' and v_target.role <> 'admin')
     or (p_role in ('student','leader') and v_target.role <> 'student') then return null; end if;
  if p_role='leader' and not exists(select 1 from app_private.room_members
    where room_id=p_room_id and account_id=v_target.id and role in ('student','leader')) then return null; end if;
  if v_actor.is_developer is not true and exists (
    select 1 from app_private.room_members m join app_private.accounts a on a.id=m.account_id
    where m.room_id=p_room_id and m.account_id=v_target.id
      and (m.role='admin' or a.is_developer is true)) then return null; end if;
  insert into app_private.room_members(room_id,account_id,role)
    values(p_room_id,v_target.id,p_role)
    on conflict (room_id,account_id) do update set role=excluded.role;
  return jsonb_build_object('room_id',p_room_id,'account_id',v_target.student_id,'role',p_role);
end;
$$;
