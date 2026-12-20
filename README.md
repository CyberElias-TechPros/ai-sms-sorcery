# Sorcery — Divine AI Messaging for SMS & WhatsApp

**Sorcery** is an in-development AI messaging studio: generate on-brand SMS & WhatsApp copy
in seconds, manage contacts and templates, schedule campaigns, and track every delivery —
one calm, cinematic workspace.

> **Stack**: React + Vite + Tailwind + shadcn (frontend, deploys to **Vercel**)
> · Cloudflare **Workers + D1 + KV + Queues + Cron** (backend API, deploys to **Cloudflare**)

---

## ✨ What it does

| Area | Capability |
| --- | --- |
| **AI generation** | Single + bulk personalized copy. Bring your own OpenAI / Anthropic / Gemini / Cohere key — or use the built-in **Sorcery engine** (zero keys required). |
| **SMS sending** | Twilio, Vonage, Infobip, Termii or a custom webhook — plus a **Sandbox provider** that simulates the full carrier lifecycle with zero keys. |
| **WhatsApp** | Deep-link send flow per recipient (manual confirmation, anti-spam). |
| **Contacts** | CRUD, groups, tags, notes, search, JSON import/export, **STOP opt-outs honored at send time**. |
| **Templates** | Reusable copy with categories, `{{name}}` variables and usage tracking. |
| **Campaigns** | Draft → schedule → pause → resume → cancel → duplicate → send-now. Dispatched by **cron + queue**. |
| **Message logs** | Live status per message, filters, pagination, detail view, resend, cancel, export. |
| **Analytics** | Delivery rate, volume by channel, category breakdown — computed from real data. |
| **Security** | PBKDF2 passwords (210k), opaque hashed sessions, AES-256-GCM credential vault, rate limiting, idempotent sends, server-side validation everywhere. |

The sandbox simulates provider delivery; it does not send real SMS. The phone-URI flow opens a composer for each recipient and requires the user to send manually. It cannot verify delivery or receive opt-out replies, and carrier charges may apply. This project is **not yet production-ready**; see [the skills and production roadmap](docs/PRODUCTION-ROADMAP.md) for remaining work and limitations.

---

## 🚀 Quick start (local)

```bash
# 1. Frontend deps
npm install

# 2. Backend (Cloudflare Worker) deps + local database
cd worker && npm install
npx wrangler d1 migrations apply ai_sms_sorcery --local
cp .dev.vars.example .dev.vars   # then put a generated key inside (see file header)
npm run dev                       # → API on http://127.0.0.1:8787

# 3. Frontend (new terminal)
cd .. && npm run dev              # → app on http://localhost:8080 (proxies /api → :8787)
```

Verify everything:

```bash
API=http://127.0.0.1:8787/api bash scripts/e2e.sh   # API regression suite
```

---

## 📦 Deployment

Full guide: **[docs/DEPLOYMENT.md](docs/DEPLOYMENT.md)**. Start with an offline deployment plan:

```bash
bash scripts/deploy-cloudflare.sh
```

The checked-in configuration points to specific existing resources. Review and configure your own targets before deployment. The deploy script requires explicit confirmations and never creates resources or changes the credential-vault key. No deployment is production-ready without the reviews listed in the guide.

---

## 🧱 Architecture

```
Vercel (React SPA)  ──/api rewrite──▶  Cloudflare Worker (/api)
                                          ├─ D1    users · contacts · templates · campaigns · messages · credentials
                                          ├─ KV    rate limits · short-lived cache
                                          ├─ Queue sms-dispatch (bulk + retries)
                                          └─ Cron  * * * * *  dispatch due campaigns · reconcile · expire sessions
```

Details: [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) · API reference: [docs/API.md](docs/API.md)

---

## 🗂️ Project structure

```
├── src/                    # React frontend (pages, components, lib, hooks, providers)
│   ├── lib/api.ts          # typed API client (single data channel)
│   ├── lib/motion.tsx      # reveal / magnetic / parallax motion system
│   └── styles/sorcery.css  # motion + atmosphere (reduced-motion aware)
├── worker/                 # Cloudflare Worker API (zero runtime dependencies)
│   ├── src/                # router · routes · providers (SMS/AI) · dispatch pipeline
│   ├── migrations/         # D1 schema (SQL)
│   └── wrangler.toml       # D1 + KV + Queue + Cron bindings
├── scripts/e2e.sh          # end-to-end happy-path suite (67 checks)
└── docs/                   # architecture · deployment · API reference
```

## 🔐 Environment

See [`.env.example`](.env.example). Secrets (Worker):

| Secret | Purpose |
| --- | --- |
| `CREDENTIALS_ENCRYPTION_KEY` | AES-256-GCM key for the provider credential vault (`openssl rand -base64 32`) |

Provider status callback endpoints are disabled until authenticated, tenant-bound integrations are implemented.

## 📄 License

MIT — see `LICENSE`.
