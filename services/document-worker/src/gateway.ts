import { createHash, createHmac } from 'node:crypto';
import { WorkerError } from './process.ts';
import { MAX_BYTES } from './scan.ts';
import { createWriteStream } from 'node:fs';
import { chmod, rm } from 'node:fs/promises';
import { Transform, Readable } from 'node:stream';
import { pipeline } from 'node:stream/promises';

export function createGateway(config) {
  let endpoint;
  try { endpoint = new URL(config.endpoint); } catch { throw new WorkerError('configuration_invalid'); }
  const local = ['localhost', '127.0.0.1', '[::1]'].includes(endpoint.hostname);
  if (!(endpoint.protocol === 'https:' || (endpoint.protocol === 'http:' && local && config.allowInsecureLocalhost === true)) || endpoint.pathname !== '/functions/v1/educonnect-documents' || endpoint.username || endpoint.password || endpoint.search || endpoint.hash || typeof config.secret !== 'string' || Buffer.byteLength(config.secret) < 32 || typeof config.workerId !== 'string' || !/^[A-Za-z0-9_.-]{1,64}$/.test(config.workerId)) throw new WorkerError('configuration_invalid');
  async function request(payload) {
    const body = JSON.stringify(payload);
    const timestamp = String(Math.floor(Date.now() / 1000));
    const signature = createHmac('sha256', config.secret).update(`${timestamp}.${createHash('sha256').update(body).digest('hex')}`).digest('hex');
    const signal = AbortSignal.timeout(config.requestTimeoutMs ?? 30000);
    let response;
    try { response = await fetch(endpoint.href, { signal, method: 'POST', redirect: 'error', headers: { 'Content-Type': 'application/json', 'X-Document-Timestamp': timestamp, 'X-Document-Signature': signature }, body }); } catch (error) { throw new WorkerError(error.name === 'AbortError' || error.name === 'TimeoutError' ? 'gateway_timeout' : 'gateway_network_error'); }
    if (!response.ok) { await response.body?.cancel(); throw new WorkerError('gateway_http_error'); }
    return response;
  }
  async function json(payload) {
    const response = await request(payload);
    let value;
    const reader = response.body.getReader();
    const chunks = [];
    let total = 0;
    try {
      while (true) {
        const { value: bytes, done } = await reader.read();
        if (done) break;
        total += bytes.length;
        if (total > 65536) { await reader.cancel(); throw new WorkerError('gateway_response_limit'); }
        chunks.push(bytes);
      }
      value = JSON.parse(new TextDecoder('utf-8', { fatal: true }).decode(Buffer.concat(chunks, total)));
    } catch (error) { throw new WorkerError(error.name === 'AbortError' || error.name === 'TimeoutError' ? 'gateway_timeout' : error.code === 'gateway_response_limit' ? error.code : 'gateway_protocol_error'); }
    finally { reader.releaseLock(); }
    return value;
  }
  return {
    async complete(job, result) {
      if (!['clean', 'rejected', 'failed'].includes(result.outcome) || !/^[a-f0-9]{64}$/.test(result.sha256) || !Number.isSafeInteger(result.size_bytes) || result.size_bytes < 1 || result.size_bytes > MAX_BYTES || !['text/plain', 'application/pdf'].includes(result.mime_type) || result.scanner?.engine !== 'clamav' || typeof result.scanner.version !== 'string' || typeof result.scanner.definitions !== 'string' || (result.reason_code !== undefined && !/^[a-z0-9_]{1,80}$/.test(result.reason_code))) throw new WorkerError('callback_invalid');
      const value = await json({ action: 'worker_complete', job_id: job.id, lease_token: job.lease_token, outcome: result.outcome, sha256: result.sha256, size_bytes: result.size_bytes, mime_type: result.mime_type, scanner: result.scanner, ...(result.reason_code ? { reason_code: result.reason_code } : {}) });
      if (value?.accepted !== true) throw new WorkerError('gateway_not_accepted');
      return { accepted: true };
    },
    async cleanup(job) {
      const value = await json({ action: 'worker_cleanup_complete', job_id: job.id, lease_token: job.lease_token });
      if (value?.accepted !== true) throw new WorkerError('gateway_not_accepted');
      return { accepted: true };
    },
    async download(job, file) {
      const response = await request({ action: 'worker_download', job_id: job.id, lease_token: job.lease_token });
      const length = response.headers.get('content-length');
      if (response.headers.get('content-type')?.split(';')[0].trim().toLowerCase() !== 'application/octet-stream' || (length !== null && (!/^\d+$/.test(length) || Number(length) !== job.size_bytes))) { await response.body?.cancel(); throw new WorkerError('download_headers_invalid'); }
      const hash = createHash('sha256');
      let size_bytes = 0;
      const meter = new Transform({ transform(bytes, encoding, callback) { size_bytes += bytes.length; if (size_bytes > Math.min(job.size_bytes, MAX_BYTES)) return callback(new WorkerError('download_size_limit')); hash.update(bytes); callback(null, bytes); } });
      try { await pipeline(Readable.fromWeb(response.body), meter, createWriteStream(file, { flags: 'wx', mode: 0o600 })); } catch (error) { if (error.code !== 'EEXIST') await rm(file, { force: true }); throw new WorkerError(error.name === 'AbortError' || error.name === 'TimeoutError' ? 'gateway_timeout' : error.code ?? 'gateway_network_error'); }
      const sha256 = hash.digest('hex');
      if (size_bytes !== job.size_bytes || sha256 !== job.sha256) {
        await rm(file, { force: true });
        throw new WorkerError(size_bytes !== job.size_bytes ? 'download_size_mismatch' : 'download_hash_mismatch');
      }
      await chmod(file, 0o400);
      return { sha256, size_bytes };
    },
    async claim() {
      const value = await json({ action: 'worker_claim', worker_id: config.workerId });
      const job = value?.job;
      if (job !== null && (!job || !['scan', 'cleanup'].includes(job.kind) || !Number.isSafeInteger(job.size_bytes) || job.size_bytes < 1 || job.size_bytes > MAX_BYTES || !['text/plain', 'application/pdf'].includes(job.mime_type) || !/^[a-f0-9]{64}$/.test(job.sha256) || typeof job.id !== 'string' || !job.id || typeof job.lease_token !== 'string' || !job.lease_token || typeof job.document_id !== 'string' || !job.document_id || typeof job.original_name !== 'string')) throw new WorkerError('gateway_protocol_error');
      return { job };
    },
  };
}
