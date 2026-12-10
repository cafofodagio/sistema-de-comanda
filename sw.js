// Service worker do Sistema de Comanda — Bar do Firma.
// Recebe as notificações push (pedido novo / pedido pronto) e mostra o
// aviso no aparelho mesmo com o aplicativo fechado ou em segundo plano.
self.addEventListener('push', (event) => {
  let data = {};
  try { data = event.data ? event.data.json() : {}; } catch (e) { /* sem dados */ }
  const title = data.title || 'Bar do Firma';
  const body = data.body || 'Novo pedido';
  const tag = data.tag || 'comanda';
  event.waitUntil(
    self.registration.showNotification(title, {
      body,
      tag,
      vibrate: [300, 100, 300, 100, 300],
      requireInteraction: false
    })
  );
});

self.addEventListener('notificationclick', (event) => {
  event.notification.close();
  event.waitUntil(
    self.clients.matchAll({ type: 'window', includeUncontrolled: true }).then((clients) => {
      for (const c of clients) {
        if ('focus' in c) return c.focus();
      }
      if (self.clients.openWindow) return self.clients.openWindow('./');
    })
  );
});
