-- Migration: 20261023150000_calendar_events_standalone.sql
-- Description: Cria tabela e índices de calendar_events no schema app_private para publicação controlada do coletor Q-Acadêmico.
-- Dependências: app_private.rooms(id), app_private.subjects(id), app_private.accounts(id)

begin;

create table if not exists app_private.calendar_events (
  id uuid primary key default gen_random_uuid(),
  room_id uuid not null references app_private.rooms(id) on delete cascade,
  subject_id uuid references app_private.subjects(id) on delete set null,
  title text not null check (char_length(btrim(title)) between 1 and 160),
  description text not null default '' check (char_length(description) <= 8000),
  kind text not null check (kind in ('aula','atividade','avaliacao','academico','feriado','sabado_letivo','ferias','recesso','reuniao','evento')),
  all_day boolean not null,
  start_date date,
  end_date_exclusive date,
  starts_at timestamptz,
  ends_at timestamptz,
  timezone text not null check (char_length(timezone) <= 100),
  location text not null default '' check (char_length(location) <= 500),
  status text not null default 'draft' check (status in ('draft','published','cancelled')),
  version int not null default 1 check (version >= 1),
  source_key text,
  source_meta jsonb,
  created_by uuid references app_private.accounts(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (
    (all_day = true and start_date is not null and end_date_exclusive is not null and start_date < end_date_exclusive and starts_at is null and ends_at is null)
    or
    (all_day = false and starts_at is not null and ends_at is not null and starts_at < ends_at and start_date is null and end_date_exclusive is null)
  )
);

create unique index if not exists calendar_events_room_source_key_idx
  on app_private.calendar_events(room_id, source_key) where source_key is not null;

create index if not exists calendar_events_room_dates_idx
  on app_private.calendar_events(room_id, start_date, starts_at);

create index if not exists calendar_events_room_subject_idx
  on app_private.calendar_events(room_id, subject_id);

alter table app_private.calendar_events enable row level security;

-- Grants para service_role
grant all on app_private.calendar_events to service_role;

commit;
