import { mkdtemp, writeFile, rm, chmod } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { createClamAV } from './clamav.ts';
import { createPdfParser } from './pdf.ts';
import { UNAVAILABLE_SCANNER } from './scan.ts';
import { createServer } from 'node:http';
import { once } from 'node:events';

// Synthetic one-page PDF. This exercises binaries, not any real user document.
function benignPdf() {
  let text = '%PDF-1.7\n';
  const objects = [
    '<< /Type /Catalog /Pages 2 0 R >>',
    '<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
    '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 100 100] /Resources << >> /Contents 4 0 R >>',
    '<< /Length 4 >>\nstream\nq Q\nendstream',
  ];
  const offsets = [0];
  for (const [i, body] of objects.entries()) { offsets.push(Buffer.byteLength(text)); text += `${i + 1} 0 obj\n${body}\nendobj\n`; }
  const xref = Buffer.byteLength(text);
  text += 'xref\n0 5\n0000000000 65535 f \n';
  for (const offset of offsets.slice(1)) text += `${String(offset).padStart(10, '0')} 00000 n \n`;
  text += `trailer\n<< /Size 5 /Root 1 0 R >>\nstartxref\n${xref}\n%%EOF\n`;
  return Buffer.from(text);
}

export async function serveHealth(options = {}) {
  const check = options.check ?? (() => checkHealth(options));
  let cached = null, checkedAt = 0, pending = null;
  const server = createServer(async (request, response) => {
    if (request.method !== 'GET' || request.url !== '/healthz') { response.writeHead(404); response.end(); return; }
    if (!cached || Date.now() - checkedAt >= (options.cacheMs ?? 60000)) {
      pending ??= Promise.resolve().then(check).catch(() => ({ ready: false, clamav: { available: false }, qpdf: { available: false } })).then(value => { cached = value; checkedAt = Date.now(); pending = null; return value; });
      await pending;
    }
    response.writeHead(cached.ready ? 200 : 503, { 'Content-Type': 'application/json', 'Cache-Control': 'no-store', 'X-Content-Type-Options': 'nosniff' });
    response.end(JSON.stringify(cached));
  });
  server.requestTimeout = 5000; server.headersTimeout = 5000; server.maxConnections = 32;
  server.listen(options.port ?? 8080, options.host ?? '0.0.0.0');
  await once(server, 'listening');
  return server;
}

export async function checkHealth(options = {}) {
  const scanner = options.scanner ?? createClamAV(options.clamav);
  const parser = options.parser ?? createPdfParser(options.pdf);
  const directory = await mkdtemp(join(options.tempRoot ?? process.env.TMPDIR ?? tmpdir(), 'educonnect-health-'));
  try {
    await chmod(directory, 0o700);
    const txt = join(directory, 'benign.txt');
    const pdf = join(directory, 'benign.pdf');
    await writeFile(txt, 'EduConnect benign startup probe\n', { mode: 0o400 });
    await writeFile(pdf, benignPdf(), { mode: 0o400 });
    let textResult, pdfResult, parserResult;
    try { textResult = await scanner.scan(txt); pdfResult = await scanner.scan(pdf); } catch { textResult = pdfResult = { outcome: 'failed', scanner: UNAVAILABLE_SCANNER, reason_code: 'scanner_unavailable' }; }
    try { parserResult = await parser.inspect(pdf); } catch { parserResult = { outcome: 'failed', reason_code: 'parser_unavailable' }; }
    const clamav = { available: textResult.outcome === 'clean' && pdfResult.outcome === 'clean', scanner: textResult.scanner, ...((textResult.reason_code || pdfResult.reason_code) ? { reason_code: textResult.reason_code ?? pdfResult.reason_code } : {}) };
    const qpdf = { available: parserResult.outcome === 'clean', ...(parserResult.reason_code ? { reason_code: parserResult.reason_code } : {}) };
    return { ready: clamav.available && qpdf.available, clamav, qpdf };
  } finally { await rm(directory, { recursive: true, force: true }); }
}
