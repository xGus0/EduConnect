begin;

-- The academic API uses app_private.materials, not public.subject_materials.
alter table app_private.materials
  add column file_name text,
  add column file_size_bytes bigint,
  add column mime_type text,
  add column storage_path text,
  add column category text;
alter table app_private.materials add constraint material_category_valid
  check (category is null or category in ('pdf','slide','exercise','handout','other'));
alter table app_private.materials add constraint material_file_valid check (
  (storage_path is null and file_name is null and file_size_bytes is null and mime_type is null)
  or (storage_path is not null and file_name is not null and file_size_bytes is not null and mime_type is not null
    and char_length(file_name) between 1 and 180 and file_name !~ '[/\\[:cntrl:]]'
    and file_size_bytes between 1 and 10485760
    and storage_path ~ '^[0-9a-f-]{36}/[0-9a-f-]{36}/original\.(pdf|png|jpg|jpeg|webp)$'
    and split_part(storage_path,'/',1) = room_id::text
    and content_text is null and url is not null
    and ((mime_type = 'application/pdf' and kind = 'link' and storage_path like '%.pdf')
      or (mime_type = 'image/png' and kind = 'image' and storage_path like '%.png')
      or (mime_type = 'image/jpeg' and kind = 'image' and (storage_path like '%.jpg' or storage_path like '%.jpeg'))
      or (mime_type = 'image/webp' and kind = 'image' and storage_path like '%.webp')))
);
create unique index materials_storage_path_uq on app_private.materials(storage_path) where storage_path is not null;

create table app_private.material_uploads (
  id uuid primary key default gen_random_uuid(),
  room_id uuid not null references app_private.rooms(id),
  subject_id uuid not null references app_private.subjects(id),
  account_id uuid not null references app_private.accounts(id),
  request_id text not null check (char_length(request_id) between 8 and 128),
  payload_hash bytea not null check (octet_length(payload_hash) = 32),
  storage_path text not null unique,
  file_name text not null,
  file_size_bytes bigint not null check (file_size_bytes between 1 and 10485760),
  mime_type text not null check (mime_type in ('application/pdf','image/png','image/jpeg','image/webp')),
  state text not null default 'pending' check (state in ('pending','committed','aborted')),
  material_id uuid references app_private.materials(id),
  created_at timestamptz not null default now(),
  expires_at timestamptz not null default (now() + interval '15 minutes'),
  unique(room_id,account_id,request_id),
  check ((state='committed') = (material_id is not null))
);
-- Tombstones also track superseded, unreferenced files; a service-side janitor
-- must recheck references and wait for signed-token lifetime before deleting.
create table app_private.material_file_cleanup (
  storage_path text primary key,
  reason text not null check (reason in ('replaced')),
  created_at timestamptz not null default now()
);
alter table app_private.material_file_cleanup enable row level security;
revoke all on app_private.material_file_cleanup from public, anon, authenticated, service_role;
alter table app_private.material_uploads enable row level security;
revoke all on app_private.material_uploads from public, anon, authenticated, service_role;
-- Fail on collision; an existing bucket/policy needs manual audit, never silently adopt it.
insert into storage.buckets (id,name,public,file_size_limit,allowed_mime_types)
values ('materiais','materiais',false,10485760,array['application/pdf','image/png','image/jpeg','image/webp']);
-- No direct access to private upload intents or objects is granted to application roles.

create or replace function app_private.material_json(m app_private.materials)
returns jsonb language sql stable as $$
  select jsonb_build_object(
    'id', m.id, 'room_id', m.room_id, 'subject_id', m.subject_id,
    'title', m.title, 'description', m.description, 'kind', m.kind,
    'category', m.category, 'text', m.content_text, 'url', m.url,
    'status', m.status, 'version', m.version,
    'created_at', app_private.format_instant(m.created_at),
    'updated_at', app_private.format_instant(m.updated_at),
    'file_name', m.file_name, 'file_size_bytes', m.file_size_bytes,
    'mime_type', m.mime_type, 'storage_path', m.storage_path,
    'storage_bucket', case when m.storage_path is not null then 'materiais' else null end
  );
$$;

create or replace function public.academic_prepare_material_upload(
  p_session_token text, p_room_id uuid, p_subject_id uuid, p_request_id text, p_file jsonb
) returns jsonb language plpgsql security definer
set search_path = pg_catalog, extensions, pg_temp as $$
declare
  v_actor app_private.accounts;
  v_caps jsonb;
  v_intent app_private.material_uploads;
  v_hash bytea;
  v_ext text;
  v_name text;
  v_mime text;
  v_size bigint;
begin
  if p_room_id is null or p_subject_id is null or p_request_id is null
    or p_request_id !~ '^[A-Za-z0-9._:-]{8,128}$'
    or p_file is null or jsonb_typeof(p_file) <> 'object'
    or (p_file - 'file_name' - 'file_size_bytes' - 'mime_type') <> '{}'::jsonb then
    return jsonb_build_object('error_code','invalid_arguments');
  end if;
  v_name := p_file->>'file_name'; v_mime := p_file->>'mime_type';
  if jsonb_typeof(p_file->'file_size_bytes') <> 'number' or p_file->>'file_size_bytes' !~ '^[0-9]+$' then
    return jsonb_build_object('error_code','invalid_arguments');
  end if;
  if char_length(p_file->>'file_size_bytes') > 8 then return jsonb_build_object('error_code','file_too_large'); end if;
  v_size := (p_file->>'file_size_bytes')::bigint;
  if v_size < 1 or v_size > 10485760 then return jsonb_build_object('error_code','file_too_large'); end if;
  v_ext := lower(substring(v_name from '\.([^.]+)$'));
  if v_name is null or v_mime is null or char_length(v_name) not between 1 and 180
    or v_name ~ '[/\\[:cntrl:]]' or v_ext is null
    or not ((v_ext='pdf' and v_mime='application/pdf')
      or (v_ext='png' and v_mime='image/png')
      or (v_ext in ('jpg','jpeg') and v_mime='image/jpeg')
      or (v_ext='webp' and v_mime='image/webp')) then
    return jsonb_build_object('error_code','unsupported_media_type');
  end if;
  v_actor := app_private.session_account(p_session_token);
  if v_actor.id is null then return null; end if;
  if not exists (select 1 from app_private.subjects where id=p_subject_id and room_id=p_room_id) then
    return jsonb_build_object('error_code','invalid_arguments');
  end if;
  v_caps := public.room_capabilities(p_session_token,p_room_id,p_subject_id);
  if v_caps is null or (v_caps->>'can_upload_documents')::boolean is not true
    or ((v_caps->>'room_role')='teacher' and not (v_caps->'allowed_subject_ids' ? p_subject_id::text)) then
    return jsonb_build_object('error_code','denied');
  end if;
  v_hash := extensions.digest((jsonb_build_object('subject_id',p_subject_id,'file',p_file))::text,'sha256');
  -- Serialize all preparations by actor/room so the five-open-intents cap cannot race.
  perform pg_advisory_xact_lock(hashtextextended('material_prepare:'||p_room_id::text||':'||v_actor.id::text,0));
  select * into v_intent from app_private.material_uploads
    where room_id=p_room_id and account_id=v_actor.id and request_id=p_request_id for update;
  if v_intent.id is not null then
    if v_intent.payload_hash <> v_hash then return jsonb_build_object('error_code','idempotency_conflict'); end if;
    if v_intent.state <> 'pending' or v_intent.expires_at <= now() then
      return jsonb_build_object('error_code','upload_expired');
    end if;
  else
    if (select count(*) from app_private.material_uploads
      where room_id=p_room_id and account_id=v_actor.id and state='pending' and expires_at>now()) >= 5 then
      return jsonb_build_object('error_code','rate_limited');
    end if;
    v_intent.id := gen_random_uuid();
    insert into app_private.material_uploads
      (id,room_id,subject_id,account_id,request_id,payload_hash,storage_path,file_name,file_size_bytes,mime_type)
    values (v_intent.id,p_room_id,p_subject_id,v_actor.id,p_request_id,v_hash,
      p_room_id::text||'/'||v_intent.id::text||'/original.'||v_ext,v_name,v_size,v_mime)
    returning * into v_intent;
  end if;
  return jsonb_build_object('upload_id',v_intent.id,'bucket','materiais',
    'storage_path',v_intent.storage_path,'expires_at',app_private.format_instant(v_intent.expires_at));
end;
$$;

create or replace function public.academic_abort_material_upload(
  p_session_token text,p_room_id uuid,p_upload_id uuid
) returns jsonb language plpgsql security definer
set search_path = pg_catalog, extensions, pg_temp as $$
declare
  v_actor app_private.accounts;
  v_intent app_private.material_uploads;
  v_caps jsonb;
begin
  v_actor := app_private.session_account(p_session_token);
  if v_actor.id is null then return null; end if;
  select * into v_intent from app_private.material_uploads
    where id=p_upload_id and room_id=p_room_id for update;
  if v_intent.id is null then return jsonb_build_object('error_code','not_found'); end if;
  if v_intent.account_id <> v_actor.id then
    v_caps := public.room_capabilities(p_session_token,p_room_id,v_intent.subject_id);
    if v_caps is null or (v_caps->>'can_admin')::boolean is not true then
      return jsonb_build_object('error_code','denied');
    end if;
  end if;
  if v_intent.state='committed' then
    return jsonb_build_object('state','committed','material_id',v_intent.material_id);
  end if;
  update app_private.material_uploads set state='aborted' where id=v_intent.id;
  return jsonb_build_object('state','aborted');
end;
$$;
revoke all on function public.academic_prepare_material_upload(text,uuid,uuid,text,jsonb),
  public.academic_abort_material_upload(text,uuid,uuid) from public,anon,authenticated;
grant execute on function public.academic_prepare_material_upload(text,uuid,uuid,text,jsonb),
  public.academic_abort_material_upload(text,uuid,uuid) to service_role;

-- SECURITY DEFINER runs as the owner; no storage.objects RLS policy is created.
create or replace function public.academic_get_material(
  p_session_token text,p_room_id uuid,p_material_id uuid
) returns jsonb language plpgsql security definer
set search_path = pg_catalog, extensions, pg_temp as $$
declare
  v_caps jsonb;
  v_material app_private.materials;
begin
  select * into v_material from app_private.materials where id=p_material_id and room_id=p_room_id;
  if v_material.id is null then return jsonb_build_object('error_code','not_found'); end if;
  v_caps := public.room_capabilities(p_session_token,p_room_id,v_material.subject_id);
  if v_caps is null or (v_caps->>'can_read')::boolean is not true
    or ((v_caps->>'room_role')='teacher' and not (v_caps->'allowed_subject_ids' ? v_material.subject_id::text)) then
    return jsonb_build_object('error_code','denied');
  end if;
  return jsonb_build_object('material',app_private.material_json(v_material));
end;
$$;

create or replace function public.academic_inspect_material_upload(
  p_session_token text,p_room_id uuid,p_upload_id uuid,p_subject_id uuid,
  p_request_id text,p_material jsonb,p_expected_version int
) returns jsonb language plpgsql security definer
set search_path = pg_catalog, extensions, pg_temp as $$
declare
  v_actor app_private.accounts;
  v_caps jsonb;
  v_intent app_private.material_uploads;
  v_mutation app_private.academic_mutations;
  v_hash bytea;
begin
  v_actor := app_private.session_account(p_session_token);
  if v_actor.id is null then return null; end if;
  v_caps := public.room_capabilities(p_session_token,p_room_id,p_subject_id);
  if v_caps is null or (v_caps->>'can_upload_documents')::boolean is not true
    or ((v_caps->>'room_role')='teacher' and not (v_caps->'allowed_subject_ids' ? p_subject_id::text)) then
    return jsonb_build_object('error_code','denied');
  end if;
  if p_expected_version is not null and exists (
    select 1 from app_private.materials where id=(p_material->>'id')::uuid and room_id=p_room_id
      and subject_id<>p_subject_id and (v_caps->>'room_role')='teacher'
      and not (v_caps->'allowed_subject_ids' ? subject_id::text)
  ) then return jsonb_build_object('error_code','denied'); end if;
  if p_material->>'upload_id' is distinct from p_upload_id::text then
    return jsonb_build_object('error_code','invalid_arguments');
  end if;
  v_hash := extensions.digest(p_material::text||':'||coalesce(p_expected_version::text,'null'),'sha256');
  select * into v_mutation from app_private.academic_mutations where room_id=p_room_id and request_id=p_request_id;
  if v_mutation.id is not null then
    if v_mutation.account_id=v_actor.id and v_mutation.action='upsert_material' and v_mutation.payload_hash=v_hash then
      return jsonb_build_object('replay',true);
    end if;
    return jsonb_build_object('error_code','idempotency_conflict');
  end if;
  select * into v_intent from app_private.material_uploads where id=p_upload_id;
  if v_intent.id is null then return jsonb_build_object('error_code','upload_missing'); end if;
  if v_intent.account_id<>v_actor.id or v_intent.room_id<>p_room_id or v_intent.subject_id<>p_subject_id then
    return jsonb_build_object('error_code','denied');
  end if;
  if v_intent.state<>'pending' or v_intent.expires_at<=now() then
    return jsonb_build_object('error_code','upload_expired');
  end if;
  return jsonb_build_object('replay',false,'storage_path',v_intent.storage_path,
    'file_size_bytes',v_intent.file_size_bytes,'mime_type',v_intent.mime_type);
end;
$$;
revoke all on function public.academic_inspect_material_upload(text,uuid,uuid,uuid,text,jsonb,int)
  from public,anon,authenticated;
grant execute on function public.academic_inspect_material_upload(text,uuid,uuid,uuid,text,jsonb,int) to service_role;

create or replace function public.academic_upsert_material(
  p_session_token text,p_room_id uuid,p_material jsonb,p_expected_version int,p_request_id text
) returns jsonb language plpgsql security definer
set search_path = pg_catalog, extensions, pg_temp as $$
declare
  v_actor app_private.accounts;
  v_caps jsonb;
  v_mutation app_private.academic_mutations;
  v_intent app_private.material_uploads;
  v_material app_private.materials;
  v_id uuid;
  v_subject_id uuid;
  v_hash bytea;
  v_result jsonb;
  v_file boolean;
  v_path text;
  v_url text;
  v_old_path text;
  v_supabase_url text;
begin
  if p_room_id is null or p_material is null or p_request_id is null
    or p_request_id !~ '^[A-Za-z0-9._:-]{8,128}$'
    or (p_material - 'id' - 'subject_id' - 'title' - 'description' - 'kind' - 'category'
       - 'text' - 'url' - 'status' - 'upload_id' - 'file_name' - 'file_size_bytes'
       - 'mime_type' - 'storage_path') <> '{}'::jsonb then
    return jsonb_build_object('error_code','invalid_arguments');
  end if;
  v_actor := app_private.session_account(p_session_token);
  if v_actor.id is null then return null; end if;
  v_id := (p_material->>'id')::uuid;
  v_subject_id := (p_material->>'subject_id')::uuid;
  if v_subject_id is null or not exists (select 1 from app_private.subjects where id=v_subject_id and room_id=p_room_id) then
    return jsonb_build_object('error_code','invalid_arguments');
  end if;
  v_caps := public.room_capabilities(p_session_token,p_room_id,v_subject_id);
  if v_caps is null or (v_caps->>'can_upload_documents')::boolean is not true
    or ((v_caps->>'room_role')='teacher' and not (v_caps->'allowed_subject_ids' ? v_subject_id::text)) then
    return jsonb_build_object('error_code','denied');
  end if;
  v_file := p_material->>'upload_id' is not null;
  if p_material->>'kind' not in ('text','link','image') or p_material->>'kind' is null
    or p_material->>'status' not in ('draft','published','archived') or p_material->>'status' is null
    or p_material->>'title' is null or char_length(btrim(p_material->>'title')) not between 1 and 160
    or char_length(coalesce(p_material->>'description','')) > 8000 then
    return jsonb_build_object('error_code','invalid_arguments');
  end if;
  if v_file and (p_material->>'storage_path' is null or p_material->>'file_name' is null
    or p_material->>'file_size_bytes' is null or p_material->>'mime_type' is null
    or p_material->>'url' is not null or p_material->>'text' is not null)
    or (not v_file and (p_material->>'storage_path' is not null or p_material->>'file_name' is not null
    or p_material->>'file_size_bytes' is not null or p_material->>'mime_type' is not null))
    or (p_material->>'category' is not null and p_material->>'category' not in ('pdf','slide','exercise','handout','other')) then
    return jsonb_build_object('error_code','invalid_arguments');
  end if;
  perform pg_advisory_xact_lock(hashtextextended(p_room_id::text||':'||p_request_id,0));
  v_hash := extensions.digest(p_material::text||':'||coalesce(p_expected_version::text,'null'),'sha256');
  select * into v_mutation from app_private.academic_mutations
    where room_id=p_room_id and request_id=p_request_id for update;
  if v_mutation.id is not null then
    if v_mutation.account_id=v_actor.id and v_mutation.action='upsert_material' and v_mutation.payload_hash=v_hash then
      return v_mutation.response;
    end if;
    return jsonb_build_object('error_code','idempotency_conflict');
  end if;
  if p_expected_version is not null then
    if v_id is null then return jsonb_build_object('error_code','invalid_arguments'); end if;
    select * into v_material from app_private.materials
      where id=v_id and room_id=p_room_id for update;
    if v_material.id is null then return jsonb_build_object('error_code','not_found'); end if;
    if v_material.version<>p_expected_version then return jsonb_build_object('error_code','version_conflict'); end if;
    if (v_caps->>'room_role')='teacher' and not (v_caps->'allowed_subject_ids' ? v_material.subject_id::text) then
      return jsonb_build_object('error_code','denied');
    end if;
    if not v_file and v_material.storage_path is not null then
      return jsonb_build_object('error_code','file_edit_requires_upload');
    end if;
    v_old_path := v_material.storage_path;
  elsif v_id is not null and exists (select 1 from app_private.materials where id=v_id) then
    return jsonb_build_object('error_code','version_conflict');
  end if;
  if v_file then
    select * into v_intent from app_private.material_uploads
      where id=(p_material->>'upload_id')::uuid for update;
    if v_intent.id is null then return jsonb_build_object('error_code','upload_missing'); end if;
    if v_intent.account_id<>v_actor.id or v_intent.room_id<>p_room_id or v_intent.subject_id<>v_subject_id then
      return jsonb_build_object('error_code','denied');
    end if;
    if v_intent.state<>'pending' or v_intent.expires_at<=now() then
      return jsonb_build_object('error_code','upload_expired');
    end if;
    if v_intent.storage_path<>p_material->>'storage_path'
      or v_intent.file_name<>p_material->>'file_name'
      or v_intent.mime_type<>p_material->>'mime_type'
      or v_intent.file_size_bytes::text<>p_material->>'file_size_bytes' then
      return jsonb_build_object('error_code','file_metadata_mismatch');
    end if;
    if not exists (select 1 from storage.objects where bucket_id='materiais' and name=v_intent.storage_path) then
      return jsonb_build_object('error_code','upload_missing');
    end if;
    if not exists (select 1 from storage.objects where bucket_id='materiais' and name=v_intent.storage_path
      and metadata->>'mimetype'=v_intent.mime_type
      and metadata->>'size' ~ '^[0-9]+$'
      and char_length(metadata->>'size') <= 8
      and (metadata->>'size')::bigint=v_intent.file_size_bytes) then
      return jsonb_build_object('error_code','file_metadata_mismatch');
    end if;
    v_path := v_intent.storage_path;
    -- Canonical, unsigned private URI: it does not grant access to the object.
    v_supabase_url := nullif(current_setting('app.supabase_url',true),'');
    if v_supabase_url is null or v_supabase_url !~ '^https://[a-z0-9][a-z0-9-]*\.supabase\.co$' then
      return jsonb_build_object('error_code','storage_unavailable');
    end if;
    v_url := v_supabase_url||'/storage/v1/object/authenticated/materiais/'||v_path;
  else
    v_path := null;
    v_url := p_material->>'url';
  end if;
  v_id := coalesce(v_id,gen_random_uuid());
  if p_expected_version is null then
    insert into app_private.materials
      (id,room_id,subject_id,title,description,kind,category,content_text,url,status,
       file_name,file_size_bytes,mime_type,storage_path,created_by,created_at,updated_at,version,archived)
    values (v_id,p_room_id,v_subject_id,btrim(p_material->>'title'),coalesce(p_material->>'description',''),
      p_material->>'kind',p_material->>'category',p_material->>'text',v_url,p_material->>'status',
      v_intent.file_name,v_intent.file_size_bytes,v_intent.mime_type,v_path,v_actor.id,now(),now(),1,
      p_material->>'status'='archived') returning * into v_material;
  else
    update app_private.materials set subject_id=v_subject_id,title=btrim(p_material->>'title'),
      description=coalesce(p_material->>'description',''),kind=p_material->>'kind',category=p_material->>'category',
      content_text=p_material->>'text',url=v_url,status=p_material->>'status',
      file_name=v_intent.file_name,file_size_bytes=v_intent.file_size_bytes,mime_type=v_intent.mime_type,
      storage_path=v_path,archived=p_material->>'status'='archived',version=version+1,updated_at=now()
    where id=v_id returning * into v_material;
  end if;
  if v_file then
    update app_private.material_uploads set state='committed',material_id=v_id where id=v_intent.id;
  end if;
  if v_old_path is not null and v_old_path is distinct from v_path then
    insert into app_private.material_file_cleanup(storage_path,reason) values (v_old_path,'replaced')
      on conflict (storage_path) do nothing;
  end if;
  v_result := jsonb_build_object('material',app_private.material_json(v_material));
  insert into app_private.academic_mutations(room_id,request_id,action,account_id,payload_hash,response)
    values (p_room_id,p_request_id,'upsert_material',v_actor.id,v_hash,v_result);
  return v_result;
end;
$$;

commit;

