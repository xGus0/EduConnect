'use strict';

// Filled only by scripts/prepare_pwa.py after Flutter has emitted the release.
// An unprepared template is intentionally not a usable service worker.
const BUILD_ID = '__EDUCONNECT_BUILD_ID__';
const RESOURCES = __EDUCONNECT_RESOURCES__;
const CACHE_PREFIX = 'educonnect-shell-';
const CACHE_NAME = CACHE_PREFIX + BUILD_ID;
const STATIC_URLS = new Map(RESOURCES.map(resource => [
  new URL(resource.url, self.registration.scope).href, resource,
]));

function staticRequest(resource) {
  // Pages redirects index.html to the scope root. Fetch that exact canonical
  // URL instead of following redirects; keep the HTML integrity check intact.
  const path = resource.url === 'index.html' ? './' : resource.url;
  return new Request(new URL(path, self.registration.scope), {
    credentials: 'omit', cache: 'reload', redirect: 'error',
    integrity: resource.integrity,
  });
}

self.addEventListener('install', event => {
  event.waitUntil((async () => {
    const existed = await caches.has(CACHE_NAME);
    const cache = await caches.open(CACHE_NAME);
    try {
      for (const resource of RESOURCES) {
        const key = new URL(resource.url, self.registration.scope).href;
        if (await cache.match(key)) continue;
        const response = await fetch(staticRequest(resource));
        if (!response.ok) throw new Error('App shell download failed');
        await cache.put(key, response);
      }
    } catch (error) {
      // A partial download must not become the next active application.
      if (!existed) await caches.delete(CACHE_NAME);
      throw error;
    }
  })());
});

self.addEventListener('message', event => {
  if (event.data && event.data.type === 'ACTIVATE_UPDATE') {
    event.waitUntil(self.skipWaiting());
  }
});

self.addEventListener('activate', event => {
  // By default wait until old windows close. The explicit update button can
  // activate earlier; its client reloads only after user consent.
  event.waitUntil((async () => {
    const legacy = new Set(['flutter-app-cache', 'flutter-temp-cache', 'flutter-app-manifest']);
    for (const name of await caches.keys()) {
      if ((name.startsWith(CACHE_PREFIX) && name !== CACHE_NAME) || legacy.has(name)) {
        await caches.delete(name);
      }
    }
    await self.clients.claim();
  })());
});

self.addEventListener('fetch', event => {
  const request = event.request;
  // Never see backend responses, session-bearing requests, arbitrary URLs or
  // query strings. Only the exact public static files in this build qualify.
  if (request.method !== 'GET' || request.headers.has('authorization')) return;
  let url = request.url;
  if (request.mode === 'navigate') {
    // Flutter routes live in the fragment, which Chromium may retain on a
    // navigation request. Only strip that fragment; query-bearing URLs remain
    // excluded so OAuth/session URLs never enter the static cache.
    const navigationUrl = new URL(url);
    navigationUrl.hash = '';
    if (navigationUrl.href === self.registration.scope) {
      url = new URL('index.html', self.registration.scope).href;
    }
  }
  const resource = STATIC_URLS.get(url);
  if (!resource) return;
  event.respondWith((async () => {
    const cache = await caches.open(CACHE_NAME);
    return await cache.match(url) || fetch(staticRequest(resource));
  })());
});
