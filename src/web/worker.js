// Runs engine.wasm. The engine reads its data with ordinary C file calls,
// which arrive here as WASI calls and are answered from memory.

// Moon and planets, 1800 to 2399, from the same commit as in build.zig.zon.
// They are downloaded once, checked, and then kept on the device.
const EPHE_COMMIT = "3729404271ed525b82f517c7dabcd1a25cd6e644";
const EPHE_SOURCES = [
  `https://raw.githubusercontent.com/aloistr/swisseph/${EPHE_COMMIT}/ephe/`,
  `https://cdn.jsdelivr.net/gh/aloistr/swisseph@${EPHE_COMMIT}/ephe/`,
];
const EPHE_FILES = {
  "semo_18.se1": "sha256-7PpU2/W8C1qbw+BO0oYpqCHphiXqyuOPQHBZO7oOKYA=",
  "sepl_18.se1": "sha256-C35Bbjwb6eag3R1xHa5/doV5Og598T92NjpJPcJ7bqE=",
};
// In milliseconds. The engine starts without the data if it takes longer than
// EPHE_WAIT; the download carries on, so the data is there for the next request.
const EPHE_WAIT = 15000;
const EPHE_TIMEOUT = 120000; // For each source.
const EPHE_CACHE = `ephemeris-${EPHE_COMMIT}`;

const OK = 0, EBADF = 8, EINVAL = 28, ENOENT = 44, ENOSYS = 52;
const ROOT_FD = 3;

const files = new Map(); // path -> Uint8Array
const open = new Map(); // fd -> { data, pos }
let nextFd = ROOT_FD + 1;
let memory;

const view = () => new DataView(memory.buffer);
const bytes = (ptr, len) => new Uint8Array(memory.buffer, ptr, len);

function writeStat(ptr, type, rights) {
  bytes(ptr, 24).fill(0);
  view().setUint8(ptr, type);
  view().setBigUint64(ptr + 8, rights, true);
  view().setBigUint64(ptr + 16, rights, true);
}

const wasi = {
  environ_sizes_get(countPtr, sizePtr) {
    view().setUint32(countPtr, 0, true);
    view().setUint32(sizePtr, 0, true);
    return OK;
  },
  environ_get: () => OK,
  clock_time_get(_id, _precision, ptr) {
    view().setBigUint64(ptr, BigInt(Date.now()) * 1000000n, true);
    return OK;
  },
  random_get(ptr, len) {
    crypto.getRandomValues(bytes(ptr, len));
    return OK;
  },
  // One directory, "/", is visible to the engine.
  fd_prestat_get(fd, ptr) {
    if (fd !== ROOT_FD) return EBADF;
    view().setUint32(ptr, 0, true);
    view().setUint32(ptr + 4, 1, true);
    return OK;
  },
  fd_prestat_dir_name(fd, ptr, _len) {
    if (fd !== ROOT_FD) return EBADF;
    bytes(ptr, 1)[0] = "/".charCodeAt(0);
    return OK;
  },
  fd_fdstat_get(fd, ptr) {
    if (fd === ROOT_FD) writeStat(ptr, 3, ~0n & 0xffffffffffffffffn);
    else if (open.has(fd)) writeStat(ptr, 4, ~0n & 0xffffffffffffffffn);
    else if (fd < ROOT_FD) writeStat(ptr, 2, ~0n & 0xffffffffffffffffn);
    else return EBADF;
    return OK;
  },
  path_open(_dir, _dirFlags, pathPtr, pathLen, oflags, _rights, _inheriting, _fdFlags, fdPtr) {
    const path = new TextDecoder().decode(bytes(pathPtr, pathLen).slice());
    const data = files.get(path.replace(/^\/+/, ""));
    if (!data || oflags !== 0) return ENOENT;
    const fd = nextFd++;
    open.set(fd, { data, pos: 0 });
    view().setUint32(fdPtr, fd, true);
    return OK;
  },
  fd_read(fd, iovs, count, readPtr) {
    const file = open.get(fd);
    if (!file) return EBADF;
    let total = 0;
    for (let i = 0; i < count; i++) {
      const ptr = view().getUint32(iovs + i * 8, true);
      const len = view().getUint32(iovs + i * 8 + 4, true);
      const chunk = file.data.subarray(file.pos, file.pos + len);
      bytes(ptr, chunk.length).set(chunk);
      file.pos += chunk.length;
      total += chunk.length;
      if (chunk.length < len) break;
    }
    view().setUint32(readPtr, total, true);
    return OK;
  },
  fd_seek(fd, offset, whence, newPtr) {
    const file = open.get(fd);
    if (!file) return EBADF;
    const pos = [0, file.pos, file.data.length][whence] + Number(offset);
    if (!(pos >= 0)) return EINVAL;
    file.pos = pos;
    view().setBigUint64(newPtr, BigInt(pos), true);
    return OK;
  },
  fd_close: (fd) => (open.delete(fd) ? OK : EBADF),
  // Standard output and error are discarded.
  fd_write(_fd, iovs, count, writtenPtr) {
    let total = 0;
    for (let i = 0; i < count; i++) total += view().getUint32(iovs + i * 8 + 4, true);
    view().setUint32(writtenPtr, total, true);
    return OK;
  },
  proc_exit(code) {
    throw new Error(`engine exited with code ${code}`);
  },
};

async function download(path) {
  const response = await fetch(path);
  if (!response.ok) throw new Error(`${path}: HTTP ${response.status}`);
  return response.arrayBuffer();
}

async function downloadEphemeris(name, integrity) {
  // Not available when the page is served over plain HTTP.
  const cache = await self.caches?.open(EPHE_CACHE).catch(() => undefined);
  const saved = await cache?.match(EPHE_SOURCES[0] + name);
  if (saved) return saved.arrayBuffer();

  let failure;
  for (const source of EPHE_SOURCES) {
    try {
      const response = await fetch(source + name, { integrity, signal: AbortSignal.timeout(EPHE_TIMEOUT) });
      if (!response.ok) throw new Error(`${source}: HTTP ${response.status}`);
      await cache?.put(EPHE_SOURCES[0] + name, response.clone()).catch(() => {});
      return await response.arrayBuffer();
    } catch (error) {
      failure = error;
    }
  }
  throw failure;
}

async function loadEphemeris() {
  const downloads = Object.entries(EPHE_FILES).map(([name, integrity]) =>
    downloadEphemeris(name, integrity).then(
      (data) => files.set(`ephe/${name}`, new Uint8Array(data)),
      (error) => console.warn("Ephemeris data not loaded:", error),
    ),
  );
  await Promise.race([Promise.all(downloads), new Promise((resolve) => setTimeout(resolve, EPHE_WAIT))]);
}

async function load() {
  const [module] = await Promise.all([
    download("engine.wasm").then((code) => WebAssembly.compile(code)),
    // Without its data the engine still works, but is less accurate.
    loadEphemeris(),
  ]);

  const imports = {};
  for (const { module: from, name } of WebAssembly.Module.imports(module)) {
    imports[from] ??= {};
    imports[from][name] = wasi[name] ?? (() => ENOSYS);
  }
  const { exports } = await WebAssembly.instantiate(module, imports);
  memory = exports.memory;
  exports._initialize?.();
  return exports;
}

const calls = {
  isSwiephAvailable: (engine) => (engine.isSwiephAvailable() ? 1 : 0),
  getPanchanga(engine, json) {
    const input = new TextEncoder().encode(json);
    const ptr = engine.allocate(input.length);
    if (!ptr) throw new Error("out of memory");
    bytes(ptr, input.length).set(input);
    const out = engine.getPanchanga(ptr, input.length);
    engine.release(ptr, input.length);
    return new TextDecoder().decode(bytes(out, engine.resultLength()));
  },
};

const engine = load();

onmessage = async ({ data: { id, name, arg } }) => {
  try {
    postMessage({ id, result: calls[name](await engine, arg) });
  } catch (error) {
    postMessage({ id, error: String(error) });
  }
};
