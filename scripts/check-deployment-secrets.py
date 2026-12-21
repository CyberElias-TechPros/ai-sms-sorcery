#!/usr/bin/env python3
"""Check names in `wrangler secret list --json`; never print secret values."""
import json
import sys

try:
    value = json.load(sys.stdin)
    if not isinstance(value, list) or not any(
        isinstance(item, dict) and item.get('name') == 'CREDENTIALS_ENCRYPTION_KEY' and item.get('type') == 'secret_text'
        for item in value
    ):
        raise ValueError('required key name missing')
except (ValueError, TypeError, json.JSONDecodeError):
    sys.exit(1)
