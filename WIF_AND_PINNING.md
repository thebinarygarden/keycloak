# Keycloak Hardening Runbook: WIF + Supply-Chain Pinning

This runbook walks through four hardening changes for the `keycloak` Cloud Run service
in the `binarygarden` GCP project. Work through each section in order, checking off
steps as you go. **Do not delete the old SA key until WIF is fully verified.**

---

## Prerequisites

- [ ] `gcloud` CLI installed and authenticated (`gcloud auth login`)
- [ ] `gh` CLI installed and authenticated (`gh auth login`)
- [ ] Docker CLI available (for `docker manifest inspect`)
- [ ] You have Owner or Editor on GCP project `binarygarden`
- [ ] You have admin access to the GitHub repo

---

## 1. Workload Identity Federation (WIF)

WIF replaces the long-lived `CICD_KEY` JSON service account key with short-lived OIDC
tokens that GitHub generates per workflow run. Each token is cryptographically bound to
your specific repo, expires in 1 hour, and can't be reused. No secret to leak or rotate.

### 1.1 Gather current information

- [ ] **Find your GCP project number.** The project number is a numeric ID (different
  from the project ID `binarygarden`). WIF resource paths require it.

  ```bash
  gcloud projects describe binarygarden --format='value(projectNumber)'
  ```

  Write the number down: `PROJECT_NUMBER = _______________`

- [ ] **Identify which service account the current `CICD_KEY` belongs to.** The JSON
  key file has a `client_email` field. If you don't have the file locally, list SA
  keys and check which SA has user-managed keys:

  ```bash
  # List keys for the likely SA:
  gcloud iam service-accounts keys list \
    --iam-account=bg-cicd@binarygarden.iam.gserviceaccount.com \
    --project=binarygarden

  # If nothing matches, try:
  gcloud iam service-accounts keys list \
    --iam-account=bg-cicd-private@binarygarden.iam.gserviceaccount.com \
    --project=binarygarden
  ```

  The SA with a `USER_MANAGED` key is the one. Write down the email:

  `CICD_SA = _______________`

- [ ] **Verify the SA has the required IAM roles.** The deploy workflow needs to push
  images, deploy to Cloud Run, read secrets, and set the runtime SA.

  ```bash
  gcloud projects get-iam-policy binarygarden \
    --flatten="bindings[].members" \
    --filter="bindings.members:serviceAccount:CICD_SA" \
    --format="table(bindings.role)"
  ```

  Replace `CICD_SA` with the email from above. Confirm you see at least:
  - `roles/run.admin` (deploy to Cloud Run)
  - `roles/artifactregistry.writer` (push Docker images)
  - `roles/secretmanager.secretAccessor` (read secrets at deploy time)
  - `roles/iam.serviceAccountUser` (assign `bg-keycloak@` as the runtime SA)

  If any are missing, add them:

  ```bash
  gcloud projects add-iam-policy-binding binarygarden \
    --member="serviceAccount:CICD_SA" \
    --role="roles/MISSING_ROLE" \
    --project=binarygarden
  ```

### 1.2 Create the Workload Identity Pool

A Workload Identity Pool is a container for external identity providers. You only need
one pool for all GitHub repos in this project.

- [ ] **Create the pool:**

  ```bash
  gcloud iam workload-identity-pools create github \
    --location="global" \
    --display-name="GitHub Actions" \
    --project=binarygarden
  ```

### 1.3 Create the OIDC Provider

This tells GCP to trust OIDC tokens from GitHub Actions, but ONLY from your specific
repository. The `attribute-condition` is the security boundary — without it, any GitHub
repo could authenticate as your SA.

- [ ] **Create the provider inside the pool.**

  > **Replace `<owner>/<repo>`** below with your actual GitHub org/username and
  > repository name (e.g. `myorg/keycloak`). This is case-sensitive.

  ```bash
  gcloud iam workload-identity-pools providers create-oidc github-provider \
    --location="global" \
    --workload-identity-pool="github" \
    --issuer-uri="https://token.actions.githubusercontent.com" \
    --attribute-mapping="google.subject=assertion.sub,attribute.actor=assertion.actor,attribute.repository=assertion.repository" \
    --attribute-condition="assertion.repository == '<owner>/<repo>'" \
    --project=binarygarden
  ```

### 1.4 Bind the pool to the CI/CD service account

This grants workflows from your repo permission to impersonate the CI/CD SA.

- [ ] **Create the binding:**

  ```bash
  gcloud iam service-accounts add-iam-policy-binding CICD_SA \
    --role="roles/iam.workloadIdentityUser" \
    --member="principalSet://iam.googleapis.com/projects/PROJECT_NUMBER/locations/global/workloadIdentityPools/github/attribute.repository/<owner>/<repo>" \
    --project=binarygarden
  ```

  Replace `CICD_SA`, `PROJECT_NUMBER`, and `<owner>/<repo>` with your actual values.

### 1.5 Get the full provider resource path

- [ ] **Retrieve the provider resource name.** You will paste this into the workflow.

  ```bash
  gcloud iam workload-identity-pools providers describe github-provider \
    --location="global" \
    --workload-identity-pool="github" \
    --project=binarygarden \
    --format="value(name)"
  ```

  It will look like:
  ```
  projects/PROJECT_NUMBER/locations/global/workloadIdentityPools/github/providers/github-provider
  ```

  Write it down: `WIF_PROVIDER = _______________`

### 1.6 Update the workflow file

- [ ] **Edit `.github/workflows/deploy-keycloak.yaml`.** In the "Authenticate with
  Google Cloud" step, replace the `credentials_json` line with WIF parameters:

  **Before:**
  ```yaml
      - name: Authenticate with Google Cloud
        uses: google-github-actions/auth@v2
        with:
          credentials_json: ${{ secrets.CICD_KEY }}
  ```

  **After:**
  ```yaml
      - name: Authenticate with Google Cloud
        uses: google-github-actions/auth@v2
        with:
          workload_identity_provider: 'projects/PROJECT_NUMBER/locations/global/workloadIdentityPools/github/providers/github-provider'
          service_account: 'CICD_SA'
  ```

  Replace `PROJECT_NUMBER` and `CICD_SA` with your actual values. The
  `permissions: id-token: write` block is already present in the workflow, so no
  change is needed there.

### 1.7 Test WIF (keep old key as fallback)

- [ ] **Push to a test branch and verify the workflow passes.**

  ```bash
  git checkout -b test/wif
  git add .github/workflows/deploy-keycloak.yaml
  git commit -m "chore: switch CI/CD auth to Workload Identity Federation"
  git push -u origin test/wif
  ```

  > If the workflow only triggers on `main`, temporarily add `test/wif` to the
  > `on.push.branches` list, or open a PR and check the PR checks.

- [ ] Watch the Actions run. Confirm it authenticates, pushes the image, and deploys.

- [ ] **If it fails:** revert the workflow change and debug. The old `CICD_KEY` secret
  is still in GitHub. Common failure causes:
  - Wrong project number (verify with `gcloud projects describe`)
  - `attribute-condition` repo name mismatch (case-sensitive, include org/username)
  - Missing `roles/iam.workloadIdentityUser` binding

### 1.8 Clean up the old SA key (only after verification)

- [ ] **Delete the `CICD_KEY` GitHub Secret.**

  ```bash
  gh secret delete CICD_KEY --repo=<owner>/<repo>
  ```

  Or go to repo Settings > Secrets and variables > Actions and delete `CICD_KEY`.

- [ ] **Delete the SA JSON key in GCP.**

  ```bash
  gcloud iam service-accounts keys list \
    --iam-account=CICD_SA \
    --project=binarygarden

  gcloud iam service-accounts keys delete KEY_ID \
    --iam-account=CICD_SA \
    --project=binarygarden
  ```

  Replace `KEY_ID` with the user-managed key ID from the list output.

---

## 2. SHA-Pin All GitHub Actions

Tags like `v4` are mutable — a compromised publisher can overwrite the tag to point at
malicious code. SHA-pinning locks each action to an immutable commit hash.

### 2.1 Look up commit SHAs

For each action, run the command below. If the output shows two lines (one plain, one
ending in `^{}`), use the `^{}` SHA — that's the actual commit. If only one line, use
that SHA.

- [ ] **actions/checkout@v4**

  ```bash
  git ls-remote --tags https://github.com/actions/checkout.git 'v4' 'v4^{}'
  ```

  SHA: `_______________`

- [ ] **google-github-actions/auth@v2**

  ```bash
  git ls-remote --tags https://github.com/google-github-actions/auth.git 'v2' 'v2^{}'
  ```

  SHA: `_______________`

- [ ] **google-github-actions/setup-gcloud@v2**

  ```bash
  git ls-remote --tags https://github.com/google-github-actions/setup-gcloud.git 'v2' 'v2^{}'
  ```

  SHA: `_______________`

- [ ] **docker/setup-buildx-action@v3**

  ```bash
  git ls-remote --tags https://github.com/docker/setup-buildx-action.git 'v3' 'v3^{}'
  ```

  SHA: `_______________`

- [ ] **docker/build-push-action@v6**

  ```bash
  git ls-remote --tags https://github.com/docker/build-push-action.git 'v6' 'v6^{}'
  ```

  SHA: `_______________`

### 2.2 Update the workflow

- [ ] **Edit `.github/workflows/deploy-keycloak.yaml`.** Replace each `@vN` with the
  full SHA, keeping a comment with the version for readability:

  ```yaml
      - name: Checkout code
        uses: actions/checkout@SHA_HERE  # v4

      - name: Authenticate with Google Cloud
        uses: google-github-actions/auth@SHA_HERE  # v2

      - name: Set up Cloud SDK
        uses: google-github-actions/setup-gcloud@SHA_HERE  # v2

      - name: Set up Docker Buildx
        uses: docker/setup-buildx-action@SHA_HERE  # v3

      - name: Build and push Docker image
        uses: docker/build-push-action@SHA_HERE  # v6
  ```

---

## 3. Digest-Pin Base Images

Container image tags (like `26.4.1`) are mutable — the publisher can overwrite them.
Digest pinning adds an immutable content hash that guarantees you always pull the exact
same image bytes.

### 3.1 Look up current digests

For each image, pull it and inspect the digest. The `docker pull` + `docker inspect`
method is the most reliable:

- [ ] **maven:3.9-eclipse-temurin-21-alpine** (Docker Hub)

  ```bash
  docker pull maven:3.9-eclipse-temurin-21-alpine
  docker inspect --format='{{index .RepoDigests 0}}' maven:3.9-eclipse-temurin-21-alpine
  ```

  Digest: `sha256:_______________`

- [ ] **quay.io/keycloak/keycloak:26.4.1** (Quay.io)

  ```bash
  docker pull quay.io/keycloak/keycloak:26.4.1
  docker inspect --format='{{index .RepoDigests 0}}' quay.io/keycloak/keycloak:26.4.1
  ```

  Digest: `sha256:_______________`

- [ ] **gcr.io/cloud-sql-connectors/cloud-sql-proxy:2** (GCR)

  ```bash
  docker pull gcr.io/cloud-sql-connectors/cloud-sql-proxy:2
  docker inspect --format='{{index .RepoDigests 0}}' gcr.io/cloud-sql-connectors/cloud-sql-proxy:2
  ```

  Digest: `sha256:_______________`

### 3.2 Update the Dockerfile

- [ ] **Edit `Dockerfile`.** Add the digest after the tag on each `FROM` line. Docker
  ignores the tag when a digest is present, but keep the tag for human readability.

  **Line 2:**
  ```dockerfile
  FROM maven:3.9-eclipse-temurin-21-alpine@sha256:MAVEN_DIGEST AS maven-deps
  ```

  **Line 8:**
  ```dockerfile
  FROM quay.io/keycloak/keycloak:26.4.1@sha256:KEYCLOAK_DIGEST AS builder
  ```

  **Line 22:**
  ```dockerfile
  FROM quay.io/keycloak/keycloak:26.4.1@sha256:KEYCLOAK_DIGEST
  ```

### 3.3 Update docker-compose.yaml

- [ ] **Edit `docker-compose.yaml`.** Pin images the same way:

  **Line 3 (cloud-sql-proxy):**
  ```yaml
      image: gcr.io/cloud-sql-connectors/cloud-sql-proxy:2@sha256:PROXY_DIGEST
  ```

  **Line 22 (keycloak):**
  ```yaml
      image: quay.io/keycloak/keycloak:26.4.1@sha256:KEYCLOAK_DIGEST
  ```

---

## 4. Pin Secret Manager Versions

Using `:latest` means any new secret version is automatically picked up on the next
deploy. Pinning to a numbered version makes secret changes an explicit, auditable
workflow change.

### 4.1 List current version numbers

For each secret, find the highest-numbered version with state `ENABLED`:

- [ ] **keycloak-admin-username**

  ```bash
  gcloud secrets versions list keycloak-admin-username \
    --project=binarygarden \
    --format="table(name.basename(), state)"
  ```

  Version: `___`

- [ ] **keycloak-admin-password**

  ```bash
  gcloud secrets versions list keycloak-admin-password \
    --project=binarygarden \
    --format="table(name.basename(), state)"
  ```

  Version: `___`

- [ ] **keycloak-db-username**

  ```bash
  gcloud secrets versions list keycloak-db-username \
    --project=binarygarden \
    --format="table(name.basename(), state)"
  ```

  Version: `___`

- [ ] **keycloak-db-password**

  ```bash
  gcloud secrets versions list keycloak-db-password \
    --project=binarygarden \
    --format="table(name.basename(), state)"
  ```

  Version: `___`

- [ ] **keycloak-db-name**

  ```bash
  gcloud secrets versions list keycloak-db-name \
    --project=binarygarden \
    --format="table(name.basename(), state)"
  ```

  Version: `___`

### 4.2 Update the workflow

- [ ] **Edit `.github/workflows/deploy-keycloak.yaml`.** Replace `:latest` with the
  version numbers in two places:

  **The `--set-secrets` flag (around line 70):**
  ```yaml
  --set-secrets="KC_BOOTSTRAP_ADMIN_USERNAME=keycloak-admin-username:VERSION,KC_BOOTSTRAP_ADMIN_PASSWORD=keycloak-admin-password:VERSION,KC_DB_USERNAME=keycloak-db-username:VERSION,KC_DB_PASSWORD=keycloak-db-password:VERSION"
  ```

  **The `gcloud secrets versions access` command (around line 58):**
  ```yaml
  DB_NAME=$(gcloud secrets versions access VERSION --secret=keycloak-db-name --project=${{ env.PROJECT_ID }})
  ```

  Replace each `VERSION` with the actual version number from step 4.1.

  > **Going forward:** When you rotate a secret:
  > 1. `gcloud secrets versions add SECRET_NAME --data-file=- --project=binarygarden`
  > 2. Update the version number in the workflow
  > 3. Push → deploy picks up the new version
  > 4. After soak: `gcloud secrets versions destroy OLD_VERSION --secret=SECRET_NAME`

---

## 5. Verification

After applying all changes:

- [ ] **Commit and push all changes.**

  ```bash
  git add \
    .github/workflows/deploy-keycloak.yaml \
    Dockerfile \
    docker-compose.yaml
  git commit -m "chore: WIF, SHA-pinned actions, digest-pinned images, versioned secrets"
  git push
  ```

- [ ] **Watch the GitHub Actions workflow.** Confirm it completes successfully:
  - WIF authentication passes (no `credentials_json`)
  - Docker build succeeds with digest-pinned base images
  - Cloud Run deploy succeeds with versioned secrets

- [ ] **Verify Cloud Run is healthy:**

  ```bash
  curl -s -o /dev/null -w "%{http_code}" https://auth.binarygarden.com/health/ready
  # Expected: 200
  ```

- [ ] **Verify the service config:**

  ```bash
  gcloud run services describe keycloak \
    --region=us-central1 \
    --project=binarygarden \
    --format=json | jq '.spec.template.spec.containers[0].env[] | select(.valueFrom) | {name, version: .valueFrom.secretKeyRef.version}'
  ```

  Expected: each secret shows a numbered version, not `latest`.

- [ ] **Verify old SA key is gone** (if you completed step 1.8):

  ```bash
  gcloud iam service-accounts keys list \
    --iam-account=CICD_SA \
    --project=binarygarden
  ```

  Expected: only GCP-managed keys, no user-managed keys.

- [ ] **Smoke-test:** visit `https://auth.binarygarden.com` and confirm Keycloak loads.

---

## 6. Optional: Dependabot Configuration

Dependabot can automatically open PRs when newer image digests or action SHAs are
available, so pinned values stay current without manual lookups.

- [ ] **Create `.github/dependabot.yml`** in the repo:

  ```yaml
  version: 2
  updates:
    # Keep GitHub Actions pinned SHAs up to date
    - package-ecosystem: "github-actions"
      directory: "/"
      schedule:
        interval: "weekly"
        day: "monday"
      commit-message:
        prefix: "ci"

    # Keep Docker image digests up to date
    - package-ecosystem: "docker"
      directory: "/"
      schedule:
        interval: "weekly"
        day: "monday"
      commit-message:
        prefix: "build"
  ```

  Dependabot will open PRs against your default branch when it detects newer digests
  or action commits. Review and merge on your own schedule.

---

## Rollback Notes

- **WIF rollback:** Re-add `CICD_KEY` to GitHub Secrets, revert the auth step to
  `credentials_json: ${{ secrets.CICD_KEY }}`. The WIF pool/provider can stay — they
  do nothing if the workflow doesn't reference them.
- **Digest-pin rollback:** Remove the `@sha256:...` suffix from `FROM` / `image:`
  lines. Docker falls back to resolving the tag.
- **Secret version rollback:** Replace the numbered version with `latest` in the
  workflow.
- **Action SHA rollback:** Replace `@<SHA>` with the original `@vN` tag.
