// Run: node --test app/test/pwa_worker_test.js (no packages or network).
const { test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const crypto = require('node:crypto');

const scope = 'https://educonnect.test/';
const assets = {'index.html': '<html>shell</html>', 'main.dart.js': 'app-v1',
  'canvaskit/canvaskit.wasm': 'renderer-v1', 'assets/fonts/fallback/Roboto-Regular.ttf': 'font-v1'};
function harness({build = 'v1', files = assets, fail = null, shared = new Map(), canonicalIndex = false} = {}) {
  const handlers = new Map();
  const fetches = [];
  const resources = Object.entries(files).map(([url, body]) => ({url, bytes: Buffer.byteLength(body),
    integrity: 'sha256-' + crypto.createHash('sha256').update(body).digest('base64')}));
  const caches = {
    has: async (name) => shared.has(name),
    keys: async () => [...shared.keys()],
    delete: async (name) => shared.delete(name),
    open: async (name) => {
      if (!shared.has(name)) shared.set(name, new Map());
      const entries = shared.get(name);
      return {
        put: async (request, response) => entries.set(typeof request === 'string' ? request : request.url, response.clone()),
        match: async (request) => entries.get(typeof request === 'string' ? request : request.url)?.clone(),
        keys: async () => [...entries.keys()].map(url => new Request(url)),
      };
    },
  };
  let skipWaiting = 0;
  let claimed = 0;
  const source = fs.readFileSync(path.join(__dirname, '../web/sw.js'), 'utf8')
    .replace('__EDUCONNECT_BUILD_ID__', build)
    .replace('__EDUCONNECT_RESOURCES__', JSON.stringify(resources));
  vm.runInNewContext(source, {
    self: {registration: {scope}, location: {origin: new URL(scope).origin},
      addEventListener: (kind, handler) => handlers.set(kind, handler),
      skipWaiting: async () => { skipWaiting++; }, clients: {claim: async () => { claimed++; }}},
    URL, Request, Response, caches, console,
    fetch: async (request) => {
      fetches.push(request);
      const requestedPath = request.url.slice(scope.length);
      if (canonicalIndex && requestedPath === 'index.html') {
        throw new Error('Synthetic Pages 308 blocked by redirect:error');
      }
      const relative = requestedPath || 'index.html';
      if (relative === fail) throw new Error('Synthetic unavailable static asset');
      assert.ok(relative in files, 'fetch outside static allowlist');
      assert.equal(request.credentials, 'omit');
      assert.equal(request.cache, 'reload');
      assert.equal(request.redirect, 'error');
      assert.equal(request.integrity, resources.find(item => item.url === relative).integrity);
      return new Response(files[relative], {status: 200});
    },
  });
  return {
    shared, fetches,
    skipWaiting: () => skipWaiting, claimed: () => claimed,
    run: async (kind) => {
      assert.ok(handlers.has(kind), `Missing ${kind} service worker behavior`);
      let completion;
      handlers.get(kind)({waitUntil: promise => { completion = promise; }});
      await completion;
    },
    request: async (url, {method = 'GET', mode = 'cors', headers = {}} = {}) => {
      assert.ok(handlers.has('fetch'), 'Missing offline fetch handler');
      let result;
      handlers.get('fetch')({request: {url, method, mode, headers: new Headers(headers)},
        respondWith: promise => { result = Promise.resolve(promise); }});
      return result;
    },
  };
}

test('updates wait for old clients and activate a complete build before scoped cleanup', async () => {
  const shared = new Map([['unrelated-app-cache', new Map()], ['flutter-app-cache', new Map()],
    ['flutter-temp-cache', new Map()], ['flutter-app-manifest', new Map()]]);
  const oldWorker = harness({build: 'v1', shared});
  await oldWorker.run('install');
  const files = {...assets, 'main.dart.js': 'app-v2'};
  const nextWorker = harness({build: 'v2', files, shared});
  await nextWorker.run('install');
  assert.equal(nextWorker.skipWaiting(), 0, 'Never replace a running app/form');
  assert.equal(shared.has('educonnect-shell-v1'), true, 'Retain active cache while waiting');
  await nextWorker.run('activate');
  assert.equal(shared.has('educonnect-shell-v1'), false);
  assert.equal(shared.has('unrelated-app-cache'), true);
  for (const name of ['flutter-app-cache', 'flutter-temp-cache', 'flutter-app-manifest']) {
    assert.equal(shared.has(name), false);
  }
  assert.equal(await (await nextWorker.request(scope + 'main.dart.js')).text(), 'app-v2');
});

test('failed update preserves the active build and removes incomplete cache', async () => {
  const shared = new Map();
  const oldWorker = harness({build: 'v1', shared});
  await oldWorker.run('install');
  await oldWorker.run('activate');
  const nextWorker = harness({build: 'v2', shared, fail: 'main.dart.js'});
  await assert.rejects(() => nextWorker.run('install'), /unavailable static asset/);
  assert.equal(shared.has('educonnect-shell-v2'), false);
  assert.equal(await (await oldWorker.request(scope + 'main.dart.js')).text(), assets['main.dart.js']);
});

test('never intercepts auth, API, POST, cross-origin, unknown or query requests', async () => {
  const worker = harness();
  await worker.run('install');
  const cases = [
    [scope + 'main.dart.js', {headers: {Authorization: 'test-only-not-a-token'}}],
    [scope + 'main.dart.js', {method: 'POST'}],
    [scope + 'api/session', {}],
    [scope + 'functions/v1/activate', {method: 'POST'}],
    ['https://backend.test/main.dart.js', {}],
    [scope + 'main.dart.js?token=never-cache', {}],
    [scope + '?code=never-cache', {mode: 'navigate'}],
    [scope + 'private-document.pdf', {mode: 'navigate'}],
    [scope + 'assets/unknown.png', {}],
  ];
  for (const [url, options] of cases) {
    assert.equal(await worker.request(url, options), undefined, `Intercepted ${url}`);
  }
  assert.equal(worker.fetches.length, Object.keys(assets).length);
});

test('serves the app shell for Flutter hash-route navigation without caching tokens', async () => {
  const worker = harness();
  await worker.run('install');
  const response = await worker.request(scope + '#/activate', {mode: 'navigate'});
  assert.ok(response, 'Hash route reload must use the cached shell');
  assert.equal(await response.text(), assets['index.html']);
  assert.equal(await worker.request(scope + '?token=secret#/activate', {mode: 'navigate'}), undefined);
});

test('installs on Pages without following the canonical index redirect', async () => {
  const worker = harness({canonicalIndex: true});
  await worker.run('install');
  await worker.run('activate');
  assert.ok(worker.fetches.some(request => request.url === scope), 'Fetch the shell at its canonical root URL');
  assert.ok(worker.fetches.every(request => request.url !== scope + 'index.html'));
  const count = worker.fetches.length;
  for (const url of [scope, scope + '#/activate', scope + 'index.html']) {
    const response = await worker.request(url, {mode: 'navigate'});
    assert.equal(await response.text(), assets['index.html']);
  }
  assert.equal(worker.fetches.length, count, 'Navigation uses the cached shell, not a redirect');
});

test('installs the whole hashed shell and serves it without runtime network', async () => {
  const worker = harness();
  await worker.run('install');
  await worker.run('activate');
  assert.equal(worker.claimed(), 1);
  assert.equal(worker.fetches.length, Object.keys(assets).length);
  const root = await worker.request(scope, {mode: 'navigate'});
  assert.equal(await root.text(), assets['index.html']);
  for (const [name, content] of Object.entries(assets)) {
    assert.equal(await (await worker.request(scope + name)).text(), content);
  }
  assert.equal(worker.fetches.length, Object.keys(assets).length);
});
