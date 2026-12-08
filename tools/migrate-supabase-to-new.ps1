<#
.SYNOPSIS
  Migrasi database Supabase lama -> project Supabase baru (semua data ikut).
  Mengikuti panduan resmi: https://supabase.com/docs/guides/platform/migrating-within-supabase/backup-restore

.DESCRIPTION
  1. Backup dari project lama memakai Supabase CLI (lewat npx, tanpa install):
       roles.sql  (custom roles)
       schema.sql (semua tabel, RPC, RLS, trigger di public/auth/storage)
       data.sql   (semua data, termasuk user Auth & histori transaksi)
  2. Restore ke project baru memakai psql dalam satu transaksi.

  File backup SANGAT sensitif (berisi seluruh data + hash password user).
  Folder backup otomatis di-ignore git (lihat .gitignore) - jangan di-upload
  atau dibagikan ke mana pun. Hapus setelah migrasi terverifikasi.

  Connection string diambil dari environment variable, JANGAN ditulis di
  file ini dan jangan di-commit:
    Dashboard project > tombol Connect > "Direct connection" (port 5432),
    atau Session pooler bila jaringanmu tidak mendukung IPv6:
      postgresql://postgres:<PASSWORD_DB>@db.<PROJECT_REF>.supabase.co:5432/postgres
      postgresql://postgres.<PROJECT_REF>:<PASSWORD_DB>@aws-0-ap-northeast-1.pooler.supabase.com:5432/postgres

.EXAMPLE
  $env:OLD_DB_URL = "postgresql://postgres:<password-db-lama>@db.qqthpckefdtmvkauboiv.supabase.co:5432/postgres"
  .\tools\migrate-supabase-to-new.ps1 -BackupOnly

.EXAMPLE
  $env:NEW_DB_URL = "postgresql://postgres:<password-db-baru>@db.<ref-baru>.supabase.co:5432/postgres"
  .\tools\migrate-supabase-to-new.ps1 -RestoreOnly -BackupDir .\migration-backup-20261208-101500

.EXAMPLE
  # Backup + langsung restore dalam satu jalan:
  $env:OLD_DB_URL = "..."; $env:NEW_DB_URL = "..."
  .\tools\migrate-supabase-to-new.ps1

.NOTES
  Prasyarat: Node.js+npx (untuk Supabase CLI) dan psql (dari installer
  PostgreSQL 17 di postgresql.org, folder bin ditambahkan ke PATH,
  lalu terminal dibuka ulang). Panduan lengkap: docs/MIGRASI-SUPABASE-BARU.md
#>
[CmdletBinding()]
param(
  [switch]$BackupOnly,
  [switch]$RestoreOnly,
  [string]$BackupDir,
  [switch]$Yes
)

$ErrorActionPreference = 'Stop'
$RepoRoot = Split-Path $PSScriptRoot -Parent

function Fail([string]$Msg) { Write-Host "`n[X] $Msg" -ForegroundColor Red; exit 1 }
function Step([string]$Msg) { Write-Host "`n== $Msg" -ForegroundColor Cyan }
function Ok([string]$Msg)   { Write-Host "[OK] $Msg" -ForegroundColor Green }

function Require-Env([string]$Name) {
  $v = [Environment]::GetEnvironmentVariable($Name)
  if ([string]::IsNullOrWhiteSpace($v)) {
    Fail "$Name belum disetel. Contoh (di PowerShell ini juga):`n  `$env:${Name} = `"postgresql://postgres:<PASSWORD_DB>@db.<PROJECT_REF>.supabase.co:5432/postgres`""
  }
  if ($v -match '\[YOUR-DATABASE-PASSWORD\]|<PASSWORD_DB>|<ref-baru>') {
    Fail "$Name masih berisi placeholder - ganti dengan password database asli (Dashboard > Connect / Database > Settings)."
  }
  if ($v -notmatch '^postgres(ql)?://') {
    Fail "$Name harus connection string PostgreSQL, diawali postgresql://"
  }
  return $v
}

function Get-ProjectRef([string]$Conn) {
  if ($Conn -match 'db\.([^.]+)\.supabase\.co') { return $Matches[1] }
  if ($Conn -match '@[^/]*pooler\.supabase\.com') {
    if ($Conn -match 'postgres\.([^:@/]+):') { return $Matches[1] }
  }
  return $null
}

function Run-Step([string]$Label, [scriptblock]$Cmd) {
  Write-Host "`n-- $Label" -ForegroundColor DarkCyan
  & $Cmd
  if ($LASTEXITCODE -ne 0) {
    Fail "$Label gagal (exit code $LASTEXITCODE). Backup/restore dibatalkan - periksa pesan error di atas (lihat juga bagian Troubleshooting di docs/MIGRASI-SUPABASE-BARU.md)."
  }
  Ok "$Label selesai"
}

# ---- mode & backup dir -----------------------------------------------------
if ($RestoreOnly -and -not $BackupDir) {
  $latest = Get-ChildItem -Path $RepoRoot -Directory -Filter 'migration-backup-*' -ErrorAction SilentlyContinue |
            Sort-Object Name -Descending | Select-Object -First 1
  if ($latest) { $BackupDir = $latest.FullName }
}
if ([string]::IsNullOrWhiteSpace($BackupDir)) {
  $BackupDir = Join-Path $RepoRoot ("migration-backup-" + (Get-Date -Format 'yyyyMMdd-HHmmss'))
}
if (-not [System.IO.Path]::IsPathRooted($BackupDir)) {
  $BackupDir = Join-Path $RepoRoot $BackupDir
}

$oldUrl = $null; $newUrl = $null
if (-not $RestoreOnly) { $oldUrl = Require-Env 'OLD_DB_URL' }
if (-not $BackupOnly)  { $newUrl = Require-Env 'NEW_DB_URL' }

if ($oldUrl -and $newUrl) {
  $oldRef = Get-ProjectRef $oldUrl; $newRef = Get-ProjectRef $newUrl
  if ($oldRef -and $newRef -and $oldRef -eq $newRef) {
    Fail "OLD_DB_URL dan NEW_DB_URL menunjuk ke project yang SAMA ($oldRef). Restore ke project asal akan menimpa isinya - batal."
  }
  if ($oldRef) { Write-Host "Project lama : $oldRef" }
  if ($newRef) { Write-Host "Project baru : $newRef" }
}

# ---- BACKUP ----------------------------------------------------------------
if (-not $RestoreOnly) {
  if (-not (Get-Command npx -ErrorAction SilentlyContinue)) {
    Fail "npx tidak ditemukan. Install Node.js dulu (https://nodejs.org), lalu buka terminal baru."
  }
  New-Item -ItemType Directory -Force -Path $BackupDir | Out-Null
  $roles  = Join-Path $BackupDir 'roles.sql'
  $schema = Join-Path $BackupDir 'schema.sql'
  $data   = Join-Path $BackupDir 'data.sql'

  Step "Backup dari project lama -> $BackupDir"
  Run-Step "Dump roles"        { & npx -y supabase@latest db dump "--remote=$oldUrl" -f $roles --role-only }
  Run-Step "Dump schema"       { & npx -y supabase@latest db dump "--remote=$oldUrl" -f $schema }
  Run-Step "Dump data (COPY)"  { & npx -y supabase@latest db dump "--remote=$oldUrl" -f $data --use-copy --data-only -x "storage.buckets_vectors" -x "storage.vector_indexes" }

  Get-ChildItem $BackupDir | ForEach-Object { Write-Host ("  {0,-12} {1:N0} bytes" -f $_.Name, $_.Length) }
  Ok "Backup tersimpan. JANGAN di-commit / di-upload (folder ini sudah di-.gitignore)."
}

# ---- RESTORE ---------------------------------------------------------------
if (-not $BackupOnly) {
  if (-not (Get-Command psql -ErrorAction SilentlyContinue)) {
    Fail "psql tidak ditemukan. Install PostgreSQL 17 dari https://www.postgresql.org/download/windows/ (centang PostgreSQL Server + Command Line Tools), tambahkan folder bin-nya (mis. C:\Program Files\PostgreSQL\17\bin) ke PATH, lalu buka terminal BARU dan coba lagi. Backup kamu tetap aman di $BackupDir."
  }
  $roles  = Join-Path $BackupDir 'roles.sql'
  $schema = Join-Path $BackupDir 'schema.sql'
  $data   = Join-Path $BackupDir 'data.sql'
  foreach ($f in @($roles, $schema, $data)) {
    if (-not (Test-Path $f)) { Fail "File backup tidak ditemukan: $f`nJalankan dulu tanpa -RestoreOnly (mode backup), atau beri -BackupDir yang benar." }
  }

  Step "Restore ke project BARU (kosong)"
  if (-not $Yes) {
    Write-Host "Sumber  : $BackupDir" -ForegroundColor Yellow
    Write-Host "Tujuan  : $($newUrl -replace '://[^@]*@', '://***@')" -ForegroundColor Yellow
    $answer = Read-Host "Lanjutkan restore? Ketik RESTORE untuk lanjut, lainnya batal"
    if ($answer -ne 'RESTORE') { Write-Host "Dibatalkan. Backup tetap ada di $BackupDir - lanjutkan kapan saja dengan -RestoreOnly."; exit 0 }
  }
  Run-Step "Restore roles+schema+data (satu transaksi)" {
    & psql --single-transaction --variable ON_ERROR_STOP=1 `
        --file $roles --file $schema `
        --command "SET session_replication_role = replica" `
        --file $data --dbname $newUrl
  }
}

# ---- SELESAI ---------------------------------------------------------------
Write-Host @"

[OK] Selesai. Project lama TIDAK diubah sama sekali - jangan di-pause/dihapus dulu.

Yang BELUM ikut pindah, kerjakan manual di project baru (panduan: docs/MIGRASI-SUPABASE-BARU.md):
  1. Storage : buat bucket privat "qris", lalu upload ulang gambar QRIS
               (file gambarnya tidak ikut dalam dump SQL).
  2. Realtime: Database > Publications > supabase_realtime > aktifkan tabel
               orders, table_sessions, ingredients, products, settings.
  3. Cek Database > Extensions: pgcrypto aktif.
  4. Ganti URL + anon key project baru di js/config.js (+ tools/create-supabase-staff.mjs),
     naikkan VERSION di sw.js, lalu smoke test (login owner lama, kasir,
     pesanan QR, checkout, void) sebelum cutoff.
"@ -ForegroundColor Green
