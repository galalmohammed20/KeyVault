# Firestore rules and conditional commit tests
These are local-only development tests (synthetic accounts and ciphertext, project `demo-sitrkey`, Firestore host 127.0.0.1:8087). They do not need Firebase project access or any personal credentials. Do not use mock tokens on a real service.

Use Node.js 22+ and Java 21.
```sh
cd tool/firestore-tests
npm ci --ignore-scripts
npx --no-install firebase emulators:exec --project demo-sitrkey --only firestore "node rules_test.mjs"
```
This covers anonymous and cross-account denials, unverified email denial, allowlisted document fields, bounds, revision rules, and conditional REST commit create/update/stale-write behavior. Expected: `Firestore rule and REST checks: 28 passed`.

If the CLI reports a cleanup error after its test script succeeds, start the downloaded local Firestore emulator JAR directly:
```sh
java -jar <cloud-firestore-emulator-v1.19.8.jar> --host 127.0.0.1 --port 8087 --project_id demo-sitrkey --single_project_mode true --rules ../../firestore.rules
```
In another terminal in this directory:
```sh
FIRESTORE_EMULATOR_HOST=127.0.0.1:8087 node rules_test.mjs
```
Stop the local emulator afterward. No test packages are shipped in the Android app or exposed to the signing workflow.
