# HYMENOPTERA

Autonomous Wazuh AI Triage, Live Feed, AND-Lock Exclusions & Case Audit History built with [Laravel for Rust (`laravel-rust`)](https://github.com/laravel/rust), featuring a full HTTP API, realtime SSE streaming, a Wazuh + Ollama triage engine, PostgreSQL user management (Node.js-compatible `scrypt` hashes), and the `public/` web console.

## Key Features

- **Laravel for Rust Framework (`laravel-rust` v0.1)**: Modular routing (`web.rs`, `api.rs`), dependency container, middleware stack, Artisan-style CLI (`hymenoptera:setup`/`setup`, `hymenoptera:doctor`/`doctor`, `hash-credential`, `key:generate`), and test harness (`#[laravel::test]`).
- **Autonomous Wazuh Indexer Worker**: Background scheduler, manual `poll_now` with range selection directly from the unified **AI Triage** view (`1h`, `12h`, `24h`, `7d`, `watermark`, or custom WIB range), `catch_up`, `reanalyze_ai`, and isolated historical pull endpoints (`/api/triage/batch24h*`) that do not alter the main watermark.
- **Lane Routing & Aggregation (`lanes.rs`)**: Deterministic routing of level 7+ alerts into **Diverted A** (Vulnerability), **Diverted B** (Agent Health), and **Lanes 1–4** with 24-hour cross-lane correlation (`L2↔L4`), `dpkg` package correlation on `L3`, and runtime configuration via **Settings → Lane Routing & Aggregation**.
- **Pre-Scoring, MISP / Neuropetra IP Risk Score & Semantic Dedup (`bge-m3`)**: Local Neuropetra IP risk scoring and MISP IOC lookup (`/attributes/restSearch`), 7-day spike detection, `bge-m3` embedding deduplication before calling the LLM, and full auditability in the **Filter & Lanes** tab.
- **Ollama Micro-Batch Triage & GPU Protection**: Per-tenant classification (`TRUE_POSITIVE`, `NEEDS_REVIEW`, `FALSE_POSITIVE`) with JSON Schema output, salvage parser, automatic retry with binary splitting, real-time cancellation (`CancelSignal`), and an **Ollama/GPU circuit breaker** to avoid overloading the GPU VM when Ollama crashes or times out.
- **AND-Lock Exclusion Engine**: Multi-condition rules (`path`, `full_log`, `rule_id`, `src_ip`, `user_agent`, `referer`, `http_status`), heuristic and AI-assisted rule suggestions, regex complexity/size limits, and `excludedAlertMap` pruning when rules are deleted.
- **Hybrid Rust SSR Fragments (`src/views/`)**: Tenant/exclusion stats tables, case history cards, model performance tables, confusion matrix, evaluation queue, and evaluation history can be rendered server-side in Rust via `?ssr=1` or `/api/triage/fragments/*` (with HTML escaping and `UTC+07:00` WIB formatting).
- **Manual Outcome Controls & Consolidated UX**: Streamlined sidebar with **6 main views**, onboarding guidance (3-step banner and `? Guide` modal), 1-click verdict switching on cards and the *Quick Log* drawer, and bulk selection (`Select All` / `Select Lane`).
- **Case Handoff & Audit History**: Promotion to Diptera IRIS with payload chunking (`MAX_ALERTS_PER_CASE`), 192-bit cross-origin handoff tokens (15-minute TTL), and on-demand Wazuh document refetching.
- **Security, Authentication & Node-Compatible RBAC**: `scrypt$<32-hex>$<128-hex>` hashes matching Node.js `crypto.scryptSync`, `hymenoptera_session` cookies, per-IP password-spraying protection backed by `TrustProxies` (`request.ip()`), unauthenticated hiding of internal config in `/config.js`, admin RBAC for config mutations/probes/purges (`require_admin_if_auth_enabled`), cross-URL credential exfiltration protection, CSP headers, and `--stdin` support in `hash-credential` and `setup`.

## Quick Install (`install.sh`)

For automated setup on a fresh machine, `install.sh` acts as a thin bootstrapper that delegates `.env` creation/updates (`APP_KEY`, `HOST`/`PORT`, `ADMIN_USERNAME`, `ADMIN_PASSWORD_HASH`, `PGPASSWORD`) and diagnostics to the Rust CLI (`hymenoptera setup` & `hymenoptera doctor`), then starts either Docker or a native Rust build:

```bash
chmod +x install.sh
./install.sh              # Interactive menu (Docker or Native Rust)
./install.sh --docker     # Build & run via Docker (no host Rust required)
./install.sh --native     # Install/update official Rust toolchain (rustup >= 1.99) & build release
./install.sh --docker -y --port 9999 --admin-user admin  # Non-interactive mode
```

## Running Locally

```bash
cp .env.example .env
cargo run
```

By default, the server listens on `http://0.0.0.0:9999`.

### CLI Utilities (`setup`, `doctor`, `hash-credential`)

HYMENOPTERA provides Artisan-style commands under `src/console/`:

```bash
# 1. Safely initialize/update .env (atomic write with chmod 0600, preserves existing secrets)
cargo run -- setup --env-file .env --example .env.example
# Extra flags: --port 9999 --admin-user admin --admin-password-stdin --postgres-image <img> --non-interactive --force-app-key --skip-pg-password

# 2. Runtime readiness diagnostics (.env, APP_KEY, Auth/DB, DATA_DIR, integrations & LAN)
cargo run -- doctor
cargo run -- doctor --check-network   # Also probes Wazuh, Ollama, MISP, IP Intel, and Diptera
cargo run -- doctor --json            # JSON output for automation / CI

# 3. Generate a password hash (scrypt) or API secret hash (sha256)
# Prefer --stdin so secrets do not appear in `ps`/`/proc`
printf '%s\n' "your-secret-password" | cargo run -- hash-credential hash --stdin
cargo run -- hash-credential hash-secret "your-api-secret"
```

*(Full aliases are also available: `hymenoptera:setup` and `hymenoptera:doctor`. Inside Docker, run `docker compose exec hymenoptera hymenoptera doctor --check-network`.)*

## Testing

```bash
cargo test
cargo clippy --all-targets -- -D warnings
cargo fmt --check
```

## Docker

`Dockerfile` uses a multi-stage build (`rust:1-bookworm` with `clang` + `lld` → `debian:bookworm-slim`) with split compilation layers so dependencies are cached separately from application source (`src/`), and frontend assets (`public/`) are copied directly into the runtime stage (compatible with both the classic builder and BuildKit):

```bash
cp .env.example .env
docker compose up -d --build && docker image prune -f
```

- **Default database (`malisper/pgrust:v0.4-beta`)**: `docker-compose.yml` uses `pgrust` (PostgreSQL wire-protocol compatible, volume `hymenoptera_pgrust_data`). For a stable fallback, set `POSTGRES_IMAGE=postgres:16-alpine` in `.env` (or pass `setup --postgres-image postgres:16-alpine`).
- **Low-RAM VMs (4–8 GB)**: Set `CARGO_BUILD_JOBS=2` in `.env` to cap parallel Rust compilation jobs inside Docker and prevent heavy swapping.

> **Ubuntu 24.04 (`noble`) note:** When using the default Ubuntu repositories, install `sudo apt-get install -y docker-compose-v2 docker-buildx` so BuildKit is enabled and `docker image prune -f` does not drop the builder cache. `docker-compose.yml` also rotates container logs (`10m × 3` files per service).

## Private LAN & DHCP Access

HYMENOPTERA is ready for access from other devices on a private LAN (`10.x.x.x`, `172.16-31.x.x`, `192.168.x.x`, `100.64.x.x`, or `.local`) without editing configuration whenever the server's DHCP IP changes:

1. **Bind all interfaces (`0.0.0.0:9999`)**: Both `cargo run` and `docker compose` listen on `0.0.0.0:9999` and print `lan_urls` in the startup logs. Check the current host IP with `hostname -I` and open `http://<SERVER-LAN-IP>:9999` from another machine.
2. **DHCP-friendly URLs & cookies**:
   - Leave `HYMENOPTERA_PUBLIC_URL` empty (or set to `auto`): `/config.js` and Diptera handoffs automatically follow the incoming `Host` / `X-Forwarded-Host` header.
   - For `DIPTERA_URL`, use `http://{host}:8787` (when Diptera runs on the same host) or `http://localhost:8787` (LAN clients automatically substitute the server IP they opened).
   - Set `COOKIE_SECURE=auto` (or `false`): session cookies work over plain `http://<LAN-IP>:9999` and automatically enable the `Secure` flag behind an HTTPS reverse proxy.
   - In Docker (`docker-compose.yml`), `host.docker.internal` is mapped to `host-gateway` so containers can reach host-local services (Ollama, Neuropetra, Diptera) even when the host's DHCP IP changes.
3. **OS Firewall**: If port `9999` is blocked by the host firewall, allow LAN access:
   - UFW (Ubuntu/Debian): `sudo ufw allow 9999/tcp`
   - firewalld (RHEL/Fedora): `sudo firewall-cmd --add-port=9999/tcp --permanent && sudo firewall-cmd --reload`
4. **Optional mDNS (`.local`)**: If `avahi-daemon` is enabled on a Linux server, LAN clients can open `http://<hostname>.local:9999` instead of tracking DHCP IP changes.
