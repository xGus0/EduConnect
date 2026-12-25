import { createReadStream } from 'node:fs';
import { createHash } from 'node:crypto';
import { open } from 'node:fs/promises';

export const MAX_BYTES = 20 * 1024 * 1024;
export const UNAVAILABLE_SCANNER = Object.freeze({ engine: 'clamav', version: 'unavailable', definitions: 'unavailable' });

export async function fingerprint(file, options = {}) {
  const hash = createHash('sha256');
  let size_bytes = 0;
  for await (const bytes of createReadStream(file, { signal: AbortSignal.timeout(options.timeoutMs ?? 5000) })) {
    size_bytes += bytes.length;
    if (size_bytes > MAX_BYTES) throw new Error('size_limit');
    hash.update(bytes);
  }
  return { sha256: hash.digest('hex'), size_bytes };
}

export async function validateText(file, options = {}) {
  const decoder = new TextDecoder('utf-8', { fatal: true, ignoreBOM: true });
  try {
    let tail = '';
    let total = 0;
    for await (const bytes of createReadStream(file, { signal: AbortSignal.timeout(options.timeoutMs ?? 5000) })) {
      total += bytes.length;
      if (total > MAX_BYTES) return 'size_limit';
      const text = tail + decoder.decode(bytes, { stream: true });
      if (/[\p{Cc}\p{Cf}]/u.test(text.replace(/[\t\r\n]/g, ''))) return 'text_unsafe';
      if (/[\u0000-\u0008\u000b\u000c\u000e-\u001f\u007f-\u009f\u061c\u200e\u200f\u202a-\u202e\u2066-\u2069]|%PDF-|<|&(?:lt|#)|(?:javascript|vbscript|data)\s*:/i.test(text)) return 'text_unsafe';
      tail = text.slice(-128);
    }
    decoder.decode();
    return null;
  } catch (error) { return error.name === 'AbortError' ? 'parser_timeout' : error instanceof TypeError ? 'text_encoding' : 'file_unavailable'; }
}

async function hasPdfSignature(file, size) {
  const handle = await open(file, 'r');
  try {
    const header = Buffer.alloc(8);
    const ending = Buffer.alloc(Math.min(size, 1024));
    await handle.read(header, 0, header.length, 0);
    await handle.read(ending, 0, ending.length, size - ending.length);
    return /^%PDF-(?:1\.[0-7]|2\.0)/.test(header.toString('latin1')) && /%%EOF[\x09\x0a\x0c\x0d\x20]*$/.test(ending.toString('latin1'));
  } finally { await handle.close(); }
}

export async function scanFile(file, job, options = {}) {
  let actual;
  try { actual = await fingerprint(file); } catch (error) {
    return { sha256: job.sha256, size_bytes: job.size_bytes, mime_type: job.mime_type, scanner: UNAVAILABLE_SCANNER, outcome: error.message === 'size_limit' ? 'rejected' : 'failed', reason_code: error.message === 'size_limit' ? 'size_limit' : 'file_unavailable' };
  }
  const scanner = UNAVAILABLE_SCANNER;
  if (actual.sha256 !== job.sha256) return { ...actual, mime_type: job.mime_type, scanner, outcome: 'rejected', reason_code: 'hash_mismatch' };
  if (actual.size_bytes !== job.size_bytes) return { ...actual, mime_type: job.mime_type, scanner, outcome: 'rejected', reason_code: 'size_mismatch' };
  if (!['text/plain', 'application/pdf'].includes(job.mime_type)) return { ...actual, mime_type: job.mime_type, scanner, outcome: 'rejected', reason_code: 'mime_unsupported' };
  if (job.mime_type === 'application/pdf' && !await hasPdfSignature(file, actual.size_bytes)) return { ...actual, mime_type: job.mime_type, scanner, outcome: 'rejected', reason_code: 'pdf_signature' };
  if (!options.scanner) return { ...actual, mime_type: job.mime_type, scanner, outcome: 'failed', reason_code: 'scanner_unavailable' };
  let antivirus;
  try { antivirus = await options.scanner.scan(file); } catch { return { ...actual, mime_type: job.mime_type, scanner, outcome: 'failed', reason_code: 'scanner_unavailable' }; }
  let afterScan;
  try { afterScan = await fingerprint(file); } catch { return { ...actual, mime_type: job.mime_type, scanner: antivirus.scanner, outcome: 'rejected', reason_code: 'file_mutated' }; }
  if (actual.sha256 !== afterScan.sha256 || actual.size_bytes !== afterScan.size_bytes) return { ...actual, mime_type: job.mime_type, scanner: antivirus.scanner, outcome: 'rejected', reason_code: 'file_mutated' };
  if (antivirus.outcome !== 'clean') return { ...actual, mime_type: job.mime_type, ...antivirus };
  if (job.mime_type === 'application/pdf' && !options.parser) return { ...actual, mime_type: job.mime_type, scanner: antivirus.scanner, outcome: 'failed', reason_code: 'parser_unavailable' };
  let validation;
  if (job.mime_type === 'application/pdf') {
    try { validation = await options.parser.inspect(file); } catch { validation = { outcome: 'failed', reason_code: 'parser_unavailable' }; }
  }
  else {
    const reason = await validateText(file, { timeoutMs: options.textTimeoutMs });
    validation = reason ? { outcome: ['parser_timeout', 'file_unavailable'].includes(reason) ? 'failed' : 'rejected', reason_code: reason } : { outcome: 'clean' };
  }
  let afterParse;
  try { afterParse = await fingerprint(file); } catch { return { ...actual, mime_type: job.mime_type, scanner: antivirus.scanner, outcome: 'rejected', reason_code: 'file_mutated' }; }
  if (actual.sha256 !== afterParse.sha256 || actual.size_bytes !== afterParse.size_bytes) return { ...actual, mime_type: job.mime_type, scanner: antivirus.scanner, outcome: 'rejected', reason_code: 'file_mutated' };
  return { ...actual, mime_type: job.mime_type, ...antivirus, ...validation };
}
