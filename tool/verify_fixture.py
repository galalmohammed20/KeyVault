"""Optional independent interoperability check; install argon2-cffi and cryptography in a test venv.
Pipe the output of dart run tool/crypto_fixture.dart to this script. Synthetic fixture only.
"""
import json, sys, base64
from argon2.low_level import hash_secret_raw, Type
from cryptography.hazmat.primitives.ciphers.aead import AESGCM

obj = json.load(sys.stdin)
dec = base64.b64decode
assert obj['format'] == 'keyvault-v1'
kek = hash_secret_raw(b'synthetic integration passphrase', dec(obj['salt']),
                      time_cost=3, memory_cost=32768, parallelism=1, hash_len=32,
                      type=Type.ID, version=19)
def decrypt(box, key, purpose):
    return AESGCM(key).decrypt(dec(box['n']), dec(box['c']) + dec(box['t']),
          f"keyvault-v1|{obj['id']}|{purpose}".encode())
key = decrypt(obj['key'], kek, 'key')
entries = json.loads(decrypt(obj['data'], key, 'payload'))
assert entries[0]['password'] == 'fictional password only'
assert entries[0]['title'] == 'Fixture site'
print('Independent Argon2id + AES-GCM interoperability: PASS')
