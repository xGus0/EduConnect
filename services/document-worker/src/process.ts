import { spawn } from 'node:child_process';

export class WorkerError extends Error {
  constructor(code) { super(code); this.name = 'WorkerError'; this.code = code; }
}

export function commandSpec(command, args, options = {}, platform = process.platform) {
  if (options.cpuSeconds !== undefined) {
    if (platform !== 'linux') throw new WorkerError('sandbox_unavailable');
    return { command: '/usr/bin/prlimit', args: [`--cpu=${options.cpuSeconds}:${options.cpuSeconds + 1}`, ...(options.memoryBytes ? [`--as=${options.memoryBytes}`] : []), '--', command, ...args] };
  }
  return { command, args };
}

export function runProcess(command, args, options = {}) {
  return new Promise((resolve, reject) => {
    const spec = commandSpec(command, args, options);
    const env = {};
    for (const key of ['PATH', 'SystemRoot', 'SYSTEMROOT', 'WINDIR', 'SystemDrive', 'TMPDIR', 'TEMP', 'TMP', 'LANG', 'LC_ALL', 'TZ']) if (process.env[key] !== undefined) env[key] = process.env[key];
    const child = spawn(spec.command, spec.args, { shell: false, windowsHide: true, env, stdio: ['ignore', 'pipe', 'pipe'] });
    let stdout = '';
    let stderr = '';
    let failure = null;
    const timer = setTimeout(() => { failure = new WorkerError('command_timeout'); child.kill('SIGKILL'); }, options.timeoutMs ?? 30000);
    let outputBytes = 0;
    const collect = (bytes, target) => {
      outputBytes += bytes.length;
      if (outputBytes > (options.maxOutputBytes ?? 256 * 1024)) {
        failure ??= new WorkerError('command_output_limit'); child.kill('SIGKILL'); return;
      }
      if (target === 'stdout') stdout += bytes.toString('utf8'); else stderr += bytes.toString('utf8');
    };
    child.stdout.on('data', bytes => collect(bytes, 'stdout'));
    child.stderr.on('data', bytes => collect(bytes, 'stderr'));
    child.once('error', () => { clearTimeout(timer); reject(new WorkerError('command_unavailable')); });
    child.once('close', (code, signal) => { clearTimeout(timer); if (failure) reject(failure); else resolve({ code, signal, stdout, stderr }); });
  });
}
