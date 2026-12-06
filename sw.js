/* 多投 · 静态壳 Service Worker（Stale-While-Revalidate）
 * 只缓存同源静态壳文件，绝不拦截 Supabase API / Storage 跨源请求。
 * 手机下拉刷新时从本地 CacheStorage 毫秒级返回静态资源，同时后台静默拉取新版供下次生效。
 */
const CACHE = 'duotou-shell-20261206-4';
const SHELL = [
  './',
  './index.html',
  './style.css?v=20261206-4',
  './config.js',
  './vendor/supabase-js.js',
  './app.js?v=20261206-4',
  './icon.svg',
  './manifest.webmanifest',
];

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
  // 仅处理同源静态资源，跨源（Supabase / CDN 等）与 sw.js 自身完全放行直连
  if (url.origin !== self.location.origin || url.pathname.endsWith('/sw.js')) return;

  const isNav = req.mode === 'navigate';
  const cacheKey = isNav ? new URL('./index.html', self.registration.scope).href : req.url;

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
