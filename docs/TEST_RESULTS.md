# Verification report — 2026-12-28

## Executed on Linux
Environment: Flutter 3.35.7, Dart 3.9.2, cryptography 2.9.0.
- `flutter analyze`: **No issues found** (after lint fixes).
- `flutter test --reporter expanded`: **15/15 passed** after fixes (7 seconds reported by runner).
  - 13 core tests: generator length/sets, digits-only option, invalid generation options, encrypted bytes exclude plaintext fields, correct/wrong master password, modified ciphertext and ID rejection, invalid format/KDF rejection, data-key unlock path, fresh nonces and duplicate ID rejection, persistence/create-only/roundtrip, weak/reuse heuristic, minimum master password.
  - 2 Flutter widget tests: generator interaction and bilingual creation screen (mocked Android storage bridge).
- Independent interoperability: Dart-generated synthetic envelope was decrypted and checked by Python argon2-cffi 25.1.0 and cryptography 51.0.1. **PASS** (verifies the chosen format against a separate implementation, not an audit).
- Android bridge syntax/type compilation: Kotlin 2.1.0 compiler, Android 36 stub jar, Flutter engine jar and AndroidX dependencies including biometric 1.1.0; native check compiled MainActivity.kt into a JAR. **PASS**. This is not an Android APK or runtime test.

## Blocked / not executed
- Full Android Gradle APK build attempted twice with the cloud environment's network configuration. Failed during Gradle distribution download with connection refused / network unreachable. No APK emitted; no successful Gradle, resource merge, installation or device test claimed.
- Actual fingerprint/Keystore operations, app lifecycle, clipboard, file picker, backup restore on physical Android phone, and release manifest merger: **not verified**.
- No independent security audit or real account data. Do not store real credentials or deploy to production.
