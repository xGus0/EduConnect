import { runProcess } from './process.ts';
import { UNAVAILABLE_SCANNER } from './scan.ts';

export function createClamAV(options = {}) {
  const command = options.command ?? 'clamscan';
  const run = options.run ?? runProcess;
  const databaseArgs = options.databaseDir ? [`--database=${options.databaseDir}`] : [];
  return {
    async scan(file) {
      let scanner = UNAVAILABLE_SCANNER;
      try {
        const probe = await run(command, [...databaseArgs, '--version'], { timeoutMs: 5000, maxOutputBytes: 4096 });
        const match = /^ClamAV ([^/\s]+)\/(\d+)\/(.+)$/.exec(probe.stdout.trim());
        if (probe.code !== 0 || !match) throw new Error('scanner_unavailable');
        const definitionsDate = Date.parse(`${match[3]} GMT`);
        const age = (options.now ?? Date.now)() - definitionsDate;
        if (!Number.isFinite(age) || age < -300000 || age > (options.maxDefinitionAgeMs ?? 48 * 60 * 60 * 1000)) throw new Error('scanner_unavailable');
        scanner = { engine: 'clamav', version: match[1], definitions: `${match[2]}/${match[3]}` };
        const result = await run(command, [...databaseArgs, '--no-summary', '--stdout', '--infected', '--alert-exceeds-max=yes', '--max-filesize=21M', '--max-scansize=100M', '--max-recursion=16', '--max-files=1000', '--', file], { timeoutMs: options.timeoutMs ?? 60000, maxOutputBytes: 16384 });
        if (result.code === 0) return { outcome: 'clean', scanner };
        if (result.code === 1) return { outcome: 'rejected', reason_code: 'malware', scanner };
        return { outcome: 'failed', reason_code: 'scanner_error', scanner };
      } catch (error) { return { outcome: 'failed', reason_code: error.code === 'command_timeout' ? 'scanner_timeout' : 'scanner_unavailable', scanner }; }
    },
  };
}
