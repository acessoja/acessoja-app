"""Version the static Web shell after flutter build web; never cache API or tiles."""
import hashlib
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1] / "frontend" / "build" / "web"


def prepare():
    files = sorted(
        p for p in ROOT.rglob("*")
        if p.is_file() and p.name not in {"offline_shell.js", ".last_build_id", "release-manifest.json"}
        and p.suffix not in {".map", ".gz"}
    )
    if not (ROOT / "main.dart.js").exists():
        raise SystemExit("Run flutter build web first")
    digest = hashlib.sha256()
    paths = []
    for path in files:
        relative = path.relative_to(ROOT).as_posix()
        paths.append(relative)
        digest.update(relative.encode())
        digest.update(path.read_bytes())
    version = digest.hexdigest()[:20]
    worker = """// Generated static-only shell. No dynamic requests are persisted.
const CACHE = 'acessoja-shell-VERSION';
const FILES = PATHS;
const BASE = new URL('./', self.location.href);
const ALLOWED = new Set(FILES.map(p => new URL(p, BASE).href));
self.addEventListener('install', event => event.waitUntil((async () => {
  const cache = await caches.open(CACHE);
  await cache.addAll(FILES.map(p => new URL(p, BASE).href));
  await self.skipWaiting();
})()));
self.addEventListener('activate', event => event.waitUntil((async () => {
  for (const key of await caches.keys()) {
    if (key.startsWith('acessoja-shell-') && key !== CACHE) await caches.delete(key);
  }
  await self.clients.claim();
})()));
self.addEventListener('fetch', event => {
  const request = event.request;
  const url = new URL(request.url);
  if (request.method !== 'GET' || url.origin !== BASE.origin) return;
  if (request.mode === 'navigate' &&
      (url.pathname === BASE.pathname || url.pathname.startsWith(BASE.pathname + 'p/'))) {
    event.respondWith(fetch(request).catch(async () =>
      (await caches.open(CACHE)).match(new URL('index.html', BASE).href)));
  } else if (ALLOWED.has(url.href)) {
    event.respondWith((async () => {
      const cached = await (await caches.open(CACHE)).match(request);
      return cached || fetch(request);
    })());
  }
});
""".replace("VERSION", version).replace("PATHS", json.dumps(paths))
    (ROOT / "offline_shell.js").write_text(worker, encoding="utf-8")
    size = sum(path.stat().st_size for path in files)
    print(f"Static shell {version}: {len(files)} files, {size} bytes (no API/tiles)")


if __name__ == "__main__":
    prepare()
