"""Synthetic-only tests for CI config conversion and signing guards."""
import base64
import copy
import json
import os
import pathlib
import subprocess
import sys
import tempfile
import unittest

from prepare_firebase_config import convert

ROOT = pathlib.Path(__file__).resolve().parent
FAKE = {'project_info': {'project_number': '123456', 'project_id': 'keyvault-example'},
        'client': [{'client_info': {'mobilesdk_app_id': '1:123456:android:abcdef',
                                   'android_client_info': {'package_name': 'dev.galal.keyvault'}},
                    'api_key': [{'current_key': 'SYNTHETIC-API-KEY'}],
                    'oauth_client': [{'client_type': 1, 'client_id': 'android-id.apps.googleusercontent.com'},
                                     {'client_type': 3, 'client_id': 'web-test.apps.googleusercontent.com'}]}]}
DIGEST = 'a' * 64


class ConfigTests(unittest.TestCase):
    def test_valid_uses_web_oauth_client(self):
        config = convert(json.dumps(FAKE))
        self.assertEqual(config['KV_GOOGLE_WEB_CLIENT_ID'], 'web-test.apps.googleusercontent.com')
        self.assertEqual(config['KV_FIREBASE_APP_ID'], '1:123456:android:abcdef')
        self.assertEqual(config['KV_FIREBASE_SENDER_ID'], '123456')
        self.assertEqual(config['KV_FIREBASE_PROJECT_ID'], 'keyvault-example')
        self.assertEqual(config['KV_FIREBASE_API_KEY'], 'SYNTHETIC-API-KEY')

    def test_wrong_package(self):
        bad = copy.deepcopy(FAKE)
        bad['client'][0]['client_info']['android_client_info']['package_name'] = 'example.wrong'
        with self.assertRaises(ValueError): convert(json.dumps(bad))

    def test_missing_and_ambiguous_web_ids(self):
        bad = copy.deepcopy(FAKE)
        bad['client'][0]['oauth_client'].pop()
        with self.assertRaises(ValueError): convert(json.dumps(bad))
        bad = copy.deepcopy(FAKE)
        bad['client'][0]['oauth_client'].append({'client_type': 3, 'client_id': 'other.apps.googleusercontent.com'})
        with self.assertRaises(ValueError): convert(json.dumps(bad))

    def test_cross_project_app_id(self):
        bad = copy.deepcopy(FAKE)
        bad['client'][0]['client_info']['mobilesdk_app_id'] = '1:999:android:abcdef'
        with self.assertRaises(ValueError): convert(json.dumps(bad))

    def test_cli_sanitizes_errors(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = pathlib.Path(tmp) / 'new.json'
            proc = subprocess.run([sys.executable, str(ROOT/'prepare_firebase_config.py'), str(path)],
                                  env={**os.environ, 'KEYVAULT_FIREBASE_JSON': 'SYNTHETIC-SECRET-INVALID'}, capture_output=True, text=True)
            self.assertNotEqual(proc.returncode, 0)
            self.assertNotIn('SYNTHETIC-SECRET-INVALID', proc.stdout+proc.stderr)
            self.assertFalse(path.exists())
            env = {**os.environ, 'KEYVAULT_FIREBASE_JSON': json.dumps(FAKE)}
            proc = subprocess.run([sys.executable, str(ROOT/'prepare_firebase_config.py'), str(path)], env=env, capture_output=True, text=True)
            self.assertEqual(proc.returncode, 0)
            self.assertNotIn('SYNTHETIC-API-KEY', proc.stdout+proc.stderr)
            self.assertEqual(path.stat().st_mode & 0o777, 0o600)


class SigningGuards(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.path = pathlib.Path(self.tmp.name)
        sdk = self.path/'sdk'
        signer = sdk/'build-tools'/'35.0.0'/'apksigner'
        signer.parent.mkdir(parents=True)
        # Mock the SDK CLI; assert signing key/password are available only in
        # the signing call, then simulate a signer-certificate report.
        signer.write_text('''#!/usr/bin/env python3
import os,sys,pathlib
args=sys.argv[1:]
if args[0]=='sign':
    assert 'KEYVAULT_SIGNING_P12_BASE64' not in os.environ
    assert os.environ['KEYVAULT_SIGNING_PASSWORD']=='fake-password'
    assert pathlib.Path(args[args.index('--ks')+1]).read_bytes()==b'fake-key'
    pathlib.Path(args[args.index('--out')+1]).write_bytes(b'fake-signed-apk')
elif args[0]=='verify':
    assert 'KEYVAULT_SIGNING_PASSWORD' not in os.environ
    print('Signer #1 certificate SHA-256 digest: '+os.environ['FAKE_DIGEST'])
    if os.environ.get('FAKE_TWO')=='1': print('Signer #2 certificate SHA-256 digest: '+'b'*64)
else: sys.exit(2)
''')
        signer.chmod(0o700)
        self.input = self.path/'input.apk'
        self.input.write_bytes(b'fake-source-apk')
        self.output = self.path/'output.apk'
        self.env = {**os.environ, 'ANDROID_HOME': str(sdk), 'RUNNER_TEMP': str(self.path),
                    'KEYVAULT_SIGNING_P12_BASE64': base64.b64encode(b'fake-key').decode(),
                    'KEYVAULT_SIGNING_PASSWORD': 'fake-password', 'KEYVAULT_SIGNING_SHA256': ':'.join(['AA']*32),
                    'FAKE_DIGEST': DIGEST}

    def run_sign(self):
        proc = subprocess.run(['bash', str(ROOT/'sign_test_apk.sh'), str(self.input), str(self.output)],
                              env=self.env, capture_output=True, text=True)
        self.assertFalse(list(self.path.glob('keyvault-signing.*')))
        self.assertNotIn('fake-password', proc.stdout+proc.stderr)
        return proc

    def test_matching_certificate(self):
        self.assertEqual(self.run_sign().returncode, 0)
        self.assertEqual(self.output.read_bytes(), b'fake-signed-apk')

    def test_wrong_certificate_rejected(self):
        self.env['FAKE_DIGEST'] = 'b'*64
        self.assertNotEqual(self.run_sign().returncode, 0)
        self.assertFalse(self.output.exists())

    def test_multiple_signers_rejected(self):
        self.env['FAKE_TWO'] = '1'
        self.assertNotEqual(self.run_sign().returncode, 0)
        self.assertFalse(self.output.exists())

    def test_missing_secret_rejected(self):
        del self.env['KEYVAULT_SIGNING_PASSWORD']
        self.assertNotEqual(self.run_sign().returncode, 0)
        self.assertFalse(self.output.exists())


if __name__ == '__main__': unittest.main()
