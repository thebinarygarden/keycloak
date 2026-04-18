# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

Keycloak 26.4.1 distribution configured for Google Cloud Run deployment with Cloud SQL PostgreSQL. This is a **pre-built distribution** (not source code) — there is no build system for Keycloak itself.

## Essential Commands

### Local Development
```bash
bash scripts/generate-certs.sh         # Generate local HTTPS certs (one-time, requires mkcert)
docker compose up                      # Start with Cloud SQL via proxy (requires .env)
```
Admin console at https://localhost:8443/admin (login with `admin`/`admin` or values from `.env`). HTTP on port 8080 is still available for health checks.

**HSTS warning:** Open the admin console in **Chrome only**. Keycloak's default HSTS header (`max-age=31536000`) tells the browser to force-upgrade all `http://localhost` URLs to HTTPS for one year. This breaks OAuth loopback flows (`gcloud auth`, Claude Code `/login`, etc.) in whichever browser visits the admin console. Isolating it to Chrome keeps Safari clean. See [keycloak/keycloak#32366](https://github.com/keycloak/keycloak/issues/32366).

`docker-compose.yaml` uses the stock Keycloak image with `start-dev` — it is **not** used in production. The production `Dockerfile` is only used by CI/CD (GitHub Actions). Theme changes apply immediately in dev mode (no cache).

### Admin CLI
```bash
bin/kcadm.sh config credentials --server http://localhost:8080 --realm master --user admin
bin/kcadm.sh create realms -s realm=myrealm -s enabled=true
bin/kcadm.sh get users -r myrealm
```

### Health Checks
```bash
curl http://localhost:8080/health/ready
curl http://localhost:8080/health/live
curl http://localhost:8080/metrics
```

## Architecture

### Deployment: Single Cloud Run Service

Deploys on push to `main` via `.github/workflows/deploy-keycloak.yaml`:

| Service | Admin Console | Instances | Resources | Hostname |
|---------|--------------|-----------|-----------|----------|
| `keycloak` | Disabled at **build time** via `Dockerfile` (`kc.sh build --features-disabled=admin,admin-api,impersonation,device-flow,ciba`). Cannot be re-enabled at runtime under `start --optimized`. | 0–5 | 2 CPU, 2 GB | `auth.binarygarden.com` |

Admin access is done locally via `docker compose up` (which runs `start-dev` with full admin console).

### Dockerfile (production only, used by CI/CD)
1. **maven-deps** (stage 1): Uses `maven:3.9-eclipse-temurin-21-alpine` to resolve Cloud SQL JDBC driver dependencies from `providers/pom.xml` into `/deps/jars/`.
2. **builder** (stage 2): Copies themes and resolved JDBC jars into the Keycloak provider directory, then runs `kc.sh build` with features disabled (`admin,admin-api,impersonation,device-flow,ciba`) and cache locked to `local`. Bakes the optimized distribution.
3. **production** (stage 3): Copies built output and runs `start --optimized`.

**Note:** `docker-compose.yaml` does **not** use the Dockerfile. It pulls the stock Keycloak image and runs `start-dev` for local admin access against the **production** Cloud SQL database via the Cloud SQL Auth Proxy sidecar. Local admin changes write directly to prod. This is the intended management workflow — the production image has the admin console compiled out.

### Cloud SQL Connection
- **Production (Cloud Run)**: Connects via Unix socket at `/cloudsql/INSTANCE`. Cloud Run's built-in Cloud SQL integration mounts the socket automatically via `--add-cloudsql-instances`.
- **Local dev (docker-compose)**: Cloud SQL Auth Proxy sidecar exposes the database on TCP port 5432.

JDBC URLs:
- Production: `jdbc:postgresql:///DB_NAME?host=/cloudsql/INSTANCE`
- Local: `jdbc:postgresql://cloud-sql-proxy:5432/DB_NAME`

### Key Directories
- **themes/** — Custom UI themes (currently empty; changes apply immediately in dev mode)
- **providers/** — Custom provider JARs go here
- **lib/** — Runtime (do not modify)

### Configuration
Environment variable-based (12-factor). Production env vars set by the deploy workflow:
- `KC_DB_URL`, `KC_HOSTNAME`, `KC_PROXY_HEADERS`, `KC_HTTP_ENABLED`, `KC_HOSTNAME_STRICT`
- `KC_CACHE=local`, `KC_LOG_CONSOLE_OUTPUT=json`, `KC_LOG_LEVEL=INFO`
- `KC_HTTP_POOL_MAX_THREADS=50`, `KC_HTTP_MAX_QUEUED_REQUESTS=200`
- `KC_DB_POOL_INITIAL_SIZE=2`, `KC_DB_POOL_MIN_SIZE=2`, `KC_DB_POOL_MAX_SIZE=20`
- `KC_HTTP_ACCESS_LOG_ENABLED=true`

Production secrets via GCP Secret Manager:
- `KC_BOOTSTRAP_ADMIN_USERNAME` / `KC_BOOTSTRAP_ADMIN_PASSWORD` (bootstrap only — no-op if admin exists)
- `KC_DB_USERNAME` / `KC_DB_PASSWORD` / `KC_DB_URL_DATABASE`

GitHub Secrets for infrastructure: `CICD_KEY` (GCP SA key), `CLOUD_SQL_INSTANCE`

## Customization

### Themes
Create structure in `themes/mytheme/{login,account,email}/`. Reference built-in templates from `lib/lib/main/org.keycloak.keycloak-themes-26.4.1.jar`. Rebuild Docker image for production.

### Custom Providers
Place JARs in `providers/`, rebuild Docker image. For dependencies sourced via Maven (e.g., JDBC drivers), add them to `providers/pom.xml`; stage 1 resolves them. For hand-built JARs, drop them directly into `providers/`. Types: authentication, user storage, protocol handlers, event listeners, validators.

## Important Notes

- `start-dev` for development (includes admin); `start --optimized` for production (requires prior `build`)
- The `lib/` directory should not be modified
- GCP project: `binarygarden`, region: `us-central1`, service account: `bg-keycloak@binarygarden.iam.gserviceaccount.com`
