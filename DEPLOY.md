# DEPLOY — Publicar o Sistema de Comanda do Bar do Firma

Objetivo: deixar o sistema no ar num link público, de graça, para
a equipe do bar usar no celular de cada um.

Tempo estimado: 30–60 minutos (a maior parte é esperar o projeto
Supabase ser criado). Nada é pago, nenhum cartão é pedido.

## O que é preciso

- Conta no **Supabase** (grátis) — banco de dados + tempo real.
- Conta no **GitHub `cafofodagio`** (já existe) — código.
- Conta na **Vercel** (grátis) **ou** GitHub Pages — hospedagem do site.
- Acesso ao email **velazquezeteixeira@gmail.com** (confirmação do
  Supabase, se pedida) e ao celular do Daniel (primeiro login).

## Passo 1 — Criar o projeto no Supabase

1. Abrir https://supabase.com e clicar em **Start your project**.
2. Entrar com a conta do GitHub `cafofodagio` ou com o email
   `velazquezeteixeira@gmail.com`.
   - Se o Supabase mandar email de confirmação, o Daniel confirma
     na caixa de entrada dele. **É o único clique dele neste passo.**
3. No Dashboard, clicar em **New project**.
4. Preencher:
   - **Name:** `bar-do-firma`
   - **Database Password:** clicar em Generate (anotar num lugar
     seguro — é a senha direta do banco; o aplicativo **não** usa
     ela, mas o Supabase exige na criação).
   - **Region:** South America (São Paulo).
5. Clicar em **Create new project** e aguardar 1–2 minutos.

## Passo 2 — Criar o banco (tabelas + cardápio)

1. No menu esquerdo, abrir **SQL Editor** → **New query**.
2. Colar o conteúdo inteiro do arquivo `supabase.sql` deste pacote.
3. Clicar em **Run** (ou Ctrl+Enter). Esperado: "Success".
4. Conferir o cardápio — rodar esta consulta no SQL Editor:
   ```sql
   select count(*) from public.products;
   ```
   Tem que dar **159**. E esta, para ver os tipos:
   ```sql
   select type, station, count(*) from public.products group by 1, 2;
   ```
   Tem que dar **comida / cozinha / 17** e **bebida / bar / 142**.
5. Se der erro, não seguir: copiar a mensagem de erro e revisar o
   arquivo (ele pode ser rodado de novo sem duplicar produtos).

## Passo 3 — Pegar a URL e a chave, e preencher o `config.js`

1. No menu esquerdo, abrir **Project Settings** (engrenagem) → **API**.
2. Copiar:
   - **Project URL** → vai em `SUPABASE_URL`
   - **anon public** → vai em `SUPABASE_ANON_KEY`
3. Abrir o arquivo `config.js` e substituir os dois valores:
   ```js
   window.COMANDA_CONFIG = {
     SUPABASE_URL: 'https://xxxxxxxxxxxx.supabase.co',
     SUPABASE_ANON_KEY: 'eyJhbGciOi...'
   };
   ```
4. **Nunca** colar a `service_role` key em arquivo nenhum: ela dá
   acesso total ao banco e não é necessária.

## Passo 4 — Criar o repositório no GitHub `cafofodagio`

1. Entrar no GitHub com a conta `cafofodagio`.
2. **New repository**: nome `sistema-de-comanda`, **Public**,
   sem README inicial (os arquivos já trazem README).
3. Enviar os arquivos deste pacote (`index.html`, `config.js`,
   `supabase.sql`, `README.md`, `DEPLOY.md`):
   - pela web: na página do repositório, **Add file → Upload files**;
   - ou por git (na máquina do assistente, com o login do GitHub):
     `git init && git add . && git commit -m "Sistema de Comanda — Bar do Firma" && git remote add origin https://github.com/cafofodagio/sistema-de-comanda.git && git push -u origin main`.

## Passo 5 — Publicar o site (escolher UMA opção)

### Opção A — Vercel (recomendada)

1. Abrir https://vercel.com → entrar com o GitHub `cafofodagio`.
2. **Add New... → Project** → **Import** o repositório
   `sistema-de-comanda`.
3. Framework Preset: **Other**. Não precisa de Build Command
   nem Output Directory (é um site estático, um arquivo só).
4. **Deploy**. A URL sai como
   `https://sistema-de-comanda.vercel.app` (ou similar).

### Opção B — GitHub Pages (zero conta nova)

1. No repositório, **Settings → Pages**.
2. **Source:** Deploy from a branch; **Branch:** main; pasta `/ (root)`.
3. **Save**. A URL sai como
   `https://cafofodagio.github.io/sistema-de-comanda/`.

### Opção C — Netlify Drop

1. Abrir https://app.netlify.com/drop e arrastar a pasta com os
   arquivos. A URL sai como `https://<nome>.netlify.app`.

## Passo 6 — Primeiro acesso e teste (com o Daniel)

1. Abrir o link no celular do Daniel.
2. **Primeiro acesso:** criar o administrador (nome, usuário,
   senha). Guardar bem: é a conta-mãe do sistema.
3. Na aba **Equipe**, cadastrar um usuário de cada função para
   testar: garçom, cozinha, bar e caixa.
4. Teste rápido, nesta ordem:
   - Garçom: abrir comanda (tirar a foto do cliente pela câmera),
     lançar 2 bebidas nos botões grandes;
   - Bar: abrir a fila do Bar, ver os 2 pedidos, avançar
     Preparar → Pronto! → Entregue;
   - Caixa: fechar a conta com Pix e conferir o resumo do dia.
5. Apagar os dados do teste no Supabase → **Table Editor** →
   `comandas` → apagar a comanda de teste (os itens somem junto,
   por cascade). O cardápio (159 produtos) fica.

## O que falta do Daniel — checklist

- [ ] Confirmar o email do Supabase, se chegar confirmação em
      `velazquezeteixeira@gmail.com` (passo 1).
- [ ] Criar o administrador no primeiro acesso pelo link
      (passo 6) e cadastrar a equipe na aba Equipe.
- [ ] Nada de cartão, nada pago, nenhuma senha enviada por chat.

## Observações

- **Supabase grátis pausa** após cerca de 1 semana sem uso. O bar
  usa todo dia, então não é problema; se pausar, o projeto acorda
  sozinho ao ser acessado (pode demorar ~1 minuto na primeira vez).
- Os dados do sistema atual (artefato do Muse) **não migram**: o
  sistema em nuvem começa vazio, só com o cardápio de 40 produtos.
- O cardápio também pode ser lançado depois, na tela Cardápio —
  e o botão "Importar cardápio do Bar do Firma" existe no sistema
  atual (artefato) como caminho alternativo.
- Se o Supabase pedir verificação de telefone ou cartão em algum
  momento (não é o padrão do plano grátis), parar e avisar o
  Daniel: não informar dados de pagamento sem ele decidir.

## Notificações push (pedido novo / pedido pronto com o app fechado)

Arquivos: `sw.js` (service worker), `supabase/functions/send-push/index.ts`
(Edge Function), `migrate-push.sql` (tabela `push_subscriptions`).

1. Rodar `migrate-push.sql` no SQL Editor do Supabase (cria a tabela
   `push_subscriptions`).
2. Criar a Edge Function `send-push` no painel do Supabase (Edge Functions
   → Deploy a new function), colando o conteúdo de
   `supabase/functions/send-push/index.ts`.
3. Em Project Settings → Edge Functions → Secrets, criar:
   `VAPID_PUBLIC_KEY`, `VAPID_PRIVATE_KEY` e `VAPID_SUBJECT`
   (ex.: `mailto:velazquezeteixeira@gmail.com`). A chave privada VAPID
   NUNCA vai para o repositório — só como segredo do projeto. A chave
   pública também está no `index.html` (ela é pública por desenho).
4. Criar o Database Webhook (Database → Webhooks): tabela
   `public.order_items`, eventos INSERT e UPDATE, POST para
   `https://<ref-do-projeto>.supabase.co/functions/v1/send-push`,
   com o cabeçalho `Authorization: Bearer <anon key>`.
5. No aparelho de cada funcionário: abrir o sistema, tocar em
   "Notificações" no topo e permitir. O botão mostra ON quando o
   aparelho está inscrito. Quem lança o pedido não recebe o push do
   próprio pedido: cozinha/bar recebem os novos, garçom/admin recebem
   os "pronto".
6. A tela da fila (Cozinha/Bar) também pede para o aparelho não apagar
   a tela (wake lock) enquanto estiver aberta.
