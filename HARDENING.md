# Keycloak Hardening — Admin Console Steps

Manual steps to execute in the local admin console (`https://localhost:8443/admin`) via `docker compose up`. Each step writes directly to the production Cloud SQL database.

## Keycloak concepts quick reference

- **Realm** — Isolated tenant with its own users, roles, clients, flows, settings. Two realms can't see each other.
- **Master realm** — Admin-only realm. Never put application users or clients here.
- **Application realm** — Where your real users and clients live. Substitute your realm name for `<your-realm>` below.
- **Client** — A registered app that uses Keycloak for auth. One per app.
- **Confidential client** — Has a server backend that keeps a secret (Next.js API routes, etc.). **Public client** = pure SPA, uses PKCE.
- **Valid Redirect URIs** — Exact-match allowlist. Login attempts with a `redirect_uri` outside this list are rejected. This enforces "only my apps can use my auth server."
- **Web Origins** — CORS allowlist for browser calls to Keycloak.
- **Flow** — Authentication step sequence (username → password → OTP → etc.).
- **Session** — User's logged-in state, with idle timeout + max lifespan.
- **Access token** — Short-lived bearer credential (default 5 min). **Refresh token** — longer-lived, used to get new access tokens.
- **Brute force detection** — Temporarily locks accounts after N failed logins.
- **Event** — Audit record (login, logout, password change, etc.). Can go to Cloud Logging via `jboss-logging` listener.
- **Required action** — One-time task at next login (e.g., "Configure OTP").

---

## A.1 — Get local admin access working

```bash
# one-time, requires mkcert
bash scripts/generate-certs.sh

# confirm .env has: CLOUD_SQL_INSTANCE, KEYCLOAK_ADMIN, KEYCLOAK_ADMIN_PASSWORD,
# KC_DB_USERNAME, KC_DB_PASSWORD, KC_DB_URL_DATABASE
cat .env

# bring up Keycloak + cloud-sql-proxy
docker compose up
```

- [ ] Navigate to `https://localhost:8443/admin`
- [ ] Log in with `KEYCLOAK_ADMIN` / `KEYCLOAK_ADMIN_PASSWORD`
- [ ] In the top-left realm dropdown, switch to `<your-realm>` (not `master`)

**All steps A.2–A.10 happen inside your application realm, not master.**

---

## A.2 — Audit current state (read-only)

Before changing anything, write down:

- [ ] Realm name
- [ ] **Clients**: list existing entries (skip built-ins: `account`, `account-console`, `admin-cli`, `broker`, `realm-management`, `security-admin-console`)
- [ ] **Users**: count and admin-like roles
- [ ] **Authentication → Flows**: any customizations from defaults
- [ ] **Realm settings → Login**: current toggles

---

## A.3 — Realm settings: Login tab

**Path:** Realm settings → Login

- [ ] **User registration: OFF**
- [ ] **Forgot password: ON** (requires SMTP in A.4; leave OFF if no SMTP)
- [ ] **Remember me: OFF**
- [ ] **Email as username: ON**
- [ ] **Login with email: ON**
- [ ] **Duplicate emails: OFF**
- [ ] **Verify email: ON** (requires SMTP; skip if no SMTP)
- [ ] **SSL required: `external requests`**
- [ ] Click **Save**

---

## A.4 — Realm settings: Email tab (optional)

**Path:** Realm settings → Email

If you have an SMTP provider (SendGrid, Postmark, Google Workspace SMTP relay, SES, etc.):

- [ ] **From:** `noreply@binarygarden.com`
- [ ] **From display name:** `Binary Garden Auth`
- [ ] **Reply-to:** your support email
- [ ] **Host / Port / Encryption / Authentication / Username / Password:** from provider
- [ ] Click **Test connection** with your own email

**No SMTP yet?** Skip this step. Leave Verify email / Forgot password OFF in A.3.

---

## A.5 — Realm settings: Tokens tab

**Path:** Realm settings → Tokens

- [ ] **Revoke refresh token: ON**
- [ ] **Refresh token max reuse: 0** (single-use)
- [ ] **SSO session idle: 30 minutes**
- [ ] **SSO session max: 10 hours**
- [ ] **SSO session idle (remember me): 7 days** (only if Remember Me on)
- [ ] **SSO session max (remember me): 30 days** (only if Remember Me on)
- [ ] **Client session idle/max: inherit**
- [ ] **Access token lifespan: 5 minutes** (default)
- [ ] **Client login timeout: 5 minutes** (default)
- [ ] **Login timeout: 30 minutes** (default)
- [ ] **Login action timeout: 5 minutes** (default)
- [ ] **Default admin-initiated action lifespan: 12 hours**
- [ ] Click **Save**

---

## A.6 — Realm settings: Security Defenses tab

**Path:** Realm settings → Security Defenses

### Headers sub-tab

- [ ] **X-Frame-Options:** `DENY`
- [ ] **Content-Security-Policy:** `frame-src 'self'; frame-ancestors 'self'; object-src 'none';`
- [ ] **Strict-Transport-Security:** `max-age=31536000; includeSubDomains`
- [ ] **X-Content-Type-Options:** `nosniff`
- [ ] **Referrer-Policy:** `no-referrer`
- [ ] **X-Robots-Tag:** `none`
- [ ] Click **Save**

### Brute Force Detection sub-tab

- [ ] **Brute Force Detection: Enabled**
- [ ] **Permanent lockout: OFF**
- [ ] **Max login failures: 10**
- [ ] **Wait increment: 60 seconds**
- [ ] **Max wait: 15 minutes**
- [ ] **Failure reset time: 12 hours**
- [ ] **Quick login check (ms): 1000**
- [ ] **Minimum quick login wait: 60 seconds**
- [ ] Click **Save**

---

## A.7 — Realm settings: Events tab

**Path:** Realm settings → Events

### Event Listeners

- [ ] Confirm `jboss-logging` is listed (sends events to stdout → Cloud Logging)

### User Events Settings

- [ ] **Save events: ON**
- [ ] **Expiration: 30 days**
- [ ] **Saved types:** `LOGIN`, `LOGIN_ERROR`, `LOGOUT`, `REGISTER`, `UPDATE_PASSWORD`, `UPDATE_PROFILE`, `SEND_RESET_PASSWORD`, `RESET_PASSWORD_ERROR`, `REMOVE_TOTP`, `IDENTITY_PROVIDER_LOGIN`, `CLIENT_LOGIN`, `REFRESH_TOKEN_ERROR`, `CODE_TO_TOKEN_ERROR`, `INVALID_SIGNATURE`
- [ ] Click **Save**

### Admin Events Settings

- [ ] **Save events: ON**
- [ ] **Include representation: ON**
- [ ] **Expiration: 90 days**
- [ ] Click **Save**

---

## A.8 — Password policy

**Path:** Authentication → Policies → Password Policy → **Add policy**

- [ ] **Minimum length: 12**
- [ ] **Digits: 1**
- [ ] **Lower case: 1**
- [ ] **Upper case: 1**
- [ ] **Special characters: 1**
- [ ] **Not username: 1**
- [ ] **Not email: 1**
- [ ] **Password history: 5**
- [ ] **Hashing algorithm:** leave default (Argon2)
- [ ] **Expire password:** optional (e.g., 365 days)
- [ ] Click **Save**

Existing passwords aren't re-validated until the next change.

---

## A.9 — Require OTP for admins

**Path:** Authentication → Required Actions

- [ ] Find **Configure OTP** → set **Default action: ON**

For each admin user:

- [ ] **Users → select admin user → Required user actions → add Configure OTP → Save**

At next login, they'll be forced to set up TOTP (Google Authenticator / 1Password / Authy / etc.).

### Optional: stronger OTP enforcement via conditional flow

1. Authentication → Flows → browser → Duplicate → name `browser-with-admin-otp`
2. In new flow, set **Browser - Conditional OTP** to **Required** (or add **Condition - User Role** targeting `admin`)
3. Action → Bind flow → Browser flow → select `browser-with-admin-otp`

Skip if you're new to flows — the required action approach above is sufficient.

---

## A.10 — Admin user hygiene

- [ ] **In the master realm**, create a personal admin (e.g., `eduardo`) with a strong password + OTP required
- [ ] Test login with the new admin at `https://localhost:8443/admin`
- [ ] After confirming it works, disable the generic `admin` user (keep disabled 24h as rollback, then delete)
- [ ] Rotate secrets in GCP:
  ```bash
  echo -n "<new-value>" | gcloud secrets versions add keycloak-admin-username --data-file=- --project=binarygarden
  echo -n "<new-value>" | gcloud secrets versions add keycloak-admin-password --data-file=- --project=binarygarden
  ```
- [ ] Note: `KEYCLOAK_ADMIN` / `KEYCLOAK_ADMIN_PASSWORD` only bootstrap the admin on first startup of an empty DB. They're no-ops now. Rotating is defense in depth.
- [ ] In master realm: **never** add application clients. Only admin users.

---

## A.11 — Register clients for Binary Garden apps

**Path (in your application realm, not master):** Clients → **Create client**

### Per client: wizard steps

**Step 1 — General settings:**
- Client type: `OpenID Connect`
- Client ID: stable kebab-case (e.g., `flora`)
- Name: display name (e.g., `Flora`)
- Always display in UI: OFF

**Step 2 — Capability config:**
- Client authentication: **ON** (confidential)
- Authorization: OFF
- Standard flow: **ON** (authorization code)
- Direct access grants: **OFF** (password grant — never turn on)
- Implicit flow: **OFF**
- Service accounts roles: ON only if app calls APIs as itself
- Device Authorization Grant: **OFF**
- OIDC CIBA Grant: **OFF**

**Step 3 — Login settings:**

| Client ID | Root URL | Valid Redirect URIs |
|---|---|---|
| `flora` | `https://flora.binarygarden.com` | `https://flora.binarygarden.com/api/auth/callback/keycloak` |
| `sol` | `https://sol.binarygarden.com` | `https://sol.binarygarden.com/api/auth/callback/keycloak` |
| `binary-garden` | `https://binarygarden.com` | `https://binarygarden.com/api/auth/callback/keycloak` |
| `docs` | `https://docs.binarygarden.com` | `https://docs.binarygarden.com/api/auth/callback/keycloak` |

- Valid post logout redirect URIs: the root URL
- Web Origins: the exact origin
- **Avoid wildcards** like `https://*.binarygarden.com/*`

Adjust callback path to your auth library: `/api/auth/callback/keycloak` = next-auth default, `/auth/callback/keycloak` = auth.js v5. Use a placeholder if unsure.

- [ ] Click **Save** for each client

### After save: capture client secrets

- [ ] Go to **Credentials** tab → copy the client secret
- [ ] Store in GCP Secret Manager:
  ```bash
  echo -n "<secret>" | gcloud secrets create <app>-keycloak-client-secret \
    --data-file=- --project=binarygarden --replication-policy=automatic
  ```

### Clients created

- [ ] `flora`
- [ ] `sol`
- [ ] `binary-garden`
- [ ] `docs`

---

## A.12 — Verification

### Admin UI checks

- [ ] Realm settings → Login: toggles match A.3
- [ ] Realm settings → Tokens: values match A.5
- [ ] Security Defenses → Brute Force Detection: enabled with A.6 values
- [ ] Events → User Events: save events on, correct types
- [ ] Password Policy: all A.8 rules listed
- [ ] Clients: all apps present with exact redirect URIs

### Live tests (incognito browser / terminal)

- [ ] **Bogus redirect URI rejected:**
  ```
  https://localhost:8443/realms/<your-realm>/protocol/openid-connect/auth?client_id=flora&redirect_uri=https://evil.com/cb&response_type=code&scope=openid
  ```
  Expected: "Invalid parameter: redirect_uri"

- [ ] **Correct redirect URI renders login form:**
  ```
  https://localhost:8443/realms/<your-realm>/protocol/openid-connect/auth?client_id=flora&redirect_uri=https://flora.binarygarden.com/api/auth/callback/keycloak&response_type=code&scope=openid
  ```
  Expected: Keycloak login form

- [ ] **Brute force:** create throwaway user, try 11 wrong logins → locked out even with correct password on 11th → unlocks after 60s → delete throwaway user

- [ ] **Events appear:** Realm settings → Events → User events → Search shows `LOGIN_ERROR` entries

- [ ] **Admin events appear:** Realm settings → Events → Admin events → Search shows config changes

- [ ] **Password policy:** try setting a weak password → rejected with policy violation

- [ ] **OTP required:** log out, log back in as personal admin → prompted to scan QR code
