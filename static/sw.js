var CACHE_NAME = 'eyeguard-v1';
var SHELL_ASSETS = [
  '/',
  '/assets/logo.jpeg',
  '/assets/icon-192.png',
  '/assets/icon-512.png',
  '/assets/fonts/cairo-arabic.woff2',
  '/assets/fonts/cairo-latin.woff2',
  '/manifest.json'
];

// Install: pre-cache the app shell
self.addEventListener('install', function(event) {
  event.waitUntil(
    caches.open(CACHE_NAME).then(function(cache) {
      return cache.addAll(SHELL_ASSETS);
    })
  );
  self.skipWaiting();
});

// Activate: clean old caches
self.addEventListener('activate', function(event) {
  event.waitUntil(
    caches.keys().then(function(keys) {
      return Promise.all(
        keys.filter(function(k) { return k !== CACHE_NAME; })
            .map(function(k) { return caches.delete(k); })
      );
    })
  );
  self.clients.claim();
});

// Fetch strategy
self.addEventListener('fetch', function(event) {
  var url = new URL(event.request.url);

  // API calls and stream: always network, never cache
  if (url.pathname.startsWith('/api/')) {
    return;
  }

  // Shell assets: cache-first, fallback to network
  event.respondWith(
    caches.match(event.request).then(function(cached) {
      if (cached) return cached;
      return fetch(event.request).then(function(response) {
        if (response.ok && event.request.method === 'GET') {
          var clone = response.clone();
          caches.open(CACHE_NAME).then(function(cache) {
            cache.put(event.request, clone);
          });
        }
        return response;
      });
    }).catch(function() {
      if (event.request.mode === 'navigate') {
        return caches.match('/');
      }
    })
  );
});
