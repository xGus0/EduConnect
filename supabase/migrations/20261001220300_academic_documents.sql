-- Academic documents storage and metadata migration.
-- Private buckets, immutable document records, quarantine isolation, scanner queue and restricted RPCs.
begin;

-- 1. Storage Buckets
do $$
begin
  if exists (select 1 from pg_namespace where nspname = 'storage') then
    insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
    values
      ('educonnect-documents-quarantine', 'educonnect-documents-quarantine', false, 20971520, array['application/pdf', 'text/plain']),
      ('educonnect-documents', 'educonnect-documents', false, 20971520, array['application/pdf', 'text/plain'])
    on conflict (id) do update set
      public = false,
      file_size_limit = 20971520,
      allowed_mime_types = array['application/pdf', 'text/plain'];
  end if;
end;
$$;

-- 2. Metadata Tables in app_private
create table if not exists app_private.academic_documents (
  id uuid primary key default gen_random_uuid(),
  room_id uuid not null references app_private.rooms(id) on delete cascade,
  subject_id uuid references app_private.subjects(id) on delete set null,
  title text not null check (char_length(btrim(title)) between 1 and 160),
  description text not null default '' check (char_length(description) <= 8000),
  file_name text not null check (char_length(btrim(file_name)) between 1 and 255 and file_name !~ '[\r\n\x00/\\\\]'),
  mime_type text not null check (mime_type in ('application/pdf', 'text/plain')),
  size_bytes bigint not null check (size_bytes between 1 and 20971520),
  sha256 text not null check (sha256 ~ '^[a-f0-9]{64}$'),
  storage_bucket text not null default 'educonnect-documents-quarantine' check (storage_bucket in ('educonnect-documents-quarantine', 'educonnect-documents')),
  storage_path text not null,
  ingestion_status text not null default 'uploading' check (ingestion_status in ('uploading', 'quarantined', 'scanning', 'clean', 'rejected', 'failed')),
  status text not null default 'draft' check (status in ('draft', 'published', 'archived', 'deleted')),
  scan_reason_code text check (scan_reason_code is null or scan_reason_code ~ '^[a-z0-9_]{1,80}$'),
  scanner_info jsonb check (scanner_info is null or jsonb_typeof(scanner_info) = 'object'),
  version integer not null default 1 check (version >= 1),
  created_by uuid not null references app_private.accounts(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz
);

create index if not exists academic_documents_room_idx on app_private.academic_documents(room_id, status) where status <> 'deleted';
create index if not exists academic_documents_subject_idx on app_private.academic_documents(room_id, subject_id, status) where status <> 'deleted';
create index if not exists academic_documents_sha256_idx on app_private.academic_documents(sha256);

create table if not exists app_private.document_uploads (
  id uuid primary key default gen_random_uuid(),
  document_id uuid not null references app_private.academic_documents(id) on delete cascade,
  account_id uuid not null references app_private.accounts(id) on delete cascade,
  room_id uuid not null references app_private.rooms(id) on delete cascade,
  upload_token text not null unique check (octet_length(upload_token) >= 32),
  expected_size bigint not null check (expected_size between 1 and 20971520),
  expected_sha256 text not null check (expected_sha256 ~ '^[a-f0-9]{64}$'),
  mime_type text not null check (mime_type in ('application/pdf', 'text/plain')),
  storage_path text not null,
  status text not null default 'pending' check (status in ('pending', 'completed', 'expired', 'failed')),
  expires_at timestamptz not null,
  created_at timestamptz not null default now(),
  completed_at timestamptz
);

create index if not exists document_uploads_token_idx on app_private.document_uploads(upload_token);
create index if not exists document_uploads_account_pending_idx on app_private.document_uploads(account_id, status) where status = 'pending';

create table if not exists app_private.document_scan_jobs (
  id uuid primary key default gen_random_uuid(),
  document_id uuid not null references app_private.academic_documents(id) on delete cascade,
  lease_token text not null unique check (octet_length(lease_token) >= 32),
  kind text not null default 'scan' check (kind in ('scan', 'cleanup')),
  status text not null default 'pending' check (status in ('pending', 'claimed', 'completed', 'failed', 'expired')),
  worker_id text check (worker_id is null or worker_id ~ '^[A-Za-z0-9_.-]{1,64}$'),
  lease_expires_at timestamptz,
  attempts integer not null default 0 check (attempts >= 0),
  outcome text check (outcome is null or outcome in ('clean', 'rejected', 'failed')),
  reason_code text check (reason_code is null or reason_code ~ '^[a-z0-9_]{1,80}$'),
  scanner_info jsonb check (scanner_info is null or jsonb_typeof(scanner_info) = 'object'),
  created_at timestamptz not null default now(),
  claimed_at timestamptz,
  completed_at timestamptz
);

create index if not exists document_scan_jobs_pending_idx on app_private.document_scan_jobs(status, created_at) where status in ('pending', 'claimed');
create index if not exists document_scan_jobs_doc_idx on app_private.document_scan_jobs(document_id);

alter table app_private.academic_documents enable row level security;
alter table app_private.document_uploads enable row level security;
alter table app_private.document_scan_jobs enable row level security;

revoke all on schema app_private from public, anon, authenticated;
revoke all on app_private.academic_documents, app_private.document_uploads, app_private.document_scan_jobs from public, anon, authenticated, service_role;

-- 3. Room Capabilities Seam (contract matching public.room_capabilities)
create or replace function public.room_capabilities(
  p_session_token text,
  p_room_id uuid,
  p_subject_id uuid default null
) returns jsonb language plpgsql security definer
set search_path = pg_catalog, extensions, pg_temp as $$
declare
  v_actor app_private.accounts;
  v_member app_private.room_members;
  v_role text;
  v_can_read boolean := false;
  v_can_admin boolean := false;
  v_can_publish_events boolean := false;
  v_can_publish_notices boolean := false;
  v_can_upload_documents boolean := false;
  v_allowed_subject_ids jsonb := '[]'::jsonb;
begin
  v_actor := app_private.session_account(p_session_token);
  if v_actor.id is null or p_room_id is null then return null; end if;
  if not exists (select 1 from app_private.rooms where id = p_room_id) then return null; end if;

  select * into v_member from app_private.room_members
    where room_id = p_room_id and account_id = v_actor.id;

  if v_actor.is_developer is true then
    v_role := coalesce(v_member.role, 'admin');
    v_can_read := true;
    v_can_admin := true;
    v_can_publish_events := true;
    v_can_publish_notices := true;
    v_can_upload_documents := true;
    select coalesce(jsonb_agg(id), '[]'::jsonb) into v_allowed_subject_ids
      from app_private.subjects where room_id = p_room_id;
  elsif v_member.room_id is not null then
    v_role := v_member.role;
    v_can_read := true;
    if v_role = 'admin' then
      v_can_admin := true;
      v_can_publish_events := true;
      v_can_publish_notices := true;
      v_can_upload_documents := true;
      select coalesce(jsonb_agg(id), '[]'::jsonb) into v_allowed_subject_ids
        from app_private.subjects where room_id = p_room_id;
    elsif v_role = 'leader' then
      v_can_publish_events := true;
      v_can_publish_notices := true;
      v_can_upload_documents := true;
    elsif v_role = 'teacher' then
      v_can_publish_events := true;
      v_can_upload_documents := true;
      select coalesce(jsonb_agg(id), '[]'::jsonb) into v_allowed_subject_ids
        from app_private.subjects where room_id = p_room_id;
    elsif v_role = 'student' then
      v_can_read := true;
    end if;
  else
    return null;
  end if;

  return jsonb_build_object(
    'can_read', v_can_read,
    'can_admin', v_can_admin,
    'can_publish_events', v_can_publish_events,
    'can_publish_notices', v_can_publish_notices,
    'can_upload_documents', v_can_upload_documents,
    'room_role', v_role,
    'allowed_subject_ids', v_allowed_subject_ids
  );
end;
$$;

-- 4. RPC: documents_init_upload
create or replace function public.documents_init_upload(
  p_session_token text,
  p_room_id uuid,
  p_subject_id uuid,
  p_title text,
  p_description text,
  p_file_name text,
  p_mime_type text,
  p_size_bytes bigint,
  p_sha256 text,
  p_request_id text
) returns jsonb language plpgsql security definer
set search_path = pg_catalog, extensions, pg_temp as $$
declare
  v_actor app_private.accounts;
  v_caps jsonb;
  v_pending integer;
  v_doc_id uuid := gen_random_uuid();
  v_upload_token text := encode(extensions.gen_random_bytes(32), 'hex');
  v_storage_path text;
  v_doc app_private.academic_documents;
begin
  v_actor := app_private.session_account(p_session_token);
  if v_actor.id is null or p_room_id is null then return null; end if;

  v_caps := public.room_capabilities(p_session_token, p_room_id, p_subject_id);
  if v_caps is null or (v_caps->>'can_upload_documents')::boolean is not true then
    return jsonb_build_object('error_code', 'denied');
  end if;

  if (v_caps->>'room_role') = 'teacher' then
    if p_subject_id is null or not exists (
      select 1 from jsonb_array_elements_text(v_caps->'allowed_subject_ids') as s(id)
      where s.id::uuid = p_subject_id
    ) then
      return jsonb_build_object('error_code', 'denied');
    end if;
  end if;

  if p_title is null or char_length(btrim(p_title)) not between 1 and 160 or p_title ~ '[\x00]' then
    return jsonb_build_object('error_code', 'invalid_arguments');
  end if;
  if p_description is not null and (char_length(p_description) > 8000 or p_description ~ '[\x00]') then
    return jsonb_build_object('error_code', 'invalid_arguments');
  end if;
  if p_file_name is null or char_length(btrim(p_file_name)) not between 1 and 255 or p_file_name ~ '[\r\n\x00/\\\\]|\.\.' then
    return jsonb_build_object('error_code', 'invalid_arguments');
  end if;
  if p_mime_type not in ('application/pdf', 'text/plain') then
    return jsonb_build_object('error_code', 'invalid_arguments');
  end if;
  if p_size_bytes is null or p_size_bytes not between 1 and 20971520 then
    return jsonb_build_object('error_code', 'invalid_arguments');
  end if;
  if p_sha256 is null or p_sha256 !~ '^[a-f0-9]{64}$' then
    return jsonb_build_object('error_code', 'invalid_arguments');
  end if;
  if p_request_id is null or p_request_id !~ '^[A-Za-z0-9._:-]{8,128}$' then
    return jsonb_build_object('error_code', 'invalid_arguments');
  end if;
  if p_subject_id is not null and not exists (select 1 from app_private.subjects where id = p_subject_id and room_id = p_room_id) then
    return jsonb_build_object('error_code', 'invalid_arguments');
  end if;

  -- Bounded concurrency quota: max 2 pending uploads per account
  select count(*) into v_pending from app_private.document_uploads
    where account_id = v_actor.id and status = 'pending' and expires_at > clock_timestamp();
  if v_pending >= 2 then
    return jsonb_build_object('error_code', 'quota_exceeded');
  end if;

  v_storage_path := p_room_id::text || '/' || v_doc_id::text || '/' || lower(p_sha256);

  insert into app_private.academic_documents(
    id, room_id, subject_id, title, description, file_name,
    mime_type, size_bytes, sha256, storage_bucket, storage_path,
    ingestion_status, status, created_by
  ) values (
    v_doc_id, p_room_id, p_subject_id, btrim(p_title), coalesce(p_description, ''), btrim(p_file_name),
    p_mime_type, p_size_bytes, lower(p_sha256), 'educonnect-documents-quarantine', v_storage_path,
    'uploading', 'draft', v_actor.id
  ) returning * into v_doc;

  insert into app_private.document_uploads(
    document_id, account_id, room_id, upload_token,
    expected_size, expected_sha256, mime_type, storage_path,
    status, expires_at
  ) values (
    v_doc_id, v_actor.id, p_room_id, v_upload_token,
    p_size_bytes, lower(p_sha256), p_mime_type, v_storage_path,
    'pending', clock_timestamp() + interval '1 hour'
  );

  return jsonb_build_object(
    'document', jsonb_build_object(
      'id', v_doc.id, 'room_id', v_doc.room_id, 'subject_id', v_doc.subject_id,
      'title', v_doc.title, 'description', v_doc.description, 'file_name', v_doc.file_name,
      'mime_type', v_doc.mime_type, 'size_bytes', v_doc.size_bytes, 'sha256', v_doc.sha256,
      'storage_bucket', v_doc.storage_bucket, 'storage_path', v_doc.storage_path,
      'ingestion_status', v_doc.ingestion_status, 'status', v_doc.status,
      'version', v_doc.version, 'created_at', v_doc.created_at, 'updated_at', v_doc.updated_at
    ),
    'upload', jsonb_build_object(
      'upload_token', v_upload_token,
      'storage_bucket', 'educonnect-documents-quarantine',
      'storage_path', v_storage_path,
      'expires_at', clock_timestamp() + interval '1 hour'
    )
  );
end;
$$;

-- 5. RPC: documents_complete_upload
create or replace function public.documents_complete_upload(
  p_session_token text,
  p_room_id uuid,
  p_document_id uuid,
  p_upload_token text,
  p_sha256 text,
  p_size_bytes bigint
) returns jsonb language plpgsql security definer
set search_path = pg_catalog, extensions, pg_temp as $$
declare
  v_actor app_private.accounts;
  v_upload app_private.document_uploads;
  v_doc app_private.academic_documents;
  v_job_id uuid := gen_random_uuid();
  v_lease_token text := encode(extensions.gen_random_bytes(32), 'hex');
begin
  v_actor := app_private.session_account(p_session_token);
  if v_actor.id is null or p_room_id is null or p_document_id is null or p_upload_token is null then
    return null;
  end if;

  select * into v_upload from app_private.document_uploads
    where upload_token = p_upload_token and document_id = p_document_id for update;

  if v_upload.id is null or v_upload.account_id <> v_actor.id or v_upload.room_id <> p_room_id then
    return jsonb_build_object('error_code', 'not_found');
  end if;

  if v_upload.status <> 'pending' or v_upload.expires_at <= clock_timestamp() then
    return jsonb_build_object('error_code', 'invalid_arguments');
  end if;

  if v_upload.expected_sha256 <> lower(p_sha256) or v_upload.expected_size <> p_size_bytes then
    return jsonb_build_object('error_code', 'invalid_arguments');
  end if;

  update app_private.document_uploads
    set status = 'completed', completed_at = clock_timestamp()
    where id = v_upload.id;

  update app_private.academic_documents
    set ingestion_status = 'quarantined', updated_at = clock_timestamp()
    where id = p_document_id
    returning * into v_doc;

  insert into app_private.document_scan_jobs(
    id, document_id, lease_token, kind, status
  ) values (
    v_job_id, p_document_id, v_lease_token, 'scan', 'pending'
  );

  return jsonb_build_object(
    'document', jsonb_build_object(
      'id', v_doc.id, 'room_id', v_doc.room_id, 'subject_id', v_doc.subject_id,
      'title', v_doc.title, 'description', v_doc.description, 'file_name', v_doc.file_name,
      'mime_type', v_doc.mime_type, 'size_bytes', v_doc.size_bytes, 'sha256', v_doc.sha256,
      'storage_bucket', v_doc.storage_bucket, 'storage_path', v_doc.storage_path,
      'ingestion_status', v_doc.ingestion_status, 'status', v_doc.status,
      'version', v_doc.version, 'created_at', v_doc.created_at, 'updated_at', v_doc.updated_at
    ),
    'job_id', v_job_id
  );
end;
$$;

-- 6. RPC: documents_publish
create or replace function public.documents_publish(
  p_session_token text,
  p_room_id uuid,
  p_document_id uuid,
  p_expected_version int,
  p_request_id text
) returns jsonb language plpgsql security definer
set search_path = pg_catalog, extensions, pg_temp as $$
declare
  v_actor app_private.accounts;
  v_caps jsonb;
  v_doc app_private.academic_documents;
begin
  v_actor := app_private.session_account(p_session_token);
  if v_actor.id is null or p_room_id is null or p_document_id is null then return null; end if;
  if p_expected_version is null or p_expected_version < 1 then return jsonb_build_object('error_code', 'invalid_arguments'); end if;
  if p_request_id is null or p_request_id !~ '^[A-Za-z0-9._:-]{8,128}$' then return jsonb_build_object('error_code', 'invalid_arguments'); end if;

  select * into v_doc from app_private.academic_documents
    where id = p_document_id and room_id = p_room_id for update;

  if v_doc.id is null or v_doc.status = 'deleted' then
    return jsonb_build_object('error_code', 'not_found');
  end if;

  v_caps := public.room_capabilities(p_session_token, p_room_id, v_doc.subject_id);
  if v_caps is null or (v_caps->>'can_upload_documents')::boolean is not true then
    return jsonb_build_object('error_code', 'denied');
  end if;

  if v_doc.ingestion_status <> 'clean' then
    return jsonb_build_object('error_code', 'document_quarantined');
  end if;

  if v_doc.version <> p_expected_version then
    return jsonb_build_object('error_code', 'version_conflict');
  end if;

  update app_private.academic_documents
    set status = 'published', version = version + 1, updated_at = clock_timestamp()
    where id = v_doc.id
    returning * into v_doc;

  return jsonb_build_object(
    'document', jsonb_build_object(
      'id', v_doc.id, 'room_id', v_doc.room_id, 'subject_id', v_doc.subject_id,
      'title', v_doc.title, 'description', v_doc.description, 'file_name', v_doc.file_name,
      'mime_type', v_doc.mime_type, 'size_bytes', v_doc.size_bytes, 'sha256', v_doc.sha256,
      'storage_bucket', v_doc.storage_bucket, 'storage_path', v_doc.storage_path,
      'ingestion_status', v_doc.ingestion_status, 'status', v_doc.status,
      'version', v_doc.version, 'created_at', v_doc.created_at, 'updated_at', v_doc.updated_at
    )
  );
end;
$$;

-- 7. RPC: documents_remove (logical removal + enqueue cleanup job)
create or replace function public.documents_remove(
  p_session_token text,
  p_room_id uuid,
  p_document_id uuid,
  p_expected_version int,
  p_request_id text
) returns jsonb language plpgsql security definer
set search_path = pg_catalog, extensions, pg_temp as $$
declare
  v_actor app_private.accounts;
  v_caps jsonb;
  v_doc app_private.academic_documents;
  v_job_id uuid := gen_random_uuid();
  v_lease_token text := encode(extensions.gen_random_bytes(32), 'hex');
begin
  v_actor := app_private.session_account(p_session_token);
  if v_actor.id is null or p_room_id is null or p_document_id is null then return null; end if;
  if p_expected_version is null or p_expected_version < 1 then return jsonb_build_object('error_code', 'invalid_arguments'); end if;
  if p_request_id is null or p_request_id !~ '^[A-Za-z0-9._:-]{8,128}$' then return jsonb_build_object('error_code', 'invalid_arguments'); end if;

  select * into v_doc from app_private.academic_documents
    where id = p_document_id and room_id = p_room_id for update;

  if v_doc.id is null or v_doc.status = 'deleted' then
    return jsonb_build_object('error_code', 'not_found');
  end if;

  v_caps := public.room_capabilities(p_session_token, p_room_id, v_doc.subject_id);
  if v_caps is null then return jsonb_build_object('error_code', 'denied'); end if;

  -- Only document creator, class admin, or leader may delete
  if v_doc.created_by <> v_actor.id and (v_caps->>'can_admin')::boolean is not true and (v_caps->>'room_role') <> 'leader' then
    return jsonb_build_object('error_code', 'denied');
  end if;

  if v_doc.version <> p_expected_version then
    return jsonb_build_object('error_code', 'version_conflict');
  end if;

  update app_private.academic_documents
    set status = 'deleted', deleted_at = clock_timestamp(),
        version = version + 1, updated_at = clock_timestamp()
    where id = v_doc.id
    returning * into v_doc;

  -- Queue cleanup job for physical storage removal
  insert into app_private.document_scan_jobs(
    id, document_id, lease_token, kind, status
  ) values (
    v_job_id, v_doc.id, v_lease_token, 'cleanup', 'pending'
  );

  return jsonb_build_object(
    'document', jsonb_build_object(
      'id', v_doc.id, 'room_id', v_doc.room_id, 'subject_id', v_doc.subject_id,
      'title', v_doc.title, 'description', v_doc.description, 'file_name', v_doc.file_name,
      'mime_type', v_doc.mime_type, 'size_bytes', v_doc.size_bytes, 'sha256', v_doc.sha256,
      'storage_bucket', v_doc.storage_bucket, 'storage_path', v_doc.storage_path,
      'ingestion_status', v_doc.ingestion_status, 'status', v_doc.status,
      'version', v_doc.version, 'created_at', v_doc.created_at, 'updated_at', v_doc.updated_at,
      'deleted_at', v_doc.deleted_at
    )
  );
end;
$$;

-- 8. RPC: documents_get
create or replace function public.documents_get(
  p_session_token text,
  p_room_id uuid,
  p_document_id uuid
) returns jsonb language plpgsql security definer
set search_path = pg_catalog, extensions, pg_temp as $$
declare
  v_actor app_private.accounts;
  v_caps jsonb;
  v_doc app_private.academic_documents;
begin
  v_actor := app_private.session_account(p_session_token);
  if v_actor.id is null or p_room_id is null or p_document_id is null then return null; end if;

  select * into v_doc from app_private.academic_documents
    where id = p_document_id and room_id = p_room_id;

  if v_doc.id is null or v_doc.status = 'deleted' then return null; end if;

  v_caps := public.room_capabilities(p_session_token, p_room_id, v_doc.subject_id);
  if v_caps is null or (v_caps->>'can_read')::boolean is not true then return null; end if;

  -- Students can only read clean + published documents
  if (v_caps->>'room_role') = 'student' and (v_doc.status <> 'published' or v_doc.ingestion_status <> 'clean') then
    return null;
  end if;

  return jsonb_build_object(
    'document', jsonb_build_object(
      'id', v_doc.id, 'room_id', v_doc.room_id, 'subject_id', v_doc.subject_id,
      'title', v_doc.title, 'description', v_doc.description, 'file_name', v_doc.file_name,
      'mime_type', v_doc.mime_type, 'size_bytes', v_doc.size_bytes, 'sha256', v_doc.sha256,
      'storage_bucket', v_doc.storage_bucket, 'storage_path', v_doc.storage_path,
      'ingestion_status', v_doc.ingestion_status, 'status', v_doc.status,
      'version', v_doc.version, 'created_at', v_doc.created_at, 'updated_at', v_doc.updated_at
    )
  );
end;
$$;

-- 9. RPC: documents_list
create or replace function public.documents_list(
  p_session_token text,
  p_room_id uuid,
  p_subject_id uuid default null,
  p_limit int default 50,
  p_cursor text default null,
  p_include_archived bool default false
) returns jsonb language plpgsql security definer
set search_path = pg_catalog, extensions, pg_temp as $$
declare
  v_actor app_private.accounts;
  v_caps jsonb;
  v_limit int := least(greatest(coalesce(p_limit, 50), 1), 50);
  v_total int;
  v_rows jsonb;
  v_next_cursor text := null;
  v_is_student boolean;
begin
  v_actor := app_private.session_account(p_session_token);
  if v_actor.id is null or p_room_id is null then return null; end if;

  v_caps := public.room_capabilities(p_session_token, p_room_id, p_subject_id);
  if v_caps is null or (v_caps->>'can_read')::boolean is not true then return null; end if;

  v_is_student := (v_caps->>'room_role') = 'student';

  select count(*) into v_total from app_private.academic_documents d
    where d.room_id = p_room_id and d.status <> 'deleted'
      and (p_subject_id is null or d.subject_id = p_subject_id)
      and (coalesce(p_include_archived, false) is true or d.status <> 'archived')
      and (not v_is_student or (d.status = 'published' and d.ingestion_status = 'clean'));

  select coalesce(jsonb_agg(row_data), '[]'::jsonb) into v_rows
    from (
      select jsonb_build_object(
        'id', d.id, 'room_id', d.room_id, 'subject_id', d.subject_id,
        'title', d.title, 'description', d.description, 'file_name', d.file_name,
        'mime_type', d.mime_type, 'size_bytes', d.size_bytes, 'sha256', d.sha256,
        'storage_bucket', d.storage_bucket, 'storage_path', d.storage_path,
        'ingestion_status', d.ingestion_status, 'status', d.status,
        'version', d.version, 'created_at', d.created_at, 'updated_at', d.updated_at
      ) as row_data, d.id as doc_id
      from app_private.academic_documents d
      where d.room_id = p_room_id and d.status <> 'deleted'
        and (p_subject_id is null or d.subject_id = p_subject_id)
        and (coalesce(p_include_archived, false) is true or d.status <> 'archived')
        and (not v_is_student or (d.status = 'published' and d.ingestion_status = 'clean'))
        and (p_cursor is null or d.id::text > p_cursor)
      order by d.created_at desc, d.id asc
      limit v_limit
    ) sub;

  if jsonb_array_length(v_rows) = v_limit then
    v_next_cursor := (v_rows->(v_limit - 1)->>'id');
  end if;

  return jsonb_build_object(
    'documents', v_rows,
    'next_cursor', v_next_cursor,
    'total_count', v_total,
    'capabilities', v_caps
  );
end;
$$;

-- 10. RPC: documents_record_scan_result (called by worker gateway callback)
create or replace function public.documents_record_scan_result(
  p_job_id uuid,
  p_lease_token text,
  p_outcome text,
  p_sha256 text,
  p_size_bytes bigint,
  p_mime_type text,
  p_scanner jsonb,
  p_reason_code text default null
) returns jsonb language plpgsql security definer
set search_path = pg_catalog, extensions, pg_temp as $$
declare
  v_job app_private.document_scan_jobs;
  v_cleanup_id uuid := gen_random_uuid();
  v_cleanup_lease text := encode(extensions.gen_random_bytes(32), 'hex');
begin
  if p_job_id is null or p_lease_token is null or p_outcome not in ('clean', 'rejected', 'failed') then
    return jsonb_build_object('accepted', false);
  end if;

  select * into v_job from app_private.document_scan_jobs
    where id = p_job_id and lease_token = p_lease_token for update;

  if v_job.id is null or v_job.status not in ('pending', 'claimed') then
    return jsonb_build_object('accepted', false);
  end if;

  update app_private.document_scan_jobs
    set status = 'completed', outcome = p_outcome,
        reason_code = p_reason_code, scanner_info = p_scanner,
        completed_at = clock_timestamp()
    where id = v_job.id;

  if p_outcome = 'clean' then
    update app_private.academic_documents
      set ingestion_status = 'clean',
          storage_bucket = 'educonnect-documents',
          scanner_info = p_scanner,
          scan_reason_code = null,
          updated_at = clock_timestamp()
      where id = v_job.document_id;
  else
    update app_private.academic_documents
      set ingestion_status = p_outcome,
          scan_reason_code = p_reason_code,
          scanner_info = p_scanner,
          updated_at = clock_timestamp()
      where id = v_job.document_id;

    -- Enqueue cleanup to purge the rejected/failed quarantine file
    insert into app_private.document_scan_jobs(
      id, document_id, lease_token, kind, status
    ) values (
      v_cleanup_id, v_job.document_id, v_cleanup_lease, 'cleanup', 'pending'
    );
  end if;

  return jsonb_build_object('accepted', true);
end;
$$;

-- 11. RPC: documents_claim_job (worker durable claim)
create or replace function public.documents_claim_job(p_worker_id text)
returns jsonb language plpgsql security definer
set search_path = pg_catalog, extensions, pg_temp as $$
declare
  v_job app_private.document_scan_jobs;
  v_doc app_private.academic_documents;
begin
  if p_worker_id is null or p_worker_id !~ '^[A-Za-z0-9_.-]{1,64}$' then
    return jsonb_build_object('job', null);
  end if;

  select * into v_job from app_private.document_scan_jobs
    where status = 'pending' or (status = 'claimed' and lease_expires_at < clock_timestamp())
    order by created_at asc
    limit 1
    for update skip locked;

  if v_job.id is null then
    return jsonb_build_object('job', null);
  end if;

  update app_private.document_scan_jobs
    set status = 'claimed',
        worker_id = p_worker_id,
        claimed_at = clock_timestamp(),
        lease_expires_at = clock_timestamp() + interval '5 minutes',
        attempts = attempts + 1
    where id = v_job.id;

  select * into v_doc from app_private.academic_documents where id = v_job.document_id;

  return jsonb_build_object(
    'job', jsonb_build_object(
      'id', v_job.id,
      'lease_token', v_job.lease_token,
      'kind', v_job.kind,
      'document_id', v_job.document_id,
      'original_name', v_doc.file_name,
      'mime_type', v_doc.mime_type,
      'size_bytes', v_doc.size_bytes,
      'sha256', v_doc.sha256
    )
  );
end;
$$;

-- 12. RPC: documents_worker_cleanup_complete
create or replace function public.documents_worker_cleanup_complete(
  p_job_id uuid,
  p_lease_token text
) returns jsonb language plpgsql security definer
set search_path = pg_catalog, extensions, pg_temp as $$
declare
  v_job app_private.document_scan_jobs;
begin
  if p_job_id is null or p_lease_token is null then return jsonb_build_object('accepted', false); end if;

  select * into v_job from app_private.document_scan_jobs
    where id = p_job_id and lease_token = p_lease_token and kind = 'cleanup' for update;

  if v_job.id is null then return jsonb_build_object('accepted', false); end if;

  update app_private.document_scan_jobs
    set status = 'completed', completed_at = clock_timestamp()
    where id = v_job.id;

  return jsonb_build_object('accepted', true);
end;
$$;

-- 13. RPC: documents_worker_get_job
create or replace function public.documents_worker_get_job(
  p_job_id uuid,
  p_lease_token text
) returns jsonb language plpgsql security definer
set search_path = pg_catalog, extensions, pg_temp as $$
declare
  v_job app_private.document_scan_jobs;
  v_doc app_private.academic_documents;
begin
  if p_job_id is null or p_lease_token is null then return null; end if;

  select * into v_job from app_private.document_scan_jobs
    where id = p_job_id and lease_token = p_lease_token;

  if v_job.id is null or v_job.status <> 'claimed' then return null; end if;

  select * into v_doc from app_private.academic_documents where id = v_job.document_id;
  if v_doc.id is null then return null; end if;

  return jsonb_build_object(
    'job', jsonb_build_object(
      'id', v_job.id, 'lease_token', v_job.lease_token, 'kind', v_job.kind,
      'document_id', v_job.document_id, 'storage_bucket', v_doc.storage_bucket,
      'storage_path', v_doc.storage_path, 'mime_type', v_doc.mime_type,
      'size_bytes', v_doc.size_bytes, 'sha256', v_doc.sha256
    )
  );
end;
$$;

-- 14. Access Control / Grants: Restrict execution strictly to service_role
revoke all on function public.documents_init_upload(text,uuid,uuid,text,text,text,text,bigint,text,text) from public, anon, authenticated;
revoke all on function public.documents_complete_upload(text,uuid,uuid,text,text,bigint) from public, anon, authenticated;
revoke all on function public.documents_publish(text,uuid,uuid,int,text) from public, anon, authenticated;
revoke all on function public.documents_remove(text,uuid,uuid,int,text) from public, anon, authenticated;
revoke all on function public.documents_get(text,uuid,uuid) from public, anon, authenticated;
revoke all on function public.documents_list(text,uuid,uuid,int,text,bool) from public, anon, authenticated;
revoke all on function public.documents_record_scan_result(uuid,text,text,text,bigint,text,jsonb,text) from public, anon, authenticated;
revoke all on function public.documents_claim_job(text) from public, anon, authenticated;
revoke all on function public.documents_worker_cleanup_complete(uuid,text) from public, anon, authenticated;
revoke all on function public.documents_worker_get_job(uuid,text) from public, anon, authenticated;
revoke all on function public.room_capabilities(text,uuid,uuid) from public, anon, authenticated;

grant execute on function public.documents_init_upload(text,uuid,uuid,text,text,text,text,bigint,text,text) to service_role;
grant execute on function public.documents_complete_upload(text,uuid,uuid,text,text,bigint) to service_role;
grant execute on function public.documents_publish(text,uuid,uuid,int,text) to service_role;
grant execute on function public.documents_remove(text,uuid,uuid,int,text) to service_role;
grant execute on function public.documents_get(text,uuid,uuid) to service_role;
grant execute on function public.documents_list(text,uuid,uuid,int,text,bool) to service_role;
grant execute on function public.documents_record_scan_result(uuid,text,text,text,bigint,text,jsonb,text) to service_role;
grant execute on function public.documents_claim_job(text) to service_role;
grant execute on function public.documents_worker_cleanup_complete(uuid,text) to service_role;
grant execute on function public.documents_worker_get_job(uuid,text) to service_role;
grant execute on function public.room_capabilities(text,uuid,uuid) to service_role;

commit;
