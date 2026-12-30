#!/usr/bin/env python3
"""Translate a Firebase Android configuration into KeyVault Dart defines.
Never print the source config or credential values, including on errors.
"""
import json
import os
import re
import sys
from pathlib import Path

PACKAGE = 'dev.galal.keyvault'
MAX_BYTES = 48 * 1024


def require_string(value, label):
    if not isinstance(value, str) or not value.strip() or len(value) > 2048:
        raise ValueError(label)
    return value


def convert(raw):
    if not isinstance(raw, str) or not raw or len(raw.encode('utf-8')) > MAX_BYTES:
        raise ValueError('Missing or oversized Firebase Android configuration')
    data = json.loads(raw)
    project = data['project_info']
    number = require_string(project['project_number'], 'Missing project number')
    project_id = require_string(project['project_id'], 'Missing project ID')
    clients = [c for c in data['client'] if c['client_info']['android_client_info']['package_name'] == PACKAGE]
    if len(clients) != 1:
        raise ValueError('Expected exactly one matching Android client')
    client = clients[0]
    app_id = require_string(client['client_info']['mobilesdk_app_id'], 'Missing app ID')
    if not number.isdecimal() or not app_id.startswith(f'1:{number}:android:'):
        raise ValueError('Android app ID does not match Firebase project number')
    api_keys = {require_string(k['current_key'], 'Missing API key') for k in client['api_key']}
    if len(api_keys) != 1:
        raise ValueError('Expected exactly one API key for the Android app')
    web = {require_string(o['client_id'], 'Missing web client ID') for o in client.get('oauth_client', []) if o.get('client_type') == 3}
    if len(web) != 1:
        raise ValueError('Missing or ambiguous Google web OAuth client ID; download the updated Android config')
    web_id = web.pop()
    if not re.fullmatch(r'[A-Za-z0-9_-]+\.apps\.googleusercontent\.com', web_id):
        raise ValueError('Invalid Google web OAuth ID')
    return {
        'KV_FIREBASE_API_KEY': api_keys.pop(),
        'KV_FIREBASE_APP_ID': app_id,
        'KV_FIREBASE_SENDER_ID': number,
        'KV_FIREBASE_PROJECT_ID': project_id,
        'KV_GOOGLE_WEB_CLIENT_ID': web_id,
    }


def main():
    if len(sys.argv) != 2:
        print('Usage: prepare_firebase_config.py OUTPUT_PATH', file=sys.stderr)
        return 2
    try:
        config = convert(os.environ.get('KEYVAULT_FIREBASE_JSON', ''))
        target = Path(sys.argv[1])
        with open(target, 'x', encoding='utf-8') as output:
            json.dump(config, output, ensure_ascii=True)
        os.chmod(target, 0o600)
    except (ValueError, KeyError, TypeError, AttributeError, OSError):
        print('Firebase configuration rejected. Confirm the updated google-services.json contains the exact Android package and Google web OAuth client.', file=sys.stderr)
        return 1
    print('Firebase Android configuration validated without printing its values.')
    return 0


if __name__ == '__main__':
    sys.exit(main())
