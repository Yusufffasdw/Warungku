# Database (Supabase)

Project: `yymrgvwqnwuoeknwuaun` · PostgreSQL 17 · region ap-northeast-1
(dibangun dari nol via `supabase/db-baru/01-skema.sql` — lihat
[`docs/DB-BARU-DARI-NOL.md`](../docs/DB-BARU-DARI-NOL.md))

> Pindah ke project Supabase baru:
> - Punya akses DB lama ini → [`docs/MIGRASI-SUPABASE-BARU.md`](../docs/MIGRASI-SUPABASE-BARU.md)
>   + script `tools/migrate-supabase-to-new.ps1` (semua data ikut).
> - Clone tanpa akses DB lama → bangun dari nol mengikuti
>   [`docs/DB-BARU-DARI-NOL.md`](../docs/DB-BARU-DARI-NOL.md) +
>   skema `supabase/db-baru/01-skema.sql`.

The live database is the source of truth. The **original** project this app was
cloned from (`qqthpckefdtmvkauboiv`, no access available) had been built with these
migrations (historical reference for the schema in `db-baru/01-skema.sql`):

1. `menu_and_qr_order_functions`
2. `staff_functions`
3. `rls_realtime_seed`
4. `security_fix_and_staff_rpcs`
5. `qris_storage_and_fixes`
6. `orders_served_at`
7. `fix_checkout_ambiguity`
8. `lock_down_function_grants`

> ⚠️ Do NOT run old `schema.sql` drafts against production — they began with
> `DROP TABLE` and would wipe all transactions.

## Tables
| Table | Purpose |
|---|---|
| `profiles` | Staff (owner/kasir), linked to `auth.users`. New sign-ups are **inactive** until an owner activates them. |
| `settings` | Single row: store name, receipt footer, `qr_open`, QRIS image path |
| `categories`, `products` | Menu |
| `ingredients` | 6 separate chicken stocks (Bakar/Goreng × Dada/Paha/Sayap) |
| `product_ingredients` | Recipe: which stock a menu uses (Paket 1 → Goreng Dada, Paket 2 → Bakar Dada) |
| `tables` | 6 tables, each with a rotatable `qr_token` |
| `table_sessions` | One open bill per table; also the paid/void record for cashier sales |
| `orders`, `order_items` | Orders (price & cost snapshotted for accurate reports) |
| `stock_movements` | Manual stock adjustment audit trail |
| `expenses` | Expenses (kasir can add, owner edits/deletes) |

## Buat akun staf pertama (via Supabase)

Akun pertama (Owner) tidak bisa dibuat dari aplikasi — halaman *Tambah Akun Staf*
di Pengaturan hanya muncul untuk Owner yang sudah login. Buat lewat Supabase:

### Cara 1 — Script admin (direkomendasikan)

Butuh `service_role` key (rahasia — jangan di-commit), dari Dashboard →
Settings → API. Script membuat user terkonfirmasi di Auth Admin API, lalu
men-upsert baris `profiles`-nya (`role` + `active = true`):

```powershell
$env:SUPABASE_SERVICE_ROLE_KEY = "<service_role key>"
node tools/create-supabase-staff.mjs --name "Mbak Indar" --email indar@warung.com --role owner
# password lewat prompt env agar tidak masuk history shell:
$env:STAFF_PASSWORD = "<password, min. 6 karakter>"
```

### Cara 2 — Manual di Dashboard

1. **Authentication → Users → Add user → Create user**: isi email + password,
   centang **Auto Confirm User** (wajib, kalau tidak user tidak bisa login).
2. **Table Editor → profiles**: pastikan ada baris dengan `id` = UUID user
   tadi. Trigger signup biasanya membuatnya `active = false` — ubah
   `name`, `role` (`owner`/`kasir`), dan `active = true`. Bila baris belum
   ada, Insert row manual. Bisa juga lewat SQL Editor:

```sql
insert into public.profiles (id, name, role, active)
values ('<UUID-dari-Authentication-Users>', 'Mbak Indar', 'owner', true)
on conflict (id) do update set name = excluded.name, role = excluded.role, active = true;
```

Setelah itu user bisa login di aplikasi. Akun staf berikutnya dibuat Owner
dari aplikasi: **Pengaturan → Akun Staf → Tambah** (RPC `owner_create_staff`).

## Security model
- RLS on every table. `anon` (customer phone) can read **nothing** directly.
- Customers use only 4 RPCs: `menu_public`, `shop_info`, `place_customer_order` (requires valid table QR token), `order_status` (by order UUIDs the phone created).
- Every staff RPC checks `is_staff()` / `is_owner()` internally **and** has `EXECUTE` revoked from `anon`.
- Stock is locked (`SELECT … FOR UPDATE`) when an order is placed, so two tables can't take the last piece. Rejected/voided orders restore stock.
- QRIS image lives in a private Storage bucket `qris`, served to staff via short-lived signed URLs.
