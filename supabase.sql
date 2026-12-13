-- ============================================================
-- Sistema de Comanda — Bar do Firma (Candeias Blues Bar)
-- Ibitipoca — MG | Instagram @bardofirma_
-- Banco: Supabase (Postgres) — plano grátis
--
-- COMO USAR: no painel do Supabase, abrir SQL Editor > New query,
-- colar este arquivo inteiro e clicar em Run.
-- Pode rodar mais de uma vez: o seed do cardápio não duplica
-- (ON CONFLICT DO NOTHING) e nada do que já foi lançado se perde.
--
-- O QUE ESTE ARQUIVO CRIA:
--   users       — usuários do bar (admin, garçom, cozinha, bar, caixa)
--   sessions    — sessões de login (30 dias)
--   products    — cardápio (nome, preço, tipo, estação)
--   comandas    — comandas abertas/fechadas (com foto do cliente)
--   order_items — itens lançados em cada comanda
--   funções fn_* — login, validação de sessão e gestão de usuários
--   seed        — 40 produtos do cardápio do Bar do Firma
-- ============================================================

create extension if not exists pgcrypto;

-- ================= TABELAS =================

create table if not exists public.users (
  id uuid primary key default gen_random_uuid(),
  username text unique not null,
  name text not null default '',
  roles text[] not null default '{}' check (roles <@ array['admin', 'garcom', 'cozinha', 'bar', 'caixa'] and cardinality(roles) > 0),
  password_hash text not null,
  salt text not null,
  active boolean not null default true,
  created_at timestamptz not null default now()
);

create table if not exists public.sessions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.users (id) on delete cascade,
  token text unique not null,
  expires_at timestamptz not null,
  created_at timestamptz not null default now()
);

create table if not exists public.products (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  price numeric(10, 2) not null check (price >= 0),
  type text not null check (type in ('comida', 'bebida', 'vinhos', 'drink', 'outros')),
  station text not null check (station in ('cozinha', 'bar', 'nenhum')),
  active boolean not null default true,
  created_at timestamptz not null default now()
);

-- Nome único (sem diferenciar maiúsculas/minúsculas) para o seed não duplicar.
create unique index if not exists products_name_unique
  on public.products (lower(name));

create table if not exists public.comandas (
  id uuid primary key default gen_random_uuid(),
  customer_name text not null default '',
  table_label text not null default '',
  photo_data text,
  status text not null default 'aberta' check (status in ('aberta', 'fechada')),
  opened_by uuid references public.users (id) on delete set null,
  opened_by_name text not null default '',
  service_fee_pct numeric(5, 2) not null default 10,
  discount numeric(10, 2) not null default 0,
  payment_method text,
  closed_at timestamptz,
  created_at timestamptz not null default now()
);

create table if not exists public.order_items (
  id uuid primary key default gen_random_uuid(),
  comanda_id uuid not null references public.comandas (id) on delete cascade,
  product_id uuid references public.products (id) on delete set null,
  product_name text not null,
  price numeric(10, 2) not null,
  quantity integer not null default 1 check (quantity > 0),
  station text not null check (station in ('cozinha', 'bar', 'nenhum')),
  status text not null default 'aguardando'
    check (status in ('aguardando', 'preparo', 'pronto', 'entregue')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists order_items_comanda_idx on public.order_items (comanda_id);

-- Inscrições de notificação push (um registro por aparelho que ativou as notificações).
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
create policy "app grava inscricoes push" on public.push_subscriptions
  for insert with check (true);
create policy "app atualiza inscricoes push" on public.push_subscriptions
  for update using (true) with check (true);
create policy "app remove inscricoes push" on public.push_subscriptions
  for delete using (true);
grant select, insert, update, delete on public.push_subscriptions to anon, authenticated;
create index if not exists order_items_station_status_idx
  on public.order_items (station, status);
create index if not exists comandas_status_idx on public.comandas (status);

-- Atualiza updated_at automaticamente.
create or replace function public.fn_touch_updated_at()
returns trigger
language plpgsql
as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

drop trigger if exists trg_order_items_updated on public.order_items;
create trigger trg_order_items_updated
  before update on public.order_items
  for each row execute function public.fn_touch_updated_at();

-- ================= SEGURANÇA (RLS) =================
-- users e sessions: SEM policy para anon — ninguém lê hash de senha
-- pela API. Só as funções SECURITY DEFINER abaixo tocam essas tabelas.
-- products, comandas e order_items: acesso pelo app com a anon key
-- (a chave é pública por desenho do Supabase; o login do sistema é
-- a porta de entrada, como no sistema atual).
alter table public.users enable row level security;
alter table public.sessions enable row level security;
alter table public.products enable row level security;
alter table public.comandas enable row level security;
alter table public.order_items enable row level security;

drop policy if exists "app_all_products" on public.products;
create policy "app_all_products" on public.products
  for all to anon, authenticated using (true) with check (true);

drop policy if exists "app_all_comandas" on public.comandas;
create policy "app_all_comandas" on public.comandas
  for all to anon, authenticated using (true) with check (true);

drop policy if exists "app_all_order_items" on public.order_items;
create policy "app_all_order_items" on public.order_items
  for all to anon, authenticated using (true) with check (true);

-- As policies acima NÃO bastam sozinhas: o Postgres também exige
-- o GRANT na tabela. Sem ele, o insert devolve
-- "permission denied for table comandas" (erro visto em 09/12).
grant select, insert, update, delete on public.products to anon, authenticated;
grant select, insert, update, delete on public.comandas to anon, authenticated;
grant select, insert, update, delete on public.order_items to anon, authenticated;

-- ================= FUNÇÕES DE AUTENTICAÇÃO =================

-- Já existe algum usuário? (para o primeiro acesso criar o admin)
create or replace function public.fn_has_users()
returns boolean
language sql
security definer
set search_path = public
as $$
  select exists (select 1 from public.users);
$$;

-- Salt do usuário (o salt não é segredo; a senha nunca sai do aparelho).
create or replace function public.fn_get_salt(p_username text)
returns text
language sql
security definer
set search_path = public
as $$
  select salt from public.users
  where username = p_username and active = true
  limit 1;
$$;

-- Login: confere usuário + hash, cria sessão de 30 dias.
create or replace function public.fn_login(p_username text, p_hash text)
returns table (token text, user_id uuid, username text, name text, roles text[])
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user public.users%rowtype;
  v_token text;
begin
  select * into v_user
  from public.users
  where users.username = p_username
    and users.password_hash = p_hash
    and users.active = true
  limit 1;

  if v_user.id is null then
    return;
  end if;

  v_token := gen_random_uuid()::text;
  insert into public.sessions (user_id, token, expires_at)
    values (v_user.id, v_token, now() + interval '30 days');

  return query select v_token, v_user.id, v_user.username, v_user.name, v_user.roles;
end;
$$;

-- Primeiro acesso: cria o administrador (só funciona se não há usuários).
create or replace function public.fn_setup_admin(
  p_username text, p_name text, p_hash text, p_salt text
)
returns table (token text, user_id uuid, username text, name text, roles text[])
language plpgsql
security definer
set search_path = public
as $$
declare
  v_id uuid;
  v_token text;
begin
  if exists (select 1 from public.users) then
    return;
  end if;

  insert into public.users (username, name, roles, password_hash, salt)
    values (p_username, p_name, array['admin'], p_hash, p_salt)
    returning id into v_id;

  v_token := gen_random_uuid()::text;
  insert into public.sessions (user_id, token, expires_at)
    values (v_id, v_token, now() + interval '30 days');

  return query select v_token, v_id, p_username, p_name, array['admin']::text[];
end;
$$;

-- Valida a sessão e devolve quem está logado.
create or replace function public.fn_validate_session(p_token text)
returns table (user_id uuid, username text, name text, roles text[])
language sql
security definer
set search_path = public
as $$
  select u.id, u.username, u.name, u.roles
  from public.sessions s
  join public.users u on u.id = s.user_id
  where s.token = p_token
    and s.expires_at > now()
    and u.active = true
  limit 1;
$$;

-- Encerra a sessão.
create or replace function public.fn_logout(p_token text)
returns void
language sql
security definer
set search_path = public
as $$
  delete from public.sessions where token = p_token;
$$;

-- Lista usuários (só admin; sem hash/salt).
create or replace function public.fn_list_users(p_token text)
returns table (user_id uuid, username text, name text, roles text[], active boolean, created_at timestamptz)
language plpgsql
security definer
set search_path = public
as $$
declare
  v_is_admin boolean;
begin
  select exists (
    select 1
    from public.sessions s
    join public.users u on u.id = s.user_id
    where s.token = p_token
      and s.expires_at > now()
      and u.active = true
      and 'admin' = ANY(u.roles)
  ) into v_is_admin;

  if not v_is_admin then
    return;
  end if;

  return query
    select u.id, u.username, u.name, u.roles, u.active, u.created_at
    from public.users u
    order by u.created_at;
end;
$$;

-- Cria usuário (só admin). Devolve o id do novo usuário.
create or replace function public.fn_create_user(
  p_token text, p_username text, p_name text, p_roles text[], p_hash text, p_salt text
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_is_admin boolean;
  v_id uuid;
begin
  select exists (
    select 1
    from public.sessions s
    join public.users u on u.id = s.user_id
    where s.token = p_token
      and s.expires_at > now()
      and u.active = true
      and 'admin' = ANY(u.roles)
  ) into v_is_admin;

  if not v_is_admin then
    raise exception 'somente o administrador pode criar usuários';
  end if;

  if not (p_roles <@ array['admin', 'garcom', 'cozinha', 'bar', 'caixa'] and cardinality(p_roles) > 0) then
    raise exception 'função inválida';
  end if;

  insert into public.users (username, name, roles, password_hash, salt)
    values (p_username, p_name, p_roles, p_hash, p_salt)
    returning id into v_id;

  return v_id;
end;
$$;

-- Ativa/desativa usuário (só admin).
create or replace function public.fn_set_user_active(
  p_token text, p_user_id uuid, p_active boolean
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_is_admin boolean;
begin
  select exists (
    select 1
    from public.sessions s
    join public.users u on u.id = s.user_id
    where s.token = p_token
      and s.expires_at > now()
      and u.active = true
      and 'admin' = ANY(u.roles)
  ) into v_is_admin;

  if not v_is_admin then
    raise exception 'somente o administrador pode alterar acessos';
  end if;

  update public.users set active = p_active where id = p_user_id;
end;
$$;

-- Troca as funções de um usuário (só admin; sempre resta ao menos um admin ativo).
create or replace function public.fn_set_user_roles(
  p_token text, p_user_id uuid, p_roles text[]
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_is_admin boolean;
begin
  select exists (
    select 1
    from public.sessions s
    join public.users u on u.id = s.user_id
    where s.token = p_token
      and s.expires_at > now()
      and u.active = true
      and 'admin' = ANY(u.roles)
  ) into v_is_admin;

  if not v_is_admin then
    raise exception 'somente o administrador pode alterar funções';
  end if;

  if not (p_roles <@ array['admin', 'garcom', 'cozinha', 'bar', 'caixa'] and cardinality(p_roles) > 0) then
    raise exception 'função inválida';
  end if;

  if not ('admin' = ANY(p_roles)) and not exists (
    select 1 from public.users
    where id <> p_user_id and 'admin' = ANY(roles) and active = true
  ) then
    raise exception 'precisa restar pelo menos um administrador ativo';
  end if;

  update public.users set roles = p_roles where id = p_user_id;
end;
$$;

-- Troca a senha (admin troca a de qualquer um; cada um troca a própria).
create or replace function public.fn_change_password(
  p_token text, p_user_id uuid, p_hash text, p_salt text
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_caller_id uuid;
  v_caller_roles text[];
begin
  select u.id, u.roles into v_caller_id, v_caller_roles
  from public.sessions s
  join public.users u on u.id = s.user_id
  where s.token = p_token
    and s.expires_at > now()
    and u.active = true;

  if v_caller_id is null then
    raise exception 'sessão inválida';
  end if;

  if not ('admin' = ANY(v_caller_roles)) and v_caller_id <> p_user_id then
    raise exception 'sem permissão para trocar esta senha';
  end if;

  update public.users
  set password_hash = p_hash, salt = p_salt
  where id = p_user_id;
end;
$$;

-- Permissão de execução das funções para o app (anon key).
grant execute on function public.fn_has_users() to anon, authenticated;
grant execute on function public.fn_get_salt(text) to anon, authenticated;
grant execute on function public.fn_login(text, text) to anon, authenticated;
grant execute on function public.fn_setup_admin(text, text, text, text) to anon, authenticated;
grant execute on function public.fn_validate_session(text) to anon, authenticated;
grant execute on function public.fn_logout(text) to anon, authenticated;
grant execute on function public.fn_list_users(text) to anon, authenticated;
grant execute on function public.fn_create_user(text, text, text, text[], text, text) to anon, authenticated;
grant execute on function public.fn_set_user_active(text, uuid, boolean) to anon, authenticated;
grant execute on function public.fn_set_user_roles(text, uuid, text[]) to anon, authenticated;
grant execute on function public.fn_change_password(text, uuid, text, text) to anon, authenticated;

-- ================= REALTIME =================
-- As telas de Cozinha/Bar/Comandas se atualizam na hora.
do $$
begin
  alter publication supabase_realtime add table public.comandas;
exception when duplicate_object then null;
end $$;

do $$
begin
  alter publication supabase_realtime add table public.order_items;
exception when duplicate_object then null;
end $$;

do $$
begin
  alter publication supabase_realtime add table public.products;
exception when duplicate_object then null;
end $$;

-- ================= SEED: CARDÁPIO DO BAR DO FIRMA =================
-- Fonte: arquivo do cardápio enviado pelo Daniel em 09/12/2026
-- (CARDAPIO_A4.docx_...pdf). Todos tipo BEBIDA, estação BAR.
--
-- NÃO incluídos de propósito:
-- Todos os itens dos dois arquivos foram incluídos (texto + fotos).
-- O bar pode cadastrar esses itens depois, na tela Cardápio do sistema.
-- Preços conferidos no arquivo (texto + fotos das páginas 25, 34, 35 e 37); nenhum preço foi inventado.
-- Itens das fotos adicionados em 09/12: 3 comidas e 19 bebidas (destilados, vinhos e taxa de rolha).
--
-- Cachaças saborizadas — dose 50 ml — R$ 5,00 cada:
insert into public.products (name, price, type, station) values
  ('Cachaça Abacaxi', 5.00, 'bebida', 'nenhum'),
  ('Cachaça Abacaxi c/ coco', 5.00, 'bebida', 'nenhum'),
  ('Cachaça Amendoim', 5.00, 'bebida', 'nenhum'),
  ('Cachaça Amora', 5.00, 'bebida', 'nenhum'),
  ('Cachaça Banana', 5.00, 'bebida', 'nenhum'),
  ('Cachaça Bruxa (Frutas Vermelhas)', 5.00, 'bebida', 'nenhum'),
  ('Cachaça Café', 5.00, 'bebida', 'nenhum'),
  ('Cachaça Catuaba', 5.00, 'bebida', 'nenhum'),
  ('Cachaça Carqueja', 5.00, 'bebida', 'nenhum'),
  ('Cachaça Chocolate', 5.00, 'bebida', 'nenhum'),
  ('Cachaça Cereja', 5.00, 'bebida', 'nenhum'),
  ('Cachaça Cambucci', 5.00, 'bebida', 'nenhum'),
  ('Cachaça Chiclete', 5.00, 'bebida', 'nenhum'),
  ('Cachaça Coco', 5.00, 'bebida', 'nenhum'),
  ('Cachaça Cravo e Canela', 5.00, 'bebida', 'nenhum'),
  ('Cachaça Doce de Leite', 5.00, 'bebida', 'nenhum'),
  ('Cachaça Dine (Mel e Gengibre)', 5.00, 'bebida', 'nenhum'),
  ('Cachaça Jabuticaba', 5.00, 'bebida', 'nenhum'),
  ('Cachaça Janela do Céu (Blue Ice)', 5.00, 'bebida', 'nenhum'),
  ('Cachaça Leite Condensado', 5.00, 'bebida', 'nenhum'),
  ('Cachaça Limão', 5.00, 'bebida', 'nenhum'),
  ('Cachaça Maracujá', 5.00, 'bebida', 'nenhum'),
  ('Cachaça Maça Verde', 5.00, 'bebida', 'nenhum'),
  ('Cachaça Menta', 5.00, 'bebida', 'nenhum'),
  ('Cachaça Milho Verde', 5.00, 'bebida', 'nenhum'),
  ('Cachaça Morango', 5.00, 'bebida', 'nenhum'),
  ('Cachaça Nutella', 5.00, 'bebida', 'nenhum'),
  ('Cachaça Pêssego', 5.00, 'bebida', 'nenhum'),
  ('Cachaça Pequi', 5.00, 'bebida', 'nenhum'),
  ('Cachaça Pimenta', 5.00, 'bebida', 'nenhum'),
  ('Cachaça Pistache', 5.00, 'bebida', 'nenhum'),
  ('Cachaça Rapadura', 5.00, 'bebida', 'nenhum'),
  ('Cachaça Uva', 5.00, 'bebida', 'nenhum'),
  -- Dine para viagem — garrafa comum 1 litro:
  ('Dine — garrafa 1L', 50.00, 'bebida', 'nenhum'),
  -- Cachaças de marca — dose:
  ('Cachaça Seleta', 10.00, 'bebida', 'nenhum'),
  ('Cachaça Soró', 5.00, 'bebida', 'nenhum'),
  ('Cachaça São Francisco', 8.00, 'bebida', 'nenhum'),
  ('Cachaça Ypióca', 6.00, 'bebida', 'nenhum'),
  ('Cachaça Ypióca Empalhada', 8.00, 'bebida', 'nenhum'),
  ('Cachaça Ypióca Guaraná', 5.00, 'bebida', 'nenhum'),
  -- Comidas (das fotos, pág. 25) — estação cozinha:
  ('Carne Cozida em Pedaços (Paleta)', 89.90, 'comida', 'cozinha'),
  ('Galera (Batata Frita, Linguiça e Nugget''s)', 119.90, 'comida', 'cozinha'),
  ('Anel de Cebola (20 unidades)', 34.90, 'comida', 'cozinha'),
  -- Destilados (das fotos, págs. 34 e 35) — dose:
  ('Conhaque Domecq 150mL', 15.00, 'bebida', 'nenhum'),
  ('Conhaque Presidente 150mL', 10.00, 'bebida', 'nenhum'),
  ('Canelinha da Rocha', 5.00, 'bebida', 'nenhum'),
  ('Martini 150mL', 15.00, 'bebida', 'nenhum'),
  ('Licor Stock', 15.00, 'bebida', 'nenhum'),
  ('Tequila Jose Cuervo', 20.00, 'bebida', 'nenhum'),
  ('Vodka Smirnoff', 13.00, 'bebida', 'nenhum'),
  ('Vodka Orloff', 12.00, 'bebida', 'nenhum'),
  ('Gin Seagers', 12.00, 'bebida', 'nenhum'),
  ('Gin Arpo', 15.00, 'bebida', 'nenhum'),
  ('Rum Bacardi', 15.00, 'bebida', 'nenhum'),
  ('Aperol 150mL', 25.00, 'bebida', 'nenhum'),
  ('Campari 150mL', 25.00, 'bebida', 'nenhum'),
  ('Catuaba 300mL', 15.00, 'bebida', 'nenhum'),
  -- Vinhos (das fotos, pág. 37) — garrafa 750 ml:
  ('Vinho Santa Carolina Carmenére 750mL', 89.90, 'vinhos', 'nenhum'),
  ('Vinho Santa Carolina Cabernet/Merlot 750mL', 89.90, 'vinhos', 'nenhum'),
  ('Vinho Santa Carolina Rosé 750mL', 89.90, 'vinhos', 'nenhum'),
  ('Vinho Reservado Sweet Red 750mL', 89.90, 'vinhos', 'nenhum'),
  -- Taxa de rolha (pág. 37) — para clientes que trazem a própria bebida:
  ('Taxa de Rolha (unidade)', 50.00, 'outros', 'nenhum'),
  -- Vinhos V01–V10 (das fotos, pág. 36) — garrafa 750 ml:
  ('Vinho Chalise Tinto Seco 750mL', 49.90, 'vinhos', 'nenhum'),
  ('Vinho Chalise Tinto Suave 750mL', 49.90, 'vinhos', 'nenhum'),
  ('Vinho Chalise Branco Seco 750mL', 49.90, 'vinhos', 'nenhum'),
  ('Vinho Chalise Branco Suave 750mL', 49.90, 'vinhos', 'nenhum'),
  ('Vinho Chalise Rosé Suave 750mL', 49.90, 'vinhos', 'nenhum'),
  ('Vinho Santa Helena Malbec 750mL', 89.90, 'vinhos', 'nenhum'),
  ('Vinho Santa Helena Cabernet Sauvignon 750mL', 89.90, 'vinhos', 'nenhum'),
  ('Vinho Santa Helena Merlot 750mL', 89.90, 'vinhos', 'nenhum'),
  ('Vinho Santa Helena Chardonnay 750mL', 89.90, 'vinhos', 'nenhum'),
  ('Vinho Gato Negro Cabernet Sauvignon 750mL', 99.90, 'vinhos', 'nenhum'),
  -- Whisky (das fotos, pág. 33):
  ('Whisky Old Eight', 10.00, 'bebida', 'nenhum'),
  ('Whisky Red Label', 20.00, 'bebida', 'nenhum'),
  ('Whisky Jack Daniels', 25.00, 'bebida', 'nenhum'),
  ('Whisky Old Parr', 30.00, 'bebida', 'nenhum'),
  -- Drinks (arquivo DRINKS_PRONTOS_A5.pdf) — todos preparados no bar:
  ('Aperol Spritz', 35.00, 'drink', 'bar'),
  ('Cuba Libre', 25.00, 'drink', 'bar'),
  ('Jack''n Coke', 30.00, 'drink', 'bar'),
  ('Kir Royale', 25.00, 'drink', 'bar'),
  ('Maracujack', 30.00, 'drink', 'bar'),
  ('Margarita Limão', 35.00, 'drink', 'bar'),
  ('Margarita Maracujá', 35.00, 'drink', 'bar'),
  ('Margarita Morango', 35.00, 'drink', 'bar'),
  ('Mimosa', 25.00, 'drink', 'bar'),
  ('Moscow Mule', 30.00, 'drink', 'bar'),
  ('Fireball Mule', 35.00, 'drink', 'bar'),
  ('Fireball Maracujá Mule', 35.00, 'drink', 'bar'),
  ('Mojito Limão', 30.00, 'drink', 'bar'),
  ('Mojito Maracujá', 30.00, 'drink', 'bar'),
  ('Mojito Morango', 35.00, 'drink', 'bar'),
  ('Mojito Maçã Verde', 35.00, 'drink', 'bar'),
  ('Negroni', 30.00, 'drink', 'bar'),
  ('Caipirinha Limão', 25.00, 'drink', 'bar'),
  ('Caipirinha Maracujá', 25.00, 'drink', 'bar'),
  ('Caipirinha Morango', 25.00, 'drink', 'bar'),
  ('Caipirinha Abacaxi', 25.00, 'drink', 'bar'),
  ('Caipivodka Limão', 30.00, 'drink', 'bar'),
  ('Caipivodka Maracujá', 30.00, 'drink', 'bar'),
  ('Caipivodka Morango', 30.00, 'drink', 'bar'),
  ('Caipivodka Abacaxi', 30.00, 'drink', 'bar'),
  ('Caipiríssima Limão', 30.00, 'drink', 'bar'),
  ('Caipiríssima Maracujá', 30.00, 'drink', 'bar'),
  ('Caipiríssima Morango', 30.00, 'drink', 'bar'),
  ('Caipiríssima Abacaxi', 30.00, 'drink', 'bar'),
  ('Fresh Piña Colada', 30.00, 'drink', 'bar'),
  ('Gin Tônica Arpo Limão Siciliano', 30.00, 'drink', 'bar'),
  ('Gin Tônica Arpo Maçã Verde', 30.00, 'drink', 'bar'),
  ('Gin Tônica Arpo Melancia', 30.00, 'drink', 'bar'),
  ('Gin Tônica Arpo Tangerina', 30.00, 'drink', 'bar'),
  ('Energy Gin Arpo', 35.00, 'drink', 'bar'),
  ('Sunset Gin', 35.00, 'drink', 'bar'),
  ('Strawberry Gin', 35.00, 'drink', 'bar'),
  ('Limão Siciliano Gin', 35.00, 'drink', 'bar'),
  ('Pêssego c/ Melancia Gin', 35.00, 'drink', 'bar'),
  ('Smirnoff Verão', 30.00, 'drink', 'bar'),
  ('Arco Íris', 25.00, 'drink', 'bar'),
  ('Crepúsculo', 35.00, 'drink', 'bar'),
  ('Hurricane', 35.00, 'drink', 'bar'),
  ('Lagoa Blue', 30.00, 'drink', 'bar'),
  ('Lagoa Red', 30.00, 'drink', 'bar'),
  ('Lagoa Green', 30.00, 'drink', 'bar'),
  ('Aperol Spritz Zero Álcool', 35.00, 'drink', 'bar'),
  ('Mimosa Zero Álcool', 25.00, 'drink', 'bar'),
  ('Kir Royale Zero Álcool', 25.00, 'drink', 'bar'),
  ('Gin Nulla Strawberry Zero Álcool', 35.00, 'drink', 'bar'),
  ('Gin Nulla Limão Siciliano Zero Álcool', 35.00, 'drink', 'bar'),
  ('Gin Nulla Sunset Zero Álcool', 35.00, 'drink', 'bar'),
  -- Comidas (das fotos, págs. 22–27) — estação cozinha:
  ('Batata Firma Boa (2 pessoas)', 54.90, 'comida', 'cozinha'),
  ('Batata Firma Boa (4 pessoas)', 89.90, 'comida', 'cozinha'),
  ('Batata Frita', 39.90, 'comida', 'cozinha'),
  ('Batata Du''Cheff', 54.90, 'comida', 'cozinha'),
  ('Linguiça', 49.90, 'comida', 'cozinha'),
  ('Batata c/ Linguiça', 79.90, 'comida', 'cozinha'),
  ('Nugget''s (15 unid.)', 39.90, 'comida', 'cozinha'),
  ('Nugget''s c/ Linguiça', 79.90, 'comida', 'cozinha'),
  ('Batata c/ Queijo e Carne Cozida', 119.90, 'comida', 'cozinha'),
  ('Salaminho e Provolone', 49.90, 'comida', 'cozinha'),
  ('Bolinho de Mandioca c/ Carne (12 unid.)', 44.90, 'comida', 'cozinha'),
  ('Quibe com Catupiry (12 unid.)', 44.90, 'comida', 'cozinha'),
  ('Bolinho de Bacalhau (10 unid.)', 79.90, 'comida', 'cozinha'),
  ('Salgadinho (20 unid.)', 34.90, 'comida', 'cozinha'),
  -- Cervejas, águas, refrigerantes, sucos e energético (das fotos, págs. 29–30):
  ('Cerveja Latão Brahma', 13.00, 'bebida', 'nenhum'),
  ('Cerveja Latão Skol', 13.00, 'bebida', 'nenhum'),
  ('Cerveja Long Neck Budweiser', 15.00, 'bebida', 'nenhum'),
  ('Cerveja Long Neck Heineken', 15.00, 'bebida', 'nenhum'),
  ('Água com Gás', 6.00, 'bebida', 'nenhum'),
  ('Água sem Gás', 6.00, 'bebida', 'nenhum'),
  ('Coca-Cola', 8.00, 'bebida', 'nenhum'),
  ('Coca-Cola Zero', 8.00, 'bebida', 'nenhum'),
  ('Guaraná Antártica', 8.00, 'bebida', 'nenhum'),
  ('Sprite', 8.00, 'bebida', 'nenhum'),
  ('Schweppes Citrus', 8.00, 'bebida', 'nenhum'),
  ('Água Tônica', 8.00, 'bebida', 'nenhum'),
  ('Suco Del Valle Manga', 8.00, 'bebida', 'nenhum'),
  ('Suco Del Valle Maracujá', 8.00, 'bebida', 'nenhum'),
  ('Suco Del Valle Pêssego', 8.00, 'bebida', 'nenhum'),
  ('Suco Del Valle Uva', 8.00, 'bebida', 'nenhum'),
  ('Energético Red Bull', 18.00, 'bebida', 'nenhum')
on conflict (lower(name)) do nothing;

-- Fim do arquivo. Conferência rápida (rodar no SQL Editor se quiser):
--   select count(*) from public.products;  -- deve dar 159
--   select type, station, count(*) from public.products group by 1, 2;
