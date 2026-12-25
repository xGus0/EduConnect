import { checkHealth } from './health.ts';
import { startWorker } from './runtime.ts';

const flags = process.argv.slice(2);
if (flags.length > 1 || flags.some(flag => !['--check', '--once'].includes(flag))) {
  console.log(JSON.stringify({ event: 'worker_error', reason_code: 'arguments_invalid' }));
  process.exitCode = 1;
} else if (process.argv.includes('--check')) {
  const health = await checkHealth({ clamav: { command: process.env.CLAMSCAN_PATH ?? 'clamscan' }, pdf: { command: process.env.QPDF_PATH ?? 'qpdf' } });
  console.log(JSON.stringify(health));
  process.exitCode = health.ready ? 0 : 1;
} else {
  const controller = new AbortController();
  process.once('SIGTERM', () => controller.abort());
  process.once('SIGINT', () => controller.abort());
  const result = await startWorker({ once: process.argv.includes('--once'), signal: controller.signal });
  process.exitCode = result.exitCode;
}
