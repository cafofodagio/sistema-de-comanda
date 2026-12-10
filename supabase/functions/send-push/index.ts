// Edge Function: envia notificação push quando chega pedido novo ou um pedido fica pronto.
// Disparada pelo Database Webhook do Supabase na tabela order_items (INSERT e UPDATE).
//
// Segredos necessários (Supabase > Project Settings > Edge Functions > Secrets):
//   VAPID_PUBLIC_KEY, VAPID_PRIVATE_KEY, VAPID_SUBJECT (ex.: mailto:velazquezeteixeira@gmail.com)
// A chave pública VAPID também está no index.html (ela é pública por desenho).
// NUNCA commitar a chave privada no repositório — ela vive só como segredo do projeto.

import { createClient } from "npm:@supabase/supabase-js@2";
import webpush from "npm:web-push@3.6.7";

const SUPABASE_URL = Deno.env.get("SUPABASE_URL")!;
const SERVICE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
const VAPID_PUBLIC = Deno.env.get("VAPID_PUBLIC_KEY")!;
const VAPID_PRIVATE = Deno.env.get("VAPID_PRIVATE_KEY")!;
const VAPID_SUBJECT = Deno.env.get("VAPID_SUBJECT") || "mailto:velazquezeteixeira@gmail.com";

webpush.setVapidDetails(VAPID_SUBJECT, VAPID_PUBLIC, VAPID_PRIVATE);

Deno.serve(async (req) => {
  try {
    const payload = await req.json();
    if (payload.table !== "order_items" || !payload.record) {
      return Response.json({ ok: true, ignored: true });
    }
    const record = payload.record as Record<string, unknown>;
    const oldRecord = (payload.old_record || {}) as Record<string, unknown>;
    const supabase = createClient(SUPABASE_URL, SERVICE_KEY);

    let targetRoles: string[] = [];
    let title = "";
    let body = "";
    let tag = "";
    if (payload.type === "INSERT") {
      const station = String(record.station || "");
      targetRoles = station === "cozinha" ? ["cozinha", "admin"] : ["bar", "admin"];
      title = station === "cozinha" ? "Novo pedido — Cozinha" : "Novo pedido — Bar";
      body = `${record.product_name} x${record.quantity}`;
      tag = `new-${record.id}`;
    } else if (payload.type === "UPDATE") {
      if (record.status !== "pronto" || oldRecord.status === "pronto") {
        return Response.json({ ok: true, ignored: true });
      }
      targetRoles = ["garcom", "admin"];
      title = "Pedido pronto";
      body = `${record.product_name} x${record.quantity}`;
      tag = `ready-${record.id}`;
    } else {
      return Response.json({ ok: true, ignored: true });
    }

    try {
      const { data: comanda } = await supabase
        .from("comandas")
        .select("table_label")
        .eq("id", String(record.comanda_id))
        .single();
      if (comanda?.table_label) body = `Mesa ${comanda.table_label} — ${body}`;
    } catch (_e) { /* sem mesa, segue sem ela */ }

    const { data: subs, error } = await supabase
      .from("push_subscriptions")
      .select("id, endpoint, p256dh, auth, roles")
      .overlaps("roles", targetRoles);
    if (error) throw error;

    let sent = 0;
    const failed: string[] = [];
    for (const s of subs || []) {
      try {
        await webpush.sendNotification(
          { endpoint: s.endpoint, keys: { p256dh: s.p256dh, auth: s.auth } },
          JSON.stringify({ title, body, tag }),
        );
        sent++;
      } catch (e) {
        const status = (e as { statusCode?: number })?.statusCode;
        if (status === 404 || status === 410) {
          await supabase.from("push_subscriptions").delete().eq("id", s.id);
        }
        failed.push(String(s.id));
      }
    }
    return Response.json({ ok: true, sent, failed: failed.length });
  } catch (e) {
    return Response.json({ ok: false, error: String(e) }, { status: 500 });
  }
});
