import React, { useState } from 'react';
import { LogIn, UserPlus, AlertCircle, Shield, Sun, Moon } from 'lucide-react';
import logoImg from '../assets/logo.png';
import { useAuth } from '../context/AuthContext';

interface LoginViewProps {
  onOpenRegister: () => void;
  theme: 'dark' | 'light';
  onToggleTheme: () => void;
}

export const LoginView: React.FC<LoginViewProps> = ({
  onOpenRegister,
  theme,
  onToggleTheme,
}) => {
  const { login } = useAuth();
  const [identifier, setIdentifier] = useState('');
  const [password, setPassword] = useState('');
  const [loading, setLoading] = useState(false);
  const [errorMsg, setErrorMsg] = useState<string | null>(null);

  const handleSubmit = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!identifier.trim() || !password) return;
    setLoading(true);
    setErrorMsg(null);
    try {
      await login(identifier.trim(), password);
    } catch (err) {
      setErrorMsg(err instanceof Error ? err.message : 'Falha na autenticação');
    } finally {
      setLoading(false);
    }
  };

  return (
    <div style={{ minHeight: '100vh', display: 'flex', flexDirection: 'column', backgroundColor: 'var(--bg-primary)' }}>
      {/* Header bar with logo and theme switch */}
      <header style={{ height: '64px', display: 'flex', justifyContent: 'space-between', alignItems: 'center', padding: '0 1.5rem', borderBottom: '1px solid var(--border)' }}>
        <div style={{ display: 'flex', alignItems: 'center', gap: '0.65rem' }}>
          <img
            src={logoImg}
            alt="EduConnect Logo"
            style={{ width: '28px', height: '28px', objectFit: 'contain' }}
          />
          <span style={{ fontWeight: 700, fontSize: '0.95rem', color: 'var(--text-primary)' }}>
            EduConnect
          </span>
        </div>
        <button
          className="btn-ghost"
          onClick={onToggleTheme}
          aria-label={theme === 'dark' ? 'Ativar tema claro' : 'Ativar tema escuro'}
          style={{ padding: '0.45rem' }}
        >
          {theme === 'dark' ? <Sun size={18} /> : <Moon size={18} />}
        </button>
      </header>

      {/* Main Login Card */}
      <main style={{ flex: 1, display: 'flex', alignItems: 'center', justifyContent: 'center', padding: '1.5rem' }}>
        <div className="card" style={{ maxWidth: '420px', width: '100%', padding: '2rem' }}>
          <div style={{ textAlign: 'center', marginBottom: '1.75rem' }}>
            <div style={{ display: 'inline-flex', padding: '0.75rem', borderRadius: 'var(--radius-full)', backgroundColor: 'var(--accent-lilac-bg)', marginBottom: '0.75rem' }}>
              <Shield size={32} color="var(--accent-lilac)" />
            </div>
            <h1 style={{ fontSize: '1.35rem', fontWeight: 700, color: 'var(--text-primary)', marginBottom: '0.35rem' }}>
              Portal da Equipe Staff
            </h1>
            <p style={{ fontSize: '0.85rem', color: 'var(--text-muted)' }}>
              Acesso restrito para a equipe autorizada do EduConnect.
            </p>
          </div>

          {errorMsg && (
            <div className="alert-banner alert-banner-danger" role="alert" style={{ marginBottom: '1.25rem' }}>
              <AlertCircle size={18} style={{ flexShrink: 0 }} />
              <div>{errorMsg}</div>
            </div>
          )}

          <form onSubmit={handleSubmit} style={{ display: 'flex', flexDirection: 'column', gap: '1rem' }}>
            <div>
              <label htmlFor="login-identifier" style={{ display: 'block', fontSize: '0.8rem', fontWeight: 500, color: 'var(--text-secondary)', marginBottom: '0.35rem' }}>
                Identificador ou Nome de Usuário
              </label>
              <input
                id="login-identifier"
                type="text"
                autoComplete="username"
                placeholder="Ex: GustavoHenderson"
                value={identifier}
                onChange={(e) => setIdentifier(e.target.value)}
                required
              />
            </div>

            <div>
              <label htmlFor="login-password" style={{ display: 'block', fontSize: '0.8rem', fontWeight: 500, color: 'var(--text-secondary)', marginBottom: '0.35rem' }}>
                Senha
              </label>
              <input
                id="login-password"
                type="password"
                autoComplete="current-password"
                placeholder="Sua senha de acesso"
                value={password}
                onChange={(e) => setPassword(e.target.value)}
                required
              />
            </div>

            <button
              type="submit"
              className="btn-primary"
              disabled={loading}
              style={{ width: '100%', padding: '0.65rem', marginTop: '0.5rem' }}
            >
              <LogIn size={16} />
              {loading ? 'Autenticando...' : 'Entrar no Painel'}
            </button>
          </form>

          <div style={{ marginTop: '1.75rem', paddingTop: '1.25rem', borderTop: '1px solid var(--border)', textAlign: 'center' }}>
            <p style={{ fontSize: '0.8rem', color: 'var(--text-muted)', marginBottom: '0.75rem' }}>
              Ainda não possui credencial de staff autorizada?
            </p>
            <button
              type="button"
              className="btn-secondary"
              onClick={onOpenRegister}
              style={{ width: '100%', fontSize: '0.8rem' }}
            >
              <UserPlus size={15} />
              Solicitar Acesso Staff
            </button>
          </div>
        </div>
      </main>
    </div>
  );
};
