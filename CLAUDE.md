# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

This is a **Keycloak 26.4.1 distribution** configured for Google Cloud Run deployment with Cloud SQL PostgreSQL backend. It's a pre-compiled Keycloak installation (not source code) with infrastructure-as-code for automated CI/CD deployment.

## Essential Commands

### Development Mode (Local)
```bash
# Start Keycloak in development mode (hot-reload enabled, H2 database by default)
bin/kc.sh start-dev

# Start with PostgreSQL (requires database running)
export KC_DB=postgres
export KC_DB_USERNAME=keycloak
export KC_DB_PASSWORD=yourpassword
export KC_DB_URL_DATABASE=keycloak
bin/kc.sh start-dev
```

Access: http://localhost:8080

### Production Mode
```bash
# Build/optimize the server (required before production start)
bin/kc.sh build

# Build with specific database driver
bin/kc.sh build --db=postgres

# Start optimized server
bin/kc.sh start --optimized
```

### Administration CLI
```bash
# Configure admin CLI
bin/kcadm.sh config credentials --server http://localhost:8080 --realm master --user admin

# Example: Create a realm
bin/kcadm.sh create realms -s realm=myrealm -s enabled=true

# Example: List users
bin/kcadm.sh get users -r myrealm
```

### Docker Operations
```bash
# Build production image
docker build -t keycloak:local .

# Run container locally
docker run -p 8080:8080 \
  -e KEYCLOAK_ADMIN=admin \
  -e KEYCLOAK_ADMIN_PASSWORD=admin \
  -e KC_DB_URL_DATABASE=keycloak \
  -e KC_DB_USERNAME=keycloak \
  -e KC_DB_PASSWORD=password \
  keycloak:local
```

### Health Checks
```bash
# Overall health
curl http://localhost:8080/health

# Readiness probe
curl http://localhost:8080/health/ready

# Liveness probe
curl http://localhost:8080/health/live

# Metrics (Prometheus format)
curl http://localhost:8080/metrics
```

## Architecture

### Directory Structure
- **bin/** - Executable scripts (kc.sh, kcadm.sh, kcreg.sh) and admin CLI JAR
- **lib/** - Keycloak runtime (156 MB): Quarkus framework, 321 dependency JARs, pre-compiled bytecode
- **conf/** - Configuration files: keycloak.conf (production), cache-ispn.xml, truststores/
- **themes/** - Custom UI themes directory (empty, ready for customization)
- **providers/** - Custom provider JARs directory (empty, ready for extensions)

### Technology Stack
- **Keycloak 26.4.1** - Identity and Access Management platform
- **Quarkus 3.27.0** - Java application framework (fast startup, low memory)
- **PostgreSQL** - Primary database (Cloud SQL in production)
- **Infinispan** - Distributed caching
- **Docker** - Containerization
- **Google Cloud Run** - Serverless production deployment
- **GitHub Actions** - CI/CD automation

### Configuration Model
Environment variable-based configuration (12-factor app):
- Main config: `conf/keycloak.conf` with `${ENV_VAR:default}` syntax
- Database connection via environment variables
- Secrets managed through GCP Secret Manager (production)
- Local development uses `.env` file (not tracked in git)

### Deployment Architecture
```
GitHub Push to main
    ↓
GitHub Actions Workflow
    ↓
Multi-stage Docker Build
  1. Download Cloud SQL socket factory + dependencies (Maven)
  2. Copy themes/ and socket factory JARs to providers/
  3. Run kc.sh build with --transaction-xa-enabled=false
  4. Create production image
    ↓
Push to Google Artifact Registry
    ↓
Deploy to Cloud Run
  - Auto-scaling: 1-10 instances
  - 2 vCPU, 2GB memory per instance
  - Connected to Cloud SQL PostgreSQL via Unix socket (Google's recommended method)
  - Database connection: postgres-socket-factory with junixsocket native libraries
  - Health checks enabled
```

## Customization and Extensions

### Adding Custom Themes
1. Create theme directory structure in `themes/`:
   ```
   themes/
   └── mytheme/
       ├── login/
       ├── account/
       └── email/
   ```
2. Reference built-in templates from: `lib/lib/main/org.keycloak.keycloak-themes-26.4.1.jar`
3. In development mode, changes apply immediately (no cache)
4. In production, rebuild Docker image to include themes

### Adding Custom Providers
1. Place provider JAR files in `providers/` directory
2. Run `bin/kc.sh build` to integrate them
3. Restart Keycloak
4. For Docker deployment, rebuild image to include providers

Types of custom providers:
- Authentication providers
- User storage providers (LDAP, custom databases)
- Protocol handlers
- Event listeners
- Custom validators

## CI/CD Pipeline

### GitHub Actions Workflow
**File:** `.github/workflows/deploy-keycloak.yaml`

**Trigger:** Automatic on push to `main` branch

**Required GitHub Secrets:**
- `CICD_KEY` - GCP service account JSON key
- `CLOUD_SQL_INSTANCE` - Format: `project:region:instance-name`

**Deployment Configuration:**
- Project: `binarygarden`
- Service: `keycloak`
- Region: `us-central1`
- Image: `us-central1-docker.pkg.dev/binarygarden/bg-images/keycloak:${SHA}`
- Service Account: `bg-keycloak@binarygarden.iam.gserviceaccount.com`

**Environment Variables (Production):**
Set via GCP Secret Manager:
- `KEYCLOAK_ADMIN` / `KEYCLOAK_ADMIN_PASSWORD`
- `KC_DB_USERNAME` / `KC_DB_PASSWORD`
- `KC_DB_URL_DATABASE`

Hardcoded in deployment:
- `KC_DB=postgres`
- `KC_HEALTH_ENABLED=true`
- `KC_METRICS_ENABLED=true`
- `KC_HTTP_ENABLED=true`
- `KC_HOSTNAME_STRICT=false`
- `KC_PROXY=edge` (Cloud Run requires this)

## Key Configuration Files

### conf/keycloak.conf
Production configuration with environment variable substitution. Key settings:
- Database connection (PostgreSQL via Google Cloud SQL socket factory)
- Connects to Cloud SQL via Unix domain socket automatically
- Health and metrics endpoints enabled
- Proxy mode for Cloud Run
- Optional HTTPS certificate configuration

### conf/keycloak.conf.example
Comprehensive reference documentation for all configuration options including:
- Multiple database types (PostgreSQL, MySQL, MariaDB, MSSQL, Oracle)
- Cloud SQL socket factory configuration for production
- Hostname and HTTPS setup
- Production best practices

### Dockerfile
Multi-stage build:
1. **Builder stage:** Copies themes/providers, runs `kc.sh build` for optimization
2. **Production stage:** Minimal image with optimized Keycloak, starts with `--optimized` flag

## Database Support

Pre-compiled drivers included for:
- PostgreSQL (configured by default)
- MySQL
- MariaDB
- Microsoft SQL Server
- Oracle

Switch database by setting `KC_DB` environment variable and rebuilding with `bin/kc.sh build --db=<type>`.

## Important Notes

- This is a **pre-built distribution**, not source code. No Maven/Gradle build system.
- Always run `bin/kc.sh build` after adding providers or changing database drivers
- Use `start-dev` for development (hot-reload, less optimization)
- Use `start --optimized` for production (requires prior build, faster startup)
- In development mode, themes are not cached and changes apply immediately
- The `lib/` directory (156 MB) contains all runtime dependencies and should not be modified
- Health endpoints at `/health`, `/health/ready`, `/health/live` are used by Cloud Run for traffic management

### Cloud SQL Connection Notes
- **CRITICAL**: `KC_TRANSACTION_XA_ENABLED=false` must be set for Cloud SQL socket factory to work
- Without this setting, XA driver strips custom JDBC parameters and connection fails
- The socket factory connects via Unix socket at `/cloudsql/PROJECT:REGION:INSTANCE`
- junixsocket native libraries are included in the providers/ directory for Unix socket support
