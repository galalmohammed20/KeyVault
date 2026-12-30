#!/usr/bin/env bash
# Do not run with shell tracing. Signing key and password are supplied only to
# this final step, never to Flutter, Gradle or the upload action.
set -euo pipefail
umask 077
: "${RUNNER_TEMP:?Missing runner temp directory}"
: "${ANDROID_HOME:?Missing Android SDK}"
: "${KEYVAULT_SIGNING_P12_BASE64:?Missing signing key secret}"
: "${KEYVAULT_SIGNING_PASSWORD:?Missing signing password secret}"
: "${KEYVAULT_SIGNING_SHA256:?Missing expected public fingerprint}"
if [[ $# != 2 || -e "$2" ]]; then
  echo 'Provide an input APK and a new output APK path.' >&2
  exit 1
fi
expected="$(printf '%s' "$KEYVAULT_SIGNING_SHA256" | tr -d ':[:space:]' | tr '[:upper:]' '[:lower:]')"
if [[ ! "$expected" =~ ^[0-9a-f]{64}$ ]]; then
  echo 'Expected SHA-256 signing fingerprint is malformed.' >&2
  exit 1
fi
work="$(mktemp -d "$RUNNER_TEMP/keyvault-signing.XXXXXXXX")"
trap 'rm -rf -- "$work"' EXIT
printf '%s' "$KEYVAULT_SIGNING_P12_BASE64" | base64 --decode > "$work/keyvault.p12"
unset KEYVAULT_SIGNING_P12_BASE64
signer="$ANDROID_HOME/build-tools/35.0.0/apksigner"
# Re-sign the already built test APK with the student's stable test key. This
# keeps the key out of the Gradle build and validates the resulting certificate.
"$signer" sign --ks "$work/keyvault.p12" --ks-type PKCS12 \
  --ks-key-alias keyvault --ks-pass env:KEYVAULT_SIGNING_PASSWORD \
  --key-pass env:KEYVAULT_SIGNING_PASSWORD --out "$work/signed.apk" "$1"
unset KEYVAULT_SIGNING_PASSWORD
report="$("$signer" verify --verbose --print-certs "$work/signed.apk")"
actual="$(printf '%s\n' "$report" | sed -n 's/^Signer #1 certificate SHA-256 digest: //p' | tr -d ':[:space:]' | tr '[:upper:]' '[:lower:]')"
if [[ "$actual" != "$expected" ]] || printf '%s\n' "$report" | grep -q '^Signer #2 '; then
  echo 'Signed APK fingerprint or signer count does not match the registered certificate.' >&2
  exit 1
fi
mv -- "$work/signed.apk" "$2"
printf 'APK verified against expected SHA-256 certificate: %s\n' "$expected"
