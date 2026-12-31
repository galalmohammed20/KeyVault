#!/usr/bin/env bash
# The Play upload key is distinct from the existing app-signing key.
# Run only in the final CI step; never expose credentials to Gradle.
set -euo pipefail
umask 077
: "${RUNNER_TEMP:?Missing runner temp directory}"
: "${SITRKEY_UPLOAD_P12_BASE64:?Missing upload key}"
: "${SITRKEY_UPLOAD_PASSWORD:?Missing upload password}"
: "${SITRKEY_UPLOAD_SHA256:?Missing expected upload certificate}"
if [[ $# != 2 || ! -f "$1" || -e "$2" ]]; then
  echo 'Provide an unsigned AAB and a new output file.' >&2; exit 1
fi
expected="$(printf '%s' "$SITRKEY_UPLOAD_SHA256" | tr -d ':[:space:]' | tr '[:upper:]' '[:lower:]')"
[[ "$expected" =~ ^[0-9a-f]{64}$ ]] || { echo 'Malformed public certificate fingerprint.' >&2; exit 1; }
# Reject previously signed input rather than adding an extra signer.
python3 - "$1" <<'PY'
import re,sys,zipfile
with zipfile.ZipFile(sys.argv[1]) as z:
    if any(re.match(r'^META-INF/[^/]+\.(SF|RSA|DSA|EC)$', n, re.I) for n in z.namelist()):
        raise SystemExit('Expected an unsigned app bundle.')
PY
work="$(mktemp -d "$RUNNER_TEMP/sitrkey-play.XXXXXXXX")"
trap 'rm -rf -- "$work"' EXIT
printf '%s' "$SITRKEY_UPLOAD_P12_BASE64" | base64 --decode > "$work/upload.p12"
unset SITRKEY_UPLOAD_P12_BASE64
jarsigner -keystore "$work/upload.p12" -storetype PKCS12 \
  -storepass:env SITRKEY_UPLOAD_PASSWORD -keypass:env SITRKEY_UPLOAD_PASSWORD \
  -sigalg SHA256withRSA -digestalg SHA-256 -signedjar "$work/signed.aab" "$1" sitrkey-upload
unset SITRKEY_UPLOAD_PASSWORD
# jarsigner validates integrity; self-signed upload certificates are normal.
LC_ALL=C jarsigner -verify "$work/signed.aab" | tee "$work/verify.txt"
grep -Fxq 'jar verified.' "$work/verify.txt"
if grep -Eiq 'unsigned entr(y|ies)|not (signed|verified)' "$work/verify.txt"; then
  echo 'Bundle contains unsigned entries.' >&2; exit 1
fi
actual="$(LC_ALL=C keytool -printcert -jarfile "$work/signed.aab" | sed -n 's/^[[:space:]]*SHA256: //p' | tr -d ':[:space:]' | tr '[:upper:]' '[:lower:]')"
[[ "$actual" == "$expected" ]] || { echo 'Upload certificate fingerprint mismatch.' >&2; exit 1; }
mv -- "$work/signed.aab" "$2"
printf 'Verified Play upload certificate: %s\n' "$expected"
