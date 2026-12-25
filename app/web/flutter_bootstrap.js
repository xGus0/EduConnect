{{flutter_js}}
{{flutter_build_config}}

// Flutter's legacy worker is a cleanup worker in current SDKs. Registration
// below uses our prepared, static-only shell and never blocks online startup.
_flutter.loader.load();

if ('serviceWorker' in navigator && window.isSecureContext) {
  window.addEventListener('load', () => {
    navigator.serviceWorker.register('sw.js', {
      scope: './',
      updateViaCache: 'none',
    }).then(registration => {
      if (window.educonnectWatchUpdates) window.educonnectWatchUpdates(registration);
      return registration.update();
    }).catch(error => console.warn('Cache offline indisponível:', error));
  });
}
