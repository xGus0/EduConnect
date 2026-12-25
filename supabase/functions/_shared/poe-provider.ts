export type NativeToolCall = { id: string; name: string; arguments: string };
export type PoeTool = { type: 'function'; function: { name: string; description?: string; parameters: Record<string, unknown> } };
export type PoeMessage = { role: 'system' | 'user' | 'assistant' | 'tool'; content: string | null; tool_call_id?: string; tool_calls?: Array<{ id: string; type: 'function'; function: { name: string; arguments: string } }> };
export type PoeCompletion = { text: string; toolCalls: NativeToolCall[]; usage?: { prompt_tokens?: number; completion_tokens?: number } };
export type ProviderPool = {
  acquire(requestId: string, aliases: string[]): Promise<{ alias: string; owner_ref: string }>;
  report(requestId: string, alias: string, status: number, retryAfterSeconds?: number): Promise<void>;
};
export type PoeProviderOptions = { fetchImpl?: typeof fetch; credentials: Record<string, string>; pool: ProviderPool; timeoutMs?: number };
export type PoeRequest = { requestId: string; messages: PoeMessage[]; tools?: PoeTool[] };

const errorMessages: Record<string, string> = {
  brave_configuration_error: 'Configuração Brave inválida; revise o único secret de runtime sem exibi-lo.',
  brave_invalid_request: 'Pesquisa Brave inválida; revise idioma, país, paginação e filtros.',
  brave_pii_query: 'Pesquisa externa bloqueada: remova e-mail, ID de aluno ou UUID da consulta.',
  brave_invalid_response: 'Resposta Brave inválida; fontes não foram disponibilizadas.',
  brave_unauthorized: 'Chave Brave recusada; revise o secret no servidor.',
  brave_refused: 'Brave recusou a pesquisa; não contorne a recusa.',
  brave_rate_limited: 'Limite Brave atingido; respeite Retry-After antes de nova solicitação.',
  brave_unavailable: 'Brave indisponível; nenhuma fonte foi inventada nem consulta repetida.',
  brave_request_rejected: 'Brave rejeitou o contrato; revise os parâmetros no servidor.',
  brave_timeout: 'Pesquisa Brave excedeu o prazo; tente novamente somente por decisão explícita.',
  brave_network_error: 'Falha de transporte Brave; nenhuma fonte foi inventada.',
  provider_invalid_response: 'Resposta Poe inválida; não execute ferramentas nem repita automaticamente.',
  provider_incomplete_response: 'Resposta Poe incompleta; não execute ferramentas nem repita automaticamente.',
  provider_unauthorized: 'Credencial Poe recusada; desabilite o alias pelo pool e revise o secret.',
  provider_budget_exhausted: 'Saldo da conta Poe esgotado; revise o orçamento da conta proprietária.',
  provider_refused: 'Poe recusou a solicitação; não troque credencial nem modelo para contornar a recusa.',
  provider_rate_limited: 'Limite Poe atingido; respeite o cooldown da conta antes de uma nova solicitação.',
  provider_unavailable: 'Poe indisponível; cobrança pode ter ocorrido, não repita automaticamente.',
  provider_request_rejected: 'Poe rejeitou o contrato; revise os parâmetros sem fallback automático.',
  provider_timeout: 'Poe excedeu o prazo; custo/cobrança pode ter ocorrido, não repita automaticamente.',
  provider_network_error: 'Falha de transporte Poe; custo/cobrança pode ter ocorrido, não repita automaticamente.',
  provider_configuration_error: 'Configuração Poe inválida; revise aliases e secrets de runtime sem exibi-los.',
  provider_invalid_request: 'Entrada Poe inválida ou imagem desabilitada; revise o contrato de texto e ferramentas.',
  pool_invalid_response: 'Pool retornou contrato inválido; nenhuma ferramenta será executada.',
  pool_unavailable: 'Pool indisponível; confira o RPC e a configuração do servidor.',
  pool_report_failed: 'Resultado Poe não foi registrado no pool; não repita automaticamente nem execute ferramentas.',
  pool_no_eligible_key: 'Pool sem conta elegível; revise cooldown, aliases e orçamento.',
  pool_budget_exhausted: 'Orçamento da conta proprietária esgotado; não troque chave para contornar o limite.',
  pool_request_conflict: 'Request ID já reservado em outro contexto; não reutilize a operação.',
  pool_rate_limited: 'Contas do pool em cooldown; aguarde antes de nova solicitação.',
  pool_invalid_request: 'Parâmetros do pool inválidos; revise UUID, aliases e status.',
};
export class ProviderError extends Error {
  readonly code: string;
  readonly status: number;
  readonly retryable: boolean;
  readonly retryAfterSeconds?: number;
  constructor(code: string, status: number, retryable = false, retryAfterSeconds?: number) {
    super(errorMessages[code] ?? 'Integração indisponível; consulte o código seguro do erro.');
    this.name = 'ProviderError';
    this.code = code;
    this.status = status;
    this.retryable = retryable;
    if (retryAfterSeconds !== undefined) this.retryAfterSeconds = retryAfterSeconds;
  }
}
const object = (value: unknown): value is Record<string, unknown> => !!value && typeof value === 'object' && !Array.isArray(value);
function parseCompletion(body: unknown, tools: PoeTool[] = []): PoeCompletion {
  if (object(body) && object(body.error) && ['moderation', 'content_filter', 'content_policy_violation'].includes(String(body.error.code ?? body.error.type))) throw new ProviderError('provider_refused', 403);
  if (!object(body) || Object.hasOwn(body, 'error') || !Array.isArray(body.choices) || body.choices.length !== 1) throw new ProviderError('provider_invalid_response', 502);
  const choice = body.choices[0];
  if (!object(choice) || choice.index !== 0) throw new ProviderError('provider_invalid_response', 502);
  if (choice.finish_reason !== 'stop' && choice.finish_reason !== 'tool_calls') throw new ProviderError('provider_incomplete_response', 502);
  const message = choice.message;
  if (!object(message) || message.role !== 'assistant') throw new ProviderError('provider_invalid_response', 502);
  if (message.refusal !== undefined && message.refusal !== null && message.refusal !== '') throw new ProviderError('provider_refused', 403);
  if (typeof message.content !== 'string' && message.content !== null) throw new ProviderError('provider_invalid_response', 502);
  if (choice.finish_reason === 'stop' && message.content === null) throw new ProviderError('provider_invalid_response', 502);
  const nativeCalls = message.tool_calls === undefined ? [] : message.tool_calls;
  if (!Array.isArray(nativeCalls) || nativeCalls.length > 8 || (choice.finish_reason === 'tool_calls') !== (nativeCalls.length > 0)) throw new ProviderError('provider_invalid_response', 502);
  const ids = new Set<string>();
  const toolCalls: NativeToolCall[] = [];
  for (const call of nativeCalls) {
    if (!object(call) || call.type !== 'function' || typeof call.id !== 'string' || !/^[A-Za-z0-9_-]{1,128}$/.test(call.id) || ids.has(call.id) || !object(call.function)) throw new ProviderError('provider_invalid_response', 502);
    const { name, arguments: args } = call.function;
    if (typeof name !== 'string' || !/^[A-Za-z_][A-Za-z0-9_-]{0,63}$/.test(name) || !tools.some(tool => tool.function.name === name) || typeof args !== 'string' || args.length > 32768) throw new ProviderError('provider_invalid_response', 502);
    let parsed: unknown;
    try { parsed = JSON.parse(args); } catch { throw new ProviderError('provider_invalid_response', 502); }
    if (!object(parsed)) throw new ProviderError('provider_invalid_response', 502);
    ids.add(call.id);
    toolCalls.push({ id: call.id, name, arguments: args });
  }
  let usage: PoeCompletion['usage'];
  if (body.usage !== undefined) {
    if (!object(body.usage)) throw new ProviderError('provider_invalid_response', 502);
    usage = {};
    for (const field of ['prompt_tokens', 'completion_tokens'] as const) {
      const value = body.usage[field];
      if (value === undefined) continue;
      if (typeof value !== 'number' || !Number.isSafeInteger(value) || value < 0) throw new ProviderError('provider_invalid_response', 502);
      usage[field] = value;
    }
  }
  return { text: message.content ?? '', toolCalls, ...(usage ? { usage } : {}) };
}

function retryAfter(header: string | null): number | undefined {
  if (header === null) return undefined;
  const value = header.trim();
  if (/^[0-9]+$/.test(value)) return Math.min(86400, Number(value));
  if (!/^(Mon|Tue|Wed|Thu|Fri|Sat|Sun), [0-9]{2} (Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec) [0-9]{4} [0-9]{2}:[0-9]{2}:[0-9]{2} GMT$/.test(value)) return undefined;
  const date = Date.parse(value);
  return Number.isFinite(date) ? Math.min(86400, Math.max(0, Math.ceil((date - Date.now()) / 1000))) : undefined;
}

const discardBody = (response: Response) => { void response.body?.cancel().catch(() => {}); };
async function readCompletion(response: Response, signal: AbortSignal): Promise<unknown> {
  if (Number(response.headers.get('Content-Length') ?? 0) > 1048576 || response.headers.get('Content-Type')?.toLowerCase().includes('text/event-stream') || !response.body) {
    discardBody(response);
    throw new ProviderError('provider_invalid_response', 502);
  }
  const reader = response.body.getReader();
  const cancel = () => { void reader.cancel().catch(() => {}); };
  signal.addEventListener('abort', cancel, { once: true });
  if (signal.aborted) cancel();
  const chunks: Uint8Array[] = [];
  let size = 0;
  try {
    while (true) {
      const { value, done } = await reader.read();
      if (done) break;
      size += value.byteLength;
      if (size > 1048576) {
        void reader.cancel().catch(() => {});
        throw new ProviderError('provider_invalid_response', 502);
      }
      chunks.push(value);
    }
    const bytes = new Uint8Array(size);
    let offset = 0;
    for (const chunk of chunks) { bytes.set(chunk, offset); offset += chunk.byteLength; }
    return JSON.parse(new TextDecoder('utf-8', { fatal: true }).decode(bytes));
  } catch {
    throw new ProviderError('provider_invalid_response', 502);
  } finally {
    signal.removeEventListener('abort', cancel);
    reader.releaseLock();
  }
}

const uuid = (value: unknown) => typeof value === 'string' && /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(value);
const onlyKeys = (value: Record<string, unknown>, keys: string[]) => Object.keys(value).every(key => keys.includes(key));
const toolId = (value: unknown) => typeof value === 'string' && /^[A-Za-z0-9_-]{1,128}$/.test(value);
function validateRequest(requestId: unknown, messages: unknown, tools: unknown): void {
  const invalid = () => new ProviderError('provider_invalid_request', 400);
  if (!uuid(requestId) || !Array.isArray(messages) || messages.length < 1 || messages.length > 64) throw invalid();
  const pending = new Set<string>();
  const historyIds = new Set<string>();
  for (const message of messages) {
    if (!object(message) || !onlyKeys(message, ['role', 'content', 'tool_call_id', 'tool_calls']) || typeof message.role !== 'string' || !['system', 'user', 'assistant', 'tool'].includes(message.role)) throw invalid();
    if (typeof message.content !== 'string' && !(message.role === 'assistant' && message.content === null && Array.isArray(message.tool_calls) && message.tool_calls.length > 0)) throw invalid();
    if (message.role === 'tool' ? !toolId(message.tool_call_id) : message.tool_call_id !== undefined) throw invalid();
    if (message.role === 'tool') {
      if (typeof message.tool_call_id !== 'string' || !pending.delete(message.tool_call_id)) throw invalid();
    } else if (pending.size) throw invalid();
    if (message.tool_calls !== undefined) {
      if (message.role !== 'assistant' || !Array.isArray(message.tool_calls) || message.tool_calls.length < 1 || message.tool_calls.length > 8) throw invalid();
      const ids = new Set<string>();
      for (const call of message.tool_calls) {
        if (!object(call) || !onlyKeys(call, ['id', 'type', 'function']) || typeof call.id !== 'string' || !toolId(call.id) || ids.has(call.id) || call.type !== 'function' || !object(call.function) || !onlyKeys(call.function, ['name', 'arguments'])) throw invalid();
        if (historyIds.has(call.id)) throw invalid();
        const fn = call.function;
        if (typeof fn.name !== 'string' || !/^[A-Za-z_][A-Za-z0-9_-]{0,63}$/.test(fn.name) || typeof fn.arguments !== 'string' || fn.arguments.length > 32768) throw invalid();
        try { if (!object(JSON.parse(fn.arguments))) throw invalid(); } catch { throw invalid(); }
        ids.add(call.id);
        historyIds.add(call.id);
        pending.add(call.id);
      }
    }
  }
  if (pending.size) throw invalid();
  if (tools !== undefined) {
    if (!Array.isArray(tools) || tools.length > 16) throw invalid();
    const names = new Set<string>();
    for (const tool of tools) {
      if (!object(tool) || !onlyKeys(tool, ['type', 'function']) || tool.type !== 'function' || !object(tool.function) || !onlyKeys(tool.function, ['name', 'description', 'parameters'])) throw invalid();
      const fn = tool.function;
      if (typeof fn.name !== 'string' || !/^[A-Za-z_][A-Za-z0-9_-]{0,63}$/.test(fn.name) || names.has(fn.name) || !object(fn.parameters) || fn.description !== undefined && (typeof fn.description !== 'string' || fn.description.length > 2048)) throw invalid();
      names.add(fn.name);
    }
  }
  try { if (new TextEncoder().encode(JSON.stringify({ messages, tools })).byteLength > 131072) throw invalid(); } catch { throw invalid(); }
}

export function createPoeProvider({ fetchImpl = fetch, credentials, pool, timeoutMs = 30000 }: PoeProviderOptions) {
  if (typeof fetchImpl !== 'function' || !object(pool) || typeof pool.acquire !== 'function' || typeof pool.report !== 'function' || !Number.isInteger(timeoutMs) || timeoutMs < 1 || timeoutMs > 120000 || !object(credentials)) throw new ProviderError('provider_configuration_error', 503);
  const aliases = Object.keys(credentials);
  if (aliases.length < 1 || aliases.length > 64 || aliases.some(alias => !/^[A-Za-z][A-Za-z0-9_-]{0,63}$/.test(alias) || typeof credentials[alias] !== 'string' || !credentials[alias].length || credentials[alias].length > 8192 || /[\s\x00-\x1f\x7f]/.test(credentials[alias]))) throw new ProviderError('provider_configuration_error', 503);
  const runtimeCredentials = Object.fromEntries(aliases.map(alias => [alias, credentials[alias]]));
  return {
    async complete({ requestId, messages, tools }: PoeRequest): Promise<PoeCompletion> {
      validateRequest(requestId, messages, tools);
      // Snapshot the validated JSON before any async boundary or credential acquisition.
      const snapshot: { messages: PoeMessage[]; tools?: PoeTool[] } = JSON.parse(JSON.stringify({ messages, tools }));
      const payload = JSON.stringify({ model: 'gpt-oss-20b-t', messages: snapshot.messages, stream: false, n: 1, parallel_tool_calls: false, max_tokens: 2048, extra_body: { web_search: false }, ...(snapshot.tools?.length ? { tools: snapshot.tools } : {}) });
      let selected: { alias: string; owner_ref: string };
      try { selected = await pool.acquire(requestId, [...aliases]); }
      catch (error) {
        if (error instanceof ProviderError && ['pool_invalid_response', 'pool_unavailable', 'pool_no_eligible_key', 'pool_budget_exhausted', 'pool_request_conflict', 'pool_rate_limited', 'pool_invalid_request'].includes(error.code)) throw error;
        throw new ProviderError('pool_unavailable', 503);
      }
      if (!object(selected) || !onlyKeys(selected, ['alias', 'owner_ref']) || Object.keys(selected).length !== 2 || typeof selected.alias !== 'string' || !Object.hasOwn(runtimeCredentials, selected.alias) || typeof selected.owner_ref !== 'string' || !/^[A-Za-z0-9_-]{1,128}$/.test(selected.owner_ref)) throw new ProviderError('pool_invalid_response', 502);
      const controller = new AbortController();
      let timer: ReturnType<typeof setTimeout>;
      let observedStatus = 0;
      let observedRetryAfter: number | undefined;
      const deadline = new Promise<never>((_, reject) => {
        timer = setTimeout(() => { controller.abort(); reject(new ProviderError('provider_timeout', 504)); }, timeoutMs);
      });
      let result: PoeCompletion | undefined;
      let failure: unknown;
      try {
        result = await Promise.race([deadline, (async () => {
          const response = await fetchImpl('https://api.poe.com/v1/chat/completions', {
            method: 'POST', redirect: 'error', cache: 'no-store', signal: controller.signal,
            headers: { Authorization: 'Bearer ' + runtimeCredentials[selected.alias], 'Content-Type': 'application/json', Accept: 'application/json' },
            body: payload,
          });
          observedStatus = response.status;
          const retryAfterSeconds = response.status === 429 ? retryAfter(response.headers.get('Retry-After')) : undefined;
          observedRetryAfter = retryAfterSeconds;
          if (!response.ok) {
            if (response.status === 400) {
              let errorBody: unknown;
              try { errorBody = await readCompletion(response, controller.signal); } catch { /* Unknown body stays a safe generic HTTP 400. */ }
              if (object(errorBody) && object(errorBody.error) && ['moderation', 'content_filter', 'content_policy_violation'].includes(String(errorBody.error.code ?? errorBody.error.type))) throw new ProviderError('provider_refused', 403);
            }
            if (!response.bodyUsed) discardBody(response);
            const code = response.status === 401 ? 'provider_unauthorized' : response.status === 402 ? 'provider_budget_exhausted' : response.status === 403 ? 'provider_refused' : response.status === 429 ? 'provider_rate_limited' : response.status >= 500 ? 'provider_unavailable' : 'provider_request_rejected';
            throw new ProviderError(code, response.status, response.status === 429, retryAfterSeconds);
          }
          const body = await readCompletion(response, controller.signal);
          return parseCompletion(body, snapshot.tools);
        })()]);
      } catch (error) {
        failure = controller.signal.aborted ? new ProviderError('provider_timeout', 504) : error instanceof ProviderError ? error : new ProviderError('provider_network_error', 502);
      } finally { clearTimeout(timer!); }
      try { await pool.report(requestId, selected.alias, observedStatus, observedRetryAfter); }
      catch {
        if (failure instanceof ProviderError) throw failure;
        throw new ProviderError('pool_report_failed', 503);
      }
      if (failure) throw failure;
      return result!;
    },
  };
}
