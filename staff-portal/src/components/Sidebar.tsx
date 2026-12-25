import React from 'react';
import { Users, Package, Lightbulb, UserCheck, ShieldCheck, X, CalendarCheck } from 'lucide-react';
import type { StaffOverview } from '../api/client';

export type ActiveTab = 'registrations' | 'betas' | 'suggestions' | 'calendar';

interface SidebarProps {
  isOpen: boolean;
  onClose: () => void;
  activeTab: ActiveTab;
  onSelectTab: (tab: ActiveTab) => void;
  overview: StaffOverview | null;
  onOpenInviteTester: () => void;
}

export const Sidebar: React.FC<SidebarProps> = ({
  isOpen,
  onClose,
  activeTab,
  onSelectTab,
  overview,
  onOpenInviteTester,
}) => {
  const pendingCount = overview?.registrations?.length ?? 0;
  const betasCount = overview?.betas?.length ?? 0;
  const suggestionsCount = overview?.suggestions?.length ?? 0;
  const canInvite = overview?.capabilities?.can_invite_testers ?? false;

  const handleTabClick = (tab: ActiveTab) => {
    onSelectTab(tab);
    onClose();
  };

  return (
    <>
      {isOpen && <div className="sidebar-backdrop" onClick={onClose} />}

      <aside className={`portal-sidebar ${isOpen ? 'open' : ''}`}>
        <div style={{ padding: '1.25rem 1rem', display: 'flex', justifyContent: 'space-between', alignItems: 'center', borderBottom: '1px solid var(--border)' }}>
          <span style={{ fontSize: '0.8rem', fontWeight: 600, color: 'var(--text-muted)', textTransform: 'uppercase', letterSpacing: '0.05em' }}>
            Navegação Principal
          </span>
          <button
            className="btn-ghost"
            onClick={onClose}
            aria-label="Fechar menu lateral"
            style={{ padding: '0.25rem' }}
          >
            <X size={18} />
          </button>
        </div>

        <nav style={{ padding: '1rem 0.75rem', display: 'flex', flexDirection: 'column', gap: '0.35rem', flex: 1 }}>
          <button
            onClick={() => handleTabClick('registrations')}
            style={{
              display: 'flex',
              alignItems: 'center',
              justifyContent: 'space-between',
              width: '100%',
              padding: '0.65rem 0.85rem',
              backgroundColor: activeTab === 'registrations' ? 'var(--accent-lilac-bg)' : 'transparent',
              color: activeTab === 'registrations' ? 'var(--accent-lilac)' : 'var(--text-secondary)',
              border: activeTab === 'registrations' ? '1px solid var(--accent-lilac-border)' : '1px solid transparent',
              textAlign: 'left',
              fontWeight: activeTab === 'registrations' ? 600 : 500,
            }}
          >
            <div style={{ display: 'flex', alignItems: 'center', gap: '0.65rem' }}>
              <Users size={18} />
              <span>Cadastros</span>
            </div>
            {pendingCount > 0 && (
              <span className="badge badge-warning" style={{ fontSize: '0.7rem' }}>
                {pendingCount}
              </span>
            )}
          </button>

          <button
            onClick={() => handleTabClick('betas')}
            style={{
              display: 'flex',
              alignItems: 'center',
              justifyContent: 'space-between',
              width: '100%',
              padding: '0.65rem 0.85rem',
              backgroundColor: activeTab === 'betas' ? 'var(--accent-lilac-bg)' : 'transparent',
              color: activeTab === 'betas' ? 'var(--accent-lilac)' : 'var(--text-secondary)',
              border: activeTab === 'betas' ? '1px solid var(--accent-lilac-border)' : '1px solid transparent',
              textAlign: 'left',
              fontWeight: activeTab === 'betas' ? 600 : 500,
            }}
          >
            <div style={{ display: 'flex', alignItems: 'center', gap: '0.65rem' }}>
              <Package size={18} />
              <span>Versões Beta</span>
            </div>
            {betasCount > 0 && (
              <span className="badge badge-lilac" style={{ fontSize: '0.7rem' }}>
                {betasCount}
              </span>
            )}
          </button>

          <button
            onClick={() => handleTabClick('suggestions')}
            style={{
              display: 'flex',
              alignItems: 'center',
              justifyContent: 'space-between',
              width: '100%',
              padding: '0.65rem 0.85rem',
              backgroundColor: activeTab === 'suggestions' ? 'var(--accent-lilac-bg)' : 'transparent',
              color: activeTab === 'suggestions' ? 'var(--accent-lilac)' : 'var(--text-secondary)',
              border: activeTab === 'suggestions' ? '1px solid var(--accent-lilac-border)' : '1px solid transparent',
              textAlign: 'left',
              fontWeight: activeTab === 'suggestions' ? 600 : 500,
            }}
          >
            <div style={{ display: 'flex', alignItems: 'center', gap: '0.65rem' }}>
              <Lightbulb size={18} />
              <span>Sugestões</span>
            </div>
            {suggestionsCount > 0 && (
              <span className="badge" style={{ backgroundColor: 'var(--bg-surface-elevated)', fontSize: '0.7rem' }}>
                {suggestionsCount}
              </span>
            )}
          </button>

          <button
            onClick={() => handleTabClick('calendar')}
            style={{
              display: 'flex',
              alignItems: 'center',
              justifyContent: 'space-between',
              width: '100%',
              padding: '0.65rem 0.85rem',
              backgroundColor: activeTab === 'calendar' ? 'var(--accent-lilac-bg)' : 'transparent',
              color: activeTab === 'calendar' ? 'var(--accent-lilac)' : 'var(--text-secondary)',
              border: activeTab === 'calendar' ? '1px solid var(--accent-lilac-border)' : '1px solid transparent',
              textAlign: 'left',
              fontWeight: activeTab === 'calendar' ? 600 : 500,
            }}
          >
            <div style={{ display: 'flex', alignItems: 'center', gap: '0.65rem' }}>
              <CalendarCheck size={18} />
              <span>Calendário</span>
            </div>
            <span className="badge badge-lilac" style={{ fontSize: '0.7rem' }}>
              +4
            </span>
          </button>

          {canInvite && (
            <div style={{ marginTop: '1rem', paddingTop: '1rem', borderTop: '1px solid var(--border)' }}>
              <button
                className="btn-secondary"
                onClick={() => {
                  onOpenInviteTester();
                  onClose();
                }}
                style={{ width: '100%', fontSize: '0.8rem', padding: '0.5rem' }}
              >
                <UserCheck size={16} />
                Convidar Tester
              </button>
            </div>
          )}
        </nav>

        {/* Server Capabilities indicator */}
        {overview && (
          <div style={{ padding: '1rem', borderTop: '1px solid var(--border)', fontSize: '0.75rem', color: 'var(--text-muted)' }}>
            <div style={{ display: 'flex', alignItems: 'center', gap: '0.35rem', marginBottom: '0.4rem', color: 'var(--text-secondary)', fontWeight: 600 }}>
              <ShieldCheck size={14} color="var(--accent-lilac)" />
              Permissões Ativas
            </div>
            <div style={{ display: 'flex', flexDirection: 'column', gap: '0.25rem' }}>
              <div style={{ color: overview.capabilities.can_review_registrations ? 'var(--color-success)' : 'var(--text-muted)' }}>
                • Revisar Cadastros: {overview.capabilities.can_review_registrations ? 'Sim' : 'Não'}
              </div>
              <div style={{ color: overview.capabilities.can_manage_betas ? 'var(--color-success)' : 'var(--text-muted)' }}>
                • Gerenciar Betas: {overview.capabilities.can_manage_betas ? 'Sim' : 'Não'}
              </div>
              <div style={{ color: overview.capabilities.can_invite_testers ? 'var(--color-success)' : 'var(--text-muted)' }}>
                • Convidar Testers: {overview.capabilities.can_invite_testers ? 'Sim' : 'Não'}
              </div>
            </div>
          </div>
        )}
      </aside>
    </>
  );
};
