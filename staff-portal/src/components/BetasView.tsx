import React, { useState } from 'react';
import { Package, PlusCircle, CheckSquare, AlertCircle, CheckCircle2, ShieldAlert } from 'lucide-react';
import type { StaffOverview, StaffClient, BetaChecklist } from '../api/client';

interface BetasViewProps {
  overview: StaffOverview;
  client: StaffClient;
  token: string;
  onUpdated: (newOverview: StaffOverview) => void;
}

export const BetasView: React.FC<BetasViewProps> = ({
  overview,
  client,
  token,
  onUpdated,
}) => {
  const [version, setVersion] = useState('');
  const [changelog, setChangelog] = useState('');
  const [submitting, setSubmitting] = useState(false);
  const [busyBetaId, setBusyBetaId] = useState<string | null>(null);
  const [activeChecklistId, setActiveChecklistId] = useState<string | null>(null);
  const [checklist, setChecklist] = useState<BetaChecklist>({ launch: false, login: false, calendar: false });
  const [feedback, setFeedback] = useState<string | null>(null);
  const [errorMsg, setErrorMsg] = useState<string | null>(null);

  const canManage = overview.capabilities?.can_manage_betas ?? false;
  const userRoles = (overview.roles || []).map((r) => r.toLowerCase());
  const canVerifyRole = userRoles.some((r) => ['tester', 'developer', 'programmer'].includes(r));

  const handleCreate = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!version.trim()) return;
    setSubmitting(true);
    setErrorMsg(null);
    setFeedback(null);
    try {
      const updatedOverview = await client.createBeta(token, version.trim(), changelog.trim());
      onUpdated(updatedOverview);
      setVersion('');
      setChangelog('');
      setFeedback(`Versão ${version.trim()} registrada com sucesso.`);
    } catch (err) {
      setErrorMsg(err instanceof Error ? err.message : 'Falha ao registrar versão');
    } finally {
      setSubmitting(false);
    }
  };

  const handleStatusChange = async (betaId: string, newStatus: string) => {
    if (busyBetaId) return;
    setBusyBetaId(betaId);
    setErrorMsg(null);
    setFeedback(null);
    try {
      const updatedOverview = await client.setBetaStatus(token, betaId, newStatus);
      onUpdated(updatedOverview);
      setFeedback(`Status atualizado para "${newStatus}".`);
    } catch (err) {
      setErrorMsg(err instanceof Error ? err.message : 'Falha ao atualizar status');
    } finally {
      setBusyBetaId(null);
    }
  };

  const handleToggleChecklist = (betaId: string) => {
    if (activeChecklistId === betaId) {
      setActiveChecklistId(null);
    } else {
      setActiveChecklistId(betaId);
      setChecklist({ launch: false, login: false, calendar: false });
    }
  };

  const handleSaveChecklist = async (betaId: string) => {
    if (busyBetaId) return;
    setBusyBetaId(betaId);
    setErrorMsg(null);
    setFeedback(null);
    try {
      const updatedOverview = await client.verifyBeta(token, betaId, checklist);
      onUpdated(updatedOverview);
      setActiveChecklistId(null);
      setChecklist({ launch: false, login: false, calendar: false });
      setFeedback('Checklist de verificação salvo com sucesso.');
    } catch (err) {
      setErrorMsg(err instanceof Error ? err.message : 'Falha ao registrar verificação');
    } finally {
      setBusyBetaId(null);
    }
  };

  const getAllowedStatusOptions = (currentStatus: string): { value: string; label: string }[] => {
    switch (currentStatus) {
      case 'draft':
        return [
          { value: 'draft', label: 'Rascunho' },
          { value: 'testing', label: 'Em Teste' },
        ];
      case 'testing':
        return [
          { value: 'testing', label: 'Em Teste' },
          { value: 'released', label: 'Lançado' },
        ];
      case 'released':
        return [
          { value: 'released', label: 'Lançado' },
          { value: 'archived', label: 'Arquivado' },
        ];
      case 'archived':
        return [
          { value: 'archived', label: 'Arquivado' },
        ];
      default:
        return [
          { value: currentStatus, label: currentStatus },
        ];
    }
  };

  const getStatusBadge = (status: string) => {
    switch (status) {
      case 'released':
        return <span className="badge badge-success">Lançado</span>;
      case 'testing':
        return <span className="badge badge-warning">Em Teste</span>;
      case 'archived':
        return <span className="badge" style={{ backgroundColor: 'var(--bg-surface-elevated)', border: '1px solid var(--border)', color: 'var(--text-muted)' }}>Arquivado</span>;
      case 'draft':
      default:
        return <span className="badge" style={{ backgroundColor: 'var(--bg-surface-elevated)', border: '1px solid var(--border)' }}>Rascunho</span>;
    }
  };

  return (
    <div style={{ display: 'flex', flexDirection: 'column', gap: '1.5rem' }}>
      <div>
        <h2 style={{ fontSize: '1.35rem', fontWeight: 600, color: 'var(--text-primary)' }}>
          Fila de Versões Beta
        </h2>
        <p style={{ fontSize: '0.875rem', color: 'var(--text-muted)', marginTop: '0.25rem' }}>
          Registro de versão (metadados apenas, sem upload de arquivo).
        </p>
      </div>

      {feedback && (
        <div className="alert-banner alert-banner-success" role="status">
          <CheckCircle2 size={18} style={{ flexShrink: 0 }} />
          <div>{feedback}</div>
        </div>
      )}

      {errorMsg && (
        <div className="alert-banner alert-banner-danger" role="alert">
          <AlertCircle size={18} style={{ flexShrink: 0 }} />
          <div>{errorMsg}</div>
        </div>
      )}

      {/* New Beta Form */}
      {canManage ? (
        <div className="card">
          <h3 style={{ fontSize: '1.05rem', fontWeight: 600, marginBottom: '1rem', color: 'var(--text-primary)', display: 'flex', alignItems: 'center', gap: '0.5rem' }}>
            <PlusCircle size={18} color="var(--accent-lilac)" />
            Registrar Nova Versão Beta
          </h3>
          <form onSubmit={handleCreate} style={{ display: 'flex', flexDirection: 'column', gap: '0.85rem' }}>
            <div>
              <label htmlFor="beta-version" style={{ display: 'block', fontSize: '0.8rem', fontWeight: 500, color: 'var(--text-secondary)', marginBottom: '0.25rem' }}>
                Versão (Semântica)
              </label>
              <input
                id="beta-version"
                type="text"
                placeholder="Ex: 1.0.7-beta.1"
                value={version}
                onChange={(e) => setVersion(e.target.value)}
                required
              />
            </div>
            <div>
              <label htmlFor="beta-changelog" style={{ display: 'block', fontSize: '0.8rem', fontWeight: 500, color: 'var(--text-secondary)', marginBottom: '0.25rem' }}>
                Changelog / Notas de Atualização (Metadados)
              </label>
              <textarea
                id="beta-changelog"
                rows={3}
                placeholder="Descreva as alterações, correções e novos recursos desta compilação..."
                value={changelog}
                onChange={(e) => setChangelog(e.target.value)}
                required
              />
            </div>
            <div style={{ display: 'flex', justifyContent: 'flex-end' }}>
              <button type="submit" className="btn-primary" disabled={submitting}>
                {submitting ? 'Registrando...' : 'Registrar Versão Beta'}
              </button>
            </div>
          </form>
        </div>
      ) : (
        <div className="alert-banner alert-banner-warning">
          <ShieldAlert size={18} style={{ flexShrink: 0 }} />
          <div>Apenas desenvolvedores e programadores podem registrar novas versões ou alterar status de betas.</div>
        </div>
      )}

      {/* Betas List */}
      {overview.betas.length === 0 ? (
        <div className="empty-state">
          <Package size={48} className="empty-state-icon" />
          <h3 className="empty-state-title">Nenhum beta registrado</h3>
          <p className="empty-state-desc">
            Nenhum lançamento beta registrado no sistema. Novos lançamentos aparecerão aqui.
          </p>
        </div>
      ) : (
        <div style={{ display: 'flex', flexDirection: 'column', gap: '1rem' }}>
          {overview.betas.map((beta) => (
            <div key={beta.id} className="card" style={{ display: 'flex', flexDirection: 'column', gap: '0.75rem' }}>
              <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', flexWrap: 'wrap', gap: '0.5rem' }}>
                <div style={{ display: 'flex', alignItems: 'center', gap: '0.75rem' }}>
                  <Package size={20} color="var(--accent-lilac)" />
                  <span style={{ fontSize: '1.1rem', fontWeight: 600 }}>v{beta.version}</span>
                  {getStatusBadge(beta.status)}
                </div>

                <div style={{ display: 'flex', gap: '0.5rem', alignItems: 'center', flexWrap: 'wrap' }}>
                  {canManage && (
                    <div style={{ display: 'flex', gap: '0.5rem', alignItems: 'center' }}>
                      <label htmlFor={`status-${beta.id}`} style={{ fontSize: '0.75rem', color: 'var(--text-muted)' }}>Status:</label>
                      <select
                        id={`status-${beta.id}`}
                        value={beta.status}
                        disabled={busyBetaId === beta.id}
                        onChange={(e) => handleStatusChange(beta.id, e.target.value)}
                        style={{ width: 'auto', padding: '0.25rem 0.5rem', fontSize: '0.8rem' }}
                      >
                        {getAllowedStatusOptions(beta.status).map((opt) => (
                          <option key={opt.value} value={opt.value}>
                            {opt.label}
                          </option>
                        ))}
                      </select>
                    </div>
                  )}

                  {canVerifyRole && beta.status === 'testing' && (
                    <button
                      className="btn-secondary"
                      disabled={busyBetaId === beta.id}
                      style={{ padding: '0.25rem 0.6rem', fontSize: '0.8rem' }}
                      onClick={() => handleToggleChecklist(beta.id)}
                    >
                      <CheckSquare size={14} />
                      Verificação
                    </button>
                  )}
                </div>
              </div>

              <div style={{ backgroundColor: 'var(--bg-surface-elevated)', padding: '0.75rem', borderRadius: 'var(--radius-md)', fontSize: '0.875rem', color: 'var(--text-secondary)', whiteSpace: 'pre-wrap' }}>
                {beta.changelog || 'Nenhum changelog especificado.'}
              </div>

              {/* Checklist verification drawer */}
              {activeChecklistId === beta.id && (
                <div style={{ borderTop: '1px solid var(--border)', paddingTop: '0.75rem', display: 'flex', flexDirection: 'column', gap: '0.5rem' }}>
                  <div style={{ fontSize: '0.85rem', fontWeight: 600, color: 'var(--text-primary)' }}>
                    Checklist de Verificação Operacional (Smoke Check)
                  </div>
                  <div style={{ display: 'flex', flexDirection: 'column', gap: '0.4rem', fontSize: '0.85rem' }}>
                    <label style={{ display: 'inline-flex', alignItems: 'center', gap: '0.5rem', cursor: 'pointer' }}>
                      <input
                        type="checkbox"
                        checked={checklist.launch}
                        onChange={(e) => setChecklist({ ...checklist, launch: e.target.checked })}
                        style={{ width: 'auto' }}
                      />
                      <span>Inicialização sem travamentos (Launch OK)</span>
                    </label>
                    <label style={{ display: 'inline-flex', alignItems: 'center', gap: '0.5rem', cursor: 'pointer' }}>
                      <input
                        type="checkbox"
                        checked={checklist.login}
                        onChange={(e) => setChecklist({ ...checklist, login: e.target.checked })}
                        style={{ width: 'auto' }}
                      />
                      <span>Autenticação de sessão de aluno e staff (Login OK)</span>
                    </label>
                    <label style={{ display: 'inline-flex', alignItems: 'center', gap: '0.5rem', cursor: 'pointer' }}>
                      <input
                        type="checkbox"
                        checked={checklist.calendar}
                        onChange={(e) => setChecklist({ ...checklist, calendar: e.target.checked })}
                        style={{ width: 'auto' }}
                      />
                      <span>Exibição correta da grade e eventos de turma (Calendar OK)</span>
                    </label>
                  </div>
                  <div style={{ display: 'flex', justifyContent: 'flex-end', gap: '0.5rem', marginTop: '0.5rem' }}>
                    <button
                      className="btn-ghost"
                      onClick={() => {
                        setActiveChecklistId(null);
                        setChecklist({ launch: false, login: false, calendar: false });
                      }}
                    >
                      Cancelar
                    </button>
                    <button
                      className="btn-primary"
                      disabled={busyBetaId === beta.id}
                      onClick={() => handleSaveChecklist(beta.id)}
                    >
                      {busyBetaId === beta.id ? 'Salvando...' : 'Salvar Verificação'}
                    </button>
                  </div>
                </div>
              )}
            </div>
          ))}
        </div>
      )}
    </div>
  );
};
