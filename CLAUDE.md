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
| `keycloak` | Disabled at runtime (`KC_FEATURES_DISABLED=admin,admin-api`) | 0–5 | 2 CPU, 2 GB | `auth.binarygarden.com` |

Admin access is done locally via `docker compose up` (which runs `start-dev` with full admin console).

### Dockerfile (production only, used by CI/CD)
1. **builder**: Copies themes, runs `kc.sh build --db=postgres`
2. **production**: Copies built output, starts with `--optimized`

**Note:** `docker-compose.yaml` does **not** use the Dockerfile. It pulls the stock Keycloak image and runs `start-dev` for local admin access.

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
Environment variable-based (12-factor). Production secrets via GCP Secret Manager:
- `KEYCLOAK_ADMIN` / `KEYCLOAK_ADMIN_PASSWORD`
- `KC_DB_USERNAME` / `KC_DB_PASSWORD` / `KC_DB_URL_DATABASE`

GitHub Secrets for infrastructure: `CICD_KEY` (GCP SA key), `CLOUD_SQL_INSTANCE`

## Customization

### Themes
Create structure in `themes/mytheme/{login,account,email}/`. Reference built-in templates from `lib/lib/main/org.keycloak.keycloak-themes-26.4.1.jar`. Rebuild Docker image for production.

### Custom Providers
Place JARs in `providers/`, rebuild Docker image. Types: authentication, user storage, protocol handlers, event listeners, validators.

## Important Notes

- `start-dev` for development (includes admin); `start --optimized` for production (requires prior `build`)
- The `lib/` directory should not be modified
- GCP project: `binarygarden`, region: `us-central1`, service account: `bg-keycloak@binarygarden.iam.gserviceaccount.com`
