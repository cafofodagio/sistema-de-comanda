-- Notificações push: inscrições dos aparelhos (rodar no SQL Editor do Supabase).
-- Cada aparelho que ativa as notificações grava aqui sua inscrição (endpoint + chaves).
-- O envio é feito pela Edge Function send-push, que lê esta tabela com a service_role key.

create table if not exists public.push_subscriptions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid references public.users (id) on delete cascade,
  endpoint text unique not null,
  p256dh text not null,
  auth text not null,
  roles text[] not null default '{}',
  created_at timestamptz not null default now()
);

alter table public.push_subscriptions enable row level security;

drop policy if exists "app grava inscricoes push" on public.push_subscriptions;
create policy "app grava inscricoes push" on public.push_subscriptions
  for insert with check (true);

drop policy if exists "app atualiza inscricoes push" on public.push_subscriptions;
create policy "app atualiza inscricoes push" on public.push_subscriptions
  for update using (true) with check (true);

drop policy if exists "app remove inscricoes push" on public.push_subscriptions;
create policy "app remove inscricoes push" on public.push_subscriptions
  for delete using (true);

grant select, insert, update, delete on public.push_subscriptions to anon, authenticated;
