# Encrypted Google Drive support (staged plan)

## Stage 1 — implemented in 0.3.0
KeyVault remains offline-first. Its Android Storage Access Framework picker lets the user explicitly choose an available document provider. Google Drive is an option only if installed, signed in and exposed by that provider configuration. A user can also save a .kv file locally and upload it using the Google Drive app.

    Unlocked vault -> existing authenticated encrypted envelope -> user-selected Android document -> provider
    Provider document -> bounded bytes -> format validation -> master password + AES-GCM authentication
                                                           -> verify only OR create-only local restore

The manual backup subsystem does not hold OAuth tokens, account credentials, persistent URI or plaintext backup. v0.4 adds optional Firebase identity separately; manual backup still needs no in-app sign-in. The provider sees encrypted contents, size and timestamp. File-write success means the provider accepted the write; check actual upload completion in Drive, then use **Verify encrypted backup**. An older backup is not proof of freshness. Lost master passwords cannot be recovered by Google.

## Stage 2 — identity integration begun in v0.4; automatic sync NOT implemented
The optional account screen and Firebase integration are implemented in source, but real project configuration and native tests are outstanding. See [account setup](AUTH_SETUP_AR.md). Identity alone does not request Drive authorization.
Only after phone testing and a stable signing identity:
- Register a dedicated Google Cloud project and Android OAuth client matching the package and signing fingerprint. No client secret or credential in GitHub source, APK, logs or screenshots.
- Use least-scope Google Drive API authorization for app-specific storage, or user-selected files if that is more suitable. Make it opt-in, allow disconnect, and handle expired/revoked tokens. OAuth identity authorizes Drive access but cannot decrypt the vault.
- Keep local vault authoritative, offline usability unchanged, and upload ciphertext only. Test with a dedicated account and fictional records.
- Design encrypted authenticated revision metadata and immutable backup generations; detect concurrent branches and rollback risk. Never silently overwrite conflicting changes or merge credentials based solely on timestamps. Show a clear conflict-resolution UI, protect deletions and retain backups.
- Handle interrupted transfers, retry idempotently, cap size, authenticate downloads before any state change, and test wrong keys, corruption, duplicate uploads, revocation, two-device conflicts and airplane mode. Revisit threat model and independently review before real credentials.
- Existing user-visible manual exports remain available. An app-specific Drive folder is not a substitute for portable recovery backups.

## Official references
- Android Storage Access Framework: https://developer.android.com/training/data-storage/shared/documents-files
- Google Drive application-specific data: https://developers.google.com/workspace/drive/api/guides/appdata
- Google Drive API scopes: https://developers.google.com/workspace/drive/api/guides/api-specific-auth

## v0.5.0
On-demand encrypted Firestore snapshot sync is a separate optional experimental feature, not Google Drive API or background synchronization. See [SYNC_AR.md](SYNC_AR.md). The Android document picker backup has not changed.
