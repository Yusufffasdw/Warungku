-- ===========================================================
-- Patch: foto menu (URL gambar) untuk kartu menu
-- Project: yymrgvwqnwuoeknwuaun  (Lamongan Barokah)
-- Jalankan SEKALI di Supabase → SQL Editor.
-- Aman dijalankan berulang (if not exists).
-- ===========================================================

alter table public.products
  add column if not exists image_url text;

-- Cek hasil:
--   select id, name, image_url from public.products order by sort limit 5;
