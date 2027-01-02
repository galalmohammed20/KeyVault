# SitrKey v0.6.1 — account usability and validation (2 January 2027)

## Verified locally
- Source compared against the exact GitHub main commit `384bd4ae14ed11de5f3e9d06f1a56fdc62525731`; update preserves Android package ID, SDK, signing setup, all vault/crypto/sync code, Firestore rules and dependency lockfile.
- Flutter 3.35.7 (framework revision adc901062556672b4138e18a4dc62a4be8f4b3c2), Dart 3.9.2. Locked dependency restore succeeded. Analyzer: no issues. **53/53 Flutter tests passed** using synthetic data and fake account gateway.
- New checks: compact 360×640 RTL registration choice visible and tappable; registration has distinct mode and password confirmation; invalid/mismatched passwords never call registration; switching mode clears secrets without discarding the email; recovery requires only email; safe localized Firebase error messages never show raw SDK details. Existing vault, backup, sync, widget, account privacy and offline tests reran successfully.
- **9/9** CI-helper unit tests passed. Play helper suite: 5 passed, 1 synthetic Java signing check skipped because the JDK is absent in this environment. Previously verified in v0.6.0; no signing implementation changed. Workflow/pubspec YAML parsed, version metadata guards updated to 0.6.1+8.
- Firestore rules and protocol are unchanged from v0.6.0 (35 emulator tests passed in the earlier version; not rerun in this update).

## Pending
- The account interface is now clearer, but the reported live email registration failure is not yet reproduced or diagnosed against the live Firebase project. Verify Email/Password provider is enabled. Test new synthetic account creation and password sign-in; verify email and reset delivery, Google sign-in, offline vault and synthetic sync, backup/restore on Play-installed Android build.
- No actual Android APK/AAB generated here; no Android SDK/JDK or account secrets available locally. GitHub main currently remains at v0.6.0; upload and run existing Play bundle workflow in authorized session. Review SHA-256. Then submit internal release only. Do not share real secrets or production data; no independent security review.
