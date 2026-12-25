'use strict';

// Do not interrupt an attendance form: activate a waiting build only on consent.
window.educonnectWatchUpdates = function (registration) {
  let accepted = false;
  let reloaded = false;
  const workers = navigator.serviceWorker;
  workers.addEventListener('controllerchange', () => {
    if (accepted && !reloaded) {
      reloaded = true;
      window.location.reload();
    }
  });
  function offer() {
    if (!registration.waiting || !workers.controller) return;
    if (document.getElementById('educonnect-update')) return;
    const button = document.createElement('button');
    button.id = 'educonnect-update';
    button.type = 'button';
    button.textContent = 'Atualização disponível — atualizar agora';
    button.setAttribute('aria-label', 'Atualizar EduConnect. Salve suas alterações antes de continuar.');
    Object.assign(button.style, {
      position: 'fixed', bottom: '24px', left: '16px', right: '16px',
      margin: '0 auto', maxWidth: '440px', zIndex: '2147483647',
      padding: '16px', borderRadius: '16px', border: '1px solid #d3bcff',
      background: '#52328a', color: '#ffffff', font: '600 15px system-ui',
      cursor: 'pointer',
    });
    button.onclick = () => {
      if (!registration.waiting) return;
      accepted = true;
      button.disabled = true;
      button.textContent = 'Atualizando…';
      registration.waiting.postMessage({type: 'ACTIVATE_UPDATE'});
    };
    document.body.appendChild(button);
  }
  offer();
  registration.addEventListener('updatefound', () => {
    const incoming = registration.installing;
    if (incoming) incoming.addEventListener('statechange', () => {
      if (incoming.state === 'installed') offer();
    });
  });
};
