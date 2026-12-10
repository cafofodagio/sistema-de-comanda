-- Adiciona a edição de funções de usuários já cadastrados (rodar no SQL Editor do Supabase).
-- Função nova (create or replace): pode rodar mais de uma vez sem problema.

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

grant execute on function public.fn_set_user_roles(text, uuid, text[]) to anon, authenticated;
