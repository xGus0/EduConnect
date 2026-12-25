import React, { useState, useEffect, useRef } from 'react';
import { X, UserPlus, CheckCircle2, AlertCircle } from 'lucide-react';
import type { StaffClient, StaffOverview } from '../api/client';

interface TestersModalProps {
  isOpen: boolean;
  onClose: () => void;
  client: StaffClient;
  token: string;
  onUpdated: (newOverview: StaffOverview) => void;
}

export const TestersModal: React.FC<TestersModalProps> = ({
  isOpen,
  onClose,
  client,
  token,
  onUpdated,
}) => {
  const [accountId, setAccountId] = useState('');
  const [submitting, setSubmitting] = useState(false);
  const [feedback, setFeedback] = useState<string | null>(null);
  const [errorMsg, setErrorMsg] = useState<string | null>(null);

  const modalRef = useRef<HTMLDivElement>(null);
  const previousActiveElementRef = useRef<HTMLElement | null>(null);

  useEffect(() => {
    if (!isOpen) return;

    previousActiveElementRef.current = document.activeElement as HTMLElement | null;
    modalRef.current?.querySelector<HTMLElement>('button:not([disabled]), input:not([disabled])')?.focus();

    const handleKeyDown = (e: KeyboardEvent) => {
      if (e.key === 'Escape') {
        onClose();
      }
    };

    window.addEventListener('keydown', handleKeyDown);
    return () => {
      window.removeEventListener('keydown', handleKeyDown);
      if (previousActiveElementRef.current) {
        previousActiveElementRef.current.focus?.();
        previousActiveElementRef.current = null;
      }
    };
  }, [isOpen, onClose]);

  if (!isOpen) return null;

  const handleKeyDownFocusTrap = (e: React.KeyboardEvent) => {
    if (e.key !== 'Tab' || !modalRef.current) return;
    const focusable = modalRef.current.querySelectorAll<HTMLElement>(
      'button, [href], input, select, textarea, [tabindex]:not([tabindex="-1"])'
    );
    if (!focusable.length) return;
    const first = focusable[0];
    const last = focusable[focusable.length - 1];

    if (e.shiftKey && document.activeElement === first) {
      last.focus();
      e.preventDefault();
    } else if (!e.shiftKey && document.activeElement === last) {
      first.focus();
      e.preventDefault();
    }
  };

  const handleSubmit = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!accountId.trim()) return;
    setSubmitting(true);
    setErrorMsg(null);
    setFeedback(null);
    try {
      const updatedOverview = await client.inviteTester(token, accountId.trim());
      onUpdated(updatedOverview);
      setFeedback(`Convite de tester registrado para a conta ID: ${accountId.trim()}`);
      setAccountId('');
    } catch (err) {
      setErrorMsg(err instanceof Error ? err.message : 'Falha ao convidar tester');
    } finally {
      setSubmitting(false);
    }
  };

  return (
    <div
      className="modal-overlay"
      role="dialog"
      aria-modal="true"
      aria-labelledby="testers-modal-title"
      onKeyDown={handleKeyDownFocusTrap}
    >
      <div className="modal-content" ref={modalRef}>
        <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', marginBottom: '1.25rem' }}>
          <h2 id="testers-modal-title" style={{ fontSize: '1.15rem', fontWeight: 600, color: 'var(--text-primary)', display: 'flex', alignItems: 'center', gap: '0.5rem' }}>
            <UserPlus size={18} color="var(--accent-lilac)" />
            Convidar Aluno / Tester para Betas
          </h2>
          <button className="btn-ghost" onClick={onClose} aria-label="Fechar modal" style={{ padding: '0.25rem' }}>
            <X size={20} />
          </button>
        </div>

        {feedback && (
          <div className="alert-banner alert-banner-success">
            <CheckCircle2 size={18} style={{ flexShrink: 0 }} />
            <div>{feedback}</div>
          </div>
        )}

        {errorMsg && (
          <div className="alert-banner alert-banner-danger">
            <AlertCircle size={18} style={{ flexShrink: 0 }} />
            <div>{errorMsg}</div>
          </div>
        )}

        <form onSubmit={handleSubmit} style={{ display: 'flex', flexDirection: 'column', gap: '0.85rem' }}>
          <div>
            <label htmlFor="tester-acc-id" style={{ display: 'block', fontSize: '0.8rem', fontWeight: 500, color: 'var(--text-secondary)', marginBottom: '0.25rem' }}>
              Identificador da Conta (ID da conta de aluno)
            </label>
            <input
              id="tester-acc-id"
              type="text"
              placeholder="Ex: acc-uuid ou identificador numérico"
              value={accountId}
              onChange={(e) => setAccountId(e.target.value)}
              required
            />
            <span style={{ fontSize: '0.75rem', color: 'var(--text-muted)', marginTop: '0.25rem', display: 'block' }}>
              A conta indicada receberá autorização no sistema para testar versões beta.
            </span>
          </div>

          <div style={{ display: 'flex', justifyContent: 'flex-end', gap: '0.5rem', marginTop: '0.5rem' }}>
            <button type="button" className="btn-ghost" onClick={onClose}>
              Fechar
            </button>
            <button type="submit" className="btn-primary" disabled={submitting}>
              {submitting ? 'Registrando...' : 'Registrar Convite de Tester'}
            </button>
          </div>
        </form>
      </div>
    </div>
  );
};
