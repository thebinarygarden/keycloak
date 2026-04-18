# Keycloak — Binary Garden Identity

Keycloak 26.4.1 configured for Google Cloud Run with Cloud SQL PostgreSQL. Provides OAuth2/OIDC for the Binary Garden ecosystem at `auth.binarygarden.com`.

## Local Development

Connects to the real Cloud SQL database via Cloud SQL Auth Proxy. Uses locally-trusted HTTPS certificates (via `mkcert`) so the admin console works without "HTTPS required" errors.

```bash
# 1. Authenticate with GCP
gcloud auth application-default login

# 2. Configure environment
cp .env.example .env
# Fill in KC_DB_USERNAME, KC_DB_PASSWORD, and CLOUD_SQL_INSTANCE

# 3. Generate local HTTPS certificates (one-time)
brew install mkcert
mkcert -install
bash scripts/generate-certs.sh

# 4. Start
docker compose up
```

Admin console at https://localhost:8443/admin — log in with `admin`/`admin` (or the values set in `.env` via `KEYCLOAK_ADMIN` / `KEYCLOAK_ADMIN_PASSWORD`). HTTP is still available on port 8080 for health checks.

> **USE GOOGLE CHROME BROWSER** 
> 
> **HSTS warning:** Keycloak sends a `Strict-Transport-Security: max-age=31536000` header by default. Because HSTS is scoped to the hostname (not the port), visiting `https://localhost:8443` poisons the browser's HSTS cache for ALL `http://localhost:*` URLs for a full year — breaking `gcloud auth login`, Claude Code `/login`, and any other OAuth loopback flow. 


> **Note:** `docker-compose.yaml` uses the stock Keycloak image with `start-dev`. The production `Dockerfile` is only used by CI/CD (GitHub Actions).

## Deployment

Automated via GitHub Actions on push to `main`:

1. Builds Docker image (2-stage: build + optimized production)
2. Pushes to Artifact Registry (`us-central1-docker.pkg.dev/binarygarden/bg-images/keycloak`)
3. Deploys to Cloud Run with Cloud SQL Unix socket connection
4. Admin console is disabled in production via `KC_FEATURES_DISABLED`

### Required Secrets (GitHub)

| Secret | Description |
|--------|-------------|
| `CICD_KEY` | GCP service account key JSON |
| `CLOUD_SQL_INSTANCE` | Cloud SQL instance connection name |

### Required Secrets (GCP Secret Manager)

| Secret | Description |
|--------|-------------|
| `keycloak-admin-username` | Admin username |
| `keycloak-admin-password` | Admin password |
| `keycloak-db-username` | Database username |
| `keycloak-db-password` | Database password |
| `keycloak-db-name` | Database name |

## Customization

### Themes
Create in `themes/mytheme/{login,account,email}/`. Changes apply immediately in dev mode (`start-dev`). Rebuild the Docker image for production.

### Providers
Place JARs in `providers/`, rebuild the Docker image.

## Health Checks

```
/health        # Overall
/health/ready  # Readiness
/health/live   # Liveness
/metrics       # Prometheus
```
