# KeyVault v0.4.0 — test report

Date: 2026-12-30. Educational test preview, not an independent security audit.

## Executed on Linux
- Flutter 3.35.7 (revision adc901062556672b4138e18a4dc62a4be8f4b3c2), Dart 3.9.2. Dependency resolution and `flutter pub get --enforce-lockfile` succeeded.
- `flutter analyze --no-pub`: no issues found.
- `flutter test --no-pub --reporter expanded`: **36/36 passed**. All 30 v0.3 regression tests plus six account/config/widget checks. New checks cover unconfigured no-SDK account UI, returning offline during a pending connection, registration validation, fake account verification/refresh/logout, sanitized errors and password clearing, recovery/Google UI dispatch, and returning to the locked vault without retaining master input. Account flows use an injected fake gateway rather than live Firebase accounts. The v0.1 synthetic vault fixture is still decryptable.
- Android package ID and v1 vault format unchanged; `lib/vault.dart`, `lib/backup.dart`, and native `MainActivity.kt` unchanged from v0.3.0. Android manifest declares INTERNET for optional authentication; cleartext traffic and app backups remain disabled in source. Google sign-in Android dependency pinned for the existing Gradle 8.12 toolchain; root Kotlin version aligned to 2.1.10. Native build not verified.

## Not verified
- No actual Firebase project, OAuth token, network login, email delivery, Firebase emulator/native session persistence, or Google sign-in on Android was tested. The default GitHub CI build is unconfigured. No automatic sync or cloud vault data transfer is implemented.
- No Android APK compilation, merged manifest check, signature verification, on-device biometric, real Android document picker, or actual cloud upload was performed in this environment. CI must pass and phone tests must be completed with synthetic data before treating it as a working Android integration.
- No audit, penetration testing, production signing or real credential use. Do not use this preview to store real account passwords.

See [account setup](AUTH_SETUP_AR.md), [security design](SECURITY.md), and previous test reports for limitations and verification history.
