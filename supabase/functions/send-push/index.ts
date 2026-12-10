// Edge Function: envia notificação push quando chega pedido novo ou um pedido fica pronto.
// Disparada pelo Database Webhook do Supabase na tabela order_items (INSERT e UPDATE).
//
// Esta versão NÃO usa a biblioteca web-push (npm): VAPID (JWT ES256) e criptografia do
// payload (aes128gcm, RFC 8291) são feitas com o WebCrypto nativo do Deno. A única
// dependência externa é o supabase-js via jsr:. Isso evita falhas de resolução de
// pacotes npm no runtime das Edge Functions.
//
// Segredos necessários (Supabase > Project Settings > Edge Functions > Secrets):
//   VAPID_PUBLIC_KEY, VAPID_PRIVATE_KEY, VAPID_SUBJECT (ex.: mailto:velazquezeteixeira@gmail.com)
// A chave pública VAPID também está no index.html (ela é pública por desenho).
// A chave privada VAPID é a chave bruta de 32 bytes (base64url) gerada por web-push;
// aqui ela é importada como JWK (x e y vêm da chave pública) para assinar o JWT.
// NUNCA commitar a chave privada no repositório — ela vive só como segredo do projeto.

import { createClient } from "jsr:@supabase/supabase-js@2";

const SUPABASE_URL = Deno.env.get("SUPABASE_URL")!;
const SERVICE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") || "";
const ANON_KEY = Deno.env.get("SUPABASE_ANON_KEY") || "";
const VAPID_PUBLIC_KEY = Deno.env.get("VAPID_PUBLIC_KEY")!;
const VAPID_PRIVATE_KEY = Deno.env.get("VAPID_PRIVATE_KEY")!;
const VAPID_SUBJECT = Deno.env.get("VAPID_SUBJECT") ?? "mailto:velazquezeteixeira@gmail.com";

function b64url(buf: Uint8Array): string {
  let s = "";
  for (const b of buf) s += String.fromCharCode(b);
  return btoa(s).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}
function b64urlDecode(s: string): Uint8Array {
  const b64 = s.replace(/-/g, "+").replace(/_/g, "/");
  const bin = atob(b64 + "=".repeat((4 - (b64.length % 4)) % 4));
  return Uint8Array.from(bin, (c) => c.charCodeAt(0));
}
function concat(...parts: Uint8Array[]): Uint8Array {
  const out = new Uint8Array(parts.reduce((n, p) => n + p.length, 0));
  let off = 0;
  for (const p of parts) { out.set(p, off); off += p.length; }
  return out;
}
function errText(e: unknown): string {
  if (e instanceof Error) return `${e.name}: ${e.message}`;
  try { return JSON.stringify(e) ?? String(e); } catch { return String(e); }
}

// HKDF (RFC 5869) com SHA-256 via WebCrypto.
async function hkdf(ikm: Uint8Array, salt: Uint8Array, info: Uint8Array, len: number): Promise<Uint8Array> {
  const key = await crypto.subtle.importKey("raw", ikm, "HKDF", false, ["deriveBits"]);
  const bits = await crypto.subtle.deriveBits({ name: "HKDF", hash: "SHA-256", salt, info }, key, len * 8);
  return new Uint8Array(bits);
}

// JWT VAPID (ES256) para a origem do endpoint (ex.: https://fcm.googleapis.com).
async function vapidJwt(audience: string): Promise<string> {
  const header = b64url(new TextEncoder().encode(JSON.stringify({ typ: "JWT", alg: "ES256" })));
  const exp = Math.floor(Date.now() / 1000) + 12 * 3600;
  const payload = b64url(new TextEncoder().encode(JSON.stringify({ aud: audience, exp, sub: VAPID_SUBJECT })));
  const unsigned = `${header}.${payload}`;
  // Importa a chave privada como JWK (a pública dá x e y; a privada é d).
  const pubRaw = b64urlDecode(VAPID_PUBLIC_KEY); // 65 bytes: 0x04 + x(32) + y(32)
  const jwk = {
    kty: "EC",
    crv: "P-256",
    x: b64url(pubRaw.slice(1, 33)),
    y: b64url(pubRaw.slice(33, 65)),
    d: VAPID_PRIVATE_KEY,
  };
  const key = await crypto.subtle.importKey("jwk", jwk, { name: "ECDSA", namedCurve: "P-256" }, false, ["sign"]);
  const sig = await crypto.subtle.sign({ name: "ECDSA", hash: "SHA-256" }, key, new TextEncoder().encode(unsigned));
  return `${unsigned}.${b64url(new Uint8Array(sig))}`;
}

// Criptografa o payload (aes128gcm) para uma inscrição. Devolve o corpo e os cabeçalhos.
async function encryptPush(sub: { p256dh: string; auth: string }, plaintext: string) {
  const uaPublic = b64urlDecode(sub.p256dh); // 65 bytes
  const auth = b64urlDecode(sub.auth); // 16 bytes
  const asPair = await crypto.subtle.generateKey({ name: "ECDH", namedCurve: "P-256" }, true, ["deriveBits"]);
  const asPublicRaw = new Uint8Array(await crypto.subtle.exportKey("raw", asPair.publicKey)); // 65 bytes
  const uaKey = await crypto.subtle.importKey("raw", uaPublic, { name: "ECDH", namedCurve: "P-256" }, false, []);
  const shared = new Uint8Array(await crypto.subtle.deriveBits({ name: "ECDH", public: uaKey }, asPair.privateKey, 256));
  const info = concat(new TextEncoder().encode("WebPush: info"), new Uint8Array([0]), uaPublic, asPublicRaw);
  const ikm = await hkdf(shared, auth, info, 32);
  const salt = crypto.getRandomValues(new Uint8Array(16));
  const cek = await hkdf(ikm, salt, new TextEncoder().encode("Content-Encoding: aes128gcm\0"), 16);
  const nonce = await hkdf(ikm, salt, new TextEncoder().encode("Content-Encoding: nonce\0"), 12);
  const cekKey = await crypto.subtle.importKey("raw", cek, { name: "AES-GCM", length: 128 }, false, ["encrypt"]);
  const ct = await crypto.subtle.encrypt({ name: "AES-GCM", iv: nonce }, cekKey, new TextEncoder().encode(plaintext));
  const body = new Uint8Array(16 + 4 + 1 + 65 + ct.byteLength);
  body.set(salt, 0);
  body.set([0x00, 0x00, 0x10, 0x00], 16); // tamanho do registro: 4096
  body[20] = 65; // tamanho da chave pública efêmera
  body.set(asPublicRaw, 21);
  body.set(new Uint8Array(ct), 86);
  return { body, salt: b64url(salt), dh: b64url(asPublicRaw) };
}

async function sendPush(sub: { endpoint: string; p256dh: string; auth: string }, payloadObj: unknown) {
  const { body, salt, dh } = await encryptPush(sub, JSON.stringify(payloadObj));
  const url = new URL(sub.endpoint);
  const aud = `${url.protocol}//${url.host}`;
  const jwt = await vapidJwt(aud);
  const res = await fetch(sub.endpoint, {
    method: "POST",
    headers: {
      "Content-Encoding": "aes128gcm",
      "Encryption": `salt=${salt}`,
      "Crypto-Key": `dh=${dh}`,
      "Authorization": `vapid t=${jwt}, k=${VAPID_PUBLIC_KEY}`,
      "Content-Type": "application/octet-stream",
      "TTL": "86400", // exigido pelo FCM (segundos que a mensagem pode esperar)
      "Urgency": "high", // acorda o aparelho em repouso; sem isso o FCM adia o push normal
    },
    body,
  });
  if (!res.ok) {
    const err = new Error(`push falhou: HTTP ${res.status}`) as Error & { statusCode?: number };
    err.statusCode = res.status;
    throw err;
  }
}

Deno.serve(async (req) => {
  try {
    const payload = await req.json().catch(() => ({}));
    if (payload.table && payload.table !== "order_items") return Response.json({ ok: true, ignored: true });
    const record = payload.record as Record<string, unknown> | undefined;
    if (!record) return Response.json({ ok: true, ignored: true });
    const oldRecord = (payload.old_record || {}) as Record<string, unknown>;

    const key = SERVICE_KEY || ANON_KEY;
    if (!key) return Response.json({ ok: false, error: "sem SUPABASE_SERVICE_ROLE_KEY nem SUPABASE_ANON_KEY" }, { status: 500 });
    const supabase = createClient(SUPABASE_URL, key);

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
    if (error) throw new Error(`consulta push_subscriptions: ${errText(error)}`);

    let sent = 0;
    let failed = 0;
    for (const s of subs || []) {
      try {
        await sendPush(
          { endpoint: s.endpoint, p256dh: s.p256dh, auth: s.auth },
          { title, body, tag },
        );
        sent++;
      } catch (e) {
        const status = (e as { statusCode?: number })?.statusCode;
        if (status === 404 || status === 410) {
          await supabase.from("push_subscriptions").delete().eq("id", s.id);
        }
        failed++;
      }
    }
    return Response.json({ ok: true, sent, failed, total: (subs || []).length });
  } catch (e) {
    console.error("send-push error:", errText(e));
    return Response.json({ ok: false, error: errText(e) }, { status: 500 });
  }
});
