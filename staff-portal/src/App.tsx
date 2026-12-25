import React, { useState, useEffect, useCallback } from 'react';
import { AuthProvider, useAuth } from './context/AuthContext';
import {
  createStaffClient,
  StaffApiClientError,
  type StaffClient,
  type StaffOverview,
} from './api/client';
import { Navbar } from './components/Navbar';
import { Sidebar, type ActiveTab } from './components/Sidebar';
import { RegistrationsView } from './components/RegistrationsView';
import { BetasView } from './components/BetasView';
import { SuggestionsView } from './components/SuggestionsView';
import { CalendarApprovalScreen } from './features/calendar/CalendarApprovalScreen';
import { RegisterModal } from './components/RegisterModal';
import { TestersModal } from './components/TestersModal';
import { LoginView } from './pages/LoginView';
import { AlertTriangle, RefreshCw, LogOut, ShieldAlert } from 'lucide-react';
import './styles/theme.css';

interface DashboardContentProps {
  client: StaffClient;
  theme: 'dark' | 'light';
  onToggleTheme: () => void;
}

const DashboardContent: React.FC<DashboardContentProps> = ({
  client,
  theme,
  onToggleTheme,
}) => {
  const { session, logout, updateRoles } = useAuth();
  const [overview, setOverview] = useState<StaffOverview | null>(null);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<StaffApiClientError | Error | null>(null);
  const [activeTab, setActiveTab] = useState<ActiveTab>(() => {
    if (typeof window !== 'undefined' && window.location.pathname === '/staff/calendar') {
      return 'calendar';
    }
    return 'registrations';
  });
  const [sidebarOpen, setSidebarOpen] = useState(false);
  const [isTesterModalOpen, setIsTesterModalOpen] = useState(false);

  useEffect(() => {
    const onPopState = () => {
      if (window.location.pathname === '/staff/calendar') {
        setActiveTab('calendar');
      }
    };
    window.addEventListener('popstate', onPopState);
    return () => window.removeEventListener('popstate', onPopState);
  }, []);

  const handleSelectTab = (tab: ActiveTab) => {
    setActiveTab(tab);
    if (tab === 'calendar') {
      if (typeof window !== 'undefined' && window.location.pathname !== '/staff/calendar') {
        window.history.pushState(null, '', '/staff/calendar');
      }
    } else if (typeof window !== 'undefined' && window.location.pathname === '/staff/calendar') {
      window.history.pushState(null, '', '/');
    }
  };

  const fetchOverview = useCallback(async () => {
    if (!session?.token) return;
    setLoading(true);
    setError(null);
    try {
      const data = await client.getOverview(session.token);
      setOverview(data);
      if (data.roles && Array.isArray(data.roles)) {
        updateRoles(data.roles);
      }
    } catch (err) {
      setError(err instanceof Error ? err : new Error(String(err)));
    } finally {
      setLoading(false);
    }
  }, [client, session, updateRoles]);

  useEffect(() => {
    fetchOverview();
  }, [fetchOverview]);

  if (loading && !overview) {
    return (
      <div style={{ minHeight: '100vh', display: 'flex', flexDirection: 'column', alignItems: 'center', justifyContent: 'center', gap: '1rem' }}>
        <RefreshCw size={32} className="empty-state-icon" style={{ animation: 'spin 1s linear infinite' }} />
        <div style={{ color: 'var(--text-secondary)', fontSize: '0.95rem' }}>
          Carregando dados do portal...
        </div>
        <style>{`@keyframes spin { 100% { transform: rotate(360deg); } }`}</style>
      </div>
    );
  }

  // Handle 403 Forbidden specifically when an account lacks staff privileges
  if (error && (error instanceof StaffApiClientError && error.status === 403)) {
    return (
      <div style={{ minHeight: '100vh', display: 'flex', alignItems: 'center', justifyContent: 'center', padding: '1.5rem' }}>
        <div className="card" style={{ maxWidth: '480px', width: '100%', textAlign: 'center', padding: '2rem' }}>
          <div style={{ display: 'inline-flex', padding: '0.75rem', borderRadius: 'var(--radius-full)', backgroundColor: 'var(--color-danger-bg)', marginBottom: '1rem' }}>
            <ShieldAlert size={36} color="var(--color-danger)" />
          </div>
          <h2 style={{ fontSize: '1.25rem', fontWeight: 600, color: 'var(--text-primary)', marginBottom: '0.5rem' }}>
            Acesso Restrito
          </h2>
          <p style={{ fontSize: '0.875rem', color: 'var(--text-secondary)', marginBottom: '1.5rem', lineHeight: 1.5 }}>
            {error.message}
          </p>
          <button className="btn-secondary" onClick={() => logout()} style={{ display: 'inline-flex' }}>
            <LogOut size={16} /> Encerrar Sessão
          </button>
        </div>
      </div>
    );
  }

  // Generic loading error
  if (error) {
    return (
      <div style={{ minHeight: '100vh', display: 'flex', alignItems: 'center', justifyContent: 'center', padding: '1.5rem' }}>
        <div className="card" style={{ maxWidth: '480px', width: '100%', textAlign: 'center', padding: '2rem' }}>
          <div style={{ display: 'inline-flex', padding: '0.75rem', borderRadius: 'var(--radius-full)', backgroundColor: 'var(--color-danger-bg)', marginBottom: '1rem' }}>
            <AlertTriangle size={36} color="var(--color-danger)" />
          </div>
          <h2 style={{ fontSize: '1.25rem', fontWeight: 600, color: 'var(--text-primary)', marginBottom: '0.5rem' }}>
            Erro ao carregar dados
          </h2>
          <p style={{ fontSize: '0.875rem', color: 'var(--text-secondary)', marginBottom: '1.5rem' }}>
            {error.message}
          </p>
          <div style={{ display: 'flex', justifyContent: 'center', gap: '0.75rem' }}>
            <button className="btn-secondary" onClick={() => logout()}>
              <LogOut size={16} /> Sair
            </button>
            <button className="btn-primary" onClick={fetchOverview}>
              <RefreshCw size={16} /> Tentar Novamente
            </button>
          </div>
        </div>
      </div>
    );
  }

  if (!overview || !session) return null;

  return (
    <div className="portal-layout">
      <Sidebar
        isOpen={sidebarOpen}
        onClose={() => setSidebarOpen(false)}
        activeTab={activeTab}
        onSelectTab={handleSelectTab}
        overview={overview}
        onOpenInviteTester={() => setIsTesterModalOpen(true)}
      />

      <div className="portal-main">
        <Navbar
          onToggleSidebar={() => setSidebarOpen(!sidebarOpen)}
          theme={theme}
          onToggleTheme={onToggleTheme}
        />

        <main className="portal-content">
          {activeTab === 'registrations' && (
            <RegistrationsView
              overview={overview}
              client={client}
              token={session.token}
              onUpdated={(updated) => setOverview(updated)}
            />
          )}

          {activeTab === 'betas' && (
            <BetasView
              overview={overview}
              client={client}
              token={session.token}
              onUpdated={(updated) => setOverview(updated)}
            />
          )}

          {activeTab === 'suggestions' && (
            <SuggestionsView
              overview={overview}
              client={client}
              token={session.token}
              onUpdated={(updated) => setOverview(updated)}
            />
          )}

          {activeTab === 'calendar' && (
            <CalendarApprovalScreen
              client={client}
              token={session.token}
              onApproved={fetchOverview}
            />
          )}
        </main>
      </div>

      <TestersModal
        isOpen={isTesterModalOpen}
        onClose={() => setIsTesterModalOpen(false)}
        client={client}
        token={session.token}
        onUpdated={(updated) => setOverview(updated)}
      />
    </div>
  );
};

export interface AppProps {
  configured?: boolean;
  client?: StaffClient;
}

export const App: React.FC<AppProps> = ({ configured, client }) => {
  const [theme, setTheme] = useState<'dark' | 'light'>('dark');
  const [isRegisterOpen, setIsRegisterOpen] = useState(false);

  // Apply theme to document element
  useEffect(() => {
    document.documentElement.setAttribute('data-theme', theme);
  }, [theme]);

  const toggleTheme = () => {
    setTheme((prev) => (prev === 'dark' ? 'light' : 'dark'));
  };

  const envUrl = import.meta.env?.VITE_SUPABASE_URL;
  const envKey = import.meta.env?.VITE_SUPABASE_ANON_KEY;

  // Determine if backend connection is configured
  const isConfigured = configured !== undefined
    ? configured
    : Boolean(envUrl && envKey && envUrl.trim() !== '' && envKey.trim() !== '');

  if (!isConfigured) {
    return (
      <div style={{ minHeight: '100vh', display: 'flex', alignItems: 'center', justifyContent: 'center', padding: '1.5rem', backgroundColor: 'var(--bg-primary)' }}>
        <div className="card" style={{ maxWidth: '480px', width: '100%', textAlign: 'center', padding: '2rem' }}>
          <div style={{ display: 'inline-flex', padding: '0.75rem', borderRadius: 'var(--radius-full)', backgroundColor: 'var(--color-warning-bg)', marginBottom: '1rem' }}>
            <AlertTriangle size={36} color="var(--color-warning)" />
          </div>
          <h1 style={{ fontSize: '1.35rem', fontWeight: 700, color: 'var(--text-primary)', marginBottom: '0.5rem' }}>
            Conexão não configurada
          </h1>
          <p style={{ fontSize: '0.875rem', color: 'var(--text-secondary)', lineHeight: 1.5, marginBottom: '1rem' }}>
            O portal de staff requer a URL pública do Supabase e a chave anônima (publishable key) para comunicar com as Edge Functions.
          </p>
          <div style={{ backgroundColor: 'var(--bg-surface-elevated)', padding: '0.75rem', borderRadius: 'var(--radius-md)', textAlign: 'left', fontSize: '0.8rem', color: 'var(--text-muted)' }}>
            <div>Configure em <code>.env</code> ou <code>.env.local</code>:</div>
            <div style={{ marginTop: '0.25rem', fontFamily: 'monospace' }}>
              VITE_SUPABASE_URL=https://&lt;seu-projeto&gt;.supabase.co<br />
              VITE_SUPABASE_ANON_KEY=&lt;sua-chave-anon&gt;
            </div>
          </div>
        </div>
      </div>
    );
  }

  // Active client instance
  let activeClient = client;
  if (!activeClient) {
    try {
      activeClient = createStaffClient(envUrl, envKey);
    } catch {
      // In case createStaffClient throws
    }
  }

  if (!activeClient) {
    return null;
  }

  return (
    <AuthProvider client={activeClient}>
      <AppBody
        client={activeClient}
        theme={theme}
        onToggleTheme={toggleTheme}
        onOpenRegister={() => setIsRegisterOpen(true)}
      />
      <RegisterModal
        isOpen={isRegisterOpen}
        onClose={() => setIsRegisterOpen(false)}
        client={activeClient}
      />
    </AuthProvider>
  );
};

interface AppBodyProps {
  client: StaffClient;
  theme: 'dark' | 'light';
  onToggleTheme: () => void;
  onOpenRegister: () => void;
}

const AppBody: React.FC<AppBodyProps> = ({ client, theme, onToggleTheme, onOpenRegister }) => {
  const { isAuthenticated } = useAuth();

  if (!isAuthenticated) {
    return (
      <LoginView
        onOpenRegister={onOpenRegister}
        theme={theme}
        onToggleTheme={onToggleTheme}
      />
    );
  }

  return (
    <DashboardContent
      client={client}
      theme={theme}
      onToggleTheme={onToggleTheme}
    />
  );
};
