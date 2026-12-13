// Artist Marketplace service worker: makes the app open and run offline.
// Bump VERSION whenever you change any file other than index.html.
const VERSION = 'am-v4';
const SHELL = [
  './', './index.html', './manifest.webmanifest',
  './fonts/archivo-latin.woff2', './vendor/supabase-2.120.0.js',
  './icons/icon.svg', './icons/icon-192.png', './icons/icon-512.png',
  './icons/apple-touch-icon.png', './icons/favicon-32.png'
];

self.addEventListener('install', e => {
  e.waitUntil(caches.open(VERSION).then(c => c.addAll(SHELL)).then(() => self.skipWaiting()));
});

self.addEventListener('activate', e => {
  e.waitUntil(
    caches.keys()
      .then(keys => Promise.all(keys.filter(k => k !== VERSION).map(k => caches.delete(k))))
      .then(() => self.clients.claim())
  );
});

self.addEventListener('fetch', e => {
  const req = e.request;
  // Only the app's own files are cached; live market data from Supabase always goes to the network.
  if (req.method !== 'GET' || new URL(req.url).origin !== location.origin) return;

  // The page itself: try the network first so updates arrive, fall back to the cached copy offline.
  if (req.mode === 'navigate') {
    e.respondWith(
      fetch(req)
        .then(res => {
          if (res.ok) { const copy = res.clone(); caches.open(VERSION).then(c => c.put('./index.html', copy)); }
          return res;
        })
        .catch(() => caches.match('./index.html'))
    );
    return;
  }

  // Fonts, icons and the manifest: serve from the cache, fetch if missing.
  e.respondWith(caches.match(req).then(hit => hit || fetch(req)));
});
