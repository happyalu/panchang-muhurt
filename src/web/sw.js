// Keeps a copy of the app so that it opens without a connection. Files come
// from the network when possible, so an update needs no version number here.
const CACHE = "app";
const FILES = [
  "./", "style.css", "vue.js", "tz-lookup.js", "app.js", "webui.js", "worker.js", "engine.wasm",
  "manifest.webmanifest", "icon-192.png", "icon-512.png",
];

// Ask the server whether a file has changed, instead of trusting the browser's
// own cache: old and new files do not work together.
const download = (url) => new Request(url, { cache: "no-cache" });

// Replaces all files or, if any of them fails, none.
const saveCopy = async () => (await caches.open(CACHE)).addAll(FILES.map(download));

self.addEventListener("install", (event) => event.waitUntil(saveCopy().then(() => self.skipWaiting())));

self.addEventListener("activate", (event) => event.waitUntil(self.clients.claim()));

self.addEventListener("fetch", (event) => {
  const { request } = event;
  // Place search and the ephemeris download are left alone.
  if (request.method !== "GET" || new URL(request.url).origin !== location.origin) return;
  const opening = request.mode === "navigate";
  // The page can also be opened as index.html.
  event.respondWith(fromNetworkOrCopy(request.url, opening ? "./" : request.url));
  if (opening) event.waitUntil(saveCopy().catch(() => {}));
});

async function fromNetworkOrCopy(url, savedAs) {
  try {
    return await fetch(download(url));
  } catch (error) {
    const saved = await caches.match(savedAs, { ignoreSearch: true });
    if (saved) return saved;
    throw error;
  }
}
