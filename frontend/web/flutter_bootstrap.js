{{flutter_js}}
{{flutter_build_config}}

// The build preparation step generates a versioned, static-only app shell.
// It never handles API responses, tiles, routing or authentication requests.
if ('serviceWorker' in navigator) {
  navigator.serviceWorker.register(new URL('offline_shell.js', document.baseURI))
    .catch(() => { /* Online navigation remains available when storage is denied. */ });
}

// Serve the renderer with this build, including deployments without CDN access.
_flutter.loader.load({
  config: {
    canvasKitBaseUrl: new URL('canvaskit/', document.baseURI).toString(),
  },
});
