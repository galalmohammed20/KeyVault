# Verification report — KeyVault 0.2.0 (2026-12-29)

## Executed on Linux
- Flutter 3.35.7 / Dart 3.9.2 (exact revision adc901062556672b4138e18a4dc62a4be8f4b3c2).
- Locked dependency resolution: PASS (`flutter pub get --enforce-lockfile`); no new runtime dependency or lockfile change.
- `flutter analyze --no-pub`: **No issues found**.
- `flutter test --no-pub --reporter expanded`: **23/23 passed** (19 core and 4 widget tests, final run 11 seconds).
- New tests: ambiguous character generator, short retry-delay progression/reset, master password change with fresh key wrap and unchanged data/ID, wrong-current rejection, weak/reuse detail, actual v0.1.0 encrypted synthetic export reading, generated password prefill, confirmation mismatch rejection. Existing 15 tests still pass.
- The old source fixture was generated with the exact prior v0.1.0 vault.dart and original fixture program. It is synthetic, not a real credential.
- GitHub Actions workflow YAML parsed successfully; SDK manager path retains the fix used by the successful v0.1.0 CI run. APK version/asset name changed to 0.2.0.
- Android application ID, manifest, Keystore bridge, crypto format, dependency lockfile and Gradle wrapper unchanged.

## Still required
- v0.2.0 Android APK build, CI artifact, on-device biometric, storage, lock, clipboard and backup/restore checks have not run. The previous v0.1.0 APK was built by GitHub Actions and published as a pre-release.
- A device-bound biometric key is not a portable backup. Temporary debug signing can cause signature mismatch between CI builds. Do not uninstall any existing vault to fix signature conflicts.
- No independent security review or physical device test. Educational prototype; use fictional credentials only. See SECURITY.md.
