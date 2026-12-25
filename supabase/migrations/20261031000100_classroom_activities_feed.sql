-- Preserve opaque-session authentication and room authorization; include canonical Classroom materials.
CREATE OR REPLACE FUNCTION public.academic_list_activities(p_session_token text, p_room_id uuid, p_limit integer DEFAULT 8)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'extensions', 'pg_temp'
AS $function$ declare v_actor app_private.accounts; v_caps jsonb; v_limit int; v_rows jsonb; begin if p_session_token is null or p_session_token !~ '^[0-9a-f]{64}$' then return null; end if; if p_room_id is null then return null; end if; v_actor := app_private.session_account(p_session_token); if v_actor.id is null then return null; end if; if not exists (select 1 from app_private.rooms where id = p_room_id) then return null; end if; v_caps := public.room_capabilities(p_session_token, p_room_id, null); if v_caps is null or (v_caps->>'can_read')::boolean is not true then return null; end if; if not ( exists (select 1 from app_private.room_members rm where rm.room_id = p_room_id and rm.account_id = v_actor.id) or exists (select 1 from app_private.room_educators re where re.room_id = p_room_id and re.account_id = v_actor.id) or exists (select 1 from app_private.room_role_grants rrg where rrg.room_id = p_room_id and rrg.account_id = v_actor.id) ) then return null; end if; v_limit := least(greatest(coalesce(p_limit, 8), 1), 8); select coalesce(jsonb_agg( jsonb_build_object( 'id', q.id, 'subject_id', q.subject_id, 'disciplina', q.disciplina, 'titulo', q.titulo, 'data', q.data, 'caminho', q.caminho, 'created_at', case when q.created_at is null then null when date_part('microsecond', q.created_at) = 0 then replace(to_char(q.created_at at time zone 'UTC', 'YYYY-MM-DD HH24:MI:SS'), ' ', 'T') || 'Z' else replace(to_char(q.created_at at time zone 'UTC', 'YYYY-MM-DD HH24:MI:SS.US'), ' ', 'T') || 'Z' end ) ), '[]'::jsonb) into v_rows from (     select a.id, a.subject_id, a.disciplina, a.titulo, a.data, a.caminho, a.created_at
    from (
      select legacy.id, legacy.subject_id, legacy.disciplina, legacy.titulo,
             legacy.data, legacy.caminho, legacy.created_at
      from public.atividades legacy
      where not exists (select 1 from app_private.materials m
        where m.id=legacy.id and m.room_id=p_room_id)
      union all
      select m.id, m.subject_id, s.name, m.title,
             to_char(m.created_at at time zone 'America/Fortaleza','DD/MM/YYYY'),
             m.room_id::text || '/' || m.subject_id::text || '/' || m.id::text,
             m.created_at
      from app_private.materials m
      join app_private.subjects s on s.id=m.subject_id and s.room_id=m.room_id
      where m.room_id=p_room_id and m.status='published' and not m.archived
    ) a join app_private.subjects s on s.id = a.subject_id and s.room_id = p_room_id where a.caminho like (p_room_id::text || '/%') and a.subject_id is not null and ( split_part(a.caminho, '/', 2) !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$' or split_part(a.caminho, '/', 2) = a.subject_id::text ) order by a.created_at desc, a.id desc limit v_limit ) q; return jsonb_build_object('atividades', v_rows); end; $function$
;
