#!/usr/bin/env node
/**
 * Buat akun staf Warungku langsung dari Supabase (Auth Admin API + profiles).
 *
 * Kenapa butuh service_role key? Membuat user yang langsung aktif dari luar
 * aplikasi hanya bisa lewat Auth Admin API. Key itu RAHASIA — jangan pernah
 * di-commit / ditulis ke file. Beri lewat environment variable:
 *
 *   PowerShell:
 *     $env:SUPABASE_SERVICE_ROLE_KEY = "<service_role key dari Dashboard > Settings > API>"
 *     node tools/create-supabase-staff.mjs --name "Mbak Indar" --email indar@warung.com --password "rahasia123" --role owner
 *
 *   Password boleh juga lewat env agar tidak masuk history shell:
 *     $env:STAFF_PASSWORD = "rahasia123"
 *     node tools/create-supabase-staff.mjs --name "Mbak Indar" --email indar@warung.com --role owner
 *
 * Ambil key: Supabase Dashboard project ini > Settings > API > service_role
 * (label baru: "secret key"). Project: yymrgvwqnwuoeknwuaun
 */
const DEFAULT_URL = 'https://yymrgvwqnwuoeknwuaun.supabase.co'; // sama dengan js/config.js

function parseArgs(argv) {
  const args = {};
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i];
    if (!a.startsWith('--')) continue;
    const key = a.slice(2);
    if (key === 'dry-run' || key === 'help' || key === 'reset-password') args[key] = true;
    else { args[key] = argv[++i]; }
  }
  return args;
}

const args = parseArgs(process.argv.slice(2));
const HELP = `Pakai:
  set SUPABASE_SERVICE_ROLE_KEY (wajib, dari Dashboard > Settings > API)
  node tools/create-supabase-staff.mjs --name "Nama" --email a@b.com --password "****" --role owner|kasir [--dry-run] [--reset-password]

  --role            owner | kasir (default: kasir)
  --dry-run         tampilkan rencana saja, tanpa menghubungi Supabase
  --reset-password  jika email sudah terdaftar, perbarui password-nya juga
  Password bisa juga dari env STAFF_PASSWORD.`;

if (args.help) { console.log(HELP); process.exit(0); }

const url = (process.env.SUPABASE_URL || DEFAULT_URL).replace(/\/$/, '');
const serviceKey = process.env.SUPABASE_SERVICE_ROLE_KEY || process.env.SUPABASE_SECRET_KEY || '';
const name = String(args.name || '').trim();
const email = String(args.email || '').trim().toLowerCase();
const role = String(args.role || 'kasir').trim().toLowerCase();
const password = String(args.password || process.env.STAFF_PASSWORD || '');
const dryRun = !!args['dry-run'];

const fail = msg => { console.error(`✖ ${msg}`); process.exit(1); };
if (!name) fail(`--name wajib diisi.\n${HELP}`);
if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) fail(`--email tidak valid: "${email}"`);
if (!['owner', 'kasir'].includes(role)) fail(`--role harus "owner" atau "kasir", dapat: "${role}"`);
if (password.length < 6) fail('Password wajib diisi, minimal 6 karakter (beri lewat --password atau env STAFF_PASSWORD).');
if (!dryRun && !serviceKey) fail('SUPABASE_SERVICE_ROLE_KEY belum disetel. Ambil dari Supabase Dashboard > Settings > API (service_role / secret key), lalu:\n  $env:SUPABASE_SERVICE_ROLE_KEY = "<key>"');

if (dryRun) {
  console.log('— DRY RUN (tidak ada yang dibuat) —');
  console.log(`Project      : ${url}`);
  console.log(`Email        : ${email}`);
  console.log(`Nama         : ${name}`);
  console.log(`Role         : ${role} (profiles.active = true)`);
  console.log('Langkah      : 1) POST /auth/v1/admin/users (email_confirm: true)');
  console.log('               2) POST /rest/v1/profiles?on_conflict=id (upsert)');
  process.exit(0);
}

async function api(path, { method = 'GET', body, headers = {} } = {}) {
  const res = await fetch(`${url}${path}`, {
    method,
    headers: {
      apikey: serviceKey,
      Authorization: `Bearer ${serviceKey}`,
      'Content-Type': 'application/json',
      ...headers,
    },
    body: body ? JSON.stringify(body) : undefined,
  });
  const text = await res.text();
  let json;
  try { json = JSON.parse(text); } catch { json = { message: text }; }
  if (!res.ok) {
    const e = new Error(json.msg || json.message || json.error_description || `HTTP ${res.status}`);
    e.status = res.status; e.code = json.code; throw e;
  }
  return json;
}

async function findUserByEmail(target) {
  for (let page = 1; page <= 10; page++) {
    const { users = [] } = await api(`/auth/v1/admin/users?page=${page}&per_page=1000`);
    const found = users.find(u => u.email?.toLowerCase() === target);
    if (found || users.length < 1000) return found || null;
  }
  return null;
}

let user;
try {
  user = await api('/auth/v1/admin/users', {
    method: 'POST',
    body: { email, password, email_confirm: true, user_metadata: { name, role } },
  });
  console.log(`✔ User Auth dibuat: ${user.email} (id: ${user.id})`);
} catch (err) {
  if (err.status === 422 || /already.*registered|already been registered/i.test(err.message)) {
    user = await findUserByEmail(email);
    if (!user) fail(`Email ${email} sudah terdaftar, tapi tidak ditemukan lewat Admin API. Cek di Dashboard > Authentication > Users.`);
    console.log(`ℹ User Auth sudah ada: ${user.email} (id: ${user.id}) — memakai user yang ada.`);
    if (args['reset-password']) {
      await api(`/auth/v1/admin/users/${user.id}`, { method: 'PUT', body: { password, email_confirm: true } });
      console.log('✔ Password diperbarui (--reset-password).');
    }
  } else {
    fail(`Gagal membuat user di Auth Admin API: ${err.message}${err.status ? ` (HTTP ${err.status})` : ''}`);
  }
}

// Baris profiles = sumber role aktif/nonaktif di aplikasi (js/db.js loadProfile).
// Upsert agar tetap benar walau trigger auth.users sudah membuat baris inactive.
try {
  const rows = await api('/rest/v1/profiles?on_conflict=id', {
    method: 'POST',
    headers: { Prefer: 'resolution=merge-duplicates,return=representation' },
    body: { id: user.id, name, role, active: true },
  });
  console.log('✔ Profile dibuat/diaktifkan:', JSON.stringify(rows && rows[0] ? rows[0] : rows));
} catch (err) {
  fail(`User Auth "${user.id}" sudah dibuat, tapi profile gagal ditulis: ${err.message}
      Perbaiki manual di Dashboard > Table Editor > profiles, atau SQL Editor:
        insert into public.profiles (id, name, role, active)
        values ('${user.id}', '${name.replace(/'/g, "''")}', '${role}', true)
        on conflict (id) do update set name = excluded.name, role = excluded.role, active = true;`);
}

console.log(`\n✔✔ Selesai. Login di aplikasi dengan ${email} (peran: ${role}).`);
