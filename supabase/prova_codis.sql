-- Comptador de palades: codis de prova d'un sol ús.
-- Executa-ho un cop a Supabase: SQL Editor > New query > enganxa > Run.
-- Només hi ha els codis xifrats (SHA-256); els codis reals no són al repositori.

create table if not exists public.prova_codis (
  hash text primary key,
  activat_at timestamptz
);
alter table public.prova_codis enable row level security;
-- Sense polítiques: ningú no pot llegir ni canviar la taula directament.

create or replace function public.activar_prova(p_hash text)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare ok boolean;
begin
  update public.prova_codis set activat_at = now()
   where hash = p_hash and activat_at is null
  returning true into ok;
  return coalesce(ok, false);
end $$;

revoke all on function public.activar_prova(text) from public;
grant execute on function public.activar_prova(text) to anon, authenticated;

insert into public.prova_codis (hash) values
  ('1e5be4727274e503f149603f93907159e1a75dd1d3af2bb16a40202cb378f986'),
  ('e2f5f585adb0319e7839d955d2338b57bdf0841bbc7d5de4e7a352de24194ea9'),
  ('0ee4309019be21916df615a1c459cc81bed82ccb89198ce6af1040d4fcb3727f'),
  ('d7f46b2fcf5686b94e65b6cf638bc1e3c15d959b241198f105404b4f357319b7'),
  ('f83e6916d3005afee518c5b4c67d5864c350c96adf31712866bb8e3e7bb89a1c'),
  ('fea0c6bfe80f8a1fdd732f887343870f2645e97a34d478ee5b8ba534b9e4b1b4'),
  ('54ea722e6c0dcdb5b446bc0178e5da224a58101ae56c9e4a22dd70ba90c95875'),
  ('b719867abde67ef03b4919f18147a4f80441d0237188d5cfac7ef25243670324'),
  ('bd8e22ab4b8dc6bb6d97e86caf25c76d5da4e71be6e43d1c8679e3ae36a569dc'),
  ('615cba9ff1384d1489224d093777e5ff13117d10277d2b3d21869d9dde6d5a80')
on conflict do nothing;
