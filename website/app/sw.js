const CACHE_NAME = 'muxis-pwa-v35';
const APP_SHELL_ASSETS = [
  './',
  './index.html',
  './app.css',
  './app.js',
  './manifest.webmanifest',
  '../js/liquid_stage.js',
  './fonts/sonder-sans.black.otf',
  './fonts/modeka.otf',
  './fonts/montserrat.regular.ttf',
  './fonts/montserrat.medium.ttf',
  './fonts/montserrat.semibold.ttf',
  './fonts/montserrat.bold.ttf',
  './fonts/montserrat.extrabold.ttf',
  './fonts/arkhip.regular.ttf',
  './fonts/munich-sans.ttf',
  './fonts/coco-gothic.regular.ttf',
  './fonts/coco-gothic.bold.otf',
  './icons/apple-touch-icon.png',
  './icons/icon-192.png',
  './icons/icon-512.png',
  '../assets/muxis_mark.png',
  '../assets/muxis_mark_square.png',
  '../assets/muxis_app_icon.png',
  '../assets/a_leaf_mark.svg',
  '../assets/a_leaf_org_logo.svg'
];

self.addEventListener('install', (event) => {
  event.waitUntil(
    caches.open(CACHE_NAME).then((cache) => cache.addAll(APP_SHELL_ASSETS)).then(() => self.skipWaiting())
  );
});

self.addEventListener('activate', (event) => {
  event.waitUntil(
    caches.keys().then((keys) =>
      Promise.all(keys.filter((k) => k !== CACHE_NAME).map((k) => caches.delete(k)))
    ).then(() => self.clients.claim())
  );
});

self.addEventListener('fetch', (event) => {
  if (event.request.method !== 'GET') return;
  const reqUrl = new URL(event.request.url);
  if (reqUrl.origin !== self.location.origin) return;
  if (!reqUrl.pathname.includes('/app/') && !reqUrl.pathname.includes('/assets/') && !reqUrl.pathname.includes('/js/liquid_stage.js')) return;

  event.respondWith(
    fetch(event.request)
      .then((res) => {
        if (res && res.ok) {
          const clone = res.clone();
          caches.open(CACHE_NAME).then((c) => c.put(event.request, clone));
        }
        return res;
      })
      .catch(() => caches.match(event.request).then((cached) => cached || caches.match('./index.html')))
  );
});
