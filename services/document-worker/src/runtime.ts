import { checkHealth, serveHealth } from './health.ts';
import { createGateway } from './gateway.ts';
import { runOnce } from './worker.ts';
import { WorkerError } from './process.ts';
import { setTimeout as delay } from 'node:timers/promises';
import { createClamAV } from './clamav.ts';
import { createPdfParser } from './pdf.ts';
import { updateDefinitions } from './definitions.ts';

export function readConfig(env) {
  const integer = (key, fallback, min, max) => {
    const raw = env[key] ?? String(fallback);
    if (!/^\d+$/.test(raw) || !Number.isSafeInteger(Number(raw)) || Number(raw) < min || Number(raw) > max) throw new WorkerError('configuration_invalid');
    return Number(raw);
  };
  const config = {
    endpoint: env.DOCUMENT_GATEWAY_URL, secret: env.DOCUMENT_WORKER_SECRET, workerId: env.DOCUMENT_WORKER_ID,
    requestTimeoutMs: integer('DOCUMENT_REQUEST_TIMEOUT_MS', 30000, 100, 60000),
    pollIntervalMs: integer('DOCUMENT_POLL_INTERVAL_MS', 10000, 1000, 60000),
    healthPort: integer('DOCUMENT_HEALTH_PORT', 8080, 1, 65535),
    clamav: { command: env.CLAMSCAN_PATH ?? 'clamscan', databaseDir: env.CLAMAV_DATABASE_DIR, timeoutMs: integer('DOCUMENT_SCAN_TIMEOUT_MS', 60000, 1000, 90000), maxDefinitionAgeMs: integer('DOCUMENT_DEFINITION_MAX_AGE_HOURS', 48, 1, 168) * 60 * 60 * 1000 },
    pdf: { command: env.QPDF_PATH ?? 'qpdf', timeoutMs: integer('DOCUMENT_PDF_TIMEOUT_MS', 15000, 1000, 30000) },
    tempRoot: env.DOCUMENT_TMPDIR ?? env.TMPDIR,
    definitions: { enabled: env.DOCUMENT_MANAGE_DEFINITIONS === 'true', command: env.FRESHCLAM_PATH ?? 'freshclam', configFile: env.FRESHCLAM_CONFIG, databaseDir: env.CLAMAV_DATABASE_DIR, intervalMs: 6 * 60 * 60 * 1000 },
  };
  if (env.DOCUMENT_MANAGE_DEFINITIONS && !['true', 'false'].includes(env.DOCUMENT_MANAGE_DEFINITIONS)) throw new WorkerError('configuration_invalid');
  if (config.definitions.enabled && (!config.definitions.configFile || !config.definitions.databaseDir)) throw new WorkerError('configuration_invalid');
  if (3 * config.requestTimeoutMs + config.clamav.timeoutMs + 2 * config.pdf.timeoutMs + 20000 > 240000) throw new WorkerError('configuration_invalid');
  createGateway(config);
  return config;
}

export async function startWorker(options = {}) {
  const log = options.log ?? (value => console.log(JSON.stringify(value)));
  const env = options.env ?? process.env;
  let config;
  try { config = readConfig(env); } catch { log({ event: 'worker_error', reason_code: 'configuration_invalid' }); return { exitCode: 1 }; }
  const refresh = async () => {
    try { return await (options.update ?? updateDefinitions)(config.definitions); } catch { return { updated: false, reason_code: 'definitions_unavailable' }; }
  };
  let lastUpdate = (options.now ?? Date.now)();
  if (config.definitions.enabled) { const result = await refresh(); log({ event: 'worker_definitions', ...result }); }
  const health = await (options.health ?? checkHealth)({ clamav: config.clamav, pdf: config.pdf, tempRoot: config.tempRoot });
  (options.log ?? (value => console.log(JSON.stringify(value))))({ event: 'worker_health', ...health });
  if (!health.ready) return { exitCode: 1 };
  const gateway = options.gateway ?? createGateway(config);
  const healthServer = options.once ? null : await (options.openHealth ?? serveHealth)({ port: config.healthPort, check: () => (options.health ?? checkHealth)({ clamav: config.clamav, pdf: config.pdf, tempRoot: config.tempRoot }) });
  try {
  const scanner = options.scanner ?? createClamAV(config.clamav);
  const parser = options.parser ?? createPdfParser(config.pdf);
  while (!options.signal?.aborted) {
    if (config.definitions.enabled && (options.now ?? Date.now)() - lastUpdate >= config.definitions.intervalMs) {
      const update = await refresh();
      log({ event: 'worker_definitions', ...update });
      lastUpdate = (options.now ?? Date.now)();
    }
    let result;
    try {
      result = await runOnce({ gateway, scanner, parser, tempRoot: options.tempRoot ?? config.tempRoot });
      log({ event: 'worker_job', ...result });
    } catch (error) {
      const reason = ['gateway_timeout', 'gateway_http_error', 'gateway_protocol_error', 'gateway_network_error', 'gateway_not_accepted', 'gateway_response_limit'].includes(error.code) ? error.code : 'processing_failed';
      log({ event: 'worker_error', reason_code: reason });
      if (options.once) return { exitCode: 1 };
      result = { status: 'idle' };
    }
    if (options.once || options.signal?.aborted) break;
    if (result.status === 'idle') {
      try { await (options.sleep ?? delay)(config.pollIntervalMs, undefined, { signal: options.signal }); } catch (error) { if (!options.signal?.aborted) throw error; }
    }
  }
  return { exitCode: 0 };
  } finally { if (healthServer) await new Promise(resolve => healthServer.close(resolve)); }
}
