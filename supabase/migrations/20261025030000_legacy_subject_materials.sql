begin;

-- Description: Integrate legacy activities (public.atividades) into authenticated subject materials flow.
-- Preserves canonical app_private.materials, deduplicates by storage_path and id,
-- validates session, room membership, capabilities, and room/subject-scoped storage paths.

-- 1. Prerequisites validation
do $$
begin
  if not exists (
    select 1 from pg_tables where schemaname = 'public' and tablename = 'atividades'
  ) then
    raise exception 'Prerequisite table public.atividades does not exist.';
  end if;
  if not exists (
    select 1 from pg_tables where schemaname = 'app_private' and tablename = 'materials'
  ) then
    raise exception 'Prerequisite table app_private.materials does not exist.';
  end if;
end $$;

-- 2. Helper to build consistent JSON envelope for legacy materials
create or replace function app_private.legacy_material_json(a public.atividades, p_room_id uuid)
returns jsonb language sql stable as $$
  select jsonb_build_object(
    'id', a.id,
    'room_id', p_room_id,
    'subject_id', a.subject_id,
    'title', btrim(a.titulo),
    'description', '',
    'kind', case
      when lower(substring(a.caminho from '\.([^.]+)$')) in ('png','jpg','jpeg','webp') then 'image'
      else 'link'
    end,
    'category', case
      when lower(substring(a.caminho from '\.([^.]+)$')) = 'pdf' then 'pdf'
      when lower(substring(a.caminho from '\.([^.]+)$')) in ('ppt','pptx') then 'slide'
      when lower(substring(a.caminho from '\.([^.]+)$')) in ('doc','docx','odt','txt','md','xlsx') then 'handout'
      else 'other'
    end,
    'text', null,
    'url', null,
    'status', 'published',
    'version', 1,
    'created_at', app_private.format_instant(a.created_at),
    'updated_at', app_private.format_instant(a.created_at),
    'file_name', regexp_replace(a.caminho, '^.*/', ''),
    'file_size_bytes', null,
    'mime_type', case lower(substring(a.caminho from '\.([^.]+)$'))
      when 'pdf' then 'application/pdf'
      when 'png' then 'image/png'
      when 'jpg' then 'image/jpeg'
      when 'jpeg' then 'image/jpeg'
      when 'webp' then 'image/webp'
      when 'docx' then 'application/vnd.openxmlformats-officedocument.wordprocessingml.document'
      when 'pptx' then 'application/vnd.openxmlformats-officedocument.presentationml.presentation'
      when 'xlsx' then 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'
      when 'odt' then 'application/vnd.oasis.opendocument.text'
      when 'txt' then 'text/plain'
      when 'md' then 'text/plain'
      when 'doc' then 'application/msword'
      when 'ppt' then 'application/vnd.ms-powerpoint'
      else 'application/octet-stream'
    end,
    'storage_path', a.caminho,
    'storage_bucket', 'atividades'
  );
$$;

revoke all on function app_private.legacy_material_json(public.atividades, uuid) from public, anon, authenticated;
grant execute on function app_private.legacy_material_json(public.atividades, uuid) to service_role;

-- 3. Replace academic_list_materials with union of canonical and legacy materials
create or replace function public.academic_list_materials(
  p_session_token text,
  p_room_id uuid,
  p_subject_id uuid default null,
  p_query text default '',
  p_limit int default 50,
  p_cursor text default null,
  p_include_archived boolean default false
) returns jsonb language plpgsql security definer
set search_path = pg_catalog, extensions, pg_temp as $$
declare
  v_caps jsonb;
  v_limit int := coalesce(p_limit, 50);
  v_offset int := 0;
  v_total_count int;
  v_rows jsonb;
  v_next_cursor text := null;
  v_q text := btrim(coalesce(p_query, ''));
begin
  if p_session_token is null or p_session_token !~ '^[0-9a-f]{64}$'
    or p_room_id is null then
    return null;
  end if;

  v_caps := public.room_capabilities(p_session_token, p_room_id, p_subject_id);
  if v_caps is null or (v_caps->>'can_read')::boolean is not true then
    return null;
  end if;
  if (v_caps->>'room_role') = 'teacher' and p_subject_id is not null
    and not (v_caps->'allowed_subject_ids' ? p_subject_id::text) then
    return null;
  end if;

  if v_limit < 1 or v_limit > 50 then v_limit := 50; end if;
  if p_cursor is not null and p_cursor ~ '^offset:[0-9]+$' then
    v_offset := substring(p_cursor from 8)::int;
  end if;

  with combined as (
    -- Canonical materials from app_private.materials
    select
      m.id,
      m.room_id,
      m.subject_id,
      m.title,
      coalesce(m.description, '') as description,
      m.kind,
      m.category,
      m.content_text as text,
      m.url,
      m.status,
      m.version,
      app_private.format_instant(m.created_at) as created_at,
      app_private.format_instant(m.updated_at) as updated_at,
      m.created_at as sort_created_at,
      m.file_name,
      m.file_size_bytes,
      m.mime_type,
      m.storage_path,
      case when m.storage_path is not null then 'materiais' else null end as storage_bucket
    from app_private.materials m
    where m.room_id = p_room_id
      and (p_subject_id is null or m.subject_id = p_subject_id)
      and (coalesce(p_include_archived, false) or (m.status <> 'archived' and not m.archived))
      and (v_q = '' or m.title ilike '%' || v_q || '%' or m.description ilike '%' || v_q || '%' or coalesce(m.content_text, '') ilike '%' || v_q || '%')

    union all

    -- Legacy activities from public.atividades
    select
      a.id,
      p_room_id as room_id,
      a.subject_id,
      btrim(a.titulo) as title,
      '' as description,
      case
        when lower(substring(a.caminho from '\.([^.]+)$')) in ('png','jpg','jpeg','webp') then 'image'
        else 'link'
      end as kind,
      case
        when lower(substring(a.caminho from '\.([^.]+)$')) = 'pdf' then 'pdf'
        when lower(substring(a.caminho from '\.([^.]+)$')) in ('ppt','pptx') then 'slide'
        when lower(substring(a.caminho from '\.([^.]+)$')) in ('doc','docx','odt','txt','md','xlsx') then 'handout'
        else 'other'
      end as category,
      null as text,
      null as url,
      'published' as status,
      1 as version,
      app_private.format_instant(a.created_at) as created_at,
      app_private.format_instant(a.created_at) as updated_at,
      a.created_at as sort_created_at,
      regexp_replace(a.caminho, '^.*/', '') as file_name,
      null::bigint as file_size_bytes,
      case lower(substring(a.caminho from '\.([^.]+)$'))
        when 'pdf' then 'application/pdf'
        when 'png' then 'image/png'
        when 'jpg' then 'image/jpeg'
        when 'jpeg' then 'image/jpeg'
        when 'webp' then 'image/webp'
        when 'docx' then 'application/vnd.openxmlformats-officedocument.wordprocessingml.document'
        when 'pptx' then 'application/vnd.openxmlformats-officedocument.presentationml.presentation'
        when 'xlsx' then 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'
        when 'odt' then 'application/vnd.oasis.opendocument.text'
        when 'txt' then 'text/plain'
        when 'md' then 'text/plain'
        when 'doc' then 'application/msword'
        when 'ppt' then 'application/vnd.ms-powerpoint'
        else 'application/octet-stream'
      end as mime_type,
      a.caminho as storage_path,
      'atividades' as storage_bucket
    from public.atividades a
    join app_private.subjects s on s.id = a.subject_id and s.room_id = p_room_id
    where a.caminho like (p_room_id::text || '/%')
      and a.subject_id is not null
      and a.caminho like (p_room_id::text || '/' || a.subject_id::text || '/%')
      and array_length(string_to_array(a.caminho, '/'), 1) = 3
      and split_part(a.caminho, '/', 3) not in ('', '.', '..')
      and (p_subject_id is null or a.subject_id = p_subject_id)
      and ((v_caps->>'room_role') <> 'teacher' or (v_caps->'allowed_subject_ids' ? a.subject_id::text))
      and (v_q = '' or a.titulo ilike '%' || v_q || '%' or coalesce(a.disciplina, '') ilike '%' || v_q || '%')
      and not exists (
        select 1 from app_private.materials cm
        where cm.room_id = p_room_id and (cm.storage_path = a.caminho or cm.id = a.id)
      )
  ), page as (
    select * from combined
    order by sort_created_at desc, id desc
    limit v_limit offset v_offset
  )
  select (select count(*) from combined), coalesce(jsonb_agg(
    jsonb_build_object(
      'id', c.id,
      'room_id', c.room_id,
      'subject_id', c.subject_id,
      'title', c.title,
      'description', c.description,
      'kind', c.kind,
      'category', c.category,
      'text', c.text,
      'url', c.url,
      'status', c.status,
      'version', c.version,
      'created_at', c.created_at,
      'updated_at', c.updated_at,
      'file_name', c.file_name,
      'file_size_bytes', c.file_size_bytes,
      'mime_type', c.mime_type,
      'storage_path', c.storage_path,
      'storage_bucket', c.storage_bucket
    )
  ), '[]'::jsonb)
  into v_total_count, v_rows
  from page c;

  if v_offset + v_limit < v_total_count then
    v_next_cursor := 'offset:' || (v_offset + v_limit)::text;
  end if;

  return jsonb_build_object(
    'materials', v_rows,
    'next_cursor', v_next_cursor,
    'total_count', v_total_count,
    'capabilities', v_caps
  );
end;
$$;

-- 4. Replace academic_get_material with fallback to public.atividades
create or replace function public.academic_get_material(
  p_session_token text,
  p_room_id uuid,
  p_material_id uuid
) returns jsonb language plpgsql security definer
set search_path = pg_catalog, extensions, pg_temp as $$
declare
  v_caps jsonb;
  v_material app_private.materials;
  v_atividade public.atividades;
begin
  if p_session_token is null or p_session_token !~ '^[0-9a-f]{64}$'
    or p_room_id is null or p_material_id is null then
    return null;
  end if;

  select * into v_material from app_private.materials
    where id = p_material_id and room_id = p_room_id;
  if v_material.id is not null then
    v_caps := public.room_capabilities(p_session_token, p_room_id, v_material.subject_id);
    if v_caps is null or (v_caps->>'can_read')::boolean is not true
      or ((v_caps->>'room_role') = 'teacher' and not (v_caps->'allowed_subject_ids' ? v_material.subject_id::text)) then
      return jsonb_build_object('error_code', 'denied');
    end if;
    return jsonb_build_object('material', app_private.material_json(v_material));
  end if;

  select a.* into v_atividade
  from public.atividades a
  join app_private.subjects s on s.id = a.subject_id and s.room_id = p_room_id
  where a.id = p_material_id
    and a.caminho like (p_room_id::text || '/%')
    and a.subject_id is not null
    and a.caminho like (p_room_id::text || '/' || a.subject_id::text || '/%')
    and array_length(string_to_array(a.caminho, '/'), 1) = 3
    and split_part(a.caminho, '/', 3) not in ('', '.', '..');

  if v_atividade.id is null then
    return jsonb_build_object('error_code', 'not_found');
  end if;

  v_caps := public.room_capabilities(p_session_token, p_room_id, v_atividade.subject_id);
  if v_caps is null or (v_caps->>'can_read')::boolean is not true
    or ((v_caps->>'room_role') = 'teacher' and not (v_caps->'allowed_subject_ids' ? v_atividade.subject_id::text)) then
    return jsonb_build_object('error_code', 'denied');
  end if;

  return jsonb_build_object('material', app_private.legacy_material_json(v_atividade, p_room_id));
end;
$$;

-- 5. Privileges strictly to service_role; revoked from public/anon/authenticated
revoke all on function public.academic_list_materials(text, uuid, uuid, text, int, text, boolean) from public, anon, authenticated;
grant execute on function public.academic_list_materials(text, uuid, uuid, text, int, text, boolean) to service_role;

revoke all on function public.academic_get_material(text, uuid, uuid) from public, anon, authenticated;
grant execute on function public.academic_get_material(text, uuid, uuid) to service_role;

commit;
