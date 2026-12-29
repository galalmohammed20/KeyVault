# KeyVault | Android password vault

**Educational security engineering prototype · v0.1.0**
A bilingual Flutter application for generating unique passwords and keeping account details in an encrypted local vault. No account or remote server is required.

> **Not production-ready or independently audited. Use synthetic credentials only.** Use a reputable reviewed password manager for real accounts until this project has been independently reviewed and tested on physical devices.

## Features
- Arabic (RTL) and English interface.
- CSPRNG password generator, length 12–128, selectable lowercase/uppercase/digits/symbols.
- Create, edit, delete, search, categorize and favorite accounts.
- Local weak/reused-password review (simple heuristic, not breach checking or a comprehensive estimator).
- AES-256-GCM encrypted vault; Argon2id master-key derivation; fresh nonces.
- Optional strong Android biometric unlock backed by a separate Android Keystore key; master password required to enable it.
- Lock on background and after approximately 90 seconds without touch.
- Android secure-window flag; sensitive clipboard flag and best-effort delayed clearing.
- Export encrypted backup with Android's file picker; restore only into an empty vault after authenticating the backup with its master password.

## Run locally
Requirements: Flutter 3.35.7 / Dart 3.9.2 or compatible Flutter; working Android SDK, JDK and Gradle toolchain. The first dependency/build step needs internet. Application runtime is local.

From this folder in a terminal:
```powershell
flutter --version
flutter doctor -v
flutter pub get
flutter analyze
flutter test
```

To build a **test-only** ARM64 APK for a compatible Android phone:
```powershell
flutter build apk --release --target-platform android-arm64
```
Output: `build/app/outputs/flutter-apk/app-release.apk`.
This sample Gradle project uses debug signing for test builds. Do not publish it as a production release. Do not uninstall a future existing vault to fix an incompatible signing key.

## Architecture
```text
Flutter UI (AR/EN) -> VaultSession -> VaultCrypto -> VaultStore
                                    |              |
                   Argon2id + AES-GCM (cryptography) -> encrypted vault.kv
                                    |
            platform channel -> Android Keystore + BiometricPrompt
                                    -> system file picker / clipboard
```

Read [Threat model and crypto design](docs/SECURITY.md), [Test results](docs/TEST_RESULTS.md), and [Arabic setup / phone checklist](docs/START_AR.md).

## Scope
No sync, autofill service, password history, recovery service, breach APIs, AI access, or shared vaults. Language setting is session-only. Biometric unlock is device-bound and not part of a portable backup. Losing the master password and all usable recovery routes can make the encrypted data unrecoverable.

## References
- [OWASP Cryptographic Storage Cheat Sheet](https://cheatsheetseries.owasp.org/cheatsheets/Cryptographic_Storage_Cheat_Sheet.html)
- [NIST SP 800-63B-4](https://pages.nist.gov/800-63-4/sp800-63b.html)
- [Android biometric authentication and CryptoObject](https://developer.android.com/identity/sign-in/biometric-auth)
- [Dart cryptography](https://pub.dev/packages/cryptography)

## GitHub Actions: test APK
The workflow **Android APK (test only)** builds for Android ARM64 on pushes to main or manual dispatch. It runs static analysis and tests first, verifies the package signature and checks the APK's manifest permissions for unexpected INTERNET permission. Only a successful run provides an artifact named `KeyVault-v0.1.0-TEST-arm64`; open the run's Artifacts section, download the ZIP while signed in, extract the APK and compare SHA-256 with SHA256SUMS.txt. Retention is 14 days. The runner may produce a new debug signing key on each run. Do not use these builds with real data or uninstall a data-bearing app to resolve a signature mismatch. No production release or CI success is claimed until the workflow actually passes.
