# API Reference

Base path: `/api` · Content type: `application/json` · Auth: `Authorization: Bearer <token>`

**Envelope** — success: `{ "data": … }` · failure: `{ "error": { "code", "message", "details?" }, "requestId" }`

Common error codes: `bad_request`, `unauthorized`, `forbidden`, `not_found`, `conflict`,
`rate_limited`, `validation_failed`, `upstream_error`, `server_error`.

---

## Health

| Method | Path | Auth | Description |
| --- | --- | --- | --- |
| GET | `/health` | — | `{ status, service, environment, time }` |

## Auth

| Method | Path | Auth | Description |
| --- | --- | --- | --- |
| POST | `/auth/register` | — | `{ email, password (8+, letter+number), name, phoneNumber? }` → `{ token, expiresAt, user }` |
| POST | `/auth/login` | — | `{ email, password }` → `{ token, expiresAt, user }` (enumeration-safe) |
| POST | `/auth/logout` | bearer | invalidates current session |
| POST | `/auth/logout-all` | bearer | invalidates every session |
| GET | `/auth/me` | bearer | current user |
| POST | `/auth/change-password` | bearer | `{ currentPassword, newPassword }` — other sessions revoked |

## Contacts

| Method | Path | Description |
| --- | --- | --- |
| GET | `/contacts` | `?q=&group=&tag=&page=&pageSize=&sort=name\|phone\|created\|updated` → `{ items, total, groups[] }` |
| POST | `/contacts` | `{ name, phoneNumber (E.164), email?, group?, tags?[], notes? }` |
| GET | `/contacts/export` | portable JSON dump |
| POST | `/contacts/import` | `{ contacts: [...] }` (≤2000) → `{ created, updated, skipped, errors[] }` |
| GET | `/contacts/:id` | |
| PATCH | `/contacts/:id` | partial update (incl. `optedOut`) |
| DELETE | `/contacts/:id` | |

## Templates

| Method | Path | Description |
| --- | --- | --- |
| GET | `/templates` | `?q=&category=` |
| POST | `/templates` | `{ title, content, category: marketing\|notification\|reminder\|alert\|other, model? }` |
| GET/PATCH/DELETE | `/templates/:id` | |
| POST | `/templates/:id/use` | increments `usageCount` |

## AI

| Method | Path | Description |
| --- | --- | --- |
| POST | `/ai/generate` | `{ prompt, kind, maxLength?, variants? (1-5), audience?, tone? }` → `{ texts[], provider, model, segments[] }` |
| POST | `/ai/generate-bulk` | `{ prompt, kind, recipients[] }` → `{ master, items[{recipient, text, segments}] }` (`{{name}}` personalization) |
| GET | `/ai/history` | `?limit=` recent generations |

Providers: `sorcery` (built-in, key-free) · `openai` · `anthropic` · `google` · `cohere`
(selected in `/credentials`; falls back to `sorcery` when unconfigured or on decrypt failure).

## Messages

| Method | Path | Description |
| --- | --- | --- |
| POST | `/messages/send` | `{ body, recipients[], channel: sms\|whatsapp\|both, mediaUrl?, templateId?, aiGenerated? }` · `X-Idempotency-Key` dedupes retries · skips opted-out contacts · auto compliance footer |
| GET | `/messages` | `?q=&status=&channel=&source=&campaignId=&page=&pageSize=` |
| GET | `/messages/:id` | |
| POST | `/messages/:id/resend` | new message, `source: resend` |
| POST | `/messages/:id/cancel` | only while `queued` |
| GET | `/messages/export` | JSON dump (≤10k) |

Message status: `queued → sending → sent → delivered | failed | cancelled`.

## Scheduled campaigns

| Method | Path | Description |
| --- | --- | --- |
| GET | `/scheduled` | `?tab=all\|drafts\|scheduled\|paused\|completed&q=` |
| POST | `/scheduled` | `{ title, body, channel?, recipients[], scheduledAt?, draft? }` |
| GET/PATCH/DELETE | `/scheduled/:id` | |
| POST | `/scheduled/:id/pause` · `/resume` · `/cancel` | lifecycle |
| POST | `/scheduled/:id/duplicate` | copies to a new draft |
| POST | `/scheduled/:id/schedule` | `{ scheduledAt }` draft/paused → scheduled |
| POST | `/scheduled/:id/send-now` | dispatch immediately (sync for ≤10 recipients) |

Campaign status: `draft | scheduled → sending → completed | failed` (+ `paused`, `cancelled`).

## Stats

| Method | Path | Description |
| --- | --- | --- |
| GET | `/stats/dashboard` | totals, quota, 7-day series, recent AI messages, upcoming campaigns |
| GET | `/stats/analytics` | `?range=7days\|30days\|90days\|12months` → deliveryRate, byStatus, byChannel, byCategory, daily |

## Settings · profile · account

| Method | Path | Description |
| --- | --- | --- |
| GET/PUT | `/settings` | notification, appearance, compliance toggles, timezone |
| GET | `/settings/security` | active sessions |
| PATCH | `/profile` | `{ name?, email?, phoneNumber?, avatarUrl? }` |
| GET | `/account/export` | GDPR-style full export |
| DELETE | `/account` | `{ password }` — cascades all data, revokes sessions |

## Credentials (write-only vault)

| Method | Path | Description |
| --- | --- | --- |
| GET | `/credentials` | masked views only (`maskedKey`, provider, non-secret meta) |
| PUT | `/credentials` | `{ kind: sms\|ai, provider, …secrets, …meta }` — partial updates never wipe stored secrets |
| POST | `/credentials/test` | `{ kind, draft? }` verifies saved creds or an unsaved form draft |
| DELETE | `/credentials/:id` | |

## Webhooks

| Method | Path | Description |
| --- | --- | --- |
| POST | `/webhooks/sms/twilio/:messageId` | Disabled: returns HTTP 503 (`webhook_disabled`) |
| POST | `/webhooks/sms/status` | Disabled: returns HTTP 503 (`webhook_disabled`) |

Provider dispatch does not configure status callback URLs. Do not configure provider callbacks until a tenant-bound authenticated integration with replay and ordering protection is implemented and tested. Cloud provider statuses are not manually editable.

### Device handoff

`POST /messages/send` with `via: "device"` stages rows as `queued`; it does not send SMS. `GET /messages/:id/device-check` checks ownership, queued state and current contact opt-out status. It is a point-in-time check, not a reservation or evidence of consent. The client must let the user initiate each URI handoff. `POST /messages/:id/mark` with `sent`, `failed` or `cancelled` records a user-reported outcome. Repeating the same outcome is safe; conflicting outcomes are rejected. Device delivery cannot be verified or marked `delivered`. Cloud WhatsApp dispatch is not supported.

### Suppressions

`GET /suppressions?page=1` lists the signed-in account's suppressed E.164 numbers. `POST /suppressions` accepts `{ "phoneNumber": "+12025550142", "action": "suppress", "note": "STOP received" }` even if no contact exists. To remove a suppression, send `action: "restore"`, `confirmed: true`, and a `note` of 5–500 characters describing the reason or evidence reference. An audit event is stored for each actual change. An explanation is not proof of consent. Existing `PATCH /contacts/:id` with `optedOut: true` also records a durable suppression; removal uses the suppression endpoint. Suppressions and events are included in account export and deleted with the account.

Apply D1 migration `0002_suppressions.sql` before deploying this API; it backfills existing opted-out contacts. Restoring a number or losing a contact must not be treated as recipient consent. Device SMS replies must still be reviewed and recorded manually.

### SMS segment estimates

The `segments` field estimates the final stored SMS body using the default GSM-7 alphabet (extension characters use two septets) or UTF-16 code units for Unicode. Multipart estimates reserve space for concatenation headers and avoid splitting an extension escape pair or surrogate pair. These are estimates only: phone apps, national-language tables, carriers, transformations and pricing may differ. WhatsApp and MMS are not billed as SMS segments. Historical stored segment counts are not recalculated.

### Pending device recovery

`GET /messages/device-pending?page=1&pageSize=25` lists only the authenticated account's queued phone-URI and WhatsApp deep-link rows, newest first. `pageSize` is limited to 50. Each row includes its final stored text and a point-in-time `suppressed` flag. The response is `no-store`. Pending means no outcome was saved, not that the phone did not send. Recovery is user-driven, with no automatic send or status changes; `GET /messages/:id/device-check` must still be used before opening the phone composer. Offset pages can shift when other sessions update records.

### Composer personalization

`POST /messages/send` and scheduled campaign bodies support `{{name}}` (case-insensitive, optional inner whitespace). Each non-suppressed recipient must supply a non-empty `name`; the complete batch is validated before message rows are inserted. Names are substituted as literal text, once, and other placeholders are left unchanged. Per-recipient final bodies include any compliance footer and their own SMS-segment estimates. The top-level `segments` field describes only the first created message; inspect each message's `segments` for recipient-specific estimates.

For text already personalized per recipient (such as generated bulk variants), clients may explicitly set `alreadyPersonalized: true` on `/messages/send`; the server then preserves literal `{{name}}` text instead of substituting again. Do not use this flag for an unrendered template. Scheduled campaigns always render at dispatch. A rendered message, including the footer, is limited to 3,200 UTF-16 code units. Draft previews exclude automatic footers; review final staged text before device handoff.
