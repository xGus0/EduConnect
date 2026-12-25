import { runProcess } from './process.ts';

export function createPdfParser(options = {}) {
  const run = options.run ?? runProcess;
  const command = options.command ?? 'qpdf';
  return {
    async inspect(file) {
      try {
      const limits = { timeoutMs: options.timeoutMs ?? 15000, cpuSeconds: 15, memoryBytes: 1024 * 1024 * 1024, maxOutputBytes: 8 * 1024 * 1024 };
      const check = await run(command, ['--check', file], limits);
      if (check.code === null || check.signal) return { outcome: 'failed', reason_code: 'parser_resource_limit' };
      if (check.code !== 0) return { outcome: 'rejected', reason_code: 'pdf_invalid' };
      const parsed = await run(command, ['--json=2', '--json-stream-data=none', '--json-key=qpdf', '--json-key=encrypt', file], limits);
      if (parsed.code === null || parsed.signal) return { outcome: 'failed', reason_code: 'parser_resource_limit' };
      if (parsed.code !== 0) return { outcome: 'rejected', reason_code: 'pdf_invalid' };
      let data;
      try { data = JSON.parse(parsed.stdout); } catch { return { outcome: 'rejected', reason_code: 'pdf_invalid' }; }
      if (data.version !== 2 || typeof data.encrypt?.encrypted !== 'boolean' || !Array.isArray(data.qpdf) || data.qpdf.length !== 2 || data.qpdf[0]?.jsonversion !== 2 || !data.qpdf[1]?.trailer?.value?.['/Root']) return { outcome: 'rejected', reason_code: 'pdf_invalid' };
      if (data.encrypt?.encrypted === true) return { outcome: 'rejected', reason_code: 'pdf_encrypted' };
      const forbidden = new Set(['/JavaScript', '/JS', '/Launch', '/EmbeddedFiles', '/EF', '/RichMedia', '/OpenAction', '/AA', '/XFA', '/AcroForm', '/A', '/Sound', '/Movie', '/Rendition', '/Collection', '/GoToR', '/GoToE', '/URI', '/SubmitForm', '/ResetForm', '/ImportData', '/Filespec', '/3D', '/3DD', '/3DA', '/Annots', '/Annot', '/FileAttachment', '/EmbeddedFile', '/FS', '/OPI', '/Alternates', '/PS', '/PostScript', '/RichMediaContent', '/RichMediaSettings', '/Screen', '/Widget']);
      const stack = [{ node: data, depth: 0 }];
      let count = 0;
      const started = performance.now();
      while (stack.length) {
        const { node, depth } = stack.pop();
        if (++count > 100000 || depth > 64 || performance.now() - started > 1000) return { outcome: 'failed', reason_code: 'parser_complexity_limit' };
        if (typeof node === 'string' && forbidden.has(node.replace(/#([0-9a-f]{2})/gi, (_, hex) => String.fromCharCode(parseInt(hex, 16))))) return { outcome: 'rejected', reason_code: 'pdf_active_content' };
        if (node && typeof node === 'object') {
          for (const [key, value] of Object.entries(node)) {
            if (stack.length > 100000) return { outcome: 'failed', reason_code: 'parser_complexity_limit' };
            stack.push({ node: key, depth: depth + 1 }, { node: value, depth: depth + 1 });
          }
        }
      }
      return { outcome: 'clean' };
      } catch (error) {
        return { outcome: 'failed', reason_code: error.code === 'command_timeout' ? 'parser_timeout' : error.code === 'command_output_limit' ? 'parser_output_limit' : 'parser_unavailable' };
      }
    },
  };
}
