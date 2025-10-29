# Keycloak Deployment Guide

This guide covers both local development and production deployment to Google Cloud Run.

## Production Deployment

### Automated Deployment (GitHub Actions)

The repository includes a GitHub Actions workflow that automatically:
1. Builds the Docker image
2. Pushes to Google Artifact Registry
3. Deploys to Cloud Run

**Workflow Triggers:**
- Automatically on push to `main` branch

**Required GitHub Secrets:**
- `CICD_KEY` - GCP service account key JSON
- `CLOUD_SQL_INSTANCE` - Cloud SQL connection string (format: `project:region:instance-name`)

The workflow references GCP Secret Manager secrets for application credentials.

### Deployment Configuration Details

**Environment Variables (Non-sensitive):**
- `KC_DB=postgres` - Database type
- `KC_HEALTH_ENABLED=true` - Enable health endpoints
- `KC_METRICS_ENABLED=true` - Enable metrics endpoints
- `KC_HTTP_ENABLED=true` - Enable HTTP (HTTPS handled by Cloud Run)
- `KC_HOSTNAME_STRICT=false` - Allow flexible hostname
- `KC_PROXY=edge` - Proxy mode for Cloud Run

**Secrets (from GCP Secret Manager):**
- `KEYCLOAK_ADMIN` - Admin username
- `KEYCLOAK_ADMIN_PASSWORD` - Admin password
- `KC_DB_USERNAME` - Database username
- `KC_DB_PASSWORD` - Database password
- `KC_DB_URL_DATABASE` - Database name

**GitHub Secrets (Infrastructure Configuration):**
- `CLOUD_SQL_INSTANCE` - Cloud SQL instance connection string

---

## Monitoring and Health Checks

### Health Endpoints

- **Health:** `https://your-service-url/health`
- **Readiness:** `https://your-service-url/health/ready`
- **Liveness:** `https://your-service-url/health/live`

### Metrics

- **Metrics:** `https://your-service-url/metrics`


## Maintenance

### Updating Keycloak

1. Download new version
2. Extract to this directory
3. Update Dockerfile version tag
4. Test locally
5. Push to trigger deployment

### Rotating Secrets

```bash
# Update secret value
echo -n "new_password" | gcloud secrets versions add keycloak-db-password --data-file=-

# Redeploy to pick up new secret
gcloud run services update keycloak --region=us-central1
```

### Database Backups

```bash
# Create on-demand backup
gcloud sql backups create --instance=keycloak-db

# List backups
gcloud sql backups list --instance=keycloak-db
```

---

## Additional Resources

- [Keycloak Official Documentation](https://www.keycloak.org/documentation)
- [Google Cloud Run Documentation](https://cloud.google.com/run/docs)
- [Cloud SQL Documentation](https://cloud.google.com/sql/docs)
- [Secret Manager Documentation](https://cloud.google.com/secret-manager/docs)
