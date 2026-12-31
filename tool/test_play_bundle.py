import base64
import os
import shutil
import subprocess
import struct
import tempfile
import unittest
import zipfile
from pathlib import Path
from check_play_bundle import check_bundle, check_elf


def elf(align=16384, vaddr=0, fileoff=0):
    data = bytearray(120)
    data[:6] = b'\x7fELF\x02\x01'
    struct.pack_into('<Q', data, 32, 64)
    struct.pack_into('<HH', data, 54, 56, 1)
    struct.pack_into('<IIQQQQQQ', data, 64, 1, 0, fileoff, vaddr, 0, 0, 0, align)
    return bytes(data)


class AlignmentTests(unittest.TestCase):
    def test_16k(self):
        check_elf(elf(), 'good')

    def test_4k(self):
        with self.assertRaises(ValueError): check_elf(elf(4096), 'bad')

    def test_congruence(self):
        with self.assertRaises(ValueError): check_elf(elf(vaddr=4096), 'bad')

    def test_invalid_elf(self):
        with self.assertRaises(ValueError): check_elf(b'fake', 'bad')

    def test_bundle_and_missing_abi(self):
        with tempfile.TemporaryDirectory() as folder:
            path = str(Path(folder) / 'test.aab')
            with zipfile.ZipFile(path,'w') as z:
                z.writestr('BundleConfig.pb', b'fake')
                z.writestr('base/manifest/AndroidManifest.xml', b'fake')
                z.writestr('base/lib/arm64-v8a/libapp.so', elf())
            with self.assertRaises(ValueError): check_bundle(path)
            with zipfile.ZipFile(path,'a') as z:
                z.writestr('base/lib/x86_64/libapp.so', elf())
            self.assertEqual(check_bundle(path), 2)


@unittest.skipUnless(shutil.which('jarsigner') and shutil.which('keytool'), 'JDK not available')
class SyntheticSigningTests(unittest.TestCase):
    def test_sign_and_reject_mismatched_fingerprint(self):
        with tempfile.TemporaryDirectory() as folder:
            work = Path(folder)
            key = work / 'synthetic.p12'
            password = 'synthetic-ONLY-test-password'
            opts = ['-storepass', password, '-keystore', str(key)]
            subprocess.run(['keytool', '-genkeypair', '-storetype', 'PKCS12',
                            '-alias', 'sitrkey-upload', '-keyalg', 'RSA',
                            '-keysize', '2048', '-validity', '30',
                            '-dname', 'CN=Synthetic Fixture', *opts],
                           check=True, capture_output=True)
            result = subprocess.run(['keytool', '-list', '-v', '-alias',
                                     'sitrkey-upload', *opts],
                                    check=True, capture_output=True, text=True,
                                    env={**os.environ, 'LC_ALL': 'C'})
            digest = next(x.split('SHA256:',1)[1].strip() for x in result.stdout.splitlines() if 'SHA256:' in x)
            source = work / 'synthetic.aab'
            with zipfile.ZipFile(source, 'w') as z:
                z.writestr('base/manifest/AndroidManifest.xml', 'synthetic only')
            helper = str(Path(__file__).with_name('sign_play_bundle.sh'))
            env = {**os.environ, 'RUNNER_TEMP': folder,
                   'SITRKEY_UPLOAD_P12_BASE64': base64.b64encode(key.read_bytes()).decode(),
                   'SITRKEY_UPLOAD_PASSWORD': password, 'SITRKEY_UPLOAD_SHA256': digest}
            out = work / 'signed.aab'
            def run(inp, output, env):
                r = subprocess.run(['bash', helper, str(inp), str(output)], env=env,
                                   capture_output=True, text=True)
                self.assertNotIn(password, r.stdout+r.stderr)
                self.assertFalse(list(work.glob('sitrkey-play.*')))
                return r
            ok = run(source, out, env)
            self.assertEqual(ok.returncode, 0, ok.stdout+ok.stderr)
            self.assertTrue(out.exists())
            bad = work / 'rejected.aab'
            self.assertNotEqual(run(source, bad, {**env, 'SITRKEY_UPLOAD_SHA256': '0'*64}).returncode, 0)
            self.assertFalse(bad.exists())
            self.assertNotEqual(run(out, bad, env).returncode, 0)
            self.assertFalse(bad.exists())


if __name__ == '__main__': unittest.main()
