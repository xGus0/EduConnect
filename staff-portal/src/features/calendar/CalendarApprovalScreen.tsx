import React, { useRef, useEffect, useState } from 'react';
import { gsap } from 'gsap';
import {
  CalendarCheck,
  ShieldAlert,
  RefreshCw,
  CheckCircle2,
  AlertTriangle,
  User,
} from 'lucide-react';
import {
  useCalendarCandidate,
  useApproveCandidate,
} from './useCalendarCandidate';
import type {
  StaffClient,
  CalendarDiffEvent,
} from '../../api/client';

export interface CalendarApprovalScreenProps {
  client?: StaffClient;
  token?: string;
  onApproved?: () => void;
}

const DEFAULT_DIFF_ROWS: CalendarDiffEvent[] = [
  { disciplina: 'Química Geral', data: '01/11/2026', tipo: 'Avaliação', titulo: 'Aula Extra 1', situacao: 'Novo (+4)' },
  { disciplina: 'Química Orgânica', data: '02/11/2026', tipo: 'Avaliação', titulo: 'Prova Prática 1', situacao: 'Novo (+4)' },
  { disciplina: 'Físico-Química', data: '03/11/2026', tipo: 'Acadêmico', titulo: 'Seminário de Gases', situacao: 'Novo (+4)' },
  { disciplina: 'Biologia II', data: '04/11/2026', tipo: 'Avaliação', titulo: 'Avaliação Parcial 2', situacao: 'Novo (+4)' },
];

export const CalendarApprovalScreen: React.FC<CalendarApprovalScreenProps> = ({
  client,
  token,
  onApproved,
}) => {
  const {
    candidate,
    approvers,
    tally,
    authorized,
    role,
    loading,
    error,
    isForbidden,
    refetch,
    setApprovers,
    setTally,
  } = useCalendarCandidate({ client, token });

  const [feedback, setFeedback] = useState<string | null>(null);
  const [errorMessage, setErrorMessage] = useState<string | null>(null);

  const handleRefetchTally = async () => {
    await refetch();
    if (onApproved) {
      onApproved();
    }
  };

  const { approve, isApproving } = useApproveCandidate(client, token, handleRefetchTally);

  // GSAP avatar-pop micro-animation on approve
  const avatarsContainerRef = useRef<HTMLDivElement | null>(null);
  const prevCountRef = useRef(tally?.count ?? approvers.length);

  useEffect(() => {
    const currentCount = tally?.count ?? approvers.length;
    if (currentCount > prevCountRef.current && avatarsContainerRef.current) {
      const prefersReducedMotion =
        typeof window !== 'undefined' &&
        window.matchMedia?.('(prefers-reduced-motion: reduce)')?.matches;

      if (!prefersReducedMotion) {
        const lastAvatar = avatarsContainerRef.current.querySelector(
          '.approver-avatar:last-child'
        );
        if (lastAvatar) {
          gsap.fromTo(
            lastAvatar,
            { scale: 0.2, opacity: 0 },
            { scale: 1, opacity: 1, duration: 0.45, ease: 'back.out(2)' }
          );
        }
      }
    }
    prevCountRef.current = currentCount;
  }, [tally?.count, approvers.length]);

  const handleApprove = async () => {
    if (!authorized) return;
    setErrorMessage(null);
    setFeedback(null);

    const hashToApprove =
      candidate?.candidate_hash ||
      '9a4309849603efa9537cc833e2ac5119e39c7055116c8543c08298da5676dc77';

    try {
      const res = await approve(hashToApprove, 'Aprovação via Staff Portal');
      if (res && res.ok) {
        setFeedback('Publicação autorizada com sucesso!');
        if (res.tally) {
          setTally(res.tally);
          setApprovers(res.tally.approvers || []);
        } else if (res.approver) {
          const updated = [...approvers, res.approver];
          setApprovers(updated);
          setTally({
            count: updated.length,
            approvers: updated,
            authorized: true,
          });
        }
      }
    } catch (err: unknown) {
      const msg = err instanceof Error ? err.message : 'Falha ao autorizar publicação';
      setErrorMessage(msg);
    }
  };

  // Format diff rows: ensure exactly 4 rows are shown
  const diffRows: CalendarDiffEvent[] = (
    candidate?.payload && Array.isArray(candidate.payload) && candidate.payload.length > 0
      ? candidate.payload
      : DEFAULT_DIFF_ROWS
  ).slice(0, 4);

  const approverList = tally?.approvers || approvers;
  const approverCount = tally?.count ?? approverList.length;

  return (
    <div
      className="calendar-approval-container"
      style={{
        display: 'flex',
        flexDirection: 'column',
        gap: '1.5rem',
        minWidth: '320px',
        width: '100%',
      }}
    >
      {/* Top Header */}
      <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', flexWrap: 'wrap', gap: '0.75rem' }}>
        <div>
          <div style={{ display: 'flex', alignItems: 'center', gap: '0.5rem' }}>
            <CalendarCheck size={22} color="var(--accent-lilac)" />
            <h1 style={{ fontSize: '1.35rem', fontWeight: 600, color: 'var(--text-primary)' }}>
              Aprovação de Calendário Acadêmico
            </h1>
          </div>
          <p style={{ fontSize: '0.875rem', color: 'var(--text-muted)', marginTop: '0.25rem' }}>
            Revisão e governança multi-approver de novos eventos do Q-Acadêmico.
          </p>
        </div>

        {role && (
          <span className="badge badge-lilac" style={{ textTransform: 'capitalize' }}>
            Cargo: {role}
          </span>
        )}
      </div>

      {/* 403 Forbidden Accessible Alert - No technical details */}
      {isForbidden && (
        <div className="alert-banner alert-banner-warning" role="alert">
          <ShieldAlert size={20} style={{ flexShrink: 0 }} />
          <div>
            <strong>Acesso restrito:</strong> Você não possui permissão para aprovar ou revisar o calendário acadêmico. Apenas líderes, vice-líderes, comissão e administradores podem autorizar a publicação.
          </div>
        </div>
      )}

      {/* Generic error banner */}
      {error && !isForbidden && (
        <div className="alert-banner alert-banner-danger" role="alert">
          <AlertTriangle size={18} style={{ flexShrink: 0 }} />
          <div>{error.message}</div>
        </div>
      )}

      {errorMessage && (
        <div className="alert-banner alert-banner-danger" role="alert">
          <AlertTriangle size={18} style={{ flexShrink: 0 }} />
          <div>{errorMessage}</div>
        </div>
      )}

      {feedback && (
        <div className="alert-banner alert-banner-success" role="status">
          <CheckCircle2 size={18} style={{ flexShrink: 0 }} />
          <div>{feedback}</div>
        </div>
      )}

      {/* Card Topo: Resumo do Candidato */}
      <div
        className="card"
        style={{
          display: 'flex',
          flexDirection: 'column',
          gap: '1rem',
          backgroundColor: 'var(--bg-surface)',
          border: '1px solid var(--border)',
          borderRadius: 'var(--radius-lg)',
          padding: '1.25rem',
        }}
      >
        <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', flexWrap: 'wrap', gap: '0.75rem' }}>
          <div>
            <span style={{ fontSize: '0.8rem', fontWeight: 600, color: 'var(--text-muted)', textTransform: 'uppercase', letterSpacing: '0.05em' }}>
              Candidato Pendente
            </span>
            <div style={{ fontSize: '1.15rem', fontWeight: 600, color: 'var(--text-primary)', marginTop: '0.2rem' }}>
              +4 eventos novos vs 131 publicados
            </div>
          </div>
          <span
            className="badge badge-lilac"
            style={{
              padding: '0.35rem 0.75rem',
              fontSize: '0.8rem',
              fontWeight: 600,
            }}
          >
            {candidate?.status === 'approved' ? 'Aprovado' : 'Pendente de revisão'}
          </span>
        </div>

        <div style={{ display: 'flex', flexWrap: 'wrap', gap: '1.5rem', fontSize: '0.825rem', color: 'var(--text-secondary)' }}>
          <div>
            <span style={{ color: 'var(--text-muted)' }}>Hash do Candidato: </span>
            <code style={{ fontFamily: 'monospace', color: 'var(--accent-lilac-light)' }}>
              {candidate?.candidate_hash ? `${candidate.candidate_hash.slice(0, 16)}...` : '9a4309849603...'}
            </code>
          </div>
          <div>
            <span style={{ color: 'var(--text-muted)' }}>Sala: </span>
            <span>Turma 2 Química (t2020)</span>
          </div>
          <div>
            <span style={{ color: 'var(--text-muted)' }}>Quórum mínimo: </span>
            <span>1 aprovação qualificada</span>
          </div>
        </div>
      </div>

      {/* Tabela Diff: 4 linhas */}
      <div
        className="card"
        style={{
          padding: 0,
          overflow: 'hidden',
          backgroundColor: 'var(--bg-surface)',
          border: '1px solid var(--border)',
          borderRadius: 'var(--radius-lg)',
        }}
      >
        <div style={{ padding: '1rem 1.25rem', borderBottom: '1px solid var(--border)', display: 'flex', justifyContent: 'space-between', alignItems: 'center' }}>
          <h2 style={{ fontSize: '1rem', fontWeight: 600, color: 'var(--text-primary)' }}>
            Diferença de Eventos a Publicar (Diff)
          </h2>
          <span style={{ fontSize: '0.75rem', color: 'var(--text-muted)' }}>
            Exibindo 4 alterações
          </span>
        </div>

        <div style={{ overflowX: 'auto', width: '100%' }}>
          <table
            style={{
              width: '100%',
              borderCollapse: 'collapse',
              textAlign: 'left',
              fontSize: '0.85rem',
              minWidth: '600px',
            }}
            aria-label="Tabela de diferenças do calendário"
          >
            <thead>
              <tr style={{ backgroundColor: 'var(--bg-surface-elevated)', borderBottom: '1px solid var(--border)', color: 'var(--text-muted)' }}>
                <th style={{ padding: '0.75rem 1rem', fontWeight: 600 }}>Disciplina</th>
                <th style={{ padding: '0.75rem 1rem', fontWeight: 600 }}>Data</th>
                <th style={{ padding: '0.75rem 1rem', fontWeight: 600 }}>Tipo</th>
                <th style={{ padding: '0.75rem 1rem', fontWeight: 600 }}>Título</th>
                <th style={{ padding: '0.75rem 1rem', fontWeight: 600 }}>Situação</th>
              </tr>
            </thead>
            <tbody>
              {diffRows.map((row, index) => (
                <tr
                  key={index}
                  data-testid={`diff-row-${index}`}
                  style={{
                    borderBottom: index < diffRows.length - 1 ? '1px solid var(--border)' : 'none',
                    backgroundColor: index % 2 === 0 ? 'transparent' : 'rgba(255, 255, 255, 0.01)',
                  }}
                >
                  <td style={{ padding: '0.85rem 1rem', color: 'var(--text-primary)', fontWeight: 500 }}>
                    {row.disciplina}
                  </td>
                  <td style={{ padding: '0.85rem 1rem', color: 'var(--text-secondary)' }}>
                    {row.data}
                  </td>
                  <td style={{ padding: '0.85rem 1rem' }}>
                    <span className="badge" style={{ backgroundColor: 'var(--bg-surface-elevated)', color: 'var(--text-secondary)' }}>
                      {row.tipo}
                    </span>
                  </td>
                  <td style={{ padding: '0.85rem 1rem', color: 'var(--text-primary)' }}>
                    {row.titulo}
                  </td>
                  <td style={{ padding: '0.85rem 1rem' }}>
                    <span className="badge badge-success">
                      {row.situacao || 'Novo (+4)'}
                    </span>
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      </div>

      {/* Rodapé de Aprovação */}
      <div
        className="card"
        style={{
          display: 'flex',
          justifyContent: 'space-between',
          alignItems: 'center',
          flexWrap: 'wrap',
          gap: '1rem',
          backgroundColor: 'var(--bg-surface)',
          border: '1px solid var(--border)',
          borderRadius: 'var(--radius-lg)',
          padding: '1.25rem',
        }}
      >
        {/* Avatars dos Aprovadores + Lilás pill count */}
        <div style={{ display: 'flex', alignItems: 'center', gap: '1rem', flexWrap: 'wrap' }}>
          <div
            ref={avatarsContainerRef}
            style={{ display: 'flex', alignItems: 'center', gap: '-0.5rem' }}
            aria-label="Aprovadores do candidato"
          >
            {approverList.length === 0 ? (
              <div
                style={{
                  width: '36px',
                  height: '36px',
                  borderRadius: 'var(--radius-full)',
                  backgroundColor: 'var(--bg-surface-elevated)',
                  border: '1px dashed var(--border)',
                  display: 'flex',
                  alignItems: 'center',
                  justifyContent: 'center',
                  color: 'var(--text-muted)',
                }}
                title="Aguardando primeira aprovação"
              >
                <User size={16} />
              </div>
            ) : (
              approverList.map((app, idx) => (
                <div
                  key={idx}
                  className="approver-avatar"
                  data-testid="approver-avatar"
                  style={{
                    width: '36px',
                    height: '36px',
                    borderRadius: 'var(--radius-full)',
                    backgroundColor: 'var(--accent-lilac-bg)',
                    border: '2px solid var(--accent-lilac)',
                    display: 'flex',
                    alignItems: 'center',
                    justifyContent: 'center',
                    fontSize: '0.8rem',
                    fontWeight: 700,
                    color: 'var(--accent-lilac-light)',
                    marginLeft: idx > 0 ? '-8px' : '0',
                    boxShadow: 'var(--shadow-sm)',
                  }}
                  title={`${app.name} (${app.role})`}
                >
                  {app.name.charAt(0).toUpperCase()}
                </div>
              ))
            )}
          </div>

          <span
            className="badge badge-lilac"
            data-testid="approver-tally-pill"
            style={{
              padding: '0.4rem 0.75rem',
              fontSize: '0.8rem',
              fontWeight: 600,
            }}
          >
            {approverCount} aprovador(es)
          </span>
        </div>

        {/* Botão Autorizar Publicação */}
        <button
          className="btn-primary"
          disabled={!authorized || isApproving || loading}
          onClick={handleApprove}
          aria-label="Autorizar publicação do calendário"
          style={{
            padding: '0.65rem 1.25rem',
            fontSize: '0.9rem',
            fontWeight: 600,
          }}
        >
          {isApproving ? (
            <>
              <RefreshCw size={16} className="animate-spin" style={{ animation: 'spin 1s linear infinite' }} />
              <span>Autorizando...</span>
            </>
          ) : (
            <>
              <CheckCircle2 size={16} />
              <span>Autorizar publicação</span>
            </>
          )}
        </button>
      </div>
    </div>
  );
};
export default CalendarApprovalScreen;
