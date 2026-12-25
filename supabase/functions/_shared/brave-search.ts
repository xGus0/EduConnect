import { ProviderError } from './poe-provider.ts';

export type BraveSource = { title: string; url: string; description: string };
export type BraveRequest = { query: string; language?: string; country?: string; count?: number; offset?: number; freshness?: string; site_allowlist?: string[] };
export type BraveOptions = { fetchImpl?: typeof fetch; apiKey: string; timeoutMs?: number };
const LANGUAGES = new Set(['pt-br', 'pt-pt', 'en', 'es', 'fr', 'de', 'it']);
const COUNTRIES = new Set(['BR', 'PT', 'US', 'GB', 'ES', 'FR', 'DE', 'IT', 'CA', 'AR', 'CL', 'MX', 'AU', 'IN', 'JP']);
const hostname = (value: unknown) => typeof value === 'string' && value.length <= 253 && value === value.toLowerCase() && /^(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z]{2,63}$/.test(value) && !/(?:^|\.)(?:localhost|local|internal)$/.test(value);
function validFreshness(value: unknown): boolean {
  if (value === undefined || ['pd', 'pw', 'pm', 'py'].includes(value as string)) return true;
  if (typeof value !== 'string' || !/^[0-9]{4}-[0-9]{2}-[0-9]{2}to[0-9]{4}-[0-9]{2}-[0-9]{2}$/.test(value)) return false;
  const [start, end] = value.split('to');
  return start <= end && [start, end].every(day => {
    const parsed = new Date(day + 'T00:00:00Z');
    return Number.isFinite(parsed.getTime()) && parsed.toISOString().slice(0, 10) === day;
  });
}
function evidentPII(query: string): boolean {
  let scanned = query;
  try { scanned = decodeURIComponent(query); } catch { /* Scan the literal query if not URL-encoded. */ }
  return /[A-Za-z0-9.!#$%&'*+/=?^_`{|}~-]+@[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)+/.test(scanned)
    || /\b267341[0-9]{8}\b/.test(scanned)
    || /\bEDU-[A-Za-z0-9]{20}\b/i.test(scanned)
    || /\b[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\b/i.test(scanned)
    || /(?:student[ _-]?id|id\s+(?:do\s+)?aluno|matr[ií]cula)\s*[:=#-]?\s*[0-9]{5,}\b/i.test(scanned)
    || /(?:student[ _-]?id|id\s+(?:do\s+)?aluno)\s*[:=#]\s*[A-Za-z0-9_-]+/i.test(scanned)
    || /matr[ií]cula\s*[:=#]\s*[A-Za-z0-9_-]*[0-9][A-Za-z0-9_-]*/i.test(scanned);
}
function validateSearch({ query, language = 'pt-br', country = 'BR', count = 5, offset = 0, freshness, site_allowlist }: BraveRequest): void {
  if (typeof query !== 'string' || !query.trim() || query.length > 400 || query.trim().split(/\s+/).length > 50 || /[\x00-\x1f\x7f]/.test(query) || !LANGUAGES.has(language) || !COUNTRIES.has(country) || !Number.isInteger(count) || count < 1 || count > 5 || !Number.isInteger(offset) || offset < 0 || offset > 2 || !validFreshness(freshness)) throw new ProviderError('brave_invalid_request', 400);
  if (evidentPII(query)) throw new ProviderError('brave_pii_query', 400);
  if (site_allowlist !== undefined && (!Array.isArray(site_allowlist) || site_allowlist.length < 1 || site_allowlist.length > 10 || site_allowlist.some(site => !hostname(site)) || new Set(site_allowlist).size !== site_allowlist.length)) throw new ProviderError('brave_invalid_request', 400);
}

function sourcesFrom(body: unknown, count: number, sites?: string[]): BraveSource[] {
  if (!body || typeof body !== 'object' || Array.isArray(body)) throw new ProviderError('brave_invalid_response', 502);
  const web = (body as { web?: unknown }).web;
  if (!web || typeof web !== 'object' || Array.isArray(web) || !Array.isArray((web as { results?: unknown }).results)) throw new ProviderError('brave_invalid_response', 502);
  const sources: BraveSource[] = [];
  const seen = new Set<string>();
  for (const row of (web as { results: unknown[] }).results) {
    if (!row || typeof row !== 'object' || Array.isArray(row)) continue;
    const { title, url, description } = row as Record<string, unknown>;
    if (typeof title !== 'string' || !title.trim() || typeof url !== 'string' || !/^https?:\/\/[^/?#]+(?:[/?#]|$)/i.test(url) || url.includes('\\') || url.length > 4096 || /[\s\x00-\x1f\x7f]/.test(url) || typeof description !== 'string') continue;
    let parsed: URL;
    try { parsed = new URL(url); } catch { continue; }
    if (!['http:', 'https:'].includes(parsed.protocol) || !parsed.hostname || parsed.username || parsed.password || seen.has(url) || sites && !sites.some(site => parsed.hostname === site || parsed.hostname.endsWith('.' + site))) continue;
    sources.push({ title: title.slice(0, 300), url, description: description.slice(0, 2000) });
    seen.add(url);
    if (sources.length >= count) break;
  }
  return sources;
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
async function readSearchResponse(response: Response, signal: AbortSignal): Promise<unknown> {
  if (Number(response.headers.get('Content-Length') ?? 0) > 1048576 || !response.body) {
    discardBody(response);
    throw new ProviderError('brave_invalid_response', 502);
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
        throw new ProviderError('brave_invalid_response', 502);
      }
      chunks.push(value);
    }
    const bytes = new Uint8Array(size);
    let offset = 0;
    for (const chunk of chunks) { bytes.set(chunk, offset); offset += chunk.byteLength; }
    return JSON.parse(new TextDecoder('utf-8', { fatal: true }).decode(bytes));
  } catch { throw new ProviderError('brave_invalid_response', 502); }
  finally { signal.removeEventListener('abort', cancel); reader.releaseLock(); }
}

export function createBraveSearch({ fetchImpl = fetch, apiKey, timeoutMs = 10000 }: BraveOptions) {
  if (typeof fetchImpl !== 'function' || typeof apiKey !== 'string' || !apiKey.length || apiKey.length > 8192 || /[\s\x00-\x1f\x7f]/.test(apiKey) || !Number.isInteger(timeoutMs) || timeoutMs < 1 || timeoutMs > 120000) throw new ProviderError('brave_configuration_error', 503);
  return {
    async search({ query, language = 'pt-br', country = 'BR', count = 5, offset = 0, freshness, site_allowlist }: BraveRequest): Promise<{ sources: BraveSource[]; provenance: 'brave' }> {
      validateSearch({ query, language, country, count, offset, freshness, site_allowlist });
      const sites = site_allowlist ? [...site_allowlist] : undefined;
      const finalQuery = query + (sites ? ' (' + sites.map(site => 'site:' + site).join(' OR ') + ')' : '');
      if (finalQuery.length > 400 || finalQuery.trim().split(/\s+/).length > 50) throw new ProviderError('brave_invalid_request', 400);
      if (evidentPII(finalQuery)) throw new ProviderError('brave_pii_query', 400);
      const url = new URL('https://api.search.brave.com/res/v1/web/search');
      url.search = new URLSearchParams({ q: finalQuery, search_lang: language, country, count: String(count), offset: String(offset), safesearch: 'strict', text_decorations: 'false', spellcheck: 'false' }).toString();
      if (freshness !== undefined) url.searchParams.set('freshness', freshness);
      const controller = new AbortController();
      let timer: ReturnType<typeof setTimeout>;
      const deadline = new Promise<never>((_, reject) => { timer = setTimeout(() => { controller.abort(); reject(new ProviderError('brave_timeout', 504)); }, timeoutMs); });
      try {
        return await Promise.race([deadline, (async () => {
          const response = await fetchImpl(url.toString(), { method: 'GET', redirect: 'error', cache: 'no-store', signal: controller.signal, headers: { 'X-Subscription-Token': apiKey, Accept: 'application/json' } });
          if (!response.ok) {
            discardBody(response);
            const code = response.status === 401 ? 'brave_unauthorized' : response.status === 403 ? 'brave_refused' : response.status === 429 ? 'brave_rate_limited' : response.status >= 500 ? 'brave_unavailable' : 'brave_request_rejected';
            throw new ProviderError(code, response.status, response.status === 429, response.status === 429 ? retryAfter(response.headers.get('Retry-After')) : undefined);
          }
          const body = await readSearchResponse(response, controller.signal);
          return { sources: sourcesFrom(body, count, sites), provenance: 'brave' as const };
        })()]);
      } catch (error) { throw controller.signal.aborted ? new ProviderError('brave_timeout', 504) : error instanceof ProviderError ? error : new ProviderError('brave_network_error', 502); }
      finally { clearTimeout(timer!); }
    },
  };
}
