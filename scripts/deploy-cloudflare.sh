#!/usr/bin/env bash
# Deploy an already-provisioned Worker. Dry-run by default; never changes secrets.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT/worker"

usage() {
  cat <<'USAGE'
Usage:
  bash scripts/deploy-cloudflare.sh
      Show configured targets; no network calls or changes.
  bash scripts/deploy-cloudflare.sh --execute \
      --confirm-account ACCOUNT_ID --confirm-d1 DATABASE_ID \
      --confirm-worker WORKER_NAME --confirm-backup
      Apply remote D1 migrations and deploy after checking the existing key.

The account must match CLOUDFLARE_ACCOUNT_ID. The D1 ID and Worker name must
match worker/wrangler.toml. --confirm-backup attests that a recent backup and
restore procedure have been verified; the script does not create a backup.
This script does not create resources or set, generate, print, or rotate keys.
USAGE
}

execute=false
confirm_account=''
confirm_d1=''
confirm_worker=''
backup=false
while (($#)); do
  case "$1" in
    --execute) execute=true; shift ;;
    --confirm-backup) backup=true; shift ;;
    --confirm-account|--confirm-d1|--confirm-worker)
      flag="$1"
      if (($# < 2)) || [[ "$2" == --* ]]; then echo "Missing value for $flag" >&2; exit 2; fi
      case "$flag" in
        --confirm-account) confirm_account="$2" ;;
        --confirm-d1) confirm_d1="$2" ;;
        --confirm-worker) confirm_worker="$2" ;;
      esac
      shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown option: $1" >&2; usage >&2; exit 2 ;;
  esac
done

# TOML is parsed rather than modified or searched with an ambiguous regex.
if ! config=$(python3 "$ROOT/scripts/deployment-target.py" "$ROOT/worker/wrangler.toml"); then
  echo 'Unable to read a safe deployment target; no changes made.' >&2
  exit 1
fi
mapfile -t target <<< "$config"
worker_name="${target[0]}"
db_name="${target[1]}"
db_id="${target[2]}"
kv_id="${target[3]}"
configured_account="${target[4]}"
printf 'Worker: %s\nD1: %s (%s)\nKV namespace: %s\n' "$worker_name" "$db_name" "$db_id" "$kv_id"
printf 'Configured account: %s\n' "$configured_account"
printf 'Local migration files (not a remote status):\n'
find migrations -maxdepth 1 -type f -name '*.sql' -print | LC_ALL=C sort

if ! "$execute"; then
  echo 'Dry run only: no network calls, migrations, secrets or deployments.'
  exit 0
fi

if [[ -z "${CLOUDFLARE_ACCOUNT_ID:-}" || ! "${CLOUDFLARE_ACCOUNT_ID}" =~ ^[[:xdigit:]]{32}$ ]]; then
  echo 'CLOUDFLARE_ACCOUNT_ID must be an explicit 32-character account ID.' >&2; exit 1
fi
if [[ "$configured_account" != '-' && "$configured_account" != "$CLOUDFLARE_ACCOUNT_ID" ]]; then
  echo 'The account in wrangler.toml differs from CLOUDFLARE_ACCOUNT_ID.' >&2; exit 1
fi
if [[ -n "${CLOUDFLARE_ENV:-}" ]]; then
  echo 'CLOUDFLARE_ENV is not supported by this script; configure a dedicated staging checkout instead.' >&2; exit 1
fi
if [[ "$confirm_account" != "$CLOUDFLARE_ACCOUNT_ID" || "$confirm_d1" != "$db_id" || "$confirm_worker" != "$worker_name" ]] || ! "$backup"; then
  echo 'Confirm the exact account, D1 ID, Worker name and verified backup before executing.' >&2
  exit 1
fi

# Avoid passing a local vault key into subprocesses. Never overwrite a remote key.
unset CREDENTIALS_ENCRYPTION_KEY
export WRANGLER_SEND_METRICS=false
npx --no-install wrangler whoami
# Wrangler's JSON secret list contains names, not secret values. Fail closed if
# the Worker is new, inaccessible, unconfigured or the response is malformed.
if ! secrets=$(npx --no-install wrangler secret list --format json); then
  echo 'Cannot verify existing Worker secrets; no migration or deploy performed.' >&2; exit 1
fi
if ! printf '%s' "$secrets" | python3 "$ROOT/scripts/check-deployment-secrets.py"; then
  echo 'Existing credential vault key not verified; no migration or deploy performed.' >&2; exit 1
fi
unset secrets

# Use the configured database binding, whose UUID was explicitly confirmed.
# A non-zero migration result prevents deploy. Migrations are not reversible.
npx --no-install wrangler d1 migrations apply "$db_name" --remote
npx --no-install wrangler deploy
printf '%s\n' 'Deployment command completed. Verify the intended API health and application manually.'
