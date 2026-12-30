# Verification report — KeyVault 0.3.0 (2026-12-29)

## Executed on Linux
- Flutter 3.35.7 / Dart 3.9.2 (pinned Flutter revision adc901062556672b4138e18a4dc62a4be8f4b3c2).
- `flutter pub get --enforce-lockfile`: PASS; no new runtime dependency.
- `flutter analyze --no-pub`: **No issues found**.
- `flutter test --no-pub --reporter expanded`: **30/30 passed** (24 core and 6 widget tests, final run 21 seconds).
- All prior 23 tests passed, including compatibility with authentic synthetic v0.1.0 data, master-password change, retry delay and generator.
- Seven added tests: timestamped filename, exact encrypted-only export, rejecting empty/oversized/malformed documents, authentication of v0.1.0 backup and rejection of wrong password/tamper, create-only authenticated restore with no overwrite, BackupCenter controls, and obscured password-dialog cancellation.
- GitHub Actions workflow YAML and source main manifest checked (no INTERNET permission). Existing SDK manager fix preserved, APK artifact version updated. Native document-picker code changed; full Kotlin/Gradle build and device behavior must still be confirmed on CI/device.

## Still required
- v0.3.0 APK build on GitHub Actions, merged manifest and signature verification, on-device app install, biometric, storage/file picker, cloud provider cancellation and interrupted upload, verify and restore.
- No Google Drive account access or actual cloud transfer was performed in this verification. Android provider availability and upload completion require user-side testing. This is manually selected encrypted backup, not Google OAuth or automatic synchronization.
- No independent security audit. Test with fictional credentials only. APK debug signing can differ between runs; do not uninstall an existing vault to fix a signature conflict.
- Previous test reports retained for historical context.
