// Stands in for the script that the desktop version gets from webui: provides
// the same two functions, but runs the engine in a worker in this page.
(() => {
  window.isWebVersion = true;

  const addLink = (rel, href) => document.head.append(Object.assign(document.createElement("link"), { rel, href }));
  addLink("manifest", "manifest.webmanifest");
  addLink("icon", "icon-192.png");
  addLink("apple-touch-icon", "icon-192.png");
  navigator.serviceWorker?.register("sw.js").catch((error) => console.warn("Offline use is not available:", error));

  const worker = new Worker("worker.js");
  const pending = new Map();
  let nextId = 0;

  worker.onmessage = ({ data }) => {
    const { resolve, reject } = pending.get(data.id);
    pending.delete(data.id);
    if (data.error) reject(new Error(data.error));
    else resolve(data.result);
  };
  worker.onerror = (event) => {
    for (const { reject } of pending.values()) reject(new Error(event.message));
    pending.clear();
  };

  const call = (name, arg) =>
    new Promise((resolve, reject) => {
      const id = nextId++;
      pending.set(id, { resolve, reject });
      worker.postMessage({ id, name, arg });
    });

  window.getPanchanga = (json) => call("getPanchanga", json);
  window.isSwiephAvailable = () => call("isSwiephAvailable");
})();
