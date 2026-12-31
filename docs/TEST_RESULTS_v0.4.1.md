# KeyVault v0.4.1 — CI signing preview

Date: 2026-12-30. Educational preview. No production assurance.

## Executed
- Python CI-helper tests: **9/9 passed**. They cover extraction of the exact Android package and web OAuth client ID, cross-project and ambiguous/missing config rejection, sanitization/private temp output, and simulated signing with missing/wrong/multiple signer guards and cleanup.
- GitHub workflow YAML parsed, and all embedded Bash steps and signing helper passed Bash syntax checks.
- Real Android Build Tools 35.0.0 were obtained from the official SDK archive and checked against its repository checksum. A synthetic minimal APK (not the KeyVault app) was signed with a disposable initial key and then re-signed via the new helper with a separate synthetic 3072-bit PKCS12 key. Real apksigner verified one signer and the expected SHA-256 certificate (v1/v2/v3 signatures). A second run with a deliberately wrong expected SHA-256 was rejected without producing an output. Temporary decoded test key directories were removed in both cases. No real signing key or Firebase project config was accessed.
- Application Dart files, Flutter test files, Gradle app configuration, Android manifest, dependency lock and local vault format are byte-identical to v0.4.0, where 36/36 Flutter tests passed and analysis was clean. The Flutter version number alone was changed to 0.4.1+5 for this CI update. CI re-runs the Flutter checks before building; they have not been re-executed for this exact version here.

## Not verified
- Not yet pushed to GitHub, no real GitHub Secrets are configured/inspected from here, actual KeyVault APK build and its re-signing on Actions have not run, and live Firebase login/email/Google native behavior are untested. No synchronization is implemented. Do not use real vault credentials.
- The actual signer certificate must match the test certificate registered with Firebase. Keep the key privately backed up, use a separate test installation if the earlier temporary debug APK signature is incompatible, and never uninstall a data-bearing app just to bypass signing mismatch.

See [GitHub auth setup](GITHUB_AUTH_AR.md), [v0.4.0 report](TEST_RESULTS_v0.4.0.md), and [security design](SECURITY.md).
