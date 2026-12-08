# Migrasi ke Project Supabase Baru (Semua Data Ikut)

> ⚠️ Panduan ini hanya berlaku bila kamu **memiliki akses database project lama**
> (password DB / Dashboard-nya). Bila project ini clone dan kamu tidak punya
> akses itu — seperti situasi sekarang — pakai
> [`DB-BARU-DARI-NOL.md`](DB-BARU-DARI-NOL.md) sebagai gantinya.

Memindahkan seluruh isi project Supabase lama (`qqthpckefdtmvkauboiv`) ke project
baru — tabel, RPC, RLS, user Auth, dan semua histori transaksi — mengikuti
panduan resmi Supabase:
<https://supabase.com/docs/guides/platform/migrating-within-supabase/backup-restore>

> ⚠️ Project lama **tidak diubah** oleh proses ini. Jangan pause/hapus project
> lama sampai migrasi terverifikasi (jadi rollback selalu tersedia).

## Tahap 0 — Prasyarat di komputer kamu

- **Node.js** (sudah terpakai di repo ini) — Supabase CLI dijalankan lewat `npx`, tidak perlu install terpisah.
- **`psql`** — install PostgreSQL 17 dari <https://www.postgresql.org/download/windows/>
  (centang *PostgreSQL Server* + *Command Line Tools*), tambahkan folder
  `C:\Program Files\PostgreSQL\17\bin` ke `PATH`, lalu **tutup dan buka ulang terminal**.
  Cek: `psql --version`.

## Tahap 1 — Buat project Supabase baru

1. Buka <https://database.new> → login → **New project**.
2. Nama: misalnya `Warungku` (nama project baru), organization: sama seperti project lama.
3. Region: **Northeast Asia (Tokyo) — `ap-northeast-1`**, sama dengan project lama.
4. **Database password**: buat yang kuat dan **simpan di password manager**. Password
   ini yang akan dipakai sebagai `<PASSWORD_DB>` di connection string. (Lupa? bisa
   di-reset kapan saja di Database → Settings; reset password tidak mengganggu aplikasi.)

Tunggu sampai project berstatus *healthy*.

## Tahap 2 — Ambil connection string kedua project

Di tiap project: tombol **Connect** di atas Dashboard → **Session pooler / Direct connection**.
Pakai yang **direct** bila bisa; bila gagal konek (jaringan tanpa IPv6), pakai **session pooler**:

```
Direct : postgresql://postgres:<PASSWORD_DB>@db.<PROJECT_REF>.supabase.co:5432/postgres
Pooler : postgresql://postgres.<PROJECT_REF>:<PASSWORD_DB>@aws-0-ap-northeast-1.pooler.supabase.com:5432/postgres
```

- Project lama: ref `qqthpckefdtmvkauboiv`
  → `postgresql://postgres:<PASSWORD_DB_LAMA>@db.qqthpckefdtmvkauboiv.supabase.co:5432/postgres`
- Project baru: ref dari URL barunya (`https://<ref-baru>.supabase.co`).

Connection string berisi password — setel lewat environment variable di PowerShell,
**jangan** ditulis ke file, commit, atau dikirim ke chat.

## Tahap 3 — Backup dari project lama

```powershell
cd <folder-repo-Warungku>
$env:OLD_DB_URL = "postgresql://postgres:<PASSWORD_DB_LAMA>@db.qqthpckefdtmvkauboiv.supabase.co:5432/postgres"
.\tools\migrate-supabase-to-new.ps1 -BackupOnly
```

Script membuat folder `migration-backup-<tanggal-jam>\` berisi:

| File | Isi |
|---|---|
| `roles.sql` | Role/objek kustom |
| `schema.sql` | Semua tabel, RPC, RLS, trigger (termasuk skema `auth` & `storage`) |
| `data.sql` | Semua data: produk, stok, transaksi, user Auth (password ter-hash), profil, dll. |

> 🔒 Folder backup berisi **seluruh data + hash password**. Folder ini sudah
> di-ignore oleh `.gitignore` — jangan di-upload/di-push/di-share. Hapus setelah
> migrasi sukses terverifikasi.

## Tahap 4 — Restore ke project baru

Project baru harus **masih kosong** (project baru dari Supabase memang kosong).

```powershell
$env:NEW_DB_URL = "postgresql://postgres:<PASSWORD_DB_BARU>@db.<ref-baru>.supabase.co:5432/postgres"
.\tools\migrate-supabase-to-new.ps1 -RestoreOnly
```

Script meminta ketik `RESTORE` sebagai konfirmasi, lalu menjalankan satu transaksi:

```powershell
psql --single-transaction --variable ON_ERROR_STOP=1 `
  --file roles.sql --file schema.sql `
  --command "SET session_replication_role = replica" `
  --file data.sql --dbname $env:NEW_DB_URL
```

(`SET session_replication_role = replica` menonaktifkan trigger & FK sesaat agar
urutan insert data tidak bentrok — sesuai panduan resmi Supabase.)

## Tahap 5 — Konfigurasi manual (memang tidak ikut terbawa)

Sesuai catatan resmi Supabase, hal berikut **tidak** ikut dalam dump SQL:

1. **File Storage** — metadata bucket `qris` ikut, tapi **file gambar QRIS tidak**.
   Di project baru: **Storage → New bucket** → nama `qris`, **Private**. Setelah
   aplikasi diarahkan ke project baru (Tahap 6), upload ulang gambar QRIS dari
   **Pengaturan → QRIS Warung**. Jangan hapus project lama sebelum gambar ter-upload ulang.
2. **Realtime** — di project baru: **Database → Publications → `supabase_realtime`** →
   aktifkan tabel: `orders`, `table_sessions`, `ingredients`, `products`, `settings`
   (tabel yang dipantau `Live.start()` di `js/db.js`). Atau via SQL Editor:
   `alter publication supabase_realtime add table public.orders, public.table_sessions, public.ingredients, public.products, public.settings;`
3. **Extensions** — cek **Database → Extensions**: `pgcrypto` aktif (dipakai `crypt()`/`gen_salt()` oleh RPC staff).
4. **Auth settings & API keys** — project baru punya URL & key sendiri; langkah berikutnya.

## Tahap 6 — Arahkan aplikasi ke project baru

Di repo ini, ganti referensi project lama (`qqthpckefdtmvkauboiv`) ke yang baru:

1. `js/config.js` — `url` dan `anonKey` (anon key client publik: Dashboard project
   baru → **Settings → API Keys**). Ini satu-satunya perubahan wajib di kode aplikasi.
2. `index.html` — `<link rel="preconnect">` ke `https://<ref-baru>.supabase.co`.
3. `tools/create-supabase-staff.mjs` — `DEFAULT_URL` (atau set env `SUPABASE_URL`).
4. `sw.js` — naikkan `VERSION` (mis. `wk-pos-v2.0.2`) agar tablet/kasir lama membuang cache config lama.
5. `supabase/README.md` — perbarui nomor project.

(Semua perubahan di atas bisa dilakukan/dibantu dari sini — cukup kabari setelah
Tahap 4–5 selesai dan berikan URL + anon key project barunya; anon key memang
bersifat publik sesuai komentar di `js/config.js`.)

## Tahap 7 — Smoke test sebelum cutoff

Jalankan aplikasi melawan project baru, lalu periksa satu per satu:

- [ ] Login Owner lama berhasil (password sama — ikut terbawa dari dump Auth).
- [ ] Login Kasir lama berhasil; menu Kasir tidak bisa membuka Pengaturan.
- [ ] Jumlah produk, stok, meja, dan settings sama dengan project lama.
- [ ] Halaman pelanggan QR (`pesan/?t=…`) bisa dibuka dan memesan; pesanan masuk ke tablet (Realtime).
- [ ] Checkout kasir mengurangi stok; void oleh Owner mengembalikan stok.
- [ ] Tambah akun staf dari Pengaturan berfungsi (RPC `owner_create_staff`).
- [ ] Upload gambar QRIS dari Pengaturan → QRIS tersimpan dan tampil saat checkout QRIS.
- [ ] Laporan & Keuangan: total sama dengan project lama.

## Tahap 8 — Cutover & bersih-bersih

- Deploy/pakai aplikasi dengan config baru. Project lama biarkan saja beberapa hari
  sebagai cadangan; **jangan dihapus** sebelum yakin.
- Hapus folder `migration-backup-*` secara permanen setelah yakin (berisi semua data sensitif).
- Bila password DB pernah terbagi lewat chat/file, reset di Database → Settings.

## Troubleshooting

| Gejala | Penyebab & perbaikan |
|---|---|
| `psql is not recognized` | PostgreSQL belum terinstall / folder `bin` belum masuk `PATH` — buka terminal baru setelah memperbaikinya. |
| Koneksi timeout / IPv6 error | Pakai connection string **Session pooler** (Tahap 2), bukan direct. |
| `must be owner of table` / `permission denied to grant role "postgres"` saat restore | Normal di dump Supabase: di `schema.sql` komentar-kan baris `ALTER … OWNER TO "supabase_admin"`, dan di `roles.sql` komentar-kan baris `GRANT "postgres" TO "cli_login_postgres" …`, lalu ulangi restore. |
| `relation "public.xxx" does not exist` di aplikasi | Restore schema belum berhasil / sebagian — ulangi Tahap 4 (restore bersifat satu transaksi, jadi tidak ada sisa setengah jalan). |
| Pesanan QR masuk tapi tidak bunyi / tidak live | Realtime publication belum diaktifkan (Tahap 5 no. 2). Aplikasi tetap polling tiap 15 detik sebagai cadangan. |
| Gambar QRIS kosong | File storage tidak ikut terbawa — upload ulang (Tahap 5 no. 1). |
| Login `Email not confirmed` | User Auth ikut terbawa apa adanya; di project lama user itu memang belum terkonfirmasi. Aktifkan manual: Authentication → Users → user → *Confirm email*, atau buat ulang via `tools/create-supabase-staff.mjs`. |
