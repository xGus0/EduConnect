import React, { createContext, useContext, useState, useCallback } from 'react';
import type { AuthSession, StaffClient } from '../api/client';

interface AuthContextType {
  session: AuthSession | null;
  roles: string[];
  isAuthenticated: boolean;
  isDeveloper: boolean;
  login: (identifier: string, pass: string) => Promise<AuthSession>;
  logout: () => Promise<void>;
  updateRoles: (newRoles: string[]) => void;
}

const AuthContext = createContext<AuthContextType | undefined>(undefined);

interface AuthProviderProps {
  client: StaffClient;
  children: React.ReactNode;
}

export const AuthProvider: React.FC<AuthProviderProps> = ({ client, children }) => {
  // STRICT IN-MEMORY STATE: Never saved to localStorage, sessionStorage or cookies
  const [session, setSession] = useState<AuthSession | null>(null);
  const [roles, setRoles] = useState<string[]>([]);

  const login = useCallback(
    async (identifier: string, pass: string) => {
      const authData = await client.login(identifier, pass);
      setSession(authData);

      // Attempt to load roles from me() endpoint or authData
      let loadedRoles = authData.roles || [];
      try {
        const meData = await client.me(authData.token);
        if (meData.roles && Array.isArray(meData.roles)) {
          loadedRoles = meData.roles;
        }
      } catch {
        // Fallback to roles already on authData
      }
      setRoles(loadedRoles);
      return authData;
    },
    [client]
  );

  const logout = useCallback(async () => {
    if (session?.token) {
      try {
        await client.logout(session.token);
      } catch {
        // Clear in-memory session regardless of network result
      }
    }
    setSession(null);
    setRoles([]);
  }, [client, session]);

  const updateRoles = useCallback((newRoles: string[]) => {
    setRoles(newRoles);
  }, []);

  const isDeveloper = roles.includes('developer');
  const isAuthenticated = session !== null;

  return (
    <AuthContext.Provider
      value={{
        session,
        roles,
        isAuthenticated,
        isDeveloper,
        login,
        logout,
        updateRoles,
      }}
    >
      {children}
    </AuthContext.Provider>
  );
};

export function useAuth(): AuthContextType {
  const ctx = useContext(AuthContext);
  if (!ctx) {
    throw new Error('useAuth must be used within an AuthProvider');
  }
  return ctx;
}
