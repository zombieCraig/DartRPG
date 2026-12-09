// Cache names
// Bump these when caching strategy changes; old caches are deleted on activate.
const CACHE_NAME = 'fe-runners-cache-v3';
const ASSETS_CACHE_NAME = 'fe-runners-assets-cache-v3';

// Assets that must be cached for offline use
const CORE_ASSETS = [
  './',
  './index.html',
  './offline.html',
  './main.dart.js',
  './flutter_bootstrap.js',
  './favicon.png',
  './manifest.json',
  './icons/Icon-192.png',
  './icons/Icon-512.png',
  './icons/Icon-maskable-192.png',
  './icons/Icon-maskable-512.png'
];

// Critical data files that must be cached. Flutter web serves bundled assets
// under assets/<asset path>, hence the doubled "assets/assets/".
const CRITICAL_DATA = [
  './assets/assets/data/fe_runners.json',
  './assets/assets/data/custom_oracles.json',
  './assets/assets/data/changelog.json',
  './assets/assets/docs/overview.md',
  './assets/assets/images/sentient_ai/a_glitch.webp',
  './assets/assets/images/sentient_ai/broken_code.webp',
  './assets/assets/images/sentient_ai/the_archivist.webp',
  './assets/assets/images/sentient_ai/the_broken_doll.webp',
  './assets/assets/images/sentient_ai/the_gambler.webp',
  './assets/assets/images/sentient_ai/the_ghost.webp',
  './assets/assets/images/sentient_ai/the_jester.webp',
  './assets/assets/images/sentient_ai/the_puppeteer.webp',
  './assets/assets/images/sentient_ai/the_swarm.webp',
  './assets/assets/images/sentient_ai/the_virus.webp'
];

// Install event - cache core assets and critical data
self.addEventListener('install', (event) => {
  event.waitUntil(
    Promise.all([
      precache(CACHE_NAME, CORE_ASSETS),
      precache(ASSETS_CACHE_NAME, CRITICAL_DATA),
    ])
    .then(() => {
      return self.skipWaiting();
    })
  );
});

// Activate event - clean up old caches and take control
self.addEventListener('activate', (event) => {
  event.waitUntil(
    caches.keys().then((cacheNames) => {
      return Promise.all(
        cacheNames.filter((cacheName) => {
          return cacheName.startsWith('fe-runners-') && 
                 cacheName !== CACHE_NAME &&
                 cacheName !== ASSETS_CACHE_NAME;
        }).map((cacheName) => {
          return caches.delete(cacheName);
        })
      );
    })
    .then(() => {
      return self.clients.claim();
    })
  );
});

// Cache each file independently: cache.addAll rejects on a single 404, which
// would abort the whole install and leave the app without offline support.
function precache(cacheName, urls) {
  return caches.open(cacheName).then((cache) =>
    Promise.all(urls.map((url) => cache.add(url).catch(() => {}))));
}

// Helper function to determine if a request is for an asset
function isAssetRequest(url) {
  return url.includes('/assets/');
}

// Game data (rules, oracles, changelog) lives under assets/assets/data/.
function isGameDataRequest(pathname) {
  return pathname.includes('/assets/assets/data/');
}

// Cache a response only if it is a complete, successful same-origin response.
// Returns the cache-write promise so callers can keep the worker alive for it.
// Never rejects: a failed write (e.g. storage quota exhausted) must not turn
// a good network response into an error.
function cacheResponse(cacheName, request, response) {
  if (request.method !== 'GET' || !response || response.status !== 200 || response.type !== 'basic') {
    return Promise.resolve();
  }
  const copy = response.clone();
  return caches.open(cacheName)
    .then((cache) => cache.put(request, copy))
    .catch(() => {});
}

// Network first, cache fallback. Used for game data so content updates
// (fe_runners.json, changelog) reach users as soon as they are online.
function networkFirst(event, cacheName) {
  const request = event.request;
  return fetch(request)
    .then((response) => {
      event.waitUntil(cacheResponse(cacheName, request, response));
      return response;
    })
    .catch(() => caches.match(request).then((cached) =>
      cached || new Response('Offline content not available', { status: 503 })));
}

// Serve from cache immediately, refresh the cache in the background.
// Used for images and other static assets. The background refresh is
// registered with event.waitUntil so the browser doesn't stop the worker
// before the cache write finishes.
function staleWhileRevalidate(event, cacheName) {
  const request = event.request;
  return caches.match(request).then((cached) => {
    const network = fetch(request).then((response) =>
      cacheResponse(cacheName, request, response).then(() => response));
    if (cached) {
      event.waitUntil(network.catch(() => {}));
      return cached;
    }
    return network.catch(() => new Response('Offline content not available', { status: 503 }));
  });
}

function acceptsHtml(request) {
  const accept = request.headers.get('accept') || '';
  return request.mode === 'navigate' || accept.includes('text/html');
}

self.addEventListener('fetch', (event) => {
  const url = new URL(event.request.url);

  // Only handle same-origin GET requests
  if (url.origin !== self.location.origin || event.request.method !== 'GET') {
    return;
  }

  if (isGameDataRequest(url.pathname)) {
    event.respondWith(networkFirst(event, ASSETS_CACHE_NAME));
    return;
  }

  if (isAssetRequest(url.pathname)) {
    event.respondWith(staleWhileRevalidate(event, ASSETS_CACHE_NAME));
    return;
  }

  // App shell (index.html, main.dart.js, bootstrap): network first so new
  // releases load immediately; fall back to cache, then the offline page.
  event.respondWith(
    fetch(event.request)
      .then((response) => {
        event.waitUntil(cacheResponse(CACHE_NAME, event.request, response));
        return response;
      })
      .catch(() => caches.match(event.request).then((cached) => {
        if (cached) return cached;
        if (acceptsHtml(event.request)) {
          return caches.match('./offline.html').then((offline) =>
            offline || new Response('<html><body><h1>Offline</h1><p>The app is currently offline.</p></body></html>', {
              headers: { 'Content-Type': 'text/html' }
            }));
        }
        return new Response('Offline content not available', { status: 503 });
      }))
  );
});
