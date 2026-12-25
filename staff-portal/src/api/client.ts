export class StaffApiClientError extends Error {
  status: number;
  code?: string;

  constructor(message: string, status = 400, code?: string) {
    super(message);
    this.name = 'StaffApiClientError';
    this.status = status;
    this.code = code;
  }
}

export interface Account {
  id: string;
  username: string;
  name?: string;
  full_name?: string;
  email?: string;
  role?: string;
  is_developer?: boolean;
}

export interface AuthSession {
  token: string;
  expires_at?: string;
  account: Account;
  roles?: string[];
}

export interface Registration {
  id: string;
  full_name: string;
  username: string;
  email: string;
  submitted_at: string;
}

export type BetaStatus = 'draft' | 'testing' | 'released' | 'archived';

export interface Beta {
  id: string;
  version: string;
  changelog: string;
  status: BetaStatus | string;
}

export interface Suggestion {
  id: string;
  title: string;
  description: string;
  status: 'pending' | 'accepted' | 'rejected' | string;
}

export interface Capabilities {
  can_review_registrations: boolean;
  can_invite_testers: boolean;
  can_manage_betas: boolean;
}

export interface StaffOverview {
  roles: string[];
  registrations: Registration[];
  betas: Beta[];
  suggestions: Suggestion[];
  capabilities: Capabilities;
}

export interface BetaChecklist {
  launch: boolean;
  login: boolean;
  calendar: boolean;
}

export interface PublicRegisterInput {
  full_name: string;
  username: string;
  institutional_id: string;
  email: string;
  password: string;
}

export interface CalendarDiffEvent {
  disciplina: string;
  data: string;
  tipo: string;
  titulo: string;
  situacao?: string;
}

export interface CalendarCandidateData {
  candidate_hash: string;
  ready_count: number;
  pending_count: number;
  payload: CalendarDiffEvent[];
  canonical_event_hash?: string;
  status?: string;
}

export interface Approver {
  name: string;
  role: string;
  approved_at?: string;
  at?: string;
}

export interface CalendarApprovalTally {
  count: number;
  approvers: Approver[];
  authorized: boolean;
}

export interface CalendarReviewResponse {
  authorized: boolean;
  role?: string;
  candidate: CalendarCandidateData;
  approvers: Approver[];
  tally?: CalendarApprovalTally;
  error?: string;
}

export interface CalendarApproveResponse {
  ok: boolean;
  approver?: Approver;
  tally?: CalendarApprovalTally;
  error?: string;
}

export interface StaffClient {
  login(identifier: string, pass: string): Promise<AuthSession>;
  me(token: string): Promise<{ account: Account; roles?: string[] }>;
  logout(token: string): Promise<{ revoked: boolean }>;
  getOverview(token: string): Promise<StaffOverview>;
  reviewRegistration(token: string, registration_id: string, approve: boolean): Promise<StaffOverview>;
  createBeta(token: string, version: string, changelog: string): Promise<StaffOverview>;
  setBetaStatus(token: string, beta_id: string, status: string): Promise<StaffOverview>;
  verifyBeta(token: string, beta_id: string, checklist: BetaChecklist): Promise<StaffOverview>;
  suggest(token: string, title: string, description: string): Promise<StaffOverview>;
  inviteTester(token: string, account_id: string): Promise<StaffOverview>;
  publicRegister(input: PublicRegisterInput): Promise<{ ok: boolean; pending: boolean }>;
  getCalendarCandidates(token: string): Promise<CalendarReviewResponse>;
  approveCalendarCandidate(token: string, candidate_hash: string, evidence?: string): Promise<CalendarApproveResponse>;
}

export function createStaffClient(
  baseUrl?: string,
  anonKey?: string,
  fetchFn: typeof fetch = fetch
): StaffClient {
  if (!baseUrl || !anonKey || baseUrl.trim() === '' || anonKey.trim() === '') {
    throw new StaffApiClientError('Conexão não configurada. Defina VITE_SUPABASE_URL e VITE_SUPABASE_ANON_KEY.', 500);
  }

  const cleanBase = baseUrl.replace(/\/+$/, '');
  const authUrl = `${cleanBase}/functions/v1/educonnect-auth`;
  const staffUrl = `${cleanBase}/functions/v1/educonnect-staff`;

  async function postJson<T>(url: string, body: Record<string, unknown>, token?: string): Promise<T> {
    const headers: Record<string, string> = {
      'apikey': anonKey!,
      'Content-Type': 'application/json',
    };
    if (token) {
      headers['Authorization'] = `Bearer ${token}`;
    }

    let response: Response;
    try {
      response = await fetchFn(url, {
        method: 'POST',
        headers,
        body: JSON.stringify(body),
      });
    } catch {
      throw new StaffApiClientError(
        'Falha na conexão com o servidor. Verifique sua rede e tente novamente.',
        0
      );
    }

    if (response.status === 403) {
      throw new StaffApiClientError(
        'Acesso restrito à equipe EduConnect. Sua conta não possui permissões de staff.',
        403
      );
    }

    let data: unknown;
    try {
      data = await response.json();
    } catch {
      throw new StaffApiClientError(
        'Resposta inválida do servidor.',
        response.status
      );
    }

    if (!data || typeof data !== 'object') {
      throw new StaffApiClientError('Resposta inválida do servidor.', response.status);
    }

    if (!response.ok) {
      if (response.status >= 500) {
        throw new StaffApiClientError('Erro interno do servidor. Tente novamente mais tarde.', response.status);
      }
      const errRecord = data as Record<string, unknown>;
      const msg = typeof errRecord.error === 'string'
        ? errRecord.error
        : typeof errRecord.message === 'string'
          ? errRecord.message
          : `Erro na requisição (${response.status})`;
      throw new StaffApiClientError(msg, response.status);
    }

    if (['review_registration', 'create_beta', 'set_beta_status', 'verify_beta', 'suggest', 'invite_tester', 'approve_candidate'].includes(String(body.action)) && (data as Record<string, unknown>).ok !== true) {
      throw new StaffApiClientError('Confirmação da operação inválida do servidor.', 502);
    }
    return data as T;
  }

  const client: StaffClient = {
    async login(identifier: string, pass: string): Promise<AuthSession> {
      const data = await postJson<Record<string, unknown>>(authUrl, {
        action: 'login',
        identifier,
        password: pass,
      });

      const acc = data.account as Record<string, unknown> | undefined;
      if (
        typeof data.token !== 'string' ||
        !data.token.trim() ||
        !acc ||
        typeof acc !== 'object' ||
        typeof acc.id !== 'string' ||
        typeof acc.username !== 'string'
      ) {
        throw new StaffApiClientError('Resposta de autenticação inválida do servidor.', 502);
      }

      return data as unknown as AuthSession;
    },

    async me(token: string): Promise<{ account: Account; roles?: string[] }> {
      const data = await postJson<Record<string, unknown>>(authUrl, {
        action: 'me',
      }, token);

      const acc = data.account as Record<string, unknown> | undefined;
      if (
        !acc ||
        typeof acc !== 'object' ||
        typeof acc.id !== 'string' ||
        typeof acc.username !== 'string'
      ) {
        throw new StaffApiClientError('Resposta de perfil inválida do servidor.', 502);
      }

      return data as unknown as { account: Account; roles?: string[] };
    },

    async logout(token: string): Promise<{ revoked: boolean }> {
      const data = await postJson<Record<string, unknown>>(authUrl, {
        action: 'logout',
      }, token);

      if (typeof data.revoked !== 'boolean') {
        throw new StaffApiClientError('Resposta de logout inválida do servidor.', 502);
      }

      return { revoked: data.revoked };
    },

    async getOverview(token: string): Promise<StaffOverview> {
      const data = await postJson<Record<string, unknown>>(staffUrl, {
        action: 'overview',
      }, token);

      const caps = data.capabilities as Record<string, unknown> | undefined;
      if (
        !Array.isArray(data.registrations) ||
        !Array.isArray(data.betas) ||
        !Array.isArray(data.suggestions) ||
        !caps ||
        typeof caps !== 'object' ||
        typeof caps.can_review_registrations !== 'boolean' ||
        typeof caps.can_invite_testers !== 'boolean' ||
        typeof caps.can_manage_betas !== 'boolean'
      ) {
        throw new StaffApiClientError('Dados do painel inválidos ou corrompidos.', 502);
      }

      if (!Array.isArray(data.roles)) {
        data.roles = [];
      }

      return data as unknown as StaffOverview;
    },

    async reviewRegistration(token: string, registration_id: string, approve: boolean): Promise<StaffOverview> {
      await postJson<{ ok?: boolean }>(staffUrl, {
        action: 'review_registration',
        registration_id,
        approve,
      }, token);
      return client.getOverview(token);
    },

    async createBeta(token: string, version: string, changelog: string): Promise<StaffOverview> {
      await postJson<{ ok?: boolean }>(staffUrl, {
        action: 'create_beta',
        version,
        changelog,
      }, token);
      return client.getOverview(token);
    },

    async setBetaStatus(token: string, beta_id: string, status: string): Promise<StaffOverview> {
      await postJson<{ ok?: boolean }>(staffUrl, {
        action: 'set_beta_status',
        beta_id,
        status,
      }, token);
      return client.getOverview(token);
    },

    async verifyBeta(token: string, beta_id: string, checklist: BetaChecklist): Promise<StaffOverview> {
      await postJson<{ ok?: boolean }>(staffUrl, {
        action: 'verify_beta',
        beta_id,
        checklist,
      }, token);
      return client.getOverview(token);
    },

    async suggest(token: string, title: string, description: string): Promise<StaffOverview> {
      await postJson<{ ok?: boolean }>(staffUrl, {
        action: 'suggest',
        title,
        description,
      }, token);
      return client.getOverview(token);
    },

    async inviteTester(token: string, account_id: string): Promise<StaffOverview> {
      await postJson<{ ok?: boolean }>(staffUrl, {
        action: 'invite_tester',
        account_id,
      }, token);
      return client.getOverview(token);
    },

    async publicRegister(input: PublicRegisterInput): Promise<{ ok: boolean; pending: boolean }> {
      const password = input.password || '';
      if (password.length < 12 || new TextEncoder().encode(password).length > 72) {
        throw new StaffApiClientError('A senha deve ter no mínimo 12 caracteres e no máximo 72 bytes UTF-8.', 400);
      }

      const data = await postJson<Record<string, unknown>>(staffUrl, {
        action: 'register',
        ...input,
      });

      if (data.ok !== true || data.pending !== true) {
        throw new StaffApiClientError('Resposta de cadastro inválida do servidor.', 502);
      }

      return {
        ok: Boolean(data.ok ?? true),
        pending: true,
      };
    },

    async getCalendarCandidates(token: string): Promise<CalendarReviewResponse> {
      return postJson<CalendarReviewResponse>(staffUrl, {
        action: 'calendar_candidates',
      }, token);
    },

    async approveCalendarCandidate(token: string, candidate_hash: string, evidence?: string): Promise<CalendarApproveResponse> {
      return postJson<CalendarApproveResponse>(staffUrl, {
        action: 'approve_candidate',
        candidate_hash,
        evidence,
      }, token);
    },
  };

  return client;
}
