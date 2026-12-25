import { runProcess } from './process.ts';

export async function updateDefinitions(options) {
  try {
  const result = await (options.run ?? runProcess)(options.command ?? 'freshclam', ['--stdout', '--no-dns', `--datadir=${options.databaseDir}`, `--config-file=${options.configFile}`], { timeoutMs: 180000, maxOutputBytes: 16384 });
  return result.code === 0 ? { updated: true } : { updated: false, reason_code: 'definitions_unavailable' };
  } catch { return { updated: false, reason_code: 'definitions_unavailable' }; }
}
