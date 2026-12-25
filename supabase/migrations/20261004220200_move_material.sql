-- Migration: 20261004220200_move_material.sql
-- RPC to move an academic material from one subject to another within the same classroom.

set search_path = pg_catalog, extensions, pg_temp;

create or replace function public.move_material(
  p_session_token text,
  p_material_id uuid,
  p_target_subject_id uuid
)
returns jsonb language plpgsql security definer
set search_path = pg_catalog, extensions, pg_temp as $$
declare
  v_actor app_private.accounts;
  v_material app_private.subject_materials;
  v_target_subject app_private.subjects;
begin
  v_actor := app_private.session_account(p_session_token);
  if v_actor.id is null or p_material_id is null or p_target_subject_id is null then
    return null;
  end if;

  -- Load the existing material
  select * into v_material from app_private.subject_materials where id = p_material_id;
  if v_material.id is null then return null; end if;

  -- Verify target subject exists and belongs to the same room
  select * into v_target_subject from app_private.subjects where id = p_target_subject_id;
  if v_target_subject.id is null or v_target_subject.room_id <> v_material.room_id then
    return null;
  end if;

  -- Permission: developer, or admin/teacher/leader/vice_leader in the room
  if v_actor.is_developer is not true and not exists (
    select 1 from app_private.room_members m
     where m.room_id = v_material.room_id and m.account_id = v_actor.id
       and m.role in ('admin', 'teacher', 'leader', 'vice_leader')
  ) then
    return null;
  end if;

  -- Execute update
  update app_private.subject_materials
     set subject_id = p_target_subject_id
   where id = p_material_id
  returning * into v_material;

  return jsonb_build_object(
    'id', v_material.id,
    'room_id', v_material.room_id,
    'subject_id', v_material.subject_id,
    'target_subject_name', v_target_subject.name,
    'title', v_material.title
  );
end;
$$;

revoke all on function public.move_material(text, uuid, uuid) from public, anon, authenticated;
grant execute on function public.move_material(text, uuid, uuid) to service_role;
