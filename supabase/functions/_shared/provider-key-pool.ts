import { ProviderError, type ProviderPool } from './poe-provider.ts';
export type PoolRpc = (name: 'ai_pool_acquire' | 'ai_pool_report', args: Record<string, unknown>) => Promise<unknown>;

const object = (value: unknown): value is Record<string, unknown> => !!value && typeof value === 'object' && !Array.isArray(value);
const uuid = (value: unknown) => typeof value === 'string' && /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(value);
const validAlias = (value: unknown) => typeof value === 'string' && /^[A-Za-z][A-Za-z0-9_-]{0,63}$/.test(value);
function sqlFailure(result: unknown): void {
  if (!object(result) || !Object.hasOwn(result, 'error_code')) return;
  const errors: Record<string, [string, number, boolean]> = {
    no_eligible_key: ['pool_no_eligible_key', 503, false], budget_exhausted: ['pool_budget_exhausted', 402, false],
    request_conflict: ['pool_request_conflict', 409, false], rate_limited: ['pool_rate_limited', 429, true], invalid_request: ['pool_invalid_request', 400, false],
  };
  if (Object.keys(result).length !== 1 || typeof result.error_code !== 'string' || !Object.hasOwn(errors, result.error_code)) throw new ProviderError('pool_invalid_response', 502);
  throw new ProviderError(...errors[result.error_code]);
}

export function createProviderKeyPool(rpc: PoolRpc): ProviderPool {
  if (typeof rpc !== 'function') throw new ProviderError('pool_invalid_request', 400);
  const invoke = async (name: 'ai_pool_acquire' | 'ai_pool_report', args: Record<string, unknown>) => {
    let result: unknown;
    try { result = await rpc(name, args); } catch { throw new ProviderError('pool_unavailable', 503); }
    sqlFailure(result);
    return result;
  };
  return {
    async acquire(requestId: string, aliases: string[]) {
      if (!uuid(requestId) || !Array.isArray(aliases) || aliases.length < 1 || aliases.length > 64 || aliases.some(alias => !validAlias(alias)) || new Set(aliases).size !== aliases.length) throw new ProviderError('pool_invalid_request', 400);
      const eligible = [...aliases];
      const result = await invoke('ai_pool_acquire', { p_request_id: requestId, p_aliases: [...eligible], p_reserve_units: 1 });
      if (!object(result) || Object.keys(result).length !== 2 || !Object.hasOwn(result, 'alias') || !Object.hasOwn(result, 'owner_ref') || typeof result.alias !== 'string' || !eligible.includes(result.alias) || typeof result.owner_ref !== 'string' || !/^[A-Za-z0-9_-]{1,128}$/.test(result.owner_ref)) throw new ProviderError('pool_invalid_response', 502);
      return { alias: result.alias, owner_ref: result.owner_ref };
    },
    async report(requestId: string, alias: string, status: number, retryAfterSeconds?: number) {
      if (!uuid(requestId) || !validAlias(alias) || !Number.isInteger(status) || status !== 0 && (status < 100 || status > 599) || retryAfterSeconds !== undefined && (!Number.isSafeInteger(retryAfterSeconds) || retryAfterSeconds < 0)) throw new ProviderError('pool_invalid_request', 400);
      const result = await invoke('ai_pool_report', { p_request_id: requestId, p_alias: alias, p_status: status, p_retry_after_seconds: retryAfterSeconds === undefined ? null : Math.min(86400, retryAfterSeconds) });
      if (result !== null && (!object(result) || Object.keys(result).length !== 1 || result.ok !== true)) throw new ProviderError('pool_invalid_response', 502);
    },
  };
}
