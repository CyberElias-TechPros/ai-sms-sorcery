"""Exercise the deployment script with a fake Wrangler; no network is used."""
import os
import shutil
from pathlib import Path
import subprocess
import tempfile
import tomllib
import unittest

ROOT = Path(__file__).resolve().parents[1]
SCRIPT = ROOT / 'scripts/deploy-cloudflare.sh'
with (ROOT / 'worker/wrangler.toml').open('rb') as f:
    CONFIG = tomllib.load(f)
DB_ID = next(db['database_id'] for db in CONFIG['d1_databases'] if db['binding'] == 'DB')
DB_NAME = next(db['database_name'] for db in CONFIG['d1_databases'] if db['binding'] == 'DB')
WORKER = CONFIG['name']
ACCOUNT = 'a' * 32
CONFIRM = ['--execute', '--confirm-account', ACCOUNT, '--confirm-d1', DB_ID,
           '--confirm-worker', WORKER, '--confirm-backup']


class DeploymentSafetyTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.path = Path(self.tmp.name)
        self.log = self.path / 'calls'
        mock = self.path / 'npx'
        mock.write_text('''#!/usr/bin/env bash
set -eu
printf '%s\\n' "$*" >> "$MOCK_LOG"
if [[ "$*" == *"secret list"* ]]; then
  if [[ "${FAIL_SECRETS:-}" == 1 ]]; then exit 9; fi
  printf '%s' "${MOCK_SECRET_LIST:-[]}"
fi
if [[ "$*" == *"migrations apply"* && "${FAIL_MIGRATIONS:-}" == 1 ]]; then exit 8; fi
''')
        mock.chmod(0o755)
        self.env = os.environ.copy()
        for key in ('CLOUDFLARE_ENV', 'CLOUDFLARE_ACCOUNT_ID', 'CLOUDFLARE_API_TOKEN', 'CREDENTIALS_ENCRYPTION_KEY'):
            self.env.pop(key, None)
        self.env.update({
            'PATH': f'{self.path}:{self.env["PATH"]}',
            'MOCK_LOG': str(self.log),
            'CLOUDFLARE_ACCOUNT_ID': ACCOUNT,
            'CLOUDFLARE_API_TOKEN': 'fake-token',
            'CREDENTIALS_ENCRYPTION_KEY': 'must-never-be-printed',
            'MOCK_SECRET_LIST': '[{"name":"CREDENTIALS_ENCRYPTION_KEY","type":"secret_text"}]',
        })

    def run_script(self, args=(), **overrides):
        return subprocess.run(['bash', str(SCRIPT), *args], cwd=ROOT,
                              env={**self.env, **overrides}, text=True, capture_output=True)

    def calls(self):
        return self.log.read_text().splitlines() if self.log.exists() else []

    def test_default_is_offline_dry_run(self):
        result = self.run_script()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn('Dry run only', result.stdout)
        self.assertEqual(self.calls(), [])
        self.assertNotIn('must-never-be-printed', result.stdout + result.stderr)

    def test_requires_exact_confirmations_before_network(self):
        for args in (['--execute'], CONFIRM[:-1],
                     ['--execute', '--confirm-account', ACCOUNT, '--confirm-d1', 'wrong',
                      '--confirm-worker', WORKER, '--confirm-backup']):
            result = self.run_script(args)
            self.assertNotEqual(result.returncode, 0)
            self.assertEqual(self.calls(), [])

    def test_wrong_account_and_environment_stop_before_network(self):
        self.assertNotEqual(self.run_script(CONFIRM, CLOUDFLARE_ACCOUNT_ID='b' * 32).returncode, 0)
        self.assertNotEqual(self.run_script(CONFIRM, CLOUDFLARE_ENV='staging').returncode, 0)
        self.assertEqual(self.calls(), [])

    def test_missing_or_unreadable_key_stops_migration(self):
        for override in ({'MOCK_SECRET_LIST': '[]'}, {'MOCK_SECRET_LIST': 'invalid'}, {'MOCK_SECRET_LIST': '[{"name":"CREDENTIALS_ENCRYPTION_KEY","type":"plain_text"}]'}, {'FAIL_SECRETS': '1'}):
            self.log.unlink(missing_ok=True)
            result = self.run_script(CONFIRM, **override)
            self.assertNotEqual(result.returncode, 0)
            self.assertEqual(self.calls(), ['--no-install wrangler whoami', '--no-install wrangler secret list --format json'])

    def test_migration_failure_stops_deploy(self):
        result = self.run_script(CONFIRM, FAIL_MIGRATIONS='1')
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(self.calls()[-1], f'--no-install wrangler d1 migrations apply {DB_NAME} --remote')
        self.assertFalse(any(call.endswith('wrangler deploy') for call in self.calls()))

    def test_success_never_creates_resources_or_changes_secrets(self):
        result = self.run_script(CONFIRM)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.calls(), [
            '--no-install wrangler whoami',
            '--no-install wrangler secret list --format json',
            f'--no-install wrangler d1 migrations apply {DB_NAME} --remote',
            '--no-install wrangler deploy',
        ])
        self.assertNotIn('must-never-be-printed', result.stdout + result.stderr)

    def test_configured_account_mismatch_is_rejected(self):
        root = self.path / 'fixture'
        (root / 'scripts').mkdir(parents=True)
        (root / 'worker/migrations').mkdir(parents=True)
        for name in ('deploy-cloudflare.sh', 'deployment-target.py', 'check-deployment-secrets.py'):
            shutil.copy(ROOT / 'scripts' / name, root / 'scripts' / name)
        toml = (ROOT / 'worker/wrangler.toml').read_text()
        (root / 'worker/wrangler.toml').write_text('account_id = "' + ('b' * 32) + '"\n' + toml)
        result = subprocess.run(['bash', str(root / 'scripts/deploy-cloudflare.sh'), *CONFIRM],
                                env=self.env, text=True, capture_output=True)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn('differs from CLOUDFLARE_ACCOUNT_ID', result.stderr)
        self.assertEqual(self.calls(), [])

    def test_ambiguous_database_name_is_rejected(self):
        config = self.path / 'ambiguous.toml'
        original = (ROOT / 'worker/wrangler.toml').read_text()
        config.write_text(original + '\n[[d1_databases]]\nbinding = "OTHER"\ndatabase_name = "' + DB_NAME + '"\ndatabase_id = "' + DB_ID + '"\n')
        result = subprocess.run(['python3', str(ROOT / 'scripts/deployment-target.py'), str(config)],
                                text=True, capture_output=True)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn('multiple bindings', result.stderr)

    def test_remote_e2e_is_guarded_before_network(self):
        result = subprocess.run(['bash', str(ROOT / 'scripts/e2e.sh')], cwd=ROOT,
                                env={**self.env, 'API': 'https://example.com/api', 'E2E_ALLOW_REMOTE': ''},
                                text=True, capture_output=True)
        self.assertEqual(result.returncode, 2)
        self.assertIn('Refusing remote E2E', result.stderr)


if __name__ == '__main__':
    unittest.main()
