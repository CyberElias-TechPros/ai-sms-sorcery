# Device SMS: skills and production roadmap

## Product constraints

An `sms:` link opens a composer; a website cannot send an SMS silently, read the SIM's sent status, receive STOP replies, reliably schedule a future phone send, or guarantee that the selected app supports the URI. The user must review and send each message. The carrier may charge per segment, and device, data, domain, hosting and operational costs may apply. Cloud free tiers are limited and can change. No universal free-production guarantee is possible.

## Specialist skills needed

Each line is a skill profile, not a claim that the repository already provides it:

1. Product discovery: personas, consent-based use cases, acceptance criteria and prioritization.
2. Mobile web and URI interoperability: iOS/Android composer behavior, link encoding, real-device compatibility.
3. Native mobile engineering: optional Android/iOS applications, platform policies and permission review; not a way to assume silent sending is available.
4. Messaging operations: SMS segments, carrier rules, international numbering, delivery limitations and costs.
5. Consent and communications compliance: consent evidence, lawful basis, suppression, STOP handling, quiet hours and jurisdiction-specific legal review.
6. Privacy engineering: data minimization, retention, account deletion, local-device storage and privacy notices.
7. UX research and interaction design: accessible, honest per-recipient workflows, recovery, costs and uncertain outcomes.
8. Accessibility and localization: keyboard and screen reader use, contrast, translations, time zones and number formats.
9. Frontend engineering: React state, mobile responsiveness, offline failure and secure storage.
10. Backend and API engineering: validation, authorization, idempotency, pagination, error handling and versioning.
11. Database engineering: schema, indexes, migrations, transactional consistency, tenant isolation and recovery.
12. Security engineering: threat modeling, sessions, CSRF/XSS, secret management, abuse prevention and independent review.
13. Distributed systems: scheduling, queue delivery, race conditions, retries, cancellation and reconciliation.
14. Quality engineering: unit, integration, contract, end-to-end, accessibility and real-device testing.
15. Platform engineering: reproducible environments, CI/CD, infrastructure-as-code and rollback.
16. SRE and observability: health checks, alerting, incident response, capacity and service objectives.
17. Data engineering and analytics: meaningful reported-versus-verified outcomes and privacy-preserving metrics.
18. AI product and safety: optional AI generation, evaluation, user review, prompt injection and cost controls.
19. Open-source governance: license compatibility, attribution, dependency provenance, maintenance and vulnerability management.
20. Operations and support: abuse reports, user support, documentation, backups, disaster recovery and provider escalation.
21. Finance and procurement: track actual carrier, domain, hosting, AI and operational expenses and free-tier limits.
22. Legal and policy: platform terms, telecom and privacy rules, professional legal review in each target jurisdiction.

These are tailored profiles, not copied repository skills. Before incorporating external material, inventory source URLs and exact versions, verify licenses and attribution, review security and suitability, and synthesize only compatible material. No claim is made that ten repositories per profile have been researched or incorporated.

## Release blockers and ordered work

1. **Define scope:** decide which countries, platforms, messaging categories and permissible uses are supported; obtain appropriate legal advice. Explicitly separate device handoff from provider delivery.
2. **Consent & suppression:** capture auditable consent and purpose, support manual inbound STOP processing for device sends, normalize numbers, prevent opted-out recipients from being sent to at staging and immediately before handoff, and prevent imports from silently restoring consent. Device URIs cannot automatically receive replies.
3. **Device queue:** bind local queues to the authenticated account, minimize and expire stored sensitive data, support recovery across crashes and devices, and reconcile reports that failed to synchronize. Handle concurrent tabs, reopened queues and changed opt-outs. Require explicit confirmation before destructive actions. Never infer delivery from opening a composer.
4. **Messaging correctness:** test URI syntax and encoding on actual supported phones and installed SMS apps; show per-recipient final text, segment and price estimates, and clear limitations for MMS, WhatsApp and desktop. Validate locale-specific numbers and duplicate recipients.
5. **Status integrity:** distinguish staged, opened and user-reported sent from provider-confirmed delivery in storage, logs and analytics. Review historical device rows created as sent before user confirmation; they cannot be reliably corrected automatically. Avoid reporting sandbox activity as carrier delivery.
6. **Scheduling:** design device reminders that require the user to open the app and approve each send; do not promise automatic phone sending. Clearly distinguish cloud scheduling and its costs.
7. **Security and privacy:** audit tenant isolation, status mutation, rate limiting, credential storage, session handling, webhooks and CSP; build privacy/retention controls and account deletion; independently test before release.
8. **Reliability and testing:** add automated tests for suppression, URI construction, compliance-adjusted text, partial failures, retries, idempotency, cancellation and account switches; execute accessibility and real-device tests. Validate migrations and restore backups.
9. **Deployment and operations:** establish reproducible deployment, staging, monitoring, incident response, quotas, support, abuse reporting and a cost budget. Review current free-tier service terms before choosing infrastructure.
10. **Launch:** conduct a security/privacy review, legal review, documented end-to-end acceptance and limited pilot before general availability.

## Current implementation caveats

The app still depends on its Worker and database for staging and recording outcomes; it is not an offline-only app. The browser queue stores message content and recipients in account-scoped local storage for up to seven days when next loaded. It is not encrypted or automatically synchronized across devices, and expiration is not background deletion. Old unscoped local queues are discarded because they cannot safely be attributed to an account. Use one tab per queue; storage events are not a distributed lock. Status reports are self-reported, not delivery receipts. Local pacing and counters do not guarantee carrier acceptance or legal compliance. This document is a roadmap, not a certification of production readiness.

## Progress made

Device batches start queued, use server-adjusted message text, ask for a sender consent acknowledgement, and check current opt-out/status before a separate user-initiated handoff. User-reported outcomes are saved before the queue advances, and device delivery cannot be marked as verified. Cloud dispatch rechecks suppression and claims queued jobs conditionally. These safeguards do not establish recipient consent or eliminate races between checking and sending.

Account-scoped browser queues expire on next load after seven days. Users can manually select server-side queued device records to build a new queue after losing local storage or switching devices; the original local order and opened state cannot be recovered. Legacy unscoped queues are discarded, not migrated. The consent acknowledgement is not a per-recipient consent record. Phone suppressions are independent of contacts and survive deletion and phone edits; existing contact opt-outs are backfilled by migration 0002. Manual suppression and restoration events are recorded and included in account exports. Neither suppression nor the point-in-time check protects against replies received after the check. Restoring requires an explanation, but it is not independently verified consent.

### Deployment note: durable opt-outs

Apply `0002_suppressions.sql` before deploying the updated Worker. It migrates existing contact opt-outs and sets triggers to synchronize the contact badge with the phone suppression list. The Contacts page lets the user manually record STOP requests, including numbers not in contacts; the browser cannot read inbound SMS. Suppressions persist until deliberately restored or the account is deleted. The event history and explanation are self-reported, not proof of consent. Back up the database and test the migration and restoration process before any production deployment.

### Provider status integrity

Provider status callback endpoints now fail closed with HTTP 503; outbound sends do not configure callback URLs. Cloud-message status cannot be manually overwritten, and a device-message resend cannot silently switch to a provider. Re-enable callbacks only after provider-specific, tenant-bound authentication, replay/ordering handling, callback URL configuration and real-provider testing. Historical status records may already include simulated, user-supplied or unverified values; this change cannot retroactively verify them. The analytics rate reflects logged statuses, including sandbox data, not a verified carrier delivery rate.

### SMS segment estimates

Composer, template previews, device queue and Worker use the same segment estimator for default GSM-7 and Unicode. The queue estimates the final staged SMS text, including any appended footer. Carrier and handset implementations can differ; no price or delivery guarantee is implied. National language shift tables, MMS, provider-specific transformations and historical records are not modeled. Test the supported devices and carriers before launch.

### Recovering pending device records

The composer offers explicit recovery of selected queued device records, including on another device. The server never knows whether a user actually tapped send; a queued record may already have been sent. Users must check phone history before recovering and avoid concurrent tabs or devices. Recovery preserves each recorded message body and does not send or change statuses. Opt-outs are checked again at handoff. This is not a synchronized queue or a distributed lock; the earlier, unscoped queues cannot be safely recovered automatically.

### Recipient-specific message text

Composer sends and scheduled campaigns render `{{name}}` once per recipient, reject missing names before staging, and calculate each stored body's own segment estimate. The composer previews recipient drafts; the device queue and recovery show the final server-staged text, including the footer. AI bulk sends explicitly mark their variants as already personalized. Other variables are not rendered by the composer and remain literal. Personalization is not evidence of consent and does not guarantee deliverability.

### Deployment safety

The deployment helper now defaults to an offline plan and requires explicit target and backup confirmations for execution. It never provisions resources or sets or rotates the credential-vault key, and stops before migration if the existing key name cannot be verified. This does not verify the key value or create a backup. The GitHub backend deployment is manual and must be dispatched from main; repository administrators must configure production environment approvals. The checked-in Cloudflare IDs and frontend API rewrite still point to specific existing resources and must be reviewed before use.

### Handoff URI integrity

At handoff, the browser reconstructs the URI from the reviewed phone, channel and body rather than navigating to a stored URI. The recent server check is bound to those fields and the queue run. Automated URI tests cover encoding and link construction, not actual mobile app compatibility. This does not prevent changes after a check, concurrent operations, malicious browser extensions, or confirm that a message was sent.
