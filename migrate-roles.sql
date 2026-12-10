-- MIGRAÇÃO: várias funções por usuário (rodar UMA VEZ no SQL Editor do Supabase).
-- Converte a coluna `role` (uma função só) em `roles` (lista de funções).
-- Quem já existe keeps a função atual como única função da lista.
-- ATENÇÃO: este script só pode rodar uma vez (na segunda vez a coluna `role` já não existe).

-- 1) Remove as funções antigas (elas usam a coluna `role`).
drop function if exists public.fn_login(text, text);
drop function if exists public.fn_setup_admin(text, text, text, text);
drop function if exists public.fn_validate_session(text);
drop function if exists public.fn_list_users(text);
drop function if exists public.fn_create_user(text, text, text, text, text, text);
drop function if exists public.fn_set_user_active(text, uuid, boolean);
drop function if exists public.fn_change_password(text, uuid, text, text);

-- 2) Converte a coluna.
alter table public.users add column if not exists roles text[] not null default '{}';
update public.users set roles = array[role];
alter table public.users drop column role;
alter table public.users add constraint users_roles_check check (roles <@ array['admin', 'garcom', 'cozinha', 'bar', 'caixa'] and cardinality(roles) > 0);

-- 3) Recria as funções com `roles` (definições iguais às do supabase.sql atualizado).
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

-- 4) Permissões de execução das funções para o app (anon key).
grant execute on function public.fn_login(text, text) to anon, authenticated;
grant execute on function public.fn_setup_admin(text, text, text, text) to anon, authenticated;
grant execute on function public.fn_validate_session(text) to anon, authenticated;
grant execute on function public.fn_list_users(text) to anon, authenticated;
grant execute on function public.fn_create_user(text, text, text, text[], text, text) to anon, authenticated;
grant execute on function public.fn_set_user_active(text, uuid, boolean) to anon, authenticated;
grant execute on function public.fn_change_password(text, uuid, text, text) to anon, authenticated;

-- Conferência (rodar depois, separadamente):
--   select username, roles from public.users;
--   select column_name, data_type from information_schema.columns where table_name = 'users' and column_name = 'roles';
