# Sistema de Comanda — Bar do Firma (versão em nuvem)

Aplicativo web standalone do sistema de comandas do **Bar do Firma
(Candeias Blues Bar, Ibitipoca — MG, @bardofirma_)**, pronto para
hospedar de graça e usar no celular de cada pessoa da equipe.

É a reconstrução do sistema que hoje roda como artefato do Muse
(que não pode ser compartilhado por link). Mesmas funções, agora
num link público próprio.

## O que o sistema faz

- **Login:** primeiro acesso cria o administrador. Funções:
  administrador, garçom, cozinha, bar e caixa. Cada função entra
  direto na tela dela (cozinha na fila da cozinha, bar na fila do
  bar, caixa no caixa). Sessão de 30 dias no aparelho.
- **Equipe (admin):** cadastra usuários, desativa acessos e troca
  senhas. Senhas guardadas só como hash (SHA-256 com salt); a senha
  em texto nunca sai do aparelho e nunca é gravada no banco.
- **Cardápio:** cadastro de produtos com nome, preço, tipo
  (Comida/Bebida) e "Quem prepara" (Cozinha/Bar).
- **Comandas:** abrir exige a **foto do cliente antes** — o botão
  abre a **câmera do aparelho** direto dentro da tela (com opção de
  arquivo só se a câmera falhar). Depois, mesa e nome.
- **Totem:** dentro da comanda, os itens são botões grandes de
  apertar, separados em **Comida** e **Bebida**; toque soma
  quantidade; dá para ajustar (+/-) enquanto o item está aguardando.
- **Preparo dividido:** duas filas separadas, **Cozinha** e **Bar**,
  cada uma com contador e fluxo Preparar → Pronto! → Entregue.
  O item cai na fila conforme o "Quem prepara" do produto.
  Atualização em tempo real (Supabase Realtime).
- **Caixa:** fecha a conta com taxa de serviço (padrão 10%,
  editável), desconto e forma de pagamento (Pix, Dinheiro, Cartão
  débito, Cartão crédito). Resumo do dia e histórico de 30 dias.
- **Visual:** madeira escura/marrom e preto, detalhes em âmbar
  quente, lua e estrelas — a identidade noturna do Bar do Firma.

## Arquivos

| Arquivo | Para quê |
|---|---|
| `index.html` | O aplicativo inteiro (uma página só, sem build). |
| `config.js` | URL do projeto Supabase + anon key (preencher no deploy). |
| `supabase.sql` | Banco completo: tabelas, segurança, funções de login e o cardápio inicial com os 40 produtos. |
| `DEPLOY.md` | Passo a passo exato da publicação (Supabase + GitHub + hospedagem grátis). |
| `README.md` | Este arquivo. |

## Cardápio inicial (já vem no banco)

40 produtos, todos **Bebida / Bar**, conferidos no arquivo do
cardápio enviado pelo Daniel em 09/12/2026:

- 33 cachaças saborizadas, dose 50 ml, R$ 5,00 cada
  ("Cachaça \<sabor\>");
- Dine — garrafa 1L, R$ 50,00;
- 6 cachaças de marca (dose): Seleta R$ 10,00; Soró R$ 5,00;
  São Francisco R$ 8,00; Ypióca R$ 6,00; Ypióca Empalhada R$ 8,00;
  Ypióca Guaraná R$ 5,00.

Não incluídos de propósito: refrigerantes e sucos (o arquivo lista
os nomes, mas não traz os preços) e nenhum item de comida ou
cerveja (o arquivo não tem). O bar cadastra esses itens depois, na
tela Cardápio. Nenhum preço foi inventado.

O seed é idempotente: rodar `supabase.sql` de novo não duplica
os produtos.

## Contas e custos — tudo grátis

- **Supabase** (plano grátis): Postgres + Realtime + Auth via
  funções. Atenção: projetos grátis pausam após cerca de 1 semana
  sem uso — para um bar em uso diário não é problema, e o projeto
  acorda sozinho ao ser acessado.
- **Hospedagem do site** (Vercel, Netlify ou GitHub Pages):
  plano grátis, sem cartão.
- **GitHub** (conta `cafofodagio`): repositório público com o código.
- Nada pago, nenhum cartão de crédito.

## Segurança — ler antes de publicar

- A **anon key** do Supabase vai no `config.js` e, portanto, no
  código público do site. Isso é o desenho do Supabase: ela é
  pública e só permite o que as políticas (RLS) liberam.
- As tabelas `users` e `sessions` **não têm política de leitura**:
  ninguém lê hash de senha pela API — só as funções
  `SECURITY DEFINER` tocam essas tabelas.
- `products`, `comandas` e `order_items` têm política permissiva
  para a anon key; o controle de acesso é o **login do sistema**
  (usuário e senha do bar). Os dados são comandas de bar — baixa
  sensibilidade — e o mesmo modelo do sistema atual.
- Nunca colar a **service_role key** em nenhum arquivo: ela dá
  acesso total ao banco e não é necessária aqui.

## Começa vazio (exceto o cardápio)

O banco começa sem usuários e sem comandas. No primeiro acesso
pelo link, o Daniel cria o administrador; depois cadastra a equipe
na aba Equipe. Os dados do sistema atual (artefato do Muse) não
migram para cá.
