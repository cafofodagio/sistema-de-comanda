-- ============================================================
-- Migração: categorias Drink e Outros (12/12/2026)
-- Rodar UMA vez no SQL Editor do Supabase (projeto bar-do-firma).
-- - products.type passa a aceitar: comida, bebida, drink, outros
-- - station passa a aceitar 'nenhum' (categoria Outros, sem preparo)
-- - os 52 drinks do arquivo DRINKS_PRONTOS migram de Bebida para Drink
-- - a Taxa de Rolha migra para Outros (não precisa de preparo)
-- Pode rodar de novo sem estragar nada (updates são idempotentes).
-- ============================================================

do $$
declare c record;
begin
  for c in
    select conname, conrelid::regclass::text as tbl
    from pg_constraint
    where contype = 'c'
      and conrelid in ('public.products'::regclass, 'public.order_items'::regclass)
      and (pg_get_constraintdef(oid) like '%type%' or pg_get_constraintdef(oid) like '%station%')
  loop
    execute format('alter table %s drop constraint %I', c.tbl, c.conname);
  end loop;
end $$;

alter table public.products
  add constraint products_type_check check (type in ('comida', 'bebida', 'drink', 'outros')),
  add constraint products_station_check check (station in ('cozinha', 'bar', 'nenhum'));

alter table public.order_items
  add constraint order_items_station_check check (station in ('cozinha', 'bar', 'nenhum'));

update public.products set type = 'drink', station = 'bar'
where name in (
  'Aperol Spritz',
  'Cuba Libre',
  'Jack''n Coke',
  'Kir Royale',
  'Maracujack',
  'Margarita Limão',
  'Margarita Maracujá',
  'Margarita Morango',
  'Mimosa',
  'Moscow Mule',
  'Fireball Mule',
  'Fireball Maracujá Mule',
  'Mojito Limão',
  'Mojito Maracujá',
  'Mojito Morango',
  'Mojito Maçã Verde',
  'Negroni',
  'Caipirinha Limão',
  'Caipirinha Maracujá',
  'Caipirinha Morango',
  'Caipirinha Abacaxi',
  'Caipivodka Limão',
  'Caipivodka Maracujá',
  'Caipivodka Morango',
  'Caipivodka Abacaxi',
  'Caipiríssima Limão',
  'Caipiríssima Maracujá',
  'Caipiríssima Morango',
  'Caipiríssima Abacaxi',
  'Fresh Piña Colada',
  'Gin Tônica Arpo Limão Siciliano',
  'Gin Tônica Arpo Maçã Verde',
  'Gin Tônica Arpo Melancia',
  'Gin Tônica Arpo Tangerina',
  'Energy Gin Arpo',
  'Sunset Gin',
  'Strawberry Gin',
  'Limão Siciliano Gin',
  'Pêssego c/ Melancia Gin',
  'Smirnoff Verão',
  'Arco Íris',
  'Crepúsculo',
  'Hurricane',
  'Lagoa Blue',
  'Lagoa Red',
  'Lagoa Green',
  'Aperol Spritz Zero Álcool',
  'Mimosa Zero Álcool',
  'Kir Royale Zero Álcool',
  'Gin Nulla Strawberry Zero Álcool',
  'Gin Nulla Limão Siciliano Zero Álcool',
  'Gin Nulla Sunset Zero Álcool'
);

update public.products set type = 'outros', station = 'nenhum'
where name = 'Taxa de Rolha (unidade)';

-- Conferência: deve mostrar comida 17, bebida 89, drink 52, outros 1 (total 159)
select type, station, count(*) from public.products group by 1, 2 order by 1, 2;
