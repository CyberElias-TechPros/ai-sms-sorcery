#!/usr/bin/env python3
"""Read the default Wrangler targets, failing closed on ambiguous config."""
import re
import sys
import tomllib


def main():
    if len(sys.argv) != 2:
        raise ValueError('expected a Wrangler TOML path')
    with open(sys.argv[1], 'rb') as config_file:
        config = tomllib.load(config_file)
    databases = [db for db in config.get('d1_databases', []) if db.get('binding') == 'DB']
    namespaces = [kv for kv in config.get('kv_namespaces', []) if kv.get('binding') == 'KV']
    if len(databases) != 1 or len(namespaces) != 1:
        raise ValueError('exactly one default DB and KV binding are required')
    name = config['name']
    db_name = databases[0]['database_name']
    db_id = databases[0]['database_id']
    # Wrangler resolves the first database matching a name OR binding.
    # Refuse an ambiguous name that could select a different UUID.
    matches = [db for db in config.get('d1_databases', [])
               if db.get('database_name') == db_name or db.get('binding') == db_name]
    if len(matches) != 1 or matches[0] is not databases[0]:
        raise ValueError('database name matches multiple bindings')
    kv_id = namespaces[0]['id']
    configured_account = config.get('account_id', '')
    if configured_account and not re.fullmatch(r'[0-9a-fA-F]{32}', configured_account):
        raise ValueError('configured account_id must contain 32 hexadecimal characters')
    if not re.fullmatch(r'[a-zA-Z0-9_-]+', name) or not re.fullmatch(r'[a-zA-Z0-9_-]+', db_name):
        raise ValueError('invalid Worker or database name')
    if not re.fullmatch(r'[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}', db_id):
        raise ValueError('database_id must be a UUID')
    if not re.fullmatch(r'[0-9a-fA-F]{32}', kv_id):
        raise ValueError('KV namespace id must contain 32 hexadecimal characters')
    print(name, db_name, db_id, kv_id, configured_account or '-', sep='\n')


if __name__ == '__main__':
    try:
        main()
    except (ValueError, OSError, KeyError, TypeError) as error:
        print(f'Invalid deployment configuration: {error}', file=sys.stderr)
        sys.exit(1)
