// Cache names
// Bump these when caching strategy changes; old caches are deleted on activate.
const CACHE_NAME = 'fe-runners-cache-v2';
const ASSETS_CACHE_NAME = 'fe-runners-assets-cache-v2';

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

// Critical data files that must be cached
const CRITICAL_DATA = [
  './assets/data/fe_runners.json',
  './assets/data/custom_oracles.json',
  './assets/data/changelog.json',
  './assets/docs/overview.md',
  './assets/images/sentient_ai/a_glitch.webp',
  './assets/images/sentient_ai/broken_code.webp',
  './assets/images/sentient_ai/the_archivist.webp',
  './assets/images/sentient_ai/the_broken_doll.webp',
  './assets/images/sentient_ai/the_gambler.webp',
  './assets/images/sentient_ai/the_ghost.webp',
  './assets/images/sentient_ai/the_jester.webp',
  './assets/images/sentient_ai/the_puppeteer.webp',
  './assets/images/sentient_ai/the_swarm.webp',
  './assets/images/sentient_ai/the_virus.webp'
];

// Install event - cache core assets and critical data
self.addEventListener('install', (event) => {
  event.waitUntil(
    Promise.all([
      // Cache core assets
      caches.open(CACHE_NAME).then((cache) => {
        return cache.addAll(CORE_ASSETS);
      }),
      
      // Cache critical data files
      caches.open(ASSETS_CACHE_NAME).then((cache) => {
        return cache.addAll(CRITICAL_DATA);
      })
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

// Helper function to determine if a request is for an asset
function isAssetRequest(url) {
  return url.includes('/assets/');
}

// Helper function to determine if a request is for a critical data file
function isCriticalDataRequest(url) {
  return CRITICAL_DATA.some(path => url.includes(path));
}

// Cache a response only if it is a complete, successful same-origin response.
function cacheResponse(cacheName, request, response) {
  if (request.method !== 'GET' || !response || response.status !== 200 || response.type !== 'basic') {
    return;
  }
  const copy = response.clone();
  caches.open(cacheName).then((cache) => cache.put(request, copy));
}

// Network first, cache fallback. Used for game data so content updates
// (fe_runners.json, changelog) reach users as soon as they are online.
function networkFirst(request, cacheName) {
  return fetch(request)
    .then((response) => {
      cacheResponse(cacheName, request, response);
      return response;
    })
    .catch(() => caches.match(request).then((cached) =>
      cached || new Response('Offline content not available', { status: 503 })));
}

// Serve from cache immediately, refresh the cache in the background.
// Used for images and other static assets.
function staleWhileRevalidate(request, cacheName) {
  return caches.match(request).then((cached) => {
    const network = fetch(request)
      .then((response) => {
        cacheResponse(cacheName, request, response);
        return response;
      })
      .catch(() => cached || new Response('Offline content not available', { status: 503 }));
    return cached || network;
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

  if (isCriticalDataRequest(url.pathname) && url.pathname.includes('/assets/data/')) {
    event.respondWith(networkFirst(event.request, ASSETS_CACHE_NAME));
    return;
  }

  if (isAssetRequest(url.pathname)) {
    event.respondWith(staleWhileRevalidate(event.request, ASSETS_CACHE_NAME));
    return;
  }

  // App shell (index.html, main.dart.js, bootstrap): network first so new
  // releases load immediately; fall back to cache, then the offline page.
  event.respondWith(
    fetch(event.request)
      .then((response) => {
        cacheResponse(CACHE_NAME, event.request, response);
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
