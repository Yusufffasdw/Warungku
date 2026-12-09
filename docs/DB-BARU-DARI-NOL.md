# Database Baru dari Nol (Untuk Project Clone Tanpa Akses DB Lama)

Situasi ini berbeda dari [`MIGRASI-SUPABASE-BARU.md`](MIGRASI-SUPABASE-BARU.md):

- **DB lama** = project Supabase **`qqthpckefdtmvkauboiv`** — yang sekarang dipakai
  aplikasi clone ini (alamatnya di `js/config.js`). Project ini milik orang lain;
  kamu **tidak punya** password database-nya, jadi *dump/backup penuh tidak bisa*.
- **DB baru** = project Supabase **milikmu sendiri** yang akan kamu buat — hanya
  project ini yang password database-nya kamu punya.
- Karena itu skema dibangun ulang dari nol dari kode aplikasi
  (`supabase/db-baru/01-skema.sql`): 12 tabel, trigger profil, 18 RPC, RLS,
  realtime, bucket Storage `qris`, dan seed menu/stok awal.
  File tersebut sudah diuji di PostgreSQL lokal (order QR, checkout, diskon,
  void oleh owner, buat akun kasir, stok tidak bisa minus, anon tidak bisa
  membaca tabel langsung).

> **Yang tidak ikut pindah** (mulai dari nol di DB baru): riwayat transaksi &
> pengeluaran lama, akun staf lama, file gambar QRIS, dan token QR meja lama.
> QR yang sudah tertempel di meja harus **dicetak ulang** dari Pengaturan
> (token di DB baru berbeda). Harga/HPP menu hasil seed adalah *nilai demo awal
> proyek* — periksa & sesuaikan di halaman **Menu** sebelum dipakai.

## Langkah 1 — Buat project Supabase milikmu

1. Buka <https://database.new> → **New project**.
2. Nama: misalnya `Warungku`. Region: **Northeast Asia (Tokyo) — `ap-northeast-1`**.
3. **Database password**: buat yang kuat, simpan di password manager.
4. Tunggu sampai project *healthy*. Catat **Project ref** dari URL-nya
   (`https://<ref-baru>.supabase.co`).

## Langkah 2 — Jalankan skema (sekali, di SQL Editor project BARU)

1. Di project baru: **SQL Editor → New query**.
2. Tempel **seluruh isi** [`supabase/db-baru/01-skema.sql`](../supabase/db-baru/01-skema.sql) → **Run**.
3. Pastikan tidak ada error merah. File ini membuat: semua tabel + RPC + RLS +
   trigger profil, mengaktifkan Realtime untuk `orders`, `table_sessions`,
   `ingredients`, `products`, `settings`, membuat bucket privat `qris` +
   policy-nya, dan mengisi seed (5 kategori, 12 menu, 6 stok ayam,
   6 meja, 1 baris pengaturan).

## Langkah 3 — Buat akun Owner pertama

Di project baru:

1. **Authentication → Users → Add user → Create user**: email + password,
   centang **Auto Confirm User**.
2. **SQL Editor**, aktifkan profilnya menjadi Owner:

```sql
insert into public.profiles (id, name, role, active)
values ('<UUID-user-dari Authentication>', 'Mbak Indar', 'owner', true)
on conflict (id) do update
  set name = excluded.name, role = excluded.role, active = true;
```

(UUID bisa dilihat di Authentication → Users → klik user-nya.
Trigger skema sudah membuat baris profil `kasir`/nonaktif — perintah di atas
mengubahnya menjadi Owner aktif.)

Verifikasi cepat: **Table Editor → profiles** menampilkan Owner kamu `active = true`.

## Langkah 4 — Arahkan aplikasi ke project baru

Di repo ini yang harus berubah dari project lama (`qqthpckefdtmvkauboiv`) ke barumu:

1. `js/config.js` — `url` dan `anonKey` (Dashboard project baru → **Settings → API Keys**).
2. `index.html` — `<link rel="preconnect">` ke `https://<ref-baru>.supabase.co`.
3. `tools/create-supabase-staff.mjs` — `DEFAULT_URL`.
4. `sw.js` — naikkan `VERSION` (mis. `wk-pos-v2.0.2`) agar cache config lama dibuang.
5. `supabase/README.md` — perbarui nomor project.

> Setelah Langkah 2–3 selesai, kirimkan **URL + anon key project baru**
> (anon key bersifat publik) — perubahan di atas bisa dilakukan/dibantu dari sini.

## Langkah 5 — Isi data awal dari aplikasi (login sebagai Owner baru)

1. **Stok** → *Isi Stok Pagi*: sesuaikan angka stok ayam hari pertama
   (seed awal 40/45/40 per jenis — silakan diubah).
2. **Menu** → periksa harga, HPP, dan resep tiap menu (seed dari demo awal proyek).
3. **Pengaturan** → **Profil Warung** (nama, alamat, telepon, footer struk),
   naikkan **QRIS Warung** (upload gambar), lalu **QR Meja → Cetak Semua**
   dan tempel QR baru di meja.
4. **Pengaturan → Akun Staf → Tambah** untuk akun kasir berikutnya
   (atau `tools/create-supabase-staff.mjs` dengan service_role key project baru).

## Langkah 6 — Smoke test

- [ ] Login Owner baru berhasil; menu Pengaturan tampil.
- [ ] Login Kasir (assistant): bisa Kasir/Meja/Pesanan/Stok, tidak bisa Pengaturan.
- [ ] Scan QR meja baru → pesan dari HP masuk ke halaman Pesanan + bunyi (Realtime).
- [ ] Sajikan → Meja → Bayar (tunai & QRIS) → struk tercetak, stok berkurang.
- [ ] Kasir tidak bisa void transaksi lunas; Owner bisa, stok kembali.
- [ ] Tambah akun staf dari Pengaturan, login dengan akun baru itu.
- [ ] Laporan & Keuangan terbaca (mulai dari nol sejak cutoff).

## Troubleshooting — login berhasil tapi kembali ke layar login

Penyebab tersering: baris `profiles` untuk user tersebut **tidak ada**, **UUID-nya
tidak sama** dengan user di Authentication, atau **belum aktif** (`active = false`).

1. **Authentication → Users**: pastikan user ada dan *Email confirmed*.
2. **Table Editor → profiles**: cari baris dengan `id` = UUID user itu persis.
   Tidak ada / `role` masih `kasir` / `active` bukan `true` → jalankan lagi
   snippet pengaktifan Owner di Langkah 3 dengan UUID tersebut, lalu cek hasilnya.
3. Bila profil sudah benar tapi tetap kembali ke login, jalankan patch RLS
   profil berikut sekali di SQL Editor (memperbaiki policy lama yang membuat
   profil nonaktif tidak terbaca oleh pemiliknya):

```sql
drop policy if exists "profiles staf bisa melihat" on public.profiles;
create policy "profiles staf bisa melihat" on public.profiles
  for select to authenticated
  using (id::text = auth.uid()::text or public.is_staff());
```

4. Logout, lalu login ulang (hard refresh `Ctrl+Shift+R` bila perlu).
   Profil yang belum aktif sekarang menampilkan layar *"Akun belum aktif"*
   alih-alih kembali diam-diam ke form login.

### Patch lanjutan (skema versi awal — jalankan sekali di SQL Editor)

Dua perbaikan kontrak ditemukan setelah skema pertama terpasang. File
`01-skema.sql` di repo sudah memuat keduanya; untuk database yang sudah
terpasang dari file versi lama, jalankan patch berikut:

1. **`shop_info` harus mengembalikan objek JSON, bukan tabel.** Versi
   `RETURNS TABLE` membuat PostgREST mengembalikan array, sehingga halaman
   pelanggan selalu menampilkan “QR tidak valid”. Perbaikan (return type
   berubah, jadi harus DROP dulu):

```sql
drop function if exists public.shop_info(text);
create function public.shop_info(p_token text)
returns jsonb language plpgsql volatile security definer set search_path = ''
as $$
declare
  v_row record;
begin
  select s.store_name, s.address, s.phone, s.qr_open, t.id as table_no
    into v_row
    from public.settings s
    left join public.tables t on t.qr_token = p_token and t.active
   where s.id = 1;
  return jsonb_build_object(
    'store_name', v_row.store_name,
    'address', v_row.address,
    'phone', v_row.phone,
    'qr_open', coalesce(v_row.qr_open, false),
    'table_no', v_row.table_no
  );
end;
$$;
revoke all on function public.shop_info(text) from public;
grant execute on function public.shop_info(text) to anon, authenticated;
```

2. **`owner_create_staff` membuat baris `auth.identities`** (aman, dibungkus
   exception guard) agar user hasil RPC bisa login di GoTrue versi baru.
   Salin definisi fungsi `owner_create_staff` terbaru dari
   `supabase/db-baru/01-skema.sql` lalu jalankan (signature sama,
   `CREATE OR REPLACE` biasa). Terapkan sebelum memakai fitur
   Pengaturan → Tambah Akun Staf untuk pertama kali.

## Catatan

- **Jangan hapus** project lama clone-mu sampai DB baru terverifikasi — app yang
  masih menunjuk config lama akan tetap menulis ke DB lama.
- File [`tools/migrate-supabase-to-new.ps1`](MIGRASI-SUPABASE-BARU.md) hanya
  berguna bila suatu saat kamu **memiliki** akses DB lama (mis. diberi password/
  dump oleh pemilik asli). Tanpa akses itu, jalur file ini yang dipakai.
- Bila nanti pemilik asli memberi dump/backup project lama, data lama tetap bisa
  di-restore ke project baru — tapi itu menimpa isi DB baru; lakukan hanya
  sebelum cutoff pemakaian.
