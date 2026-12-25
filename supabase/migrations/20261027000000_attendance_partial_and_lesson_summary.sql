-- Migration: 20261027000000_attendance_partial_and_lesson_summary.sql
-- EduConnect: Presença parcial individual ponderada (attended_slots 0..slots_count),
-- resumo opcional de aula (summary text <= 300), attendance_summary com parciais,
-- e RPC attendance_report com pendentes_na_grade e privacidade estrita por escopo.

set search_path = pg_catalog, extensions, pg_temp;

-- 1. Resumo da aula em attendance_sessions (opcional, máximo 300 caracteres)
alter table app_private.attendance_sessions
  add column if not exists summary text;

do $$
begin
  if not exists (
    select 1 from pg_constraint
     where conname = 'attendance_sessions_summary_check'
       and conrelid = 'app_private.attendance_sessions'::regclass
  ) then
    alter table app_private.attendance_sessions
      add constraint attendance_sessions_summary_check
      check (summary is null or length(summary) <= 300);
  end if;
end $$;

-- 2. Presença parcial individual em attendance_records (0..6)
alter table app_private.attendance_records
  add column if not exists attended_slots integer;

do $$
begin
  if not exists (
    select 1 from pg_constraint
     where conname = 'attendance_records_attended_slots_check'
       and conrelid = 'app_private.attendance_records'::regclass
  ) then
    alter table app_private.attendance_records
      add constraint attendance_records_attended_slots_check
      check (attended_slots is null or (attended_slots >= 0 and attended_slots <= 6));
  end if;
end $$;

-- 3. public.save_attendance
drop function if exists public.save_attendance(text, uuid, uuid, date, jsonb);
drop function if exists public.save_attendance(text, uuid, uuid, date, jsonb, integer);
drop function if exists public.save_attendance(text, uuid, uuid, date, jsonb, integer, text);

create or replace function public.save_attendance(
  p_session_token text,
  p_room_id uuid,
  p_subject_id uuid,
  p_date date,
  p_records jsonb,
  p_slots_count integer default null,
  p_summary text default null
)
returns jsonb language plpgsql security definer
set search_path = pg_catalog, extensions, pg_temp as $$
declare
  v_actor app_private.accounts;
  v_session_id uuid;
  v_rec jsonb;
  v_target_account_id uuid;
  v_status text;
  v_notes text;
  v_summary text;
  v_raw_attended text;
  v_attended integer;
  v_present integer := 0;
  v_absent integer := 0;
  v_justified integer := 0;
  v_total_attended integer := 0;
  v_slots_count integer := 1;
  v_is_privileged boolean := false;
  v_is_member boolean := false;
  v_has_grant boolean := false;
  v_is_educator boolean := false;
  v_is_subject_teacher boolean := false;
begin
  v_actor := app_private.session_account(p_session_token);
  if v_actor.id is null then return null; end if;
  if p_room_id is null or p_date is null or p_records is null or jsonb_typeof(p_records) <> 'array' then
    return null;
  end if;

  -- Resumo da aula: btrim e nullif vazio; rejeitar se ultrapassar 300 caracteres
  v_summary := nullif(btrim(coalesce(p_summary, '')), '');
  if v_summary is not null and length(v_summary) > 300 then
    return null;
  end if;

  -- Validar se a disciplina pertence a sala
  if p_subject_id is not null then
    if not exists (
      select 1 from app_private.subjects
       where id = p_subject_id and room_id = p_room_id
    ) then
      return null;
    end if;
  end if;

  -- Verificar vinculo na sala
  select exists (
    select 1 from app_private.room_members m
     where m.room_id = p_room_id and m.account_id = v_actor.id
  ) into v_is_member;

  -- Verificar grants de papel
  if to_regclass('app_private.room_role_grants') is not null then
    begin
      execute 'select exists (select 1 from app_private.room_role_grants ' ||
              'where room_id = $1 and account_id = $2 ' ||
              'and role in (''admin'', ''teacher'', ''leader'', ''vice_leader'', ''vice''))'
        into v_has_grant
        using p_room_id, v_actor.id;
    exception when others then
      v_has_grant := false;
    end;
  end if;

  -- Verificar educador de sala
  if to_regclass('app_private.room_educators') is not null then
    begin
      execute 'select exists (select 1 from app_private.room_educators ' ||
              'where room_id = $1 and account_id = $2)'
        into v_is_educator
        using p_room_id, v_actor.id;
    exception when others then
      v_is_educator := false;
    end;
  end if;

  -- Verificar professor da disciplina
  if to_regclass('app_private.subject_teachers') is not null then
    begin
      execute 'select exists (select 1 from app_private.subject_teachers st ' ||
              'join app_private.subjects s on s.id = st.subject_id ' ||
              'where s.room_id = $1 and st.teacher_id = $2 and not s.archived)'
        into v_is_subject_teacher
        using p_room_id, v_actor.id;
    exception when others then
      v_is_subject_teacher := false;
    end;
  end if;

  -- Nao membro sem privilegio e negado
  if v_actor.is_developer is not true
     and not v_is_member
     and not v_has_grant
     and not v_is_educator
     and not v_is_subject_teacher then
    return null;
  end if;

  -- Checagem de privilegios
  if v_actor.is_developer is true then
    v_is_privileged := true;
  elsif v_has_grant or v_is_educator or v_is_subject_teacher then
    v_is_privileged := true;
  elsif v_is_member then
    select exists (
      select 1 from app_private.room_members m
       where m.room_id = p_room_id and m.account_id = v_actor.id
         and (
           m.role in ('admin', 'teacher', 'leader', 'vice_leader', 'vice')
           or v_actor.role in ('admin', 'teacher', 'leader', 'vice_leader', 'vice')
         )
    ) into v_is_privileged;
  end if;

  if not v_is_privileged then
    return null;
  end if;

  -- Validacao e inferencia de slots_count (1..6)
  if p_slots_count is not null then
    if p_slots_count < 1 or p_slots_count > 6 then
      return null;
    end if;
    v_slots_count := p_slots_count;
  else
    if p_subject_id is not null and to_regclass('app_private.weekly_schedule_slots') is not null then
      begin
        execute 'select coalesce(count(*)::int, 0) from app_private.weekly_schedule_slots ' ||
                'where room_id = $1 and subject_id = $2 and weekday = extract(isodow from $3)::int and active = true ' ||
                'and (valid_from is null or valid_from <= $3) and (valid_to is null or valid_to >= $3)'
          into v_slots_count
          using p_room_id, p_subject_id, p_date;
      exception when others then
        v_slots_count := 1;
      end;
      if v_slots_count is null or v_slots_count < 1 then
        v_slots_count := 1;
      elsif v_slots_count > 6 then
        v_slots_count := 6;
      end if;
    else
      v_slots_count := 1;
    end if;
  end if;

  -- Pre-validacao atomica dos registros:
  -- Se qualquer registro for invalido, nada e gravado e retorna null
  for v_rec in select * from jsonb_array_elements(p_records) loop
    v_status := v_rec->>'status';
    if v_status is null or v_status not in ('present', 'absent', 'justified') then
      return null;
    end if;

    select a.id into v_target_account_id
      from app_private.accounts a
      join app_private.room_members rm on rm.account_id = a.id and rm.room_id = p_room_id
     where a.student_id = (v_rec->>'account_id')
        or a.id::text = (v_rec->>'account_id');

    if v_target_account_id is null then
      return null;
    end if;

    -- Validar attended_slots
    v_raw_attended := nullif(btrim(coalesce(v_rec->>'attended_slots', '')), '');
    if v_raw_attended is not null then
      if v_raw_attended !~ '^[0-9]+$' then
        return null;
      end if;
      v_attended := v_raw_attended::integer;
      if v_attended < 0 or v_attended > v_slots_count then
        return null;
      end if;
    else
      v_attended := null;
    end if;

    if v_status = 'present' then
      if v_attended is not null and (v_attended < 1 or v_attended > v_slots_count) then
        return null;
      end if;
    elsif v_status = 'absent' then
      if v_attended is not null and v_attended <> 0 then
        return null;
      end if;
    elsif v_status = 'justified' then
      if v_attended is not null and v_attended <> v_slots_count then
        return null;
      end if;
    end if;
  end loop;

  -- Inserir / atualizar a sessao com summary
  if p_subject_id is null then
    insert into app_private.attendance_sessions
      (room_id, subject_id, session_date, recorded_by, updated_at, slots_count, summary)
    values
      (p_room_id, null, p_date, v_actor.id, clock_timestamp(), v_slots_count, v_summary)
    on conflict (room_id, session_date) where subject_id is null
    do update set
      recorded_by = v_actor.id,
      updated_at = clock_timestamp(),
      slots_count = v_slots_count,
      summary = excluded.summary
    returning id into v_session_id;
  else
    insert into app_private.attendance_sessions
      (room_id, subject_id, session_date, recorded_by, updated_at, slots_count, summary)
    values
      (p_room_id, p_subject_id, p_date, v_actor.id, clock_timestamp(), v_slots_count, v_summary)
    on conflict (room_id, subject_id, session_date)
    do update set
      recorded_by = v_actor.id,
      updated_at = clock_timestamp(),
      slots_count = v_slots_count,
      summary = excluded.summary
    returning id into v_session_id;
  end if;

  -- Gravar os registros com attended_slots consistente
  for v_rec in select * from jsonb_array_elements(p_records) loop
    select a.id into v_target_account_id
      from app_private.accounts a
     where a.student_id = (v_rec->>'account_id')
        or a.id::text = (v_rec->>'account_id');

    v_status := v_rec->>'status';
    v_notes := nullif(btrim(coalesce(v_rec->>'notes', '')), '');

    v_raw_attended := nullif(btrim(coalesce(v_rec->>'attended_slots', '')), '');
    if v_raw_attended is not null then
      v_attended := v_raw_attended::integer;
    else
      v_attended := null;
    end if;

    if v_status = 'present' then
      v_attended := coalesce(v_attended, v_slots_count);
      v_present := v_present + 1;
    elsif v_status = 'absent' then
      v_attended := 0;
      v_absent := v_absent + 1;
    elsif v_status = 'justified' then
      v_attended := v_slots_count;
      v_justified := v_justified + 1;
    end if;

    v_total_attended := v_total_attended + v_attended;

    insert into app_private.attendance_records
      (session_id, account_id, status, notes, attended_slots)
    values
      (v_session_id, v_target_account_id, v_status, v_notes, v_attended)
    on conflict (session_id, account_id)
    do update set
      status = excluded.status,
      notes = excluded.notes,
      attended_slots = excluded.attended_slots;
  end loop;

  return jsonb_build_object(
    'session_id', v_session_id,
    'room_id', p_room_id,
    'subject_id', p_subject_id,
    'date', p_date,
    'slots_count', v_slots_count,
    'summary', v_summary,
    'present_count', v_present,
    'absent_count', v_absent,
    'justified_count', v_justified,
    'total_recorded', (v_present + v_absent + v_justified),
    'total_attended', v_total_attended
  );
end;
$$;

revoke all on function public.save_attendance(text, uuid, uuid, date, jsonb, integer, text) from public, anon, authenticated;
grant execute on function public.save_attendance(text, uuid, uuid, date, jsonb, integer, text) to service_role;


-- 4. public.get_room_attendance (incluindo summary e attended_slots)
drop function if exists public.get_room_attendance(text, uuid, date);
drop function if exists public.get_room_attendance(text, uuid, date, uuid);

create or replace function public.get_room_attendance(
  p_session_token text,
  p_room_id uuid,
  p_date date,
  p_subject_id uuid default null
)
returns jsonb language plpgsql security definer
set search_path = pg_catalog, extensions, pg_temp as $$
declare
  v_actor app_private.accounts;
  v_session_id uuid;
  v_slots_count integer := 1;
  v_summary text := null;
  v_is_privileged boolean := false;
  v_is_member boolean := false;
  v_has_grant boolean := false;
  v_is_educator boolean := false;
  v_is_subject_teacher boolean := false;
  v_scope text := 'self';
begin
  v_actor := app_private.session_account(p_session_token);
  if v_actor.id is null or p_room_id is null or p_date is null then return null; end if;

  if p_subject_id is not null then
    if not exists (
      select 1 from app_private.subjects
       where id = p_subject_id and room_id = p_room_id
    ) then
      return null;
    end if;
  end if;

  select exists (
    select 1 from app_private.room_members m
     where m.room_id = p_room_id and m.account_id = v_actor.id
  ) into v_is_member;

  if to_regclass('app_private.room_role_grants') is not null then
    begin
      execute 'select exists (select 1 from app_private.room_role_grants ' ||
              'where room_id = $1 and account_id = $2 ' ||
              'and role in (''admin'', ''teacher'', ''leader'', ''vice_leader'', ''vice''))'
        into v_has_grant
        using p_room_id, v_actor.id;
    exception when others then
      v_has_grant := false;
    end;
  end if;

  if to_regclass('app_private.room_educators') is not null then
    begin
      execute 'select exists (select 1 from app_private.room_educators ' ||
              'where room_id = $1 and account_id = $2)'
        into v_is_educator
        using p_room_id, v_actor.id;
    exception when others then
      v_is_educator := false;
    end;
  end if;

  if to_regclass('app_private.subject_teachers') is not null then
    begin
      execute 'select exists (select 1 from app_private.subject_teachers st ' ||
              'join app_private.subjects s on s.id = st.subject_id ' ||
              'where s.room_id = $1 and st.teacher_id = $2 and not s.archived)'
        into v_is_subject_teacher
        using p_room_id, v_actor.id;
    exception when others then
      v_is_subject_teacher := false;
    end;
  end if;

  if v_actor.is_developer is not true
     and not v_is_member
     and not v_has_grant
     and not v_is_educator
     and not v_is_subject_teacher then
    return null;
  end if;

  if v_actor.is_developer is true then
    v_is_privileged := true;
  elsif v_has_grant or v_is_educator or v_is_subject_teacher then
    v_is_privileged := true;
  elsif v_is_member then
    select exists (
      select 1 from app_private.room_members m
       where m.room_id = p_room_id and m.account_id = v_actor.id
         and (
           m.role in ('admin', 'teacher', 'leader', 'vice_leader', 'vice')
           or v_actor.role in ('admin', 'teacher', 'leader', 'vice_leader', 'vice')
         )
    ) into v_is_privileged;
  end if;

  v_scope := case when v_is_privileged then 'room' else 'self' end;

  select id, coalesce(slots_count, 1), summary
    into v_session_id, v_slots_count, v_summary
    from app_private.attendance_sessions
   where room_id = p_room_id
     and ((subject_id is null and p_subject_id is null) or subject_id = p_subject_id)
     and session_date = p_date;

  if v_session_id is null then
    if p_subject_id is not null and to_regclass('app_private.weekly_schedule_slots') is not null then
      begin
        execute 'select coalesce(count(*)::int, 0) from app_private.weekly_schedule_slots ' ||
                'where room_id = $1 and subject_id = $2 and weekday = extract(isodow from $3)::int and active = true ' ||
                'and (valid_from is null or valid_from <= $3) and (valid_to is null or valid_to >= $3)'
          into v_slots_count
          using p_room_id, p_subject_id, p_date;
      exception when others then
        v_slots_count := 1;
      end;
      if v_slots_count is null or v_slots_count < 1 then
        v_slots_count := 1;
      elsif v_slots_count > 6 then
        v_slots_count := 6;
      end if;
    else
      v_slots_count := 1;
    end if;
  end if;

  return jsonb_build_object(
    'room_id', p_room_id,
    'date', p_date,
    'session_id', v_session_id,
    'slots_count', v_slots_count,
    'summary', v_summary,
    'escopo', v_scope,
    'students', coalesce((
      select jsonb_agg(jsonb_build_object(
        'account_id', a.student_id,
        'name', a.full_name,
        'username', a.username,
        'email', a.delivery_email,
        'role', m.role,
        'status', r.status,
        'notes', r.notes,
        'attended_slots', case
          when r.status is not null then coalesce(r.attended_slots, case when r.status in ('present', 'justified') then v_slots_count else 0 end)
          else null
        end
      ) order by a.full_name, a.student_id)
      from app_private.room_members m
      join app_private.accounts a on a.id = m.account_id
      left join app_private.attendance_records r
        on r.session_id = v_session_id and r.account_id = a.id
      where m.room_id = p_room_id
        -- Privilegiado ve toda a sala; aluno comum ve apenas a si mesmo
        and (v_is_privileged is true or m.account_id = v_actor.id)
    ), '[]'::jsonb)
  );
end;
$$;

revoke all on function public.get_room_attendance(text, uuid, date, uuid) from public, anon, authenticated;
grant execute on function public.get_room_attendance(text, uuid, date, uuid) to service_role;


-- 5. public.attendance_summary (ponderado por attended_slots e com contagem de parciais)
drop function if exists public.attendance_summary(text, uuid, uuid, date, date, text);

create or replace function public.attendance_summary(
  p_session_token text,
  p_room_id uuid,
  p_subject_id uuid default null,
  p_from date default null,
  p_to date default null,
  p_account_id text default null
)
returns jsonb language plpgsql security definer
set search_path = pg_catalog, extensions, pg_temp as $$
declare
  v_actor app_private.accounts;
  v_is_privileged boolean := false;
  v_is_member boolean := false;
  v_has_grant boolean := false;
  v_is_educator boolean := false;
  v_is_subject_teacher boolean := false;
  v_target_account_id uuid := null;
  v_scope text := 'self';
  v_from_eff date;
  v_to_eff date;
  v_por_disciplina jsonb := '[]'::jsonb;
  v_total_aulas integer := 0;
  v_total_aluno_aulas integer := 0;
  v_total_presentes integer := 0;
  v_total_ausentes integer := 0;
  v_total_justificadas integer := 0;
  v_total_parciais integer := 0;
  v_total_pct numeric := null;
  v_total_previstas integer := 0;
begin
  v_actor := app_private.session_account(p_session_token);
  if v_actor.id is null or p_room_id is null then return null; end if;

  if p_subject_id is not null then
    if not exists (
      select 1 from app_private.subjects
       where id = p_subject_id and room_id = p_room_id
    ) then
      return null;
    end if;
  end if;

  select exists (
    select 1 from app_private.room_members m
     where m.room_id = p_room_id and m.account_id = v_actor.id
  ) into v_is_member;

  if to_regclass('app_private.room_role_grants') is not null then
    begin
      execute 'select exists (select 1 from app_private.room_role_grants ' ||
              'where room_id = $1 and account_id = $2 ' ||
              'and role in (''admin'', ''teacher'', ''leader'', ''vice_leader'', ''vice''))'
        into v_has_grant
        using p_room_id, v_actor.id;
    exception when others then
      v_has_grant := false;
    end;
  end if;

  if to_regclass('app_private.room_educators') is not null then
    begin
      execute 'select exists (select 1 from app_private.room_educators ' ||
              'where room_id = $1 and account_id = $2)'
        into v_is_educator
        using p_room_id, v_actor.id;
    exception when others then
      v_is_educator := false;
    end;
  end if;

  if to_regclass('app_private.subject_teachers') is not null then
    begin
      execute 'select exists (select 1 from app_private.subject_teachers st ' ||
              'join app_private.subjects s on s.id = st.subject_id ' ||
              'where s.room_id = $1 and st.teacher_id = $2 and not s.archived)'
        into v_is_subject_teacher
        using p_room_id, v_actor.id;
    exception when others then
      v_is_subject_teacher := false;
    end;
  end if;

  if v_actor.is_developer is not true
     and not v_is_member
     and not v_has_grant
     and not v_is_educator
     and not v_is_subject_teacher then
    return null;
  end if;

  if v_actor.is_developer is true then
    v_is_privileged := true;
  elsif v_has_grant or v_is_educator or v_is_subject_teacher then
    v_is_privileged := true;
  elsif v_is_member then
    select exists (
      select 1 from app_private.room_members m
       where m.room_id = p_room_id and m.account_id = v_actor.id
         and (
           m.role in ('admin', 'teacher', 'leader', 'vice_leader', 'vice')
           or v_actor.role in ('admin', 'teacher', 'leader', 'vice_leader', 'vice')
         )
    ) into v_is_privileged;
  end if;

  -- Resolver alvo e aplicar restricao de escopo
  if p_account_id is not null and btrim(p_account_id) <> '' then
    select a.id into v_target_account_id
      from app_private.accounts a
      join app_private.room_members rm on rm.account_id = a.id and rm.room_id = p_room_id
     where a.student_id = p_account_id or a.id::text = p_account_id;

    if v_target_account_id is null then
      return null;
    end if;

    -- Aluno comum tentando ver outro aluno e rejeitado
    if not v_is_privileged and v_target_account_id <> v_actor.id then
      return null;
    end if;
  else
    if not v_is_privileged then
      v_target_account_id := v_actor.id;
    else
      v_target_account_id := null;
    end if;
  end if;

  v_scope := case when v_target_account_id is not null then 'self' else 'room' end;

  -- Intervalo efetivo para previstas_na_grade
  v_from_eff := p_from;
  v_to_eff := p_to;
  if v_from_eff is null then
    select min(session_date) into v_from_eff
      from app_private.attendance_sessions
     where room_id = p_room_id
       and (p_subject_id is null or subject_id = p_subject_id);
  end if;
  if v_to_eff is null then
    select max(session_date) into v_to_eff
      from app_private.attendance_sessions
     where room_id = p_room_id
       and (p_subject_id is null or subject_id = p_subject_id);
  end if;

  -- Agregacao por disciplina
  -- Presenca ponderada:
  -- pres = coalesce(attended_slots, se present/justified entao slots_count senao 0)
  -- aus = slots_count - pres
  -- pendencia (sem chamada para o aluno) nao gera registros e NUNCA conta como falta
  with sess as (
    select s.id, s.room_id, s.subject_id, coalesce(s.slots_count, 1) as slots_count, s.session_date
    from app_private.attendance_sessions s
    where s.room_id = p_room_id
      and (p_subject_id is null or s.subject_id = p_subject_id)
      and (p_from is null or s.session_date >= p_from)
      and (p_to is null or s.session_date <= p_to)
  ),
  sess_by_sub as (
    select
      subject_id,
      coalesce(sum(slots_count), 0)::int as physical_aulas
    from sess
    group by subject_id
  ),
  rec_by_sub as (
    select
      s.subject_id,
      coalesce(sum(s.slots_count), 0)::int as aluno_aulas,
      coalesce(sum(coalesce(r.attended_slots, case when r.status in ('present', 'justified') then s.slots_count else 0 end)), 0)::int as pres,
      coalesce(sum(s.slots_count - coalesce(r.attended_slots, case when r.status in ('present', 'justified') then s.slots_count else 0 end)), 0)::int as aus,
      coalesce(sum(case when r.status = 'justified' then coalesce(r.attended_slots, s.slots_count) else 0 end), 0)::int as just,
      coalesce(sum(case when coalesce(r.attended_slots, case when r.status in ('present', 'justified') then s.slots_count else 0 end) >= 1
                          and coalesce(r.attended_slots, case when r.status in ('present', 'justified') then s.slots_count else 0 end) < s.slots_count
                        then 1 else 0 end), 0)::int as parciais
    from sess s
    join app_private.attendance_records r on r.session_id = s.id
    where (v_target_account_id is null or r.account_id = v_target_account_id)
    group by s.subject_id
  )
  select coalesce(jsonb_agg(jsonb_build_object(
    'subject_id', s_sub.subject_id,
    'subject_name', coalesce(sub.name, 'Geral'),
    'aulas_dadas', case when v_target_account_id is not null then coalesce(rec.aluno_aulas, 0) else s_sub.physical_aulas end,
    'aluno_aulas_total', coalesce(rec.aluno_aulas, 0),
    'presentes', coalesce(rec.pres, 0),
    'ausentes', coalesce(rec.aus, 0),
    'justificadas', coalesce(rec.just, 0),
    'parciais', coalesce(rec.parciais, 0),
    'frequencia_pct', case
      when coalesce(rec.aluno_aulas, 0) = 0 then null
      else round((coalesce(rec.pres, 0)::numeric / rec.aluno_aulas::numeric) * 100, 1)
    end,
    'previstas_na_grade', case
      when s_sub.subject_id is not null and to_regclass('app_private.weekly_schedule_slots') is not null and v_from_eff is not null and v_to_eff is not null and v_from_eff <= v_to_eff then
        (
          select coalesce(count(*)::int, 0)
          from generate_series(v_from_eff, v_to_eff, interval '1 day') as d(dt)
          join app_private.weekly_schedule_slots w
            on w.room_id = p_room_id
           and w.subject_id = s_sub.subject_id
           and w.active = true
           and w.weekday = extract(isodow from d.dt)::int
           and (w.valid_from is null or w.valid_from <= d.dt::date)
           and (w.valid_to is null or w.valid_to >= d.dt::date)
        )
      else 0
    end
  ) order by coalesce(sub.name, 'Geral'), s_sub.subject_id), '[]'::jsonb)
  into v_por_disciplina
  from sess_by_sub s_sub
  left join rec_by_sub rec on (rec.subject_id is not distinct from s_sub.subject_id)
  left join app_private.subjects sub on sub.id = s_sub.subject_id;

  -- Agregacao total
  with sess as (
    select s.id, s.room_id, s.subject_id, coalesce(s.slots_count, 1) as slots_count, s.session_date
    from app_private.attendance_sessions s
    where s.room_id = p_room_id
      and (p_subject_id is null or s.subject_id = p_subject_id)
      and (p_from is null or s.session_date >= p_from)
      and (p_to is null or s.session_date <= p_to)
  ),
  sess_totals as (
    select coalesce(sum(slots_count), 0)::int as physical_aulas from sess
  ),
  rec_totals as (
    select
      coalesce(sum(s.slots_count), 0)::int as aluno_aulas,
      coalesce(sum(coalesce(r.attended_slots, case when r.status in ('present', 'justified') then s.slots_count else 0 end)), 0)::int as pres,
      coalesce(sum(s.slots_count - coalesce(r.attended_slots, case when r.status in ('present', 'justified') then s.slots_count else 0 end)), 0)::int as aus,
      coalesce(sum(case when r.status = 'justified' then coalesce(r.attended_slots, s.slots_count) else 0 end), 0)::int as just,
      coalesce(sum(case when coalesce(r.attended_slots, case when r.status in ('present', 'justified') then s.slots_count else 0 end) >= 1
                          and coalesce(r.attended_slots, case when r.status in ('present', 'justified') then s.slots_count else 0 end) < s.slots_count
                        then 1 else 0 end), 0)::int as parciais
    from sess s
    join app_private.attendance_records r on r.session_id = s.id
    where (v_target_account_id is null or r.account_id = v_target_account_id)
  )
  select
    case when v_target_account_id is not null then r.aluno_aulas else s.physical_aulas end,
    r.aluno_aulas,
    r.pres,
    r.aus,
    r.just,
    r.parciais,
    case
      when r.aluno_aulas = 0 then null
      else round((r.pres::numeric / r.aluno_aulas::numeric) * 100, 1)
    end
  into v_total_aulas, v_total_aluno_aulas, v_total_presentes, v_total_ausentes, v_total_justificadas, v_total_parciais, v_total_pct
  from sess_totals s
  cross join rec_totals r;

  -- previstas_na_grade no periodo real
  if to_regclass('app_private.weekly_schedule_slots') is not null and v_from_eff is not null and v_to_eff is not null and v_from_eff <= v_to_eff then
    begin
      execute $q$
        with days as (
          select d::date as dt, extract(isodow from d)::int as wd
          from generate_series($1::date, $2::date, interval '1 day') as d
        )
        select coalesce(count(*)::int, 0)
        from days
        join app_private.weekly_schedule_slots s
          on s.room_id = $3
         and s.active = true
         and s.weekday = days.wd
         and (s.valid_from is null or s.valid_from <= days.dt)
         and (s.valid_to is null or s.valid_to >= days.dt)
        where ($4::uuid is null or s.subject_id = $4)
      $q$
      into v_total_previstas
      using v_from_eff, v_to_eff, p_room_id, p_subject_id;
    exception when others then
      v_total_previstas := 0;
    end;
  else
    v_total_previstas := 0;
  end if;

  return jsonb_build_object(
    'room_id', p_room_id,
    'janela', jsonb_build_object('de', p_from, 'ate', p_to),
    'por_disciplina', v_por_disciplina,
    'total', jsonb_build_object(
      'aulas_dadas', v_total_aulas,
      'aluno_aulas_total', v_total_aluno_aulas,
      'presentes', v_total_presentes,
      'ausentes', v_total_ausentes,
      'justificadas', v_total_justificadas,
      'parciais', v_total_parciais,
      'frequencia_pct', v_total_pct,
      'previstas_na_grade', v_total_previstas
    ),
    'escopo', v_scope,
    'conta_como_presenca', jsonb_build_array('present', 'justified')
  );
end;
$$;

revoke all on function public.attendance_summary(text, uuid, uuid, date, date, text) from public, anon, authenticated;
grant execute on function public.attendance_summary(text, uuid, uuid, date, date, text) to service_role;


-- 6. public.attendance_report (relatório detalhado de sessões com resumo e métricas consolidadas)
drop function if exists public.attendance_report(text, uuid, uuid, date, date, text);

create or replace function public.attendance_report(
  p_session_token text,
  p_room_id uuid,
  p_subject_id uuid default null,
  p_from date default null,
  p_to date default null,
  p_account_id text default null
)
returns jsonb language plpgsql security definer
set search_path = pg_catalog, extensions, pg_temp as $$
declare
  v_actor app_private.accounts;
  v_is_privileged boolean := false;
  v_is_member boolean := false;
  v_has_grant boolean := false;
  v_is_educator boolean := false;
  v_is_subject_teacher boolean := false;
  v_target_account_id uuid := null;
  v_scope text := 'self';
  v_from_eff date;
  v_to_eff date;
  v_total_aulas integer := 0;
  v_total_aluno_aulas integer := 0;
  v_total_presentes integer := 0;
  v_total_ausentes integer := 0;
  v_total_justificadas integer := 0;
  v_total_parciais integer := 0;
  v_total_pct numeric := null;
  v_total_previstas integer := 0;
  v_pendentes_na_grade integer := 0;
  v_sessoes jsonb := '[]'::jsonb;
begin
  v_actor := app_private.session_account(p_session_token);
  if v_actor.id is null or p_room_id is null then return null; end if;

  if p_subject_id is not null then
    if not exists (
      select 1 from app_private.subjects
       where id = p_subject_id and room_id = p_room_id
    ) then
      return null;
    end if;
  end if;

  select exists (
    select 1 from app_private.room_members m
     where m.room_id = p_room_id and m.account_id = v_actor.id
  ) into v_is_member;

  if to_regclass('app_private.room_role_grants') is not null then
    begin
      execute 'select exists (select 1 from app_private.room_role_grants ' ||
              'where room_id = $1 and account_id = $2 ' ||
              'and role in (''admin'', ''teacher'', ''leader'', ''vice_leader'', ''vice''))'
        into v_has_grant
        using p_room_id, v_actor.id;
    exception when others then
      v_has_grant := false;
    end;
  end if;

  if to_regclass('app_private.room_educators') is not null then
    begin
      execute 'select exists (select 1 from app_private.room_educators ' ||
              'where room_id = $1 and account_id = $2)'
        into v_is_educator
        using p_room_id, v_actor.id;
    exception when others then
      v_is_educator := false;
    end;
  end if;

  if to_regclass('app_private.subject_teachers') is not null then
    begin
      execute 'select exists (select 1 from app_private.subject_teachers st ' ||
              'join app_private.subjects s on s.id = st.subject_id ' ||
              'where s.room_id = $1 and st.teacher_id = $2 and not s.archived)'
        into v_is_subject_teacher
        using p_room_id, v_actor.id;
    exception when others then
      v_is_subject_teacher := false;
    end;
  end if;

  if v_actor.is_developer is not true
     and not v_is_member
     and not v_has_grant
     and not v_is_educator
     and not v_is_subject_teacher then
    return null;
  end if;

  if v_actor.is_developer is true then
    v_is_privileged := true;
  elsif v_has_grant or v_is_educator or v_is_subject_teacher then
    v_is_privileged := true;
  elsif v_is_member then
    select exists (
      select 1 from app_private.room_members m
       where m.room_id = p_room_id and m.account_id = v_actor.id
         and (
           m.role in ('admin', 'teacher', 'leader', 'vice_leader', 'vice')
           or v_actor.role in ('admin', 'teacher', 'leader', 'vice_leader', 'vice')
         )
    ) into v_is_privileged;
  end if;

  if p_account_id is not null and btrim(p_account_id) <> '' then
    select a.id into v_target_account_id
      from app_private.accounts a
      join app_private.room_members rm on rm.account_id = a.id and rm.room_id = p_room_id
     where a.student_id = p_account_id or a.id::text = p_account_id;

    if v_target_account_id is null then
      return null;
    end if;

    if not v_is_privileged and v_target_account_id <> v_actor.id then
      return null;
    end if;
  else
    if not v_is_privileged then
      v_target_account_id := v_actor.id;
    else
      v_target_account_id := null;
    end if;
  end if;

  v_scope := case when v_target_account_id is not null then 'self' else 'room' end;

  v_from_eff := p_from;
  v_to_eff := p_to;
  if v_from_eff is null then
    select min(session_date) into v_from_eff
      from app_private.attendance_sessions
     where room_id = p_room_id
       and (p_subject_id is null or subject_id = p_subject_id);
  end if;
  if v_to_eff is null then
    select max(session_date) into v_to_eff
      from app_private.attendance_sessions
     where room_id = p_room_id
       and (p_subject_id is null or subject_id = p_subject_id);
  end if;

  -- Agregacao total idêntica ao attendance_summary
  with sess as (
    select s.id, s.room_id, s.subject_id, coalesce(s.slots_count, 1) as slots_count, s.session_date
    from app_private.attendance_sessions s
    where s.room_id = p_room_id
      and (p_subject_id is null or s.subject_id = p_subject_id)
      and (p_from is null or s.session_date >= p_from)
      and (p_to is null or s.session_date <= p_to)
  ),
  sess_totals as (
    select coalesce(sum(slots_count), 0)::int as physical_aulas from sess
  ),
  rec_totals as (
    select
      coalesce(sum(s.slots_count), 0)::int as aluno_aulas,
      coalesce(sum(coalesce(r.attended_slots, case when r.status in ('present', 'justified') then s.slots_count else 0 end)), 0)::int as pres,
      coalesce(sum(s.slots_count - coalesce(r.attended_slots, case when r.status in ('present', 'justified') then s.slots_count else 0 end)), 0)::int as aus,
      coalesce(sum(case when r.status = 'justified' then coalesce(r.attended_slots, s.slots_count) else 0 end), 0)::int as just,
      coalesce(sum(case when coalesce(r.attended_slots, case when r.status in ('present', 'justified') then s.slots_count else 0 end) >= 1
                          and coalesce(r.attended_slots, case when r.status in ('present', 'justified') then s.slots_count else 0 end) < s.slots_count
                        then 1 else 0 end), 0)::int as parciais
    from sess s
    join app_private.attendance_records r on r.session_id = s.id
    where (v_target_account_id is null or r.account_id = v_target_account_id)
  )
  select
    case when v_target_account_id is not null then r.aluno_aulas else s.physical_aulas end,
    r.aluno_aulas,
    r.pres,
    r.aus,
    r.just,
    r.parciais,
    case
      when r.aluno_aulas = 0 then null
      else round((r.pres::numeric / r.aluno_aulas::numeric) * 100, 1)
    end
  into v_total_aulas, v_total_aluno_aulas, v_total_presentes, v_total_ausentes, v_total_justificadas, v_total_parciais, v_total_pct
  from sess_totals s
  cross join rec_totals r;

  if to_regclass('app_private.weekly_schedule_slots') is not null and v_from_eff is not null and v_to_eff is not null and v_from_eff <= v_to_eff then
    begin
      execute $q$
        with days as (
          select d::date as dt, extract(isodow from d)::int as wd
          from generate_series($1::date, $2::date, interval '1 day') as d
        )
        select coalesce(count(*)::int, 0)
        from days
        join app_private.weekly_schedule_slots s
          on s.room_id = $3
         and s.active = true
         and s.weekday = days.wd
         and (s.valid_from is null or s.valid_from <= days.dt)
         and (s.valid_to is null or s.valid_to >= days.dt)
        where ($4::uuid is null or s.subject_id = $4)
      $q$
      into v_total_previstas
      using v_from_eff, v_to_eff, p_room_id, p_subject_id;
    exception when others then
      v_total_previstas := 0;
    end;
  else
    v_total_previstas := 0;
  end if;

  v_pendentes_na_grade := greatest(v_total_previstas - v_total_aulas, 0);

  -- Lista detalhada de sessões e alunos vinculados
  -- Ordenado por date, subject_name, name
  -- Sessões sem registro do aluno não aparecem para aquele aluno (pendência não vira falta)
  with sess as (
    select
      s.id,
      s.session_date,
      s.subject_id,
      sub.name as subject_name,
      coalesce(s.slots_count, 1) as slots_count,
      s.summary
    from app_private.attendance_sessions s
    left join app_private.subjects sub on sub.id = s.subject_id
    where s.room_id = p_room_id
      and (p_subject_id is null or s.subject_id = p_subject_id)
      and (p_from is null or s.session_date >= p_from)
      and (p_to is null or s.session_date <= p_to)
      and (v_target_account_id is null or exists (
        select 1 from app_private.attendance_records r
        where r.session_id = s.id and r.account_id = v_target_account_id
      ))
    order by s.session_date, coalesce(sub.name, 'Geral'), s.id
  )
  select coalesce(jsonb_agg(jsonb_build_object(
    'date', to_char(s.session_date, 'YYYY-MM-DD'),
    'subject_id', s.subject_id,
    'subject_name', coalesce(s.subject_name, 'Geral'),
    'slots_count', s.slots_count,
    'summary', s.summary,
    'alunos', coalesce((
      select jsonb_agg(jsonb_build_object(
        'account_id', a.student_id,
        'name', a.full_name,
        'status', r.status,
        'attended_slots', coalesce(r.attended_slots, case when r.status in ('present', 'justified') then s.slots_count else 0 end),
        'notes', r.notes
      ) order by a.full_name, a.student_id)
      from app_private.attendance_records r
      join app_private.accounts a on a.id = r.account_id
      where r.session_id = s.id
        and (v_target_account_id is null or r.account_id = v_target_account_id)
    ), '[]'::jsonb)
  )), '[]'::jsonb)
  into v_sessoes
  from sess s;

  return jsonb_build_object(
    'room_id', p_room_id,
    'janela', jsonb_build_object('de', p_from, 'ate', p_to),
    'escopo', v_scope,
    'total', jsonb_build_object(
      'aulas_dadas', v_total_aulas,
      'aluno_aulas_total', v_total_aluno_aulas,
      'presentes', v_total_presentes,
      'ausentes', v_total_ausentes,
      'justificadas', v_total_justificadas,
      'parciais', v_total_parciais,
      'frequencia_pct', v_total_pct,
      'previstas_na_grade', v_total_previstas,
      'pendentes_na_grade', v_pendentes_na_grade
    ),
    'sessoes', v_sessoes
  );
end;
$$;

revoke all on function public.attendance_report(text, uuid, uuid, date, date, text) from public, anon, authenticated;
grant execute on function public.attendance_report(text, uuid, uuid, date, date, text) to service_role;
