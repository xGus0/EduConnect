import React from 'react';
import { Menu, Moon, Sun, LogOut, Shield } from 'lucide-react';
import logoImg from '../assets/logo.png';
import { useAuth } from '../context/AuthContext';

interface NavbarProps {
  onToggleSidebar: () => void;
  theme: 'dark' | 'light';
  onToggleTheme: () => void;
}

export const Navbar: React.FC<NavbarProps> = ({
  onToggleSidebar,
  theme,
  onToggleTheme,
}) => {
  const { session, roles, logout, isDeveloper } = useAuth();

  return (
    <header className="portal-header">
      <div style={{ display: 'flex', alignItems: 'center', gap: '0.75rem' }}>
        <button
          className="btn-ghost"
          onClick={onToggleSidebar}
          aria-label="Abrir menu de navegação"
          style={{ display: 'flex', alignItems: 'center', padding: '0.4rem' }}
        >
          <Menu size={22} />
        </button>

        <div style={{ display: 'flex', alignItems: 'center', gap: '0.65rem' }}>
          <img
            src={logoImg}
            alt="EduConnect Logo"
            style={{ width: '28px', height: '28px', objectFit: 'contain' }}
          />
          <div style={{ display: 'flex', flexDirection: 'column' }}>
            <span style={{ fontWeight: 700, fontSize: '0.95rem', letterSpacing: '-0.01em', color: 'var(--text-primary)' }}>
              EduConnect
            </span>
            <span style={{ fontSize: '0.7rem', color: 'var(--accent-lilac)', fontWeight: 600, textTransform: 'uppercase', letterSpacing: '0.05em' }}>
              Staff Portal
            </span>
          </div>
        </div>
      </div>

      <div style={{ display: 'flex', alignItems: 'center', gap: '0.75rem' }}>
        {/* Dark / Light toggle */}
        <button
          className="btn-ghost"
          onClick={onToggleTheme}
          aria-label={theme === 'dark' ? 'Ativar tema claro' : 'Ativar tema escuro'}
          title={theme === 'dark' ? 'Tema Claro' : 'Tema Escuro'}
          style={{ padding: '0.45rem' }}
        >
          {theme === 'dark' ? <Sun size={18} /> : <Moon size={18} />}
        </button>

        {/* User Info */}
        {session && (
          <div style={{ display: 'flex', alignItems: 'center', gap: '0.5rem' }}>
            <div style={{ display: 'flex', flexDirection: 'column', alignItems: 'flex-end' }}>
              <span style={{ fontSize: '0.825rem', fontWeight: 600, color: 'var(--text-primary)' }}>
                {session.account.name || session.account.full_name || session.account.username}
              </span>
              <div style={{ display: 'flex', gap: '0.25rem', alignItems: 'center' }}>
                {isDeveloper ? (
                  <span className="badge badge-lilac" style={{ fontSize: '0.65rem', padding: '0.1rem 0.4rem' }}>
                    <Shield size={10} /> Desenvolvedor
                  </span>
                ) : (
                  <span className="badge" style={{ fontSize: '0.65rem', padding: '0.1rem 0.4rem', backgroundColor: 'var(--bg-surface-elevated)' }}>
                    Staff ({roles.join(', ') || 'membro'})
                  </span>
                )}
              </div>
            </div>

            <button
              className="btn-ghost"
              onClick={() => logout()}
              aria-label="Encerrar sessão"
              title="Encerrar Sessão"
              style={{ color: 'var(--color-danger)', padding: '0.45rem' }}
            >
              <LogOut size={18} />
            </button>
          </div>
        )}
      </div>
    </header>
  );
};
