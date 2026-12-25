import React, { useState } from 'react';
import { UserCheck, UserX, Clock, Mail, ShieldAlert, CheckCircle2 } from 'lucide-react';
import type { StaffOverview, StaffClient } from '../api/client';

interface RegistrationsViewProps {
  overview: StaffOverview;
  client: StaffClient;
  token: string;
  onUpdated: (newOverview: StaffOverview) => void;
}

export const RegistrationsView: React.FC<RegistrationsViewProps> = ({
  overview,
  client,
  token,
  onUpdated,
}) => {
  const [processingId, setProcessingId] = useState<string | null>(null);
  const [errorMsg, setErrorMsg] = useState<string | null>(null);
  const [feedback, setFeedback] = useState<string | null>(null);

  const canReview = overview.capabilities?.can_review_registrations ?? false;

  const handleReview = async (id: string, approve: boolean) => {
    setProcessingId(id);
    setErrorMsg(null);
    setFeedback(null);
    try {
      const updatedOverview = await client.reviewRegistration(token, id, approve);
      onUpdated(updatedOverview);
      setFeedback(`Cadastro ${approve ? 'aprovado' : 'recusado'} com sucesso.`);
    } catch (err) {
      setErrorMsg(err instanceof Error ? err.message : 'Falha ao processar cadastro');
    } finally {
      setProcessingId(null);
    }
  };

  return (
    <div style={{ display: 'flex', flexDirection: 'column', gap: '1.25rem' }}>
      <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'flex-start', flexWrap: 'wrap', gap: '0.75rem' }}>
        <div>
          <h2 style={{ fontSize: '1.35rem', fontWeight: 600, color: 'var(--text-primary)' }}>
            Fila de Cadastros Pendentes
          </h2>
          <p style={{ fontSize: '0.875rem', color: 'var(--text-muted)', marginTop: '0.25rem' }}>
            Novos cadastros de contas aguardando validação institucional e liberação de acesso.
          </p>
        </div>
        <div>
          <span className="badge badge-lilac">
            Total pendente: {overview.registrations.length}
          </span>
        </div>
      </div>

      {!canReview && (
        <div className="alert-banner alert-banner-warning" role="alert">
          <ShieldAlert size={18} style={{ flexShrink: 0 }} />
          <div>
            <strong>Permissão de desenvolvedor requerida:</strong> Sua função atual pode visualizar os cadastros, mas apenas desenvolvedores podem aprovar ou recusar solicitações.
          </div>
        </div>
      )}

      {errorMsg && (
        <div className="alert-banner alert-banner-danger" role="alert">
          <div>{errorMsg}</div>
        </div>
      )}

      {feedback && (
        <div className="alert-banner alert-banner-success" role="status">
          <CheckCircle2 size={18} style={{ flexShrink: 0 }} />
          <div>{feedback}</div>
        </div>
      )}

      {overview.registrations.length === 0 ? (
        <div className="empty-state">
          <UserCheck size={48} className="empty-state-icon" />
          <h3 className="empty-state-title">Nenhum cadastro pendente</h3>
          <p className="empty-state-desc">
            Todas as solicitações de registro foram processadas ou nenhuma conta foi submetida recentemente.
          </p>
        </div>
      ) : (
        <div style={{ display: 'flex', flexDirection: 'column', gap: '0.75rem' }}>
          {overview.registrations.map((reg) => (
            <div
              key={reg.id}
              className="card"
              style={{
                display: 'flex',
                justifyContent: 'space-between',
                alignItems: 'center',
                flexWrap: 'wrap',
                gap: '1rem',
              }}
            >
              <div style={{ display: 'flex', flexDirection: 'column', gap: '0.25rem' }}>
                <div style={{ display: 'flex', alignItems: 'center', gap: '0.5rem' }}>
                  <span style={{ fontWeight: 600, fontSize: '1rem', color: 'var(--text-primary)' }}>
                    {reg.full_name}
                  </span>
                  <span className="badge badge-lilac">@{reg.username}</span>
                </div>
                <div style={{ display: 'flex', alignItems: 'center', gap: '1rem', color: 'var(--text-muted)', fontSize: '0.8rem', flexWrap: 'wrap' }}>
                  <span style={{ display: 'inline-flex', alignItems: 'center', gap: '0.35rem' }}>
                    <Mail size={14} /> {reg.email}
                  </span>
                  {reg.submitted_at && (
                    <span style={{ display: 'inline-flex', alignItems: 'center', gap: '0.35rem' }}>
                      <Clock size={14} /> Enviado em {new Date(reg.submitted_at).toLocaleDateString('pt-BR')} às {new Date(reg.submitted_at).toLocaleTimeString('pt-BR', { hour: '2-digit', minute: '2-digit' })}
                    </span>
                  )}
                </div>
              </div>

              {canReview && (
                <div style={{ display: 'flex', gap: '0.5rem' }}>
                  <button
                    className="btn-success"
                    onClick={() => handleReview(reg.id, true)}
                    disabled={processingId === reg.id}
                    aria-label={`Aprovar cadastro de ${reg.full_name}`}
                  >
                    <UserCheck size={16} />
                    {processingId === reg.id ? 'Processando...' : 'Aprovar'}
                  </button>
                  <button
                    className="btn-danger"
                    onClick={() => handleReview(reg.id, false)}
                    disabled={processingId === reg.id}
                    aria-label={`Recusar cadastro de ${reg.full_name}`}
                  >
                    <UserX size={16} />
                    Recusar
                  </button>
                </div>
              )}
            </div>
          ))}
        </div>
      )}
    </div>
  );
};
