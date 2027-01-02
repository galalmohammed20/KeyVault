# SitrKey | Android password vault

<img src="assets/brand/sitrkey_mark.png" alt="SitrKey mark" width="90">

**Your keys. Your privacy.**

Formerly KeyVault.

**Educational security engineering prototype · v0.6.1**
A bilingual Flutter application for generating unique passwords and keeping account details in an encrypted local vault. No account or remote server is required.

> **Not production-ready or independently audited. Use synthetic credentials only.** Use a reputable reviewed password manager for real accounts until this project has been independently reviewed and tested on physical devices.

## What's new in 0.6.1 (account usability)

- Explicit sign-in and registration modes; registration confirms the new password.
- Separate recovery mode, clearer email verification instructions, and localized, sanitized account errors.
- No change to the vault format, encryption, storage, biometric key, sync protocol, Firebase rules, dependencies or signing identities. Sign-in does not unlock or upload a vault.
- Email/Password must be enabled in Firebase Authentication. Test real service behavior and restore with synthetic data before wider testing.

## What's new in 0.6.0 (Play internal testing preparation)
- Android API 36 target, manually dispatched AAB build, separate upload key and bundle/ELF checks in CI. No automatic Play publication.
- Bilingual privacy and account-deletion request page linked from account settings, with manual developer support; no Cloud Functions or paid backend. The public page and support channel must be live before submission.
- Admin-only temporary deletion block prevents still-valid client tokens from accessing or recreating a deleted cloud snapshot during verified manual deletion. Local data, app ID and existing format stay unchanged.
- See [Google Play preparation (Arabic)](docs/PLAY_AR.md) before setting up Play signing keys. Independent security review and device testing remain necessary; test data only.

## What's new in 0.5.0
- New **SitrKey** name, original brand mark, launcher icon and midnight/teal visual identity.
- Optional, on-demand encrypted snapshot synchronization with Cloud Firestore and verified Firebase identity. No cloud upload from sign-in alone; explicit preview, account confirmation and vault password required.
- Version-conditional cloud writes, per-account local binding and shared ciphertext baseline to stop conflicting changes rather than silently overwrite; restore to a device with no local vault. The app does not merge divergent snapshots, delete cloud copies or perform background sync.
- App ID `dev.galal.keyvault`, the established stable signing configuration, local vault format and Android Keystore binding remain unchanged. No new Flutter runtime dependencies.
- Read [sync and Firebase rules setup (Arabic)](docs/SYNC_AR.md) before trying cloud sync. Test data only.

## What's new in 0.4.1
- CI offers an opt-in, main-branch manual dispatch to build an Android APK using your Firebase client configuration and re-sign it with a stable **test** certificate from GitHub Secrets. Default push builds remain unconfigured and debug-signed.
- Signing secrets are injected only into the signing step after the build; the resulting APK is verified against the expected public SHA-256 certificate. No key or password is committed. [Arabic setup instructions](docs/GITHUB_AUTH_AR.md).
- Account and vault source code unchanged from v0.4.0. No automatic sync. More device/CI tests are required.

## What's new in 0.4.0
- Optional account screen: email registration/sign-in, account password reset, email verification status, Google sign-in, and sign-out through Firebase Authentication. Local vault use never requires an account.
- Entering the account screen first locks and unmounts the vault. Cloud identity does not decrypt the vault or authorize any vault operation. No vault content, master password or DEK is submitted to Firebase. No automatic synchronization, shared vault, or cloud recovery of the master password.
- Firebase and Google SDKs require INTERNET permission; cloud features are explicitly configured at build time and initialized only when opening the account screen. Default CI preview is unconfigured and works locally. Live auth requires your own Firebase project and stable Android signing. See [setup in Arabic](docs/AUTH_SETUP_AR.md).
- Android package ID, local encryption format, local backup behavior and data are preserved.

## What's new in 0.3.0
- **Backup Center (stage 1 of cloud support):** export a timestamped encrypted vault to a provider you select in Android's document picker, including Google Drive if offered, or to local storage.
- Verify a selected encrypted backup using its own master password, without modifying the current vault. Restore only before creating a new vault.
- Document reads/writes run on a native worker rather than the Android UI thread; file sizes remain bounded. A successful file write is not proof of a completed cloud upload.
- At v0.3.0 no direct Google account connection, OAuth, automatic sync, INTERNET permission, runtime dependency or cryptographic format change. See [cloud backup and future sync](docs/CLOUD_BACKUP.md).

## What's new in 0.2.0
- Refreshed bilingual Material 3 interface, clearer dashboard and weak/reused filters with per-entry indicators.
- Change the master password after verifying the current one, without rewriting account plaintext or changing the vault format.
- Short UI retry delay after repeated failed password unlocks; this does not prevent offline guessing.
- Exclude visually ambiguous characters; create accounts directly from a generated password; copy usernames via the sensitive clipboard.
- No schema migration, no new runtime dependencies, and the same Android package ID.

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
Requirements: Flutter 3.35.7 / Dart 3.9.2 or compatible Flutter; working Android SDK, JDK and Gradle toolchain. The first dependency/build step needs internet. Vault runtime is local; optional account authentication and encrypted sync require supported network, configured Firebase and the latter requires restrictive Firestore rules.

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
This sample Gradle project uses debug signing for test builds. Do not publish it as a production release. Do not uninstall an existing vault to fix a signing mismatch. Export an encrypted test backup first. A v0.4.0 CI build may use a different key from v0.1.0; there is no guaranteed in-place APK upgrade.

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
No automatic background sync, conflict merging, in-app cloud deletion, account-based vault recovery, autofill service, password history, recovery service, breach APIs, AI access, or shared vaults. Language setting is session-only. Biometric unlock is device-bound and not part of a portable backup. Losing the master password and all usable recovery routes can make the encrypted data unrecoverable.

## References
- [OWASP Cryptographic Storage Cheat Sheet](https://cheatsheetseries.owasp.org/cheatsheets/Cryptographic_Storage_Cheat_Sheet.html)
- [NIST SP 800-63B-4](https://pages.nist.gov/800-63-4/sp800-63b.html)
- [Android biometric authentication and CryptoObject](https://developer.android.com/identity/sign-in/biometric-auth)
- [Dart cryptography](https://pub.dev/packages/cryptography)

## GitHub Actions: test APK
The workflow **Android APK (test only)** builds for Android ARM64 on pushes to main or manual dispatch. It runs static analysis and tests first, verifies the package signature and checks that the APK has the expected INTERNET permission for optional auth. Only a successful run provides an artifact named `SitrKey-v0.6.1-OFFLINE-TEST-arm64` (default) or `SitrKey-v0.6.1-AUTH-TEST-arm64` (configured manual build); open the run's Artifacts section, download the ZIP while signed in, extract the APK and compare SHA-256 with SHA256SUMS.txt. Retention is 14 days. The runner may produce a new debug signing key on each run. Do not use these builds with real data or uninstall a data-bearing app to resolve a signature mismatch. v0.4.1 was built and released; its APK installed and Google sign-in, offline vault, biometric unlock and backup verification were reported successful on the owner’s phone. v0.5.0 was published after signed CI and owner-reported device installation and successful cloud sync. v0.6.0 was installed from Google Play internal testing; Google Sign-In was reported successful. v0.6.1 requires new CI and on-device email registration and sign-in verification. Default CI builds have no live Firebase configuration; a configured manual build requires the secrets and expected certificate in the setup guide. See the test report for exact verification status.
