# Deployment

Two planes: the **Cloudflare Worker API** and the **Vercel frontend**. Follow the steps in order.

---

## 1 · Cloudflare backend

### Prerequisites

* A Cloudflare account and an explicitly chosen account ID
* Python 3.11+ (for TOML parsing and preflight checks)
* An API token with `Workers Scripts:Edit`, `D1:Edit`, `Workers KV:Edit`, `Queues:Edit` permissions
  (or the Global API Key + account email for `wrangler login`)
* Node 20+

### Review targets before deploying

**The committed `worker/wrangler.toml` and `vercel.json` reference specific existing resources and an existing API host.** Do not deploy a fork unchanged. Confirm ownership and configure your own Cloudflare account, D1, KV, queues, Worker name and frontend rewrite. Use a separate staging environment and run migration and restore rehearsals there first. Free tiers and resource limits are not production guarantees.

The deployment script does not provision resources, generate keys, write secrets or modify `wrangler.toml`. First inspect the offline plan:

```bash
bash scripts/deploy-cloudflare.sh
```

Provision the required D1 database, KV namespace, queues and Worker separately, and configure their IDs in `worker/wrangler.toml`. On a **new, empty** deployment only, establish `CREDENTIALS_ENCRYPTION_KEY` through Wrangler's secret-management workflow and store a secure recovery copy. **Never replace an existing key** without a separately designed and tested credential re-encryption procedure: existing saved provider credentials depend on it. Back up D1 and verify a restore before migration. Avoid printing secrets or storing them in repository files or logs.

Once an existing Worker and its vault key are in place, you can deploy deliberately:

```bash
# CLOUDFLARE_ACCOUNT_ID must already be configured in your environment.
bash scripts/deploy-cloudflare.sh --execute \
  --confirm-account "$CLOUDFLARE_ACCOUNT_ID" \
  --confirm-d1 YOUR_EXACT_DATABASE_UUID \
  --confirm-worker YOUR_EXACT_WORKER_NAME \
  --confirm-backup
```

The script compares the confirmations to the configured targets, checks that a vault-key secret **name** exists, applies remote migrations and deploys. The secret-list check cannot verify that the existing key is correct, and `--confirm-backup` is an operator attestation, not a backup. Migration failures prevent deployment; successful migrations are not automatically rolled back. Python 3.11+ and installed Worker dependencies are required. Environment-specific Wrangler configurations are not supported by the script; prepare a separate staging configuration instead.

The GitHub deployment workflow is **manual only**, restricted to dispatch from `main`, and requires the same confirmations. Configure the GitHub `production` environment with required reviewers and `CF_API_TOKEN` / `CF_ACCOUNT_ID` secrets before using it. GitHub environment approval is not automatic unless you configure those protections. The verification workflow does not deploy.

### Tighten CORS for production

In `wrangler.toml` set:

```toml
[vars]
CORS_ORIGINS = "https://your-app.vercel.app"
```

### Verify

```bash
curl https://YOUR_WORKER_HOST/api/health
# Run scripts/e2e.sh locally by default; see the staging warning below.
```

---

The E2E suite creates and deletes accounts and can dispatch test messages. It refuses non-local APIs unless `E2E_ALLOW_REMOTE=I_UNDERSTAND_TESTS_CREATE_AND_DELETE_DATA` is explicitly set. Use that override only for an isolated staging environment you control, after checking credentials and costs; do not run it on production.

---

## 2 · Vercel frontend

1. Push this repository to GitHub.
2. **Vercel → Add New Project → Import** the repo (framework auto-detected: Vite).
3. Edit `vercel.json` and point the `/api` rewrite at your worker URL:

   ```json
   "rewrites": [
     { "source": "/api/:path*", "destination": "https://ai-sms-sorcery-api.<subdomain>.workers.dev/api/:path*" }
   ]
   ```

4. Deploy. Every browser call to `/api/*` is same-origin and proxied to Cloudflare.

Environment variables (optional): none required — the app uses relative `/api` paths.

---

## 3 · Post-deploy checklist

* [ ] `/api/health` returns `{"status":"ok"}`
* [ ] Register a real account, send a sandbox message, watch it land in **Message Logs**
* [ ] Schedule a campaign 2 minutes out — it dispatches at the next cron tick
* [ ] (Optional) add a Twilio/… key in **API Settings → Test Connection**
* [ ] (Optional) add an OpenAI/… key in **API Settings → Test Connection**
* [ ] Do not configure provider status callbacks: endpoints are disabled pending authenticated integration.

---

## Environments

| Environment | Frontend | Backend |
| --- | --- | --- |
| Development | `npm run dev` (Vite :8080, `/api` proxy) | `cd worker && npm run dev` (miniflare :8787) |
| Preview | Vercel Preview Deployment | `wrangler versions upload` / staging worker |
| Production | Vercel Production | `wrangler deploy` |

Local secrets live in `worker/.dev.vars` (git-ignored) — see `.dev.vars.example`.

## Rollback & recovery

* **Worker**: `npx wrangler rollback` (or redeploy a previous git tag).
* **D1**: migrations are append-only; create a compensating migration rather than editing history.
  Export periodically: `npx wrangler d1 export ai_sms_sorcery --remote --output backup.sql`.
* **Queue backlog**: messages survive deploy; the DLQ `sms-dispatch-dlq` captures poison jobs.
