# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

Keycloak 26.4.1 distribution configured for Google Cloud Run deployment with Cloud SQL PostgreSQL. This is a **pre-built distribution** (not source code) — there is no Maven/Gradle build system for Keycloak itself. The `providers/pom.xml` is only used during Docker build to fetch Cloud SQL JDBC dependencies.

## Essential Commands

### Local Development
```bash
bin/kc.sh start-dev                    # Start with H2 (no DB setup needed)
bin/kc.sh start-dev --db=postgres      # Start with local PostgreSQL
```
Access at http://localhost:8080. In dev mode, theme changes apply immediately (no cache).

### Production Build
```bash
bin/kc.sh build --db=postgres          # Optimize for production (required before start)
bin/kc.sh start --optimized            # Start optimized server
```

### Docker
```bash
docker build -t keycloak:local .                              # Build with admin console
docker build --build-arg ENABLE_ADMIN=false -t keycloak:local . # Build without admin console
docker run -p 8080:8080 -e KEYCLOAK_ADMIN=admin -e KEYCLOAK_ADMIN_PASSWORD=admin keycloak:local
```

### Admin CLI
```bash
bin/kcadm.sh config credentials --server http://localhost:8080 --realm master --user admin
bin/kcadm.sh create realms -s realm=myrealm -s enabled=true
bin/kcadm.sh get users -r myrealm
```

### Health Checks
```bash
curl http://localhost:8080/health          # Overall
curl http://localhost:8080/health/ready    # Readiness
curl http://localhost:8080/health/live     # Liveness
curl http://localhost:8080/metrics         # Prometheus metrics
```

## Architecture

### Deployment: Two Cloud Run Services

Both services deploy from the same codebase on push to `main` via a **reusable GitHub Actions workflow** (`.github/workflows/deploy-keycloak-reusable.yaml`):

| Service | Admin Console | Instances | Resources | Hostname |
|---------|--------------|-----------|-----------|----------|
| `keycloak` | Disabled (`ENABLE_ADMIN=false`) | 0–5 | 2 CPU, 2 GB | `auth.binarygarden.com` (hardcoded) |
| `keycloak-admin` | Enabled (`ENABLE_ADMIN=true`) | 0–1 | 1 CPU, 1 GB | From secret `keycloak-admin-host` |

The `ENABLE_ADMIN` Docker build arg controls whether admin/admin-api features are compiled in (see `Dockerfile`).

### Dockerfile (Multi-stage)
1. **maven-deps**: Downloads Cloud SQL socket factory + junixsocket native libs via `providers/pom.xml`
2. **builder**: Copies themes + dependency JARs into providers, runs `kc.sh build`
3. **production**: Minimal image, starts with `--optimized`

### Cloud SQL Connection
- Connects via Unix socket using `postgres-socket-factory` + junixsocket native libraries
- JDBC URL includes `?socketFactory=com.google.cloud.sql.postgres.SocketFactory&cloudSqlInstance=...`
- **CRITICAL**: `KC_TRANSACTION_XA_ENABLED=false` must be set — XA driver strips custom JDBC parameters, breaking the socket factory connection

### Key Directories
- **conf/** — `keycloak.conf` (production config with `${ENV_VAR:default}` syntax)
- **themes/** — Custom UI themes (currently empty; changes apply immediately in dev mode)
- **providers/** — `pom.xml` for Cloud SQL deps; also where custom provider JARs go
- **lib/** — 156 MB runtime (Quarkus 3.27.0 + 321 dependency JARs) — do not modify

### Configuration
Environment variable-based (12-factor). Production secrets via GCP Secret Manager:
- `KEYCLOAK_ADMIN` / `KEYCLOAK_ADMIN_PASSWORD`
- `KC_DB_USERNAME` / `KC_DB_PASSWORD` / `KC_DB_URL_DATABASE`

GitHub Secrets for infrastructure: `CICD_KEY` (GCP SA key), `CLOUD_SQL_INSTANCE`

## Customization

### Themes
Create structure in `themes/mytheme/{login,account,email}/`. Reference built-in templates from `lib/lib/main/org.keycloak.keycloak-themes-26.4.1.jar`. Rebuild Docker image for production.

### Custom Providers
Place JARs in `providers/`, run `bin/kc.sh build`, restart. Types: authentication, user storage, protocol handlers, event listeners, validators.

## Important Notes

- Always run `bin/kc.sh build` after adding providers or changing database config
- `start-dev` for development; `start --optimized` for production (requires prior `build`)
- The `lib/` directory should not be modified
- GCP project: `binarygarden`, region: `us-central1`, service account: `bg-keycloak@binarygarden.iam.gserviceaccount.com`
