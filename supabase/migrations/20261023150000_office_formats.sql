begin;

-- 1. Extend allowed MIME types on the materiais storage bucket
update storage.buckets
set allowed_mime_types = array[
  'application/pdf',
  'image/png',
  'image/jpeg',
  'image/webp',
  'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
  'application/vnd.openxmlformats-officedocument.presentationml.presentation',
  'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
  'application/vnd.oasis.opendocument.text',
  'text/plain'
]
where id = 'materiais';

-- 2. Extend CHECK constraint on app_private.material_uploads
alter table app_private.material_uploads
  drop constraint if exists material_uploads_mime_type_check;

alter table app_private.material_uploads
  add constraint material_uploads_mime_type_check check (
    mime_type in (
      'application/pdf',
      'image/png',
      'image/jpeg',
      'image/webp',
      'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
      'application/vnd.openxmlformats-officedocument.presentationml.presentation',
      'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      'application/vnd.oasis.opendocument.text',
      'text/plain'
    )
  );

-- 3. Extend material_file_valid constraint on app_private.materials
alter table app_private.materials
  drop constraint if exists material_file_valid;

alter table app_private.materials
  add constraint material_file_valid check (
    (storage_path is null and file_name is null and file_size_bytes is null and mime_type is null)
    or (storage_path is not null and file_name is not null and file_size_bytes is not null and mime_type is not null
      and char_length(file_name) between 1 and 180 and file_name !~ '[/\\[:cntrl:]]'
      and file_size_bytes between 1 and 10485760
      and storage_path ~ '^[0-9a-f-]{36}/[0-9a-f-]{36}/original\.(pdf|png|jpg|jpeg|webp|docx|pptx|xlsx|odt|txt|md)$'
      and split_part(storage_path,'/',1) = room_id::text
      and content_text is null and url is not null
      and ((mime_type = 'application/pdf' and kind = 'link' and storage_path like '%.pdf')
        or (mime_type = 'image/png' and kind = 'image' and storage_path like '%.png')
        or (mime_type = 'image/jpeg' and kind = 'image' and (storage_path like '%.jpg' or storage_path like '%.jpeg'))
        or (mime_type = 'image/webp' and kind = 'image' and storage_path like '%.webp')
        or (mime_type = 'application/vnd.openxmlformats-officedocument.wordprocessingml.document' and kind = 'link' and storage_path like '%.docx')
        or (mime_type = 'application/vnd.openxmlformats-officedocument.presentationml.presentation' and kind = 'link' and storage_path like '%.pptx')
        or (mime_type = 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet' and kind = 'link' and storage_path like '%.xlsx')
        or (mime_type = 'application/vnd.oasis.opendocument.text' and kind = 'link' and storage_path like '%.odt')
        or (mime_type = 'text/plain' and kind = 'link' and (storage_path like '%.txt' or storage_path like '%.md'))))
  );

-- 4. Update public.academic_prepare_material_upload RPC to accept office formats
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
      or (v_ext='webp' and v_mime='image/webp')
      or (v_ext='docx' and v_mime='application/vnd.openxmlformats-officedocument.wordprocessingml.document')
      or (v_ext='pptx' and v_mime='application/vnd.openxmlformats-officedocument.presentationml.presentation')
      or (v_ext='xlsx' and v_mime='application/vnd.openxmlformats-officedocument.spreadsheetml.sheet')
      or (v_ext='odt' and v_mime='application/vnd.oasis.opendocument.text')
      or (v_ext in ('txt','md') and v_mime='text/plain')) then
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

revoke all on function public.academic_prepare_material_upload(text,uuid,uuid,text,jsonb) from public,anon,authenticated;
grant execute on function public.academic_prepare_material_upload(text,uuid,uuid,text,jsonb) to service_role;

commit;
