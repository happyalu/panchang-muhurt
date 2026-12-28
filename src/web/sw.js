// Keeps a copy of the app, and opens it from that copy, so that a slow or
// missing connection does not hold it up. The copy is updated after the app
// has opened: a new version shows the next time.

// Change this name together with this file: the old copy is then replaced.
const CACHE = "app-2";
const FILES = [
  "./", "style.css", "vue.js", "tz-lookup.js", "app.js", "webui.js", "worker.js", "engine.wasm",
  "manifest.webmanifest", "icon-192.png", "icon-512.png",
];
// In milliseconds. Old and new files do not work together, so the copy is left
// alone while the page is still loading from it.
const UPDATE_DELAY = 3000;

// Replaces all files or, if any of them fails, none. Asks the server whether a
// file has changed, instead of trusting the browser's own cache.
const saveCopy = async () =>
  (await caches.open(CACHE)).addAll(FILES.map((url) => new Request(url, { cache: "no-cache" })));

const updateCopy = async () => {
  await new Promise((resolve) => setTimeout(resolve, UPDATE_DELAY));
  await saveCopy().catch((error) => console.warn("Not updated:", error));
};

self.addEventListener("install", (event) => event.waitUntil(saveCopy().then(() => self.skipWaiting())));

self.addEventListener("activate", (event) => event.waitUntil(removeOldCopies().then(() => self.clients.claim())));

async function removeOldCopies() {
  const names = await caches.keys();
  // The worker keeps the ephemeris in a cache of its own.
  await Promise.all(names.filter((name) => /^app\b/.test(name) && name !== CACHE).map((name) => caches.delete(name)));
}

self.addEventListener("fetch", (event) => {
  const { request } = event;
  const url = new URL(request.url);
  // Place search and the ephemeris download are left alone.
  if (request.method !== "GET" || url.origin !== location.origin) return;
  event.respondWith(fromCopyOrNetwork(request, url));
  if (request.mode === "navigate") event.waitUntil(updateCopy());
});

async function fromCopyOrNetwork(request, url) {
  // The page can also be opened as index.html.
  const savedAs = url.pathname.endsWith("/index.html") ? "./" : request.url;
  const saved = await (await caches.open(CACHE)).match(savedAs, { ignoreSearch: true });
  return saved ?? fetch(request);
}
