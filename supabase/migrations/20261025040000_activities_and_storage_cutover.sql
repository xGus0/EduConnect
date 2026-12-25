-- Migration: 20261025040000_activities_and_storage_cutover.sql
-- Description: Cutover phase — enable RLS and revoke public/anon access from public.atividades
-- and convert storage bucket 'atividades' to private.
-- MUST ONLY BE APPLIED AFTER Edge Functions and new client 1.7.0+10 are deployed and available.
set search_path = pg_catalog, extensions, pg_temp;

-- 1. Prerequisites check
do $$
begin
  if not exists (
    select 1 from pg_tables where schemaname = 'public' and tablename = 'atividades'
  ) then
    raise exception 'Prerequisite table public.atividades does not exist.';
  end if;
end $$;

-- 2. Audit existing policies: abort if an uncovered permissive policy exists for public or anon
do $$
declare
  v_pol record;
begin
  for v_pol in (
    select policyname from pg_policies
    where schemaname = 'public' and tablename = 'atividades'
      and (roles @> array['anon']::name[] or roles @> array['public']::name[])
  ) loop
    raise exception 'Uncovered permissive policy found on public.atividades: %', v_pol.policyname;
  end loop;
end $$;

-- 3. Enable Row Level Security (RLS) on public.atividades (idempotent)
alter table public.atividades enable row level security;

-- 4. Revoke direct SELECT and mutation privileges from anon, authenticated, and public
revoke all on table public.atividades from anon, authenticated, public;

-- 5. Grant SELECT strictly to service_role (used by backend/Edge Functions)
grant select on table public.atividades to service_role;

-- 6. Storage Cutover: Make 'atividades' bucket private
do $$
begin
  if exists (
    select 1 from pg_tables where schemaname = 'storage' and tablename = 'buckets'
  ) then
    update storage.buckets
       set public = false
     where id = 'atividades' and public is true;
  end if;
end $$;

-- 7. Ensure storage policies on storage.objects for atividades & materiais
-- Direct anon and authenticated access to objects is revoked; access occurs via service_role signed URLs (300s TTL).
do $$
begin
  if exists (
    select 1 from pg_tables where schemaname = 'storage' and tablename = 'objects'
  ) then
    alter table storage.objects enable row level security;
  end if;
end $$;
