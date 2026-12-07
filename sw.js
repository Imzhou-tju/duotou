/* 多投 · 静态壳 Service Worker（Stale-While-Revalidate）
 * 仅对白名单同源静态壳文件启用缓存，绝不拦截含鉴权头或 API / Storage 路径请求，
 * 即使反代挂在同源路径下也杜绝跨账号响应串缓存。
 */
const CACHE = 'duotou-shell-20261207-1';
const SHELL = [
  './',
  './index.html',
  './style.css?v=20261207-1',
  './config.js',
  './vendor/supabase-js.js',
  './app.js?v=20261207-1',
  './icon.svg',
  './manifest.webmanifest',
];
const API_PREFIXES = ['/rest/', '/auth/', '/storage/', '/realtime/', '/functions/'];

function getShellUrlSet() {
  return new Set(SHELL.map((p) => new URL(p, self.registration.scope).href));
}

self.addEventListener('install', (event) => {
  event.waitUntil(
    caches.open(CACHE)
      .then((c) => c.addAll(SHELL).catch(() => {}))
      .then(() => self.skipWaiting())
  );
});

self.addEventListener('activate', (event) => {
  event.waitUntil(
    caches.keys()
      .then((keys) => Promise.all(keys.filter((k) => k !== CACHE).map((k) => caches.delete(k))))
      .then(() => self.clients.claim())
  );
});

self.addEventListener('fetch', (event) => {
  const req = event.request;
  if (req.method !== 'GET') return;
  const url = new URL(req.url);
  // 跨源、sw.js 自身、带鉴权头或 API 路径一律放行直连，绝不写入 CacheStorage
  if (url.origin !== self.location.origin || url.pathname.endsWith('/sw.js')) return;
  if (req.headers.has('authorization') || req.headers.has('apikey')) return;
  if (API_PREFIXES.some((p) => url.pathname.includes(p))) return;

  const isNav = req.mode === 'navigate';
  const cacheKey = isNav ? new URL('./index.html', self.registration.scope).href : url.href;
  // 仅白名单静态壳允许命中与写入缓存，避免未知同源接口响应被误缓存
  if (!isNav && !getShellUrlSet().has(cacheKey)) return;

  event.respondWith((async () => {
    const cache = await caches.open(CACHE);
    const cached = await cache.match(cacheKey);

    const networkPromise = fetch(isNav ? cacheKey : req, { cache: 'no-cache' })
      .then((res) => {
        if (res && res.ok && res.type === 'basic') {
          cache.put(cacheKey, res.clone()).catch(() => {});
        }
        return res;
      })
      .catch(() => null);

    if (cached) {
      event.waitUntil(networkPromise);
      return cached;
    }
    const fresh = await networkPromise;
    return fresh || Response.error();
  })());
});
