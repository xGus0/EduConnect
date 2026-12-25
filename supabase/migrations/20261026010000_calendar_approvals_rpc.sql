-- RPC de leitura de aprovações para o publicador de calendário.
--
-- Motivo: `app_private` NÃO é exposto pelo PostgREST (apenas public/graphql_public),
-- então o coletor não consegue ler `app_private.calendar_approvals` por REST.
-- Esta função expõe apenas a contagem/lista de aprovadores elegíveis de um candidato,
-- restrita a service_role.
--
-- ATENÇÃO: nunca usar aspas duplas em SQL enviado via MCP (o transporte JSON
-- as converte em literal `u0022`). Esta migração não contém aspas duplas.

create or replace function public.calendar_approvals_for_candidate(p_candidate_hash char(64))
returns jsonb
language sql
security definer
set search_path = pg_catalog, pg_temp
as $$
  select coalesce(
    jsonb_agg(
      jsonb_build_object(
        'approver_name', a.approver_name,
        'approver_role', a.approver_role,
        'approved_at', a.approved_at
      )
      order by a.approved_at asc
    ),
    '[]'::jsonb
  )
  from app_private.calendar_approvals a
  where a.candidate_hash = p_candidate_hash
    and a.approver_role in ('admin', 'leader', 'vice', 'committee');
$$;

revoke all on function public.calendar_approvals_for_candidate(char(64)) from public, anon, authenticated;
grant execute on function public.calendar_approvals_for_candidate(char(64)) to service_role;
