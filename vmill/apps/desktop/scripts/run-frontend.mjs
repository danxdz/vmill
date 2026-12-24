// Keep esbuild temporary files inside this portable application.
// Some Windows profiles deny deletion of esbuild files in the shared TEMP folder.
import { mkdirSync } from 'node:fs';
import { spawn } from 'node:child_process';
import { createRequire } from 'node:module';
import { fileURLToPath } from 'node:url';
import path from 'node:path';

const require = createRequire(import.meta.url);
const desktop = fileURLToPath(new URL('../', import.meta.url));
const temp = path.join(desktop, '.build-temp');
mkdirSync(temp, { recursive: true });
const env = { ...process.env, TEMP: temp, TMP: temp, TMPDIR: temp };

function run(module, args) {
  return new Promise((resolve, reject) => {
    const child = spawn(process.execPath, [(module === 'vite/bin/vite.js' ? path.join(path.dirname(require.resolve('vite/package.json')), 'bin/vite.js') : require.resolve(module)), ...args], {
      cwd: desktop, env, stdio: 'inherit',
    });
    child.on('error', reject);
    child.on('close', (code) => resolve(code ?? 1));
  });
}

const mode = process.argv[2];
const extra = process.argv.slice(3);
if (mode === 'build') {
  const check = await run('typescript/bin/tsc', ['--noEmit']);
  process.exitCode = check || await run('vite/bin/vite.js', ['build', ...extra]);
} else if (mode === 'dev' || mode === 'preview') {
  const args = mode === 'dev'
    ? ['--host', '127.0.0.1', '--port', '1420', '--strictPort']
    : ['preview', '--host', '127.0.0.1'];
  process.exitCode = await run('vite/bin/vite.js', [...args, ...extra]);
} else {
  console.error('Expected build, dev or preview.');
  process.exitCode = 1;
}
