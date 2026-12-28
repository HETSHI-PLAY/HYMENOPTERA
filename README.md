# HYMENOPTERA

Autonomous Wazuh AI Triage, Live Feed, AND-Lock Exclusions & Case Audit History berbasis [Laravel for Rust (`laravel-rust`)](https://github.com/laravel/rust) dengan endpoint HTTP API, SSE realtime stream, mesin triase Wazuh + Ollama, manajemen user PostgreSQL (scrypt Node-compatible), serta antarmuka web `public/`.

## Fitur Utama

- **Framework Laravel-Rust (`laravel-rust` v0.1)**: Modular routing (`web.rs`, `api.rs`), dependency container, middleware stack, Artisan-style CLI (`hymenoptera:setup`/`setup`, `hymenoptera:doctor`/`doctor`, `hash-credential`, `key:generate`), dan test harness (`#[laravel::test]`).
- **Wazuh Indexer Autonomous Worker**: Background scheduler, manual `poll_now` dengan pilihan rentang langsung di satu menu **AI Triage** (`1h`, `12h`, `24h`, `7d`, `watermark`, atau rentang kustom WIB), `catch_up`, `reanalyze_ai`, serta endpoint histori terisolasi `/api/triage/batch24h*` tanpa mengubah watermark utama.
- **Routing Jalur & Agregasi (`lanes.rs`)**: Pembagian deterministik alert level 7+ ke **Dialihkan A** (Vulnerability), **Dialihkan B** (Agent Health), dan **Jalur 1–4** dengan korelasi lintas jalur 24 jam (`J2↔J4`), korelasi paket `dpkg` pada `J3`, serta pengaturan dinamis lewat **Pengaturan → Routing Jalur & Agregasi**.
- **Pre-Scoring, MISP / Neuropetra IP Risk Score, & Dedup Semantik (`bge-m3`)**: Penilaian risiko IP lokal Neuropetra maupun MISP IOC (`/attributes/restSearch`), deteksi lonjakan 7 hari, deduplikasi embedding `bge-m3` sebelum memanggil LLM, serta audit lengkap di tab **Filter & Jalur**.
- **Ollama Micro-Batch Triage & Proteksi GPU**: Klasifikasi `TRUE_POSITIVE`, `NEEDS_REVIEW`, `FALSE_POSITIVE` per-tenant dengan JSON Schema output, salvage parser, retry otomatis + binary split, pembatalan real-time (`CancelSignal`), dan **Ollama/GPU circuit breaker** agar worker tidak membebani VM GPU saat Ollama crash/timeout.
- **Exclusion Engine**: Aturan AND-lock (`path`, `full_log`, `rule_id`, `src_ip`, `user_agent`, `referer`, `http_status`), saran aturan heuristik maupun AI, pembatasan ukuran regex, serta pruning `excludedAlertMap` saat aturan dihapus.
- **Hybrid Rust SSR Fragments (`src/views/`)**: Tabel statistik tenant/exclude, kartu riwayat case, tabel model/confusion matrix/antrean/histori evaluasi dapat di-render langsung dari server Rust lewat parameter `?ssr=1` maupun endpoint `/api/triage/fragments/*` (dengan auto-escape HTML & format WIB `UTC+07:00`).
- **Kontrol Outcome Manual & UX Terkonsolidasi**: Sidebar ringkas berisi **6 menu utama** + panduan pengguna baru (banner 3 langkah & modal `? Panduan`), tombol ubah outcome 1-klik di kartu / *Quick Log* drawer, dan centang massal (`Pilih Semua` / `Centang Jalur`).
- **Case Handoff & Audit History**: Promote ke Diptera IRIS dengan chunking payload (`MAX_ALERTS_PER_CASE`), token handoff cross-origin 192-bit (TTL 15 menit), dan fetch ulang detail dokumen Wazuh.
- **Keamanan, Autentikasi, & RBAC Node-Compatible**: Hash `scrypt$<32-hex>$<128-hex>` identik dengan Node.js `crypto.scryptSync`, session cookie `hymenoptera_session`, proteksi password spraying per-IP berbasis `TrustProxies` (`request.ip()`), pembatasan konfigurasi internal `/config.js` saat belum login, admin RBAC untuk mutasi config/probe/purge (`require_admin_if_auth_enabled`), anti-eksfiltrasi kredensial lintas URL, header CSP, serta `--stdin` pada CLI `hash-credential` & `setup`.

## Instalasi Cepat (`install.sh`)

Untuk setup otomatis pada mesin baru, `install.sh` bertindak sebagai *bootstrapper* tipis yang mendelegasikan pembuatan/pembaruan `.env` (`APP_KEY`, `HOST`/`PORT`, `ADMIN_USERNAME`, `ADMIN_PASSWORD_HASH`, `PGPASSWORD`) dan diagnostik ke Rust CLI (`hymenoptera setup` & `hymenoptera doctor`), lalu menjalankan Docker atau Native Rust:

```bash
chmod +x install.sh
./install.sh              # Menu interaktif (Docker atau Native Rust)
./install.sh --docker     # Build & jalankan via Docker (tidak perlu Rust di host)
./install.sh --native     # Install/update toolchain Rust resmi (rustup >= 1.99) & build release
./install.sh --docker -y --port 9999 --admin-user admin  # Mode non-interaktif
```

## Menjalankan Lokal

```bash
cp .env.example .env
cargo run
```

Server berjalan default pada `http://0.0.0.0:9999`.

### CLI Utilities (`setup`, `doctor`, `hash-credential`)

HYMENOPTERA menyediakan perintah Artisan-style di `src/console/`:

```bash
# 1. Inisialisasi/perbarui .env secara aman (atomic write chmod 0600, pertahankan rahasia lama)
cargo run -- setup --env-file .env --example .env.example
# Opsi tambahan: --port 9999 --admin-user admin --admin-password-stdin --postgres-image <img> --non-interactive --force-app-key --skip-pg-password

# 2. Diagnostik kesiapan runtime (.env, APP_KEY, Auth/DB, DATA_DIR, integrasi, & LAN)
cargo run -- doctor
cargo run -- doctor --check-network   # Sekaligus tes koneksi ke Wazuh, Ollama, MISP, IP Intel, Diptera
cargo run -- doctor --json            # Format JSON untuk automasi / CI

# 3. Membuat hash password (scrypt) atau hash API secret (sha256)
# Disarankan memakai --stdin agar rahasia tidak tampil di `ps`/`/proc`
printf '%s\n' "password-rahasia" | cargo run -- hash-credential hash --stdin
cargo run -- hash-credential hash-secret "api-secret-rahasia"
```

*(Alias penuh juga tersedia: `hymenoptera:setup` dan `hymenoptera:doctor`. Di dalam Docker, jalankan lewat `docker compose exec hymenoptera hymenoptera doctor --check-network`.)*

## Pengujian

```bash
cargo test
cargo clippy --all-targets -- -D warnings
```

## Docker

`Dockerfile` memakai multi-stage build (`rust:1-bookworm` dengan linker `clang` + `lld` → `debian:bookworm-slim`) dengan split compile layer agar layer dependency ter-cache terpisah dari kode aplikasi (`src/`) dan file frontend (`public/`) disalin langsung di stage runtime (kompatibel *classic builder* maupun BuildKit):

```bash
cp .env.example .env
docker compose up -d --build && docker image prune -f
```

- **Database default (`malisper/pgrust:v0.4-beta`)**: `docker-compose.yml` memakai `pgrust` (kompatibel wire-protocol PostgreSQL, volume `hymenoptera_pgrust_data`). Jika membutuhkan fallback stabil, set `POSTGRES_IMAGE=postgres:16-alpine` di `.env` (atau lewat `setup --postgres-image postgres:16-alpine`).
- **VM RAM terbatas (4–8 GB)**: Set `CARGO_BUILD_JOBS=2` di `.env` untuk membatasi paralelisme kompilasi Rust di Docker agar tidak memicu *swap*.

> **Catatan Ubuntu 24.04 (`noble`):** jika memakai repository bawaan Ubuntu, pasang `sudo apt-get install -y docker-compose-v2 docker-buildx` agar BuildKit aktif dan `docker image prune -f` tidak ikut menghapus cache builder. `docker-compose.yml` juga membatasi log container (`10m × 3` file per service).

## Akses dari IP Private (LAN) & IP DHCP

HYMENOPTERA siap diakses dari perangkat lain di jaringan LAN (`10.x.x.x`, `172.16-31.x.x`, `192.168.x.x`, `100.64.x.x`, maupun `.local`) tanpa perlu mengubah konfigurasi tiap kali IP DHCP server berganti:

1. **Bind semua interface (`0.0.0.0:9999`)**: Baik `cargo run` maupun `docker compose` otomatis listen di `0.0.0.0:9999` dan menampilkan `lan_urls` di log startup. Cek IP host saat ini via `hostname -I` lalu buka `http://<IP-LAN-SERVER>:9999` dari PC lain.
2. **Bebas pindah IP (DHCP-friendly)**:
   - Biarkan `HYMENOPTERA_PUBLIC_URL` kosong (atau `auto`): `/config.js` dan handoff Diptera otomatis mengikuti header `Host` / `X-Forwarded-Host` yang sedang dipakai browser.
   - Untuk `DIPTERA_URL`, gunakan `http://{host}:8787` (jika Diptera berjalan di mesin yang sama) atau `http://localhost:8787` (browser pada klien LAN otomatis mengganti `localhost` dengan IP server yang dibuka).
   - Set `COOKIE_SECURE=auto` (atau `false`): login cookie tetap diterima browser lewat `http://<IP-LAN>:9999` biasa, dan otomatis memakai flag `Secure` jika nantinya diletakkan di belakang reverse proxy HTTPS.
   - Untuk Docker (`docker-compose.yml`), `host.docker.internal` sudah diarahkan ke gateway host (`host-gateway`) agar container bisa mengakses layanan lokal host (Ollama/Neuropetra/Diptera) walau IP DHCP host berubah.
3. **Firewall OS**: Jika port `9999` diblokir oleh firewall host, buka akses dari LAN:
   - UFW (Ubuntu/Debian): `sudo ufw allow 9999/tcp`
   - firewalld (RHEL/Fedora): `sudo firewall-cmd --add-port=9999/tcp --permanent && sudo firewall-cmd --reload`
4. **Opsional mDNS (`.local`)**: Jika `avahi-daemon` aktif di server Linux, klien LAN cukup membuka `http://<hostname>.local:9999` agar tidak perlu melacak perubahan IP DHCP.
