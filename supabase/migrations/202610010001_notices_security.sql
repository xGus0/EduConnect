-- Initial notice table and least-privilege RLS baseline.
-- Run in Supabase SQL Editor or via Supabase CLI migrations.
create table if not exists public.notices (
  id uuid primary key default gen_random_uuid(),
  title text not null check (char_length(title) between 1 and 160),
  body text not null check (char_length(body) between 1 and 10000),
  created_by uuid not null references auth.users(id) on delete restrict,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  published boolean not null default false
);

create index if not exists notices_published_created_at_idx
  on public.notices (created_at desc) where published = true;

alter table public.notices enable row level security;
alter table public.notices force row level security;

-- Authenticated clients can read only published notices.
drop policy if exists notices_read_published on public.notices;
create policy notices_read_published
  on public.notices for select to authenticated
  using (published = true);

-- Clients cannot create/update/delete notices. Publishing belongs to a trusted,
-- authenticated server-side Edge Function after validating an admin role.
revoke all on table public.notices from anon, authenticated;
grant select on table public.notices to authenticated;

-- Realtime must be enabled for this table in the Supabase dashboard.
-- Configure API rate limits/WAF at the Supabase project or upstream edge.
-- Never expose service_role to Flutter/web; store it only as an Edge Function secret.
