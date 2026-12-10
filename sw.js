// Service worker do Sistema de Comanda — Bar do Firma. Versão 4.
// Recebe as notificações push (pedido novo / pedido pronto) e mostra o
// aviso no aparelho mesmo com o aplicativo fechado ou em segundo plano.
// Diagnóstico: quando um push chega ao navegador, registra o recebimento
// na tabela push_log do Supabase, para saber se o push chegou ao aparelho.
// skipWaiting + clients.claim: a versão nova assume o controle na hora,
// sem precisar fechar todas as abas.
self.addEventListener('install', (event) => { self.skipWaiting(); });
self.addEventListener('activate', (event) => { event.waitUntil(self.clients.claim()); });
const SUPABASE_URL = 'https://imfmpildgkhfzmaptbii.supabase.co';
const SUPABASE_ANON_KEY = 'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImltZm1waWxkZ2toZnptYXB0YmlpIiwicm9sZSI6ImFub24iLCJpYXQiOjE3OTY4NjQ1MjAsImV4cCI6MjExMjQ0MDUyMH0.U7JVVdlcjEhXz91nxvI3SrZP-OyyqVOxVWRDTtbe-e4';
self.addEventListener('push', (event) => {
  let data = {};
  try { data = event.data ? event.data.json() : {}; } catch (e) { /* sem dados */ }
  const title = data.title || 'Bar do Firma';
  const body = data.body || 'Novo pedido';
  const tag = data.tag || ('comanda-' + Date.now());
  event.waitUntil((async () => {
    try {
      const sub = await self.registration.pushManager.getSubscription();
      await fetch(SUPABASE_URL + '/rest/v1/push_log', {
        method: 'POST',
        headers: {
          'apikey': SUPABASE_ANON_KEY,
          'Authorization': 'Bearer ' + SUPABASE_ANON_KEY,
          'Content-Type': 'application/json',
          'Prefer': 'return=minimal'
        },
        body: JSON.stringify({ endpoint: sub ? sub.endpoint.slice(-12) : 'sem-inscricao', title: title })
      });
    } catch (e) { /* log falhou, segue para mostrar a notificação */ }
    return self.registration.showNotification(title, {
      body,
      tag,
      vibrate: [300, 100, 300, 100, 300],
      requireInteraction: false,
      silent: false
    });
  })());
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
