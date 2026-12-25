import React, { useState } from 'react';
import { Lightbulb, Send, CheckCircle2, AlertCircle } from 'lucide-react';
import type { StaffOverview, StaffClient } from '../api/client';

interface SuggestionsViewProps {
  overview: StaffOverview;
  client: StaffClient;
  token: string;
  onUpdated: (newOverview: StaffOverview) => void;
}

export const SuggestionsView: React.FC<SuggestionsViewProps> = ({
  overview,
  client,
  token,
  onUpdated,
}) => {
  const [title, setTitle] = useState('');
  const [description, setDescription] = useState('');
  const [submitting, setSubmitting] = useState(false);
  const [feedback, setFeedback] = useState<string | null>(null);
  const [errorMsg, setErrorMsg] = useState<string | null>(null);

  const handleSubmit = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!title.trim() || !description.trim()) return;
    setSubmitting(true);
    setErrorMsg(null);
    setFeedback(null);
    try {
      const updatedOverview = await client.suggest(token, title.trim(), description.trim());
      onUpdated(updatedOverview);
      setTitle('');
      setDescription('');
      setFeedback('Sugestão enviada com sucesso para a equipe.');
    } catch (err) {
      setErrorMsg(err instanceof Error ? err.message : 'Falha ao enviar sugestão');
    } finally {
      setSubmitting(false);
    }
  };

  const getStatusBadge = (status: string) => {
    switch (status) {
      case 'accepted':
        return <span className="badge badge-success">Aprovada</span>;
      case 'rejected':
        return <span className="badge badge-danger">Recusada</span>;
      default:
        return <span className="badge badge-warning">Em Análise</span>;
    }
  };

  return (
    <div style={{ display: 'flex', flexDirection: 'column', gap: '1.5rem' }}>
      <div>
        <h2 style={{ fontSize: '1.35rem', fontWeight: 600, color: 'var(--text-primary)' }}>
          Fila de Sugestões e Melhorias
        </h2>
        <p style={{ fontSize: '0.875rem', color: 'var(--text-muted)', marginTop: '0.25rem' }}>
          Ideias, ajustes de rotina e solicitações de recursos submetidas pela equipe de staff.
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

      {/* Suggestion Form */}
      <div className="card">
        <h3 style={{ fontSize: '1.05rem', fontWeight: 600, marginBottom: '1rem', color: 'var(--text-primary)', display: 'flex', alignItems: 'center', gap: '0.5rem' }}>
          <Lightbulb size={18} color="var(--accent-lilac)" />
          Enviar Nova Sugestão
        </h3>
        <form onSubmit={handleSubmit} style={{ display: 'flex', flexDirection: 'column', gap: '0.85rem' }}>
          <div>
            <label htmlFor="sug-title" style={{ display: 'block', fontSize: '0.8rem', fontWeight: 500, color: 'var(--text-secondary)', marginBottom: '0.25rem' }}>
              Título do Recurso / Melhoria
            </label>
            <input
              id="sug-title"
              type="text"
              placeholder="Ex: Alerta de substituição de professor na turma 2 Química"
              value={title}
              onChange={(e) => setTitle(e.target.value)}
              required
            />
          </div>
          <div>
            <label htmlFor="sug-desc" style={{ display: 'block', fontSize: '0.8rem', fontWeight: 500, color: 'var(--text-secondary)', marginBottom: '0.25rem' }}>
              Descrição e Justificativa
            </label>
            <textarea
              id="sug-desc"
              rows={3}
              placeholder="Explique o problema a ser resolvido ou como isso ajuda os alunos e professores..."
              value={description}
              onChange={(e) => setDescription(e.target.value)}
              required
            />
          </div>
          <div style={{ display: 'flex', justifyContent: 'flex-end' }}>
            <button type="submit" className="btn-primary" disabled={submitting}>
              <Send size={15} />
              {submitting ? 'Enviando...' : 'Enviar Sugestão'}
            </button>
          </div>
        </form>
      </div>

      {/* Suggestions Queue */}
      {overview.suggestions.length === 0 ? (
        <div className="empty-state">
          <Lightbulb size={48} className="empty-state-icon" />
          <h3 className="empty-state-title">Nenhuma sugestão enviada</h3>
          <p className="empty-state-desc">
            A fila está limpa. Envie uma nova sugestão para análise da equipe pelo formulário acima.
          </p>
        </div>
      ) : (
        <div style={{ display: 'flex', flexDirection: 'column', gap: '0.85rem' }}>
          {overview.suggestions.map((sug) => (
            <div key={sug.id} className="card" style={{ display: 'flex', flexDirection: 'column', gap: '0.5rem' }}>
              <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', flexWrap: 'wrap', gap: '0.5rem' }}>
                <span style={{ fontSize: '1rem', fontWeight: 600, color: 'var(--text-primary)' }}>
                  {sug.title}
                </span>
                {getStatusBadge(sug.status)}
              </div>
              <p style={{ fontSize: '0.875rem', color: 'var(--text-secondary)', whiteSpace: 'pre-wrap' }}>
                {sug.description}
              </p>
            </div>
          ))}
        </div>
      )}
    </div>
  );
};
