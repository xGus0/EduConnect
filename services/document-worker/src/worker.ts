import { mkdtemp, rm, chmod } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { scanFile, UNAVAILABLE_SCANNER } from './scan.ts';
import { WorkerError } from './process.ts';

export async function runOnce(options) {
  const { job } = await options.gateway.claim();
  if (job === null) return { status: 'idle' };
  if (job.kind === 'cleanup') { const ack = await options.gateway.cleanup(job); if (ack?.accepted !== true) throw new WorkerError('gateway_not_accepted'); return { status: 'cleanup_completed' }; }
  const directory = await mkdtemp(join(options.tempRoot ?? process.env.TMPDIR ?? tmpdir(), 'educonnect-job-'));
  try {
    await (options.chmod ?? chmod)(directory, 0o700);
    const file = join(directory, 'payload');
    let result;
    try {
      await options.gateway.download(job, file);
      result = await scanFile(file, job, { scanner: options.scanner, parser: options.parser });
    } catch (error) {
      const code = ['gateway_timeout', 'download_size_limit', 'download_hash_mismatch', 'download_size_mismatch', 'download_headers_invalid'].includes(error.code) ? error.code : 'processing_failed';
      result = { outcome: code.startsWith('download_') ? 'rejected' : 'failed', reason_code: code, sha256: job.sha256, size_bytes: job.size_bytes, mime_type: job.mime_type, scanner: UNAVAILABLE_SCANNER };
    }
    const ack = await options.gateway.complete(job, result);
    if (ack?.accepted !== true) throw new WorkerError('gateway_not_accepted');
    return { status: 'completed', outcome: result.outcome };
  } finally { await rm(directory, { recursive: true, force: true }); }
}
