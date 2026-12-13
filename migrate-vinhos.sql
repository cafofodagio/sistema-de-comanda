-- ============================================================
-- Migração: categoria Vinhos + bebidas sem preparo (13/12/2026)
-- Rodar UMA vez no SQL Editor do Supabase (projeto bar-do-firma).
-- - products.type passa a aceitar também 'vinhos'
-- - os 14 vinhos (nomes começando com "Vinho") migram de Bebida
--   para Vinhos, sem preparo
-- - bebidas deixam de ter preparo (station 'nenhum'): só os
--   drinks continuam indo para a fila do bar
-- Pode rodar de novo sem estragar nada (updates são idempotentes).
-- ============================================================

do $$
declare c record;
begin
  for c in
    select conname, conrelid::regclass::text as tbl
    from pg_constraint
    where contype = 'c'
      and conrelid = 'public.products'::regclass
      and pg_get_constraintdef(oid) like '%type%'
  loop
    execute format('alter table %s drop constraint %I', c.tbl, c.conname);
  end loop;
end $$;

alter table public.products
  add constraint products_type_check check (type in ('comida', 'bebida', 'vinhos', 'drink', 'outros'));

update public.products set type = 'vinhos', station = 'nenhum'
where type = 'bebida' and name ilike 'Vinho%';

update public.products set station = 'nenhum'
where type = 'bebida';

-- Conferência: comida/cozinha 17, bebida/nenhum 75, vinhos/nenhum 14,
-- drink/bar 52, outros/nenhum 3 (total 161)
select type, station, count(*) from public.products group by 1, 2 order by 1, 2;
