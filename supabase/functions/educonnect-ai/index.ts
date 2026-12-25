// EduConnect AI Gateway Edge Function
// verify_jwt = false is REQUIRED: Authorization bearer is an opaque DB session.
import { parseRoomCapabilities, hasRoomCapability } from '../_shared/capabilities.ts';
import type { RoomCapabilities } from '../_shared/capabilities.ts';

export type Rpc = (name: string, args: Record<string, unknown>) => Promise<unknown>;
export type PoeTool = {
  type: 'function';
  function: {
    name: string;
    description?: string;
    parameters: Record<string, unknown>;
  };
};
export type NativeToolCall = { id: string; name: string; arguments: string };

export type ContentReference = {
  type: 'event' | 'notice' | 'material';
  id: string;
  room_id: string;
  title: string;
  subject_id?: string;
  description?: string;
  date?: string;
};

export type Dependencies = {
  rpc: Rpc;
  poeProvider?: { complete: (req: any) => Promise<any> };
  provider?: { complete: (req: any) => Promise<any> };
  adminProvider?: { complete: (req: any) => Promise<any> };
  braveSearch?: { search: (req: any) => Promise<any> };
  keyPool?: unknown;
  isAiEnabled?: boolean | (() => boolean | Promise<boolean>);
  textOnly?: boolean;
  apiKey?: string;
};

const headers = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
  'Access-Control-Allow-Headers': 'authorization, apikey, content-type, x-client-info',
  'Access-Control-Max-Age': '86400',
  'Cache-Control': 'no-store',
  'Content-Type': 'application/json; charset=utf-8',
  'X-Content-Type-Options': 'nosniff',
};

const json = (status: number, value: unknown) =>
  new Response(JSON.stringify(value), { status, headers });

const object = (value: unknown): value is Record<string, unknown> =>
  !!value && typeof value === 'object' && !Array.isArray(value);

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;
const ACCOUNT_ID = /^267341[0-9]{8}$/;

function parseDate(value: unknown): string | null {
  if (typeof value !== 'string' || !/^\d{4}-\d{2}-\d{2}$/.test(value) || value.startsWith('0000')) return null;
  const time = Date.parse(`${value}T00:00:00Z`);
  if (!Number.isFinite(time) || new Date(time).toISOString().slice(0, 10) !== value) return null;
  return value;
}

const DAY_MS = 86400000;
function civilDate(time: number): string | null {
  const value = new Date(time).toISOString();
  if (!/^\d{4}-/.test(value) || value.startsWith('0000')) return null;
  return value.slice(0, 10);
}

function resolveCalendarWindow(args: Record<string, unknown>): { start: string; end: string } | null {
  let start: string | null = null;
  let end: string | null = null;
  const view = args.view === undefined ? (args.anchor_date ? 'day' : 'range') : args.view;

  if (view === 'range') {
    if ('anchor_date' in args) return null;
    start = parseDate(args.start_date);
    end = parseDate(args.end_date);
  } else if (view === 'day' || view === 'week' || view === 'month') {
    if ('start_date' in args || 'end_date' in args) return null;
    const anchor = parseDate(args.anchor_date);
    if (!anchor) return null;
    const time = Date.parse(`${anchor}T00:00:00Z`);
    if (view === 'day') {
      start = anchor;
      end = civilDate(time + DAY_MS);
    } else if (view === 'week') {
      const monday = time - ((new Date(time).getUTCDay() + 6) % 7) * DAY_MS;
      start = civilDate(monday);
      end = civilDate(monday + 7 * DAY_MS);
    } else {
      const first = new Date(`${anchor.slice(0, 7)}-01T00:00:00Z`);
      start = civilDate(first.getTime());
      first.setUTCMonth(first.getUTCMonth() + 1);
      end = civilDate(first.getTime());
    }
  } else {
    return null;
  }

  if (!start || !end) return null;
  const width = (Date.parse(`${end}T00:00:00Z`) - Date.parse(`${start}T00:00:00Z`)) / DAY_MS;
  if (width <= 0 || width > 93) return null;
  return { start, end };
}

function checkToolArgs(
  args: Record<string, unknown>,
  allowedKeys: string[],
  roomId: string,
): boolean {
  for (const key of Object.keys(args)) {
    if (key.startsWith('p_') || key === 'session_token' || key === 'token') {
      return false;
    }
    if (!allowedKeys.includes(key)) {
      return false;
    }
  }
  if (args.room_id !== undefined && args.room_id !== roomId) {
    return false;
  }
  return true;
}

function addReference(
  references: ContentReference[],
  seen: Set<string>,
  ref: {
    type: 'event' | 'notice' | 'material';
    id: unknown;
    room_id?: unknown;
    title: unknown;
    subject_id?: unknown;
    description?: unknown;
    date?: unknown;
  },
  currentRoomId: string,
) {
  if (references.length >= 20) return;
  if (typeof ref.id !== 'string' || !ref.id) return;
  if (typeof ref.room_id === 'string' && ref.room_id !== currentRoomId) return;
  if (typeof ref.title !== 'string' || !ref.title.trim()) return;

  const key = `${ref.type}:${ref.id}`;
  if (seen.has(key)) return;
  seen.add(key);

  const subjectId = typeof ref.subject_id === 'string' && UUID.test(ref.subject_id) ? ref.subject_id : undefined;
  const description = typeof ref.description === 'string' && ref.description.trim() ? ref.description.trim() : undefined;
  let dateStr: string | undefined;
  if (typeof ref.date === 'string' && ref.date.length >= 10) {
    dateStr = ref.date.slice(0, 10);
  }

  references.push({
    type: ref.type,
    id: ref.id,
    room_id: currentRoomId,
    title: ref.title.trim(),
    ...(subjectId ? { subject_id: subjectId } : {}),
    ...(description ? { description } : {}),
    ...(dateStr ? { date: dateStr } : {}),
  });
}

function canUserPublish(caps: RoomCapabilities, capability: 'can_publish_events' | 'can_publish_notices'): boolean {
  if (hasRoomCapability(caps, capability)) return true;
  if (caps.room_role === 'teacher' && Array.isArray(caps.allowed_subject_ids)) {
    return caps.allowed_subject_ids.some((id) => hasRoomCapability(caps, capability, id));
  }
  return false;
}

function getAuthorizedTools(caps: RoomCapabilities): PoeTool[] {
  const tools: PoeTool[] = [
    {
      type: 'function',
      function: {
        name: 'calendar_query',
        description: 'Consultar eventos da agenda da turma por dia, semana, mês ou período.',
        parameters: {
          type: 'object',
          properties: {
            room_id: { type: 'string' },
            view: { type: 'string', enum: ['day', 'week', 'month', 'range'] },
            anchor_date: { type: 'string' },
            start_date: { type: 'string' },
            end_date: { type: 'string' },
          },
        },
      },
    },
    {
      type: 'function',
      function: {
        name: 'calendar_event_get',
        description: 'Obter detalhes de um evento específico pelo ID.',
        parameters: {
          type: 'object',
          properties: {
            room_id: { type: 'string' },
            event_id: { type: 'string' },
          },
          required: ['room_id', 'event_id'],
        },
      },
    },
    {
      type: 'function',
      function: {
        name: 'notices_list',
        description: 'Consultar avisos publicados da turma.',
        parameters: {
          type: 'object',
          properties: {
            room_id: { type: 'string' },
            subject_id: { type: 'string' },
            limit: { type: 'number' },
          },
        },
      },
    },
    {
      type: 'function',
      function: {
        name: 'materials_list',
        description: 'Consultar materiais de estudo da turma.',
        parameters: {
          type: 'object',
          properties: {
            room_id: { type: 'string' },
            subject_id: { type: 'string' },
            query: { type: 'string' },
            limit: { type: 'number' },
          },
        },
      },
    },
    {
      type: 'function',
      function: {
        name: 'brave_search',
        description: 'Pesquisar informações públicas na web usando Brave Search.',
        parameters: {
          type: 'object',
          properties: {
            query: { type: 'string' },
          },
          required: ['query'],
        },
      },
    },
    {
      type: 'function',
      function: {
        name: 'app_navigate',
        description: 'Direcionar o usuário para uma tela específica do aplicativo.',
        parameters: {
          type: 'object',
          properties: {
            destination: { type: 'string', enum: ['calendar', 'notices', 'materials', 'subjects', 'profile'] },
            room_id: { type: 'string' },
            date: { type: 'string' },
            view: { type: 'string' },
          },
          required: ['destination'],
        },
      },
    },
  ];

  if (canUserPublish(caps, 'can_publish_events')) {
    tools.push({
      type: 'function',
      function: {
        name: 'calendar_draft_create',
        description: 'Propor a criação de um evento no calendário da turma. Exige confirmação humana separada.',
        parameters: {
          type: 'object',
          properties: {
            room_id: { type: 'string' },
            title: { type: 'string' },
            description: { type: 'string' },
            kind: { type: 'string' },
            all_day: { type: 'boolean' },
            start_date: { type: 'string' },
            subject_id: { type: 'string' },
          },
          required: caps.room_role === 'teacher' ? ['room_id', 'title', 'subject_id'] : ['room_id', 'title'],
        },
      },
    });
  }

  if (canUserPublish(caps, 'can_publish_notices')) {
    tools.push({
      type: 'function',
      function: {
        name: 'notices_draft_publish',
        description: 'Propor a publicação de um aviso na turma. Exige confirmação humana separada.',
        parameters: {
          type: 'object',
          properties: {
            room_id: { type: 'string' },
            title: { type: 'string' },
            body: { type: 'string' },
            subject_id: { type: 'string' },
          },
          required: caps.room_role === 'teacher' ? ['room_id', 'title', 'body', 'subject_id'] : ['room_id', 'title', 'body'],
        },
      },
    });
  }

  return tools;
}

export function createAdminProvider(config: {
  apiKey?: string;
  baseUrl?: string;
  model?: string;
  fetchImpl?: typeof fetch;
  timeoutMs?: number;
}) {
  const baseUrl = (config.baseUrl ?? 'https://admin.gusdev.online/v1').replace(/\/$/, '');
  const model = config.model ?? 'ollama/gpt-oss:120b';
  const apiKey = config.apiKey;
  const fetcher = config.fetchImpl ?? globalThis.fetch;
  const timeoutMs = config.timeoutMs ?? 15000;

  return {
    async complete(req: { requestId?: string; messages: Array<{ role: string; content: string | null }>; tools?: PoeTool[] }) {
      if (!apiKey) throw new Error('provider_unauthorized');
      const response = await fetcher(`${baseUrl}/chat/completions`, {
        method: 'POST',
        headers: {
          Authorization: `Bearer ${apiKey}`,
          'Content-Type': 'application/json',
        },
        body: JSON.stringify({
          model,
          messages: req.messages,
          temperature: 0.2,
          max_tokens: 1024,
          ...(req.tools && Array.isArray(req.tools) && req.tools.length > 0 ? { tools: req.tools } : {}),
        }),
        signal: AbortSignal.timeout(timeoutMs),
      });

      if (!response.ok) {
        if (response.status === 401 || response.status === 403) throw new Error('provider_unauthorized');
        if (response.status === 429) throw new Error('provider_rate_limited');
        throw new Error('provider_unavailable');
      }

      const data = await response.json();
      if (!object(data) || !Array.isArray(data.choices) || data.choices.length === 0) {
        throw new Error('provider_invalid_response');
      }
      const choice = data.choices[0];
      if (!object(choice) || !object(choice.message)) {
        throw new Error('provider_invalid_response');
      }
      const message = choice.message;
      const content = message.content;
      if (typeof content !== 'string' && content !== null && content !== undefined) {
        throw new Error('provider_invalid_response');
      }

      const rawCalls = message.tool_calls;
      const toolCalls: NativeToolCall[] = [];
      if (rawCalls !== undefined && rawCalls !== null) {
        if (!Array.isArray(rawCalls)) {
          throw new Error('provider_invalid_response');
        }
        for (let i = 0; i < rawCalls.length; i++) {
          const call = rawCalls[i];
          if (!object(call) || !object(call.function)) {
            throw new Error('provider_invalid_response');
          }
          const fnName = call.function.name;
          if (typeof fnName !== 'string' || !fnName) {
            throw new Error('provider_invalid_response');
          }
          let fnArgs = call.function.arguments;
          if (typeof fnArgs === 'object' && fnArgs !== null) {
            fnArgs = JSON.stringify(fnArgs);
          } else if (typeof fnArgs !== 'string') {
            throw new Error('provider_invalid_response');
          }
          try {
            JSON.parse(fnArgs);
          } catch {
            throw new Error('provider_invalid_response');
          }
          const callId = typeof call.id === 'string' && call.id.length > 0 ? call.id : `call_${i + 1}`;
          toolCalls.push({ id: callId, name: fnName, arguments: fnArgs });
        }
      }

      if (typeof content !== 'string' && toolCalls.length === 0) {
        throw new Error('provider_invalid_response');
      }

      return { text: typeof content === 'string' ? content : '', toolCalls };
    },
  };
}

export function createHandler(deps: Dependencies) {
  const { rpc, isAiEnabled } = deps;
  const provider = deps.adminProvider ?? deps.poeProvider ?? deps.provider ?? (deps.apiKey ? createAdminProvider({ apiKey: deps.apiKey }) : undefined);
  const braveSearch = deps.braveSearch;

  return async (request: Request): Promise<Response> => {
    if (request.method === 'OPTIONS') return new Response(null, { status: 204, headers });
    if (request.method !== 'POST') return json(405, { error_code: 'method_not_allowed' });

    const authHeader = request.headers.get('authorization') ?? '';
    const tokenMatch = /^Bearer ([A-Za-z0-9._~-]{16,512})$/.exec(authHeader);
    if (!tokenMatch) return json(401, { error_code: 'invalid_session' });
    const token = tokenMatch[1];

    let body: Record<string, unknown>;
    try {
      const rawText = await request.text();
      if (rawText.length > 65536) return json(400, { error_code: 'invalid_arguments' });
      const parsed = JSON.parse(rawText);
      if (!object(parsed)) return json(400, { error_code: 'invalid_arguments' });
      body = parsed;
    } catch {
      return json(400, { error_code: 'invalid_arguments' });
    }

    const account = await rpc('verify_session', { p_session_token: token });
    if (!object(account) || typeof account.id !== 'string' || !ACCOUNT_ID.test(account.id)) {
      return json(401, { error_code: 'invalid_session' });
    }

    const action = typeof body.action === 'string' ? body.action : 'chat';
    const isTextAction = ['summarize_updates', 'summarize', 'clean_text', 'clean', 'correct_notice', 'correct_calendar', 'correct'].includes(action);
    if (deps.textOnly && !isTextAction) return json(400, { error_code: 'invalid_arguments' });
    const roomId = typeof body.room_id === 'string' && UUID.test(body.room_id) ? body.room_id : null;

    if (isTextAction) {
      if (body.subject_id !== undefined && body.subject_id !== null && (typeof body.subject_id !== 'string' || !UUID.test(body.subject_id))) {
        return json(400, { error_code: 'invalid_arguments' });
      }
      const subjectId = typeof body.subject_id === 'string' && UUID.test(body.subject_id) ? body.subject_id : null;

      const purpose = typeof body.purpose === 'string' ? body.purpose : (action === 'correct_notice' ? 'notice' : (action === 'correct_calendar' ? 'calendar' : ''));
      if (purpose === 'notice') {
        if (!roomId) return json(400, { error_code: 'invalid_arguments' });
        const capsRaw = await rpc('room_capabilities', { p_session_token: token, p_room_id: roomId });
        const caps = parseRoomCapabilities(capsRaw);
        if (!caps || !hasRoomCapability(caps, 'can_publish_notices', subjectId)) {
          return json(403, { error_code: 'denied' });
        }
      } else if (purpose === 'calendar') {
        if (!roomId) return json(400, { error_code: 'invalid_arguments' });
        const capsRaw = await rpc('room_capabilities', { p_session_token: token, p_room_id: roomId });
        const caps = parseRoomCapabilities(capsRaw);
        if (!caps || !hasRoomCapability(caps, 'can_publish_events', subjectId)) {
          return json(403, { error_code: 'denied' });
        }
      }

      const gate = roomId ? ((await rpc('ai_gate', { p_session_token: token, p_room_id: roomId })) as Record<string, unknown> | null) : { enabled: true };
      const globalCheck = typeof isAiEnabled === 'function' ? await isAiEnabled() : (isAiEnabled ?? true);
      const enabled = Boolean(gate && object(gate) && gate.enabled !== false && globalCheck);

      if (!enabled) {
        const reason = (gate && typeof gate.reason === 'string') ? gate.reason : 'ai_disabled';
        return json(503, { error_code: reason });
      }

      if (!provider || typeof provider.complete !== 'function') {
        return json(503, { error_code: 'provider_unavailable' });
      }

      const inputContent = typeof body.text === 'string' && body.text.trim().length > 0
        ? body.text.trim()
        : (Array.isArray(body.changelog) ? body.changelog.join('\n') : null);
      if (!inputContent) return json(400, { error_code: 'invalid_arguments' });

      let systemPrompt: string;
      if (action === 'summarize_updates' || action === 'summarize') {
        systemPrompt = 'Você é o Assistente do EduConnect. Resuma as atualizações e notas de versão fornecidas em 1 a 2 linhas concisas e diretas em Português do Brasil (pt-BR). Não invente dados ou prazos ausentes. Apenas resuma o texto informado.';
      } else if (purpose === 'notice') {
        systemPrompt = 'Você é o Assistente do EduConnect. Corrija o texto do aviso escolar fornecido, ajustando ortografia, concordância, pontuação e clareza em Português do Brasil (pt-BR). Mantenha estritamente as informações originais. Nunca invente datas ou fatos adicionais. Nunca execute ações nem publique automaticamente.';
      } else if (purpose === 'calendar') {
        systemPrompt = 'Você é o Assistente do EduConnect. Corrija o texto do evento de calendário fornecido, garantindo clareza, pontuação e gramática correta em Português do Brasil (pt-BR). Preserve rigorosamente todas as informações originais sem inventar datas ausentes. Não execute ações nem grave eventos.';
      } else {
        systemPrompt = 'Você é o Assistente do EduConnect. Limpe e formate o texto fornecido, removendo caracteres indesejados e corrigindo a gramática e pontuação em Português do Brasil (pt-BR). Não invente nem adicione informações que não estejam no texto original.';
      }

      try {
        const requestId = typeof body.request_id === 'string' && UUID.test(body.request_id) ? body.request_id : crypto.randomUUID();
        const completion = await provider.complete({
          requestId,
          messages: [
            { role: 'system', content: systemPrompt },
            { role: 'user', content: inputContent },
          ],
        });
        return json(200, { text: completion.text });
      } catch {
        return json(502, { error_code: 'provider_unavailable' });
      }
    }

    if (!roomId) return json(400, { error_code: 'invalid_arguments' });

    const capsRaw = await rpc('room_capabilities', { p_session_token: token, p_room_id: roomId });
    const caps = parseRoomCapabilities(capsRaw);
    if (!caps || !hasRoomCapability(caps, 'can_read')) {
      return json(403, { error_code: 'denied' });
    }

    const gate = (await rpc('ai_gate', { p_session_token: token, p_room_id: roomId })) as Record<string, unknown> | null;
    const globalCheck = typeof isAiEnabled === 'function' ? await isAiEnabled() : (isAiEnabled ?? true);
    const enabled = Boolean(gate && object(gate) && gate.enabled === true && globalCheck);

    if (!enabled) {
      const reason = (gate && typeof gate.reason === 'string') ? gate.reason : 'ai_disabled';
      return json(503, { error_code: reason });
    }

    if (!provider || typeof provider.complete !== 'function') {
      return json(503, { error_code: 'provider_unavailable' });
    }

    if (action === 'confirm_proposal') {
      const proposalId = typeof body.proposal_id === 'string' && UUID.test(body.proposal_id) ? body.proposal_id : null;
      const confirmationToken = typeof body.confirmation_token === 'string' && body.confirmation_token.length >= 16 ? body.confirmation_token : null;
      if (!proposalId || !confirmationToken) return json(400, { error_code: 'invalid_arguments' });

      // Role and capability recheck: student can NEVER confirm publication proposals
      if (!canUserPublish(caps, 'can_publish_events') && !canUserPublish(caps, 'can_publish_notices')) {
        return json(403, { error_code: 'denied' });
      }

      try {
        const confirmResult = await rpc('ai_confirm_proposal', {
          p_session_token: token,
          p_room_id: roomId,
          p_proposal_id: proposalId,
          p_confirmation_token: confirmationToken,
        });
        if (!confirmResult || (object(confirmResult) && (confirmResult as any).error_code)) {
          const errCode = (confirmResult as any)?.error_code || 'invalid_proposal';
          return json(400, { error_code: errCode });
        }
        // ponytail: proposal marks confirmed state in DB; publication requires direct academic RPC actions.
        return json(200, {
          status: 'confirmed',
          proposal_id: proposalId,
          executed: false,
          execution_status: 'unexecuted',
          result: confirmResult,
        });
      } catch {
        return json(502, { error_code: 'unavailable' });
      }
    }

    if (action !== 'chat') {
      return json(400, { error_code: 'invalid_arguments' });
    }

    const promptText = typeof body.text === 'string' && body.text.trim().length > 0 ? body.text.trim() : null;
    const requestId = typeof body.request_id === 'string' && UUID.test(body.request_id) ? body.request_id : null;
    if (!promptText || !requestId) return json(400, { error_code: 'invalid_arguments' });

    const toolsEnabled = gate?.tools_enabled !== false;
    const authorizedTools = toolsEnabled ? getAuthorizedTools(caps) : [];
    const authorizedToolNames = new Set(authorizedTools.map((t) => t.function.name));

    const messages = [
      {
        role: 'system',
        content: 'Você é o assistente educacional EduConnect. Responda em Português do Brasil (pt-BR). Separe dados da turma de orientações gerais. Propostas de escrita exigem confirmação explícita fora do modelo.',
      },
      {
        role: 'user',
        content: promptText,
      },
    ];

    try {
      const completion = await provider.complete({
        requestId,
        messages,
        tools: authorizedTools.length ? authorizedTools : undefined,
      });

      const jobs: Record<string, any> = {};
      const proposals: any[] = [];
      const references: ContentReference[] = [];
      const seenRefs = new Set<string>();
      let uiEffect: any = null;

      if (!completion.toolCalls || completion.toolCalls.length === 0) {
        return json(200, {
          text: completion.text,
          jobs,
          proposals,
          references: [],
        });
      }

      // Process tool calls mapped internally as job_1, job_2...
      const toolResults: Array<{ role: 'tool'; tool_call_id: string; content: string }> = [];
      let jobIndex = 1;

      for (const call of completion.toolCalls) {
        const jobId = `job_${jobIndex++}`;

        // Reject any tool calls if tools are disabled or tool is not in authorized catalog
        if (!toolsEnabled || !authorizedToolNames.has(call.name)) {
          jobs[jobId] = { tool: call.name, status: 'denied' };
          toolResults.push({ role: 'tool', tool_call_id: call.id, content: JSON.stringify({ error: 'denied' }) });
          continue;
        }

        let parsedArgs: Record<string, unknown> = {};
        try {
          const parsed = JSON.parse(call.arguments);
          if (!object(parsed)) throw new Error('invalid_arguments');
          parsedArgs = parsed;
        } catch {
          jobs[jobId] = { tool: call.name, status: 'invalid_arguments' };
          toolResults.push({ role: 'tool', tool_call_id: call.id, content: JSON.stringify({ error: 'invalid_arguments' }) });
          continue;
        }

        // Check write tools
        if (call.name === 'calendar_draft_create' || call.name === 'notices_draft_publish') {
          const allowedKeys = call.name === 'calendar_draft_create'
            ? ['room_id', 'title', 'description', 'kind', 'all_day', 'start_date', 'end_date_exclusive', 'starts_at', 'ends_at', 'subject_id']
            : ['room_id', 'title', 'body', 'subject_id'];

          if (!checkToolArgs(parsedArgs, allowedKeys, roomId)) {
            jobs[jobId] = { tool: call.name, status: 'invalid_arguments' };
            toolResults.push({ role: 'tool', tool_call_id: call.id, content: JSON.stringify({ error: 'invalid_arguments' }) });
            continue;
          }

          if (parsedArgs.subject_id !== undefined && parsedArgs.subject_id !== null && (typeof parsedArgs.subject_id !== 'string' || !UUID.test(parsedArgs.subject_id))) {
            jobs[jobId] = { tool: call.name, status: 'invalid_arguments' };
            toolResults.push({ role: 'tool', tool_call_id: call.id, content: JSON.stringify({ error: 'invalid_arguments' }) });
            continue;
          }

          const draftSubjectId = typeof parsedArgs.subject_id === 'string' && UUID.test(parsedArgs.subject_id)
            ? parsedArgs.subject_id
            : null;

          const requiredCap = call.name === 'calendar_draft_create' ? 'can_publish_events' : 'can_publish_notices';
          if (!hasRoomCapability(caps, requiredCap, draftSubjectId)) {
            jobs[jobId] = { tool: call.name, status: 'denied', arguments: parsedArgs };
            toolResults.push({ role: 'tool', tool_call_id: call.id, content: JSON.stringify({ error: 'denied' }) });
            continue;
          }

          const proposalId = crypto.randomUUID();
          const tokenBytes = new Uint8Array(24);
          crypto.getRandomValues(tokenBytes);
          const confirmationToken = Array.from(tokenBytes, (b) => b.toString(16).padStart(2, '0')).join('');

          let ack: unknown = null;
          try {
            ack = await rpc('ai_create_proposal', {
              p_session_token: token,
              p_room_id: roomId,
              p_request_id: requestId,
              p_proposal_id: proposalId,
              p_tool: call.name,
              p_arguments: parsedArgs,
              p_confirmation_token: confirmationToken,
            });
          } catch {
            ack = null;
          }

          if (!object(ack) || (ack as any).ok !== true) {
            jobs[jobId] = { tool: call.name, status: 'failed', error: 'proposal_persistence_failed' };
            toolResults.push({ role: 'tool', tool_call_id: call.id, content: JSON.stringify({ error: 'proposal_persistence_failed' }) });
            continue;
          }

          const expiresAt = typeof (ack as any).expires_at === 'string'
            ? (ack as any).expires_at
            : new Date(Date.now() + 15 * 60 * 1000).toISOString();

          const proposalObj = {
            id: proposalId,
            room_id: roomId,
            tool: call.name,
            arguments: parsedArgs,
            confirmation_token: confirmationToken,
            status: 'pending',
            expires_at: expiresAt,
          };
          proposals.push(proposalObj);

          jobs[jobId] = {
            tool: call.name,
            arguments: parsedArgs,
            status: 'pending_confirmation',
            proposal_id: proposalId,
          };

          toolResults.push({
            role: 'tool',
            tool_call_id: call.id,
            content: JSON.stringify({
              status: 'pending_confirmation',
              proposal_id: proposalId,
              message: 'Proposta gerada. Requer confirmação humana para execução.',
            }),
          });
          continue;
        }

        // Navigation tool (typed client effect, reject cross-room)
        if (call.name === 'app_navigate') {
          if (!checkToolArgs(parsedArgs, ['destination', 'room_id', 'date', 'view'], roomId)) {
            jobs[jobId] = { tool: call.name, status: 'invalid_arguments' };
            toolResults.push({ role: 'tool', tool_call_id: call.id, content: JSON.stringify({ error: 'invalid_arguments' }) });
            continue;
          }

          const destination = typeof parsedArgs.destination === 'string' ? parsedArgs.destination : '';
          const allowedDestinations = ['calendar', 'notices', 'materials', 'subjects', 'profile'];
          if (!allowedDestinations.includes(destination)) {
            jobs[jobId] = { tool: call.name, status: 'invalid_arguments' };
            toolResults.push({ role: 'tool', tool_call_id: call.id, content: JSON.stringify({ error: 'invalid_arguments' }) });
            continue;
          }

          uiEffect = {
            type: 'navigate',
            destination,
            room_id: roomId,
            ...(typeof parsedArgs.date === 'string' ? { date: parsedArgs.date } : {}),
            ...(typeof parsedArgs.view === 'string' ? { view: parsedArgs.view } : {}),
          };
          jobs[jobId] = { tool: call.name, arguments: parsedArgs, status: 'success', ui_effect: uiEffect };
          toolResults.push({ role: 'tool', tool_call_id: call.id, content: JSON.stringify({ status: 'navigated', effect: uiEffect }) });
          continue;
        }

        // External web search tool
        if (call.name === 'brave_search') {
          if (!checkToolArgs(parsedArgs, ['query'], roomId) || typeof parsedArgs.query !== 'string' || !parsedArgs.query.trim()) {
            jobs[jobId] = { tool: call.name, status: 'invalid_arguments' };
            toolResults.push({ role: 'tool', tool_call_id: call.id, content: JSON.stringify({ error: 'invalid_arguments' }) });
            continue;
          }

          if (!braveSearch) {
            jobs[jobId] = { tool: call.name, status: 'unavailable' };
            toolResults.push({ role: 'tool', tool_call_id: call.id, content: JSON.stringify({ error: 'brave_search_unavailable' }) });
            continue;
          }
          try {
            const searchResult = await braveSearch.search({ query: parsedArgs.query.trim() });
            jobs[jobId] = { tool: call.name, arguments: parsedArgs, status: 'success', sources: searchResult.sources };
            toolResults.push({ role: 'tool', tool_call_id: call.id, content: JSON.stringify(searchResult) });
          } catch (err: any) {
            jobs[jobId] = { tool: call.name, status: 'failed', error: err?.code ?? 'search_failed' };
            toolResults.push({ role: 'tool', tool_call_id: call.id, content: JSON.stringify({ error: err?.code ?? 'search_failed' }) });
          }
          continue;
        }

        // Calendar read query
        if (call.name === 'calendar_query') {
          const allowedKeys = ['room_id', 'view', 'anchor_date', 'start_date', 'end_date', 'subject_id', 'limit', 'cursor', 'include_cancelled'];
          if (!checkToolArgs(parsedArgs, allowedKeys, roomId)) {
            jobs[jobId] = { tool: call.name, status: 'invalid_arguments' };
            toolResults.push({ role: 'tool', tool_call_id: call.id, content: JSON.stringify({ error: 'invalid_arguments' }) });
            continue;
          }

          const window = resolveCalendarWindow(parsedArgs);
          if (!window) {
            jobs[jobId] = { tool: call.name, status: 'invalid_arguments' };
            toolResults.push({ role: 'tool', tool_call_id: call.id, content: JSON.stringify({ error: 'invalid_arguments' }) });
            continue;
          }

          let subjectId: string | null = null;
          if (parsedArgs.subject_id !== undefined && parsedArgs.subject_id !== null) {
            if (typeof parsedArgs.subject_id !== 'string' || !UUID.test(parsedArgs.subject_id)) {
              jobs[jobId] = { tool: call.name, status: 'invalid_arguments' };
              toolResults.push({ role: 'tool', tool_call_id: call.id, content: JSON.stringify({ error: 'invalid_arguments' }) });
              continue;
            }
            subjectId = parsedArgs.subject_id;
          }

          try {
            const limit = typeof parsedArgs.limit === 'number' && Number.isSafeInteger(parsedArgs.limit) && parsedArgs.limit >= 1 && parsedArgs.limit <= 50 ? parsedArgs.limit : 50;
            const cursor = typeof parsedArgs.cursor === 'string' && parsedArgs.cursor.length <= 2048 ? parsedArgs.cursor : null;
            const events = await rpc('academic_list_events', {
              p_session_token: token,
              p_room_id: roomId,
              p_subject_id: subjectId,
              p_start_date: window.start,
              p_end_date: window.end,
              p_limit: limit,
              p_cursor: cursor,
              p_include_cancelled: Boolean(parsedArgs.include_cancelled),
            });
            jobs[jobId] = { tool: call.name, arguments: parsedArgs, status: 'success', data: events };
            toolResults.push({ role: 'tool', tool_call_id: call.id, content: JSON.stringify(events) });

            if (object(events) && Array.isArray((events as any).events)) {
              for (const item of (events as any).events) {
                if (object(item)) {
                  addReference(references, seenRefs, {
                    type: 'event',
                    id: item.id,
                    room_id: item.room_id,
                    title: item.title,
                    subject_id: item.subject_id,
                    description: item.description,
                    date: item.start_date || item.starts_at || item.date,
                  }, roomId);
                }
              }
            }
          } catch {
            jobs[jobId] = { tool: call.name, status: 'failed' };
            toolResults.push({ role: 'tool', tool_call_id: call.id, content: JSON.stringify({ error: 'failed' }) });
          }
          continue;
        }

        // Notices list query
        if (call.name === 'notices_list') {
          const allowedKeys = ['room_id', 'subject_id', 'limit', 'cursor', 'include_archived'];
          if (!checkToolArgs(parsedArgs, allowedKeys, roomId)) {
            jobs[jobId] = { tool: call.name, status: 'invalid_arguments' };
            toolResults.push({ role: 'tool', tool_call_id: call.id, content: JSON.stringify({ error: 'invalid_arguments' }) });
            continue;
          }

          let subjectId: string | null = null;
          if (parsedArgs.subject_id !== undefined && parsedArgs.subject_id !== null) {
            if (typeof parsedArgs.subject_id !== 'string' || !UUID.test(parsedArgs.subject_id)) {
              jobs[jobId] = { tool: call.name, status: 'invalid_arguments' };
              toolResults.push({ role: 'tool', tool_call_id: call.id, content: JSON.stringify({ error: 'invalid_arguments' }) });
              continue;
            }
            subjectId = parsedArgs.subject_id;
          }

          try {
            const limit = typeof parsedArgs.limit === 'number' && Number.isSafeInteger(parsedArgs.limit) && parsedArgs.limit >= 1 && parsedArgs.limit <= 50 ? parsedArgs.limit : 50;
            const cursor = typeof parsedArgs.cursor === 'string' && parsedArgs.cursor.length <= 2048 ? parsedArgs.cursor : null;
            const notices = await rpc('academic_list_notices', {
              p_session_token: token,
              p_room_id: roomId,
              p_subject_id: subjectId,
              p_limit: limit,
              p_cursor: cursor,
              p_include_archived: Boolean(parsedArgs.include_archived),
            });
            jobs[jobId] = { tool: call.name, arguments: parsedArgs, status: 'success', data: notices };
            toolResults.push({ role: 'tool', tool_call_id: call.id, content: JSON.stringify(notices) });

            if (object(notices) && Array.isArray((notices as any).notices)) {
              for (const item of (notices as any).notices) {
                if (object(item)) {
                  addReference(references, seenRefs, {
                    type: 'notice',
                    id: item.id,
                    room_id: item.room_id,
                    title: item.title,
                    subject_id: item.subject_id,
                    description: item.body || item.description,
                    date: item.publish_at || item.created_at,
                  }, roomId);
                }
              }
            }
          } catch {
            jobs[jobId] = { tool: call.name, status: 'failed' };
            toolResults.push({ role: 'tool', tool_call_id: call.id, content: JSON.stringify({ error: 'failed' }) });
          }
          continue;
        }

        // Materials list query
        if (call.name === 'materials_list') {
          const allowedKeys = ['room_id', 'subject_id', 'query', 'limit', 'cursor', 'include_archived'];
          if (!checkToolArgs(parsedArgs, allowedKeys, roomId)) {
            jobs[jobId] = { tool: call.name, status: 'invalid_arguments' };
            toolResults.push({ role: 'tool', tool_call_id: call.id, content: JSON.stringify({ error: 'invalid_arguments' }) });
            continue;
          }

          let subjectId: string | null = null;
          if (parsedArgs.subject_id !== undefined && parsedArgs.subject_id !== null) {
            if (typeof parsedArgs.subject_id !== 'string' || !UUID.test(parsedArgs.subject_id)) {
              jobs[jobId] = { tool: call.name, status: 'invalid_arguments' };
              toolResults.push({ role: 'tool', tool_call_id: call.id, content: JSON.stringify({ error: 'invalid_arguments' }) });
              continue;
            }
            subjectId = parsedArgs.subject_id;
          }

          try {
            const query = typeof parsedArgs.query === 'string' ? parsedArgs.query.trim().slice(0, 200) : '';
            const limit = typeof parsedArgs.limit === 'number' && Number.isSafeInteger(parsedArgs.limit) && parsedArgs.limit >= 1 && parsedArgs.limit <= 50 ? parsedArgs.limit : 50;
            const cursor = typeof parsedArgs.cursor === 'string' && parsedArgs.cursor.length <= 2048 ? parsedArgs.cursor : null;
            const materials = await rpc('academic_list_materials', {
              p_session_token: token,
              p_room_id: roomId,
              p_subject_id: subjectId,
              p_query: query,
              p_limit: limit,
              p_cursor: cursor,
              p_include_archived: Boolean(parsedArgs.include_archived),
            });
            jobs[jobId] = { tool: call.name, arguments: parsedArgs, status: 'success', data: materials };
            toolResults.push({ role: 'tool', tool_call_id: call.id, content: JSON.stringify(materials) });

            if (object(materials) && Array.isArray((materials as any).materials)) {
              for (const item of (materials as any).materials) {
                if (object(item)) {
                  addReference(references, seenRefs, {
                    type: 'material',
                    id: item.id,
                    room_id: item.room_id,
                    title: item.title,
                    subject_id: item.subject_id,
                    description: item.description || item.text,
                    date: item.created_at,
                  }, roomId);
                }
              }
            }
          } catch {
            jobs[jobId] = { tool: call.name, status: 'failed' };
            toolResults.push({ role: 'tool', tool_call_id: call.id, content: JSON.stringify({ error: 'failed' }) });
          }
          continue;
        }

        // Calendar event get
        if (call.name === 'calendar_event_get') {
          if (!checkToolArgs(parsedArgs, ['room_id', 'event_id'], roomId)) {
            jobs[jobId] = { tool: call.name, status: 'invalid_arguments' };
            toolResults.push({ role: 'tool', tool_call_id: call.id, content: JSON.stringify({ error: 'invalid_arguments' }) });
            continue;
          }

          const eventId = parsedArgs.event_id;
          if (typeof eventId !== 'string' || !eventId) {
            jobs[jobId] = { tool: call.name, status: 'invalid_arguments' };
            toolResults.push({ role: 'tool', tool_call_id: call.id, content: JSON.stringify({ error: 'invalid_arguments' }) });
            continue;
          }

          try {
            const evt = await rpc('academic_get_event', {
              p_session_token: token,
              p_room_id: roomId,
              p_event_id: eventId,
            });
            jobs[jobId] = { tool: call.name, arguments: parsedArgs, status: 'success', data: evt };
            toolResults.push({ role: 'tool', tool_call_id: call.id, content: JSON.stringify(evt) });

            const item = object(evt) && object((evt as any).event) ? (evt as any).event : evt;
            if (object(item)) {
              addReference(references, seenRefs, {
                type: 'event',
                id: item.id,
                room_id: item.room_id,
                title: item.title,
                subject_id: item.subject_id,
                description: item.description,
                date: item.start_date || item.starts_at || item.date,
              }, roomId);
            }
          } catch {
            jobs[jobId] = { tool: call.name, status: 'failed' };
            toolResults.push({ role: 'tool', tool_call_id: call.id, content: JSON.stringify({ error: 'failed' }) });
          }
          continue;
        }

        // Unknown tool
        jobs[jobId] = { tool: call.name, status: 'unknown_tool' };
        toolResults.push({ role: 'tool', tool_call_id: call.id, content: JSON.stringify({ error: 'unknown_tool' }) });
      }

      // Second round to synthesize final response
      const secondRoundMessages = [
        ...messages,
        {
          role: 'assistant',
          content: completion.text || null,
          tool_calls: completion.toolCalls.map((c: any) => ({
            id: c.id,
            type: 'function',
            function: { name: c.name, arguments: c.arguments },
          })),
        },
        ...toolResults,
      ];

      const finalCompletion = await provider.complete({
        requestId,
        messages: secondRoundMessages,
      });

      return json(200, {
        text: finalCompletion.text ?? '',
        jobs,
        proposals,
        references,
        ui_effect: uiEffect,
      });
    } catch {
      return json(502, { error_code: 'provider_unavailable' });
    }
  };
}

const RPC_ALLOWLIST = new Set([
  'verify_session',
  'room_capabilities',
  'ai_gate',
  'ai_create_proposal',
  'ai_confirm_proposal',
  'academic_list_events',
  'academic_get_event',
  'academic_list_notices',
  'academic_get_notice',
  'academic_list_materials',
  'academic_get_material',
]);

export function createPostgrestRpc(config: { url: string; key: string; fetch?: typeof fetch }): Rpc {
  if (!/^https:\/\/[a-z0-9][a-z0-9-]*\.supabase\.co\/?$/.test(config.url) || !config.key || /[\r\n]/.test(config.key)) throw new Error('Server configuration missing');
  const url = config.url.replace(/\/$/, '');
  const fetcher = config.fetch ?? globalThis.fetch;
  return async (name, args) => {
    if (!RPC_ALLOWLIST.has(name)) throw new Error('RPC not allowed');
    try {
      const response = await fetcher(`${url}/rest/v1/rpc/${name}`, {
        method: 'POST', redirect: 'error',
        headers: { apikey: config.key, Authorization: `Bearer ${config.key}`, 'Content-Type': 'application/json' },
        body: JSON.stringify(args), signal: AbortSignal.timeout(10000),
      });
      if (!response.ok) throw new Error('RPC failed');
      return await response.json();
    } catch { throw new Error('RPC failed'); }
  };
}

declare const Deno: { env: { get(name: string): string | undefined }; serve(handler: (request: Request) => Promise<Response>): unknown };
if (typeof Deno !== 'undefined') {
  const rpc = createPostgrestRpc({ url: Deno.env.get('SUPABASE_URL') ?? '', key: Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') ?? '' });
  const apiKey = Deno.env.get('IA_API_KEY');
  const adminProvider = apiKey ? createAdminProvider({ apiKey }) : undefined;
  Deno.serve(createHandler({ rpc, adminProvider, textOnly: true }));
}

