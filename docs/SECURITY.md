# Threat model and security design

This is an educational local-password-vault prototype, not a verified secure product. Test with fictional inputs only.

## Goals and boundaries
- Protect data at rest if the encrypted vault file is copied while the app is locked.
- Require a master passphrase or an explicitly enrolled, strong biometric to unlock.
- Prevent silent acceptance of modified ciphertext or a substituted vault ID.
- Do not transmit plaintext vault contents, unwrapped keys or master password to Firebase or provide AI access to them. v0.5 adds optional, explicitly confirmed ciphertext snapshot synchronization; no upload at login. The release manifest declares INTERNET for optional account auth and sync. The user’s cloud login details go to Firebase/Google when configured, not to the vault. File picker destinations remain user-selected and may be cloud providers.
- Do not store master password, unwrapped vault key, plaintext account fields or password history on disk.

## Format v1
1. Generate 32 random bytes for a DEK (data encryption key), 16 bytes for salt, and 18 bytes for a unique vault ID. Use Dart Random.secure().
2. Argon2id memory=32768 KiB, iterations=3, parallelism=1, hash length=32 derives a KEK from the UTF-8 master password and salt. Work is offloaded to an isolate. This version fixes the KDF profile rather than accepting attacker-controlled cost parameters. Benchmark on the target phone before any parameter change.
3. Wrap the DEK with AES-256-GCM using its own fresh 12-byte nonce and 16-byte tag. AAD binds format, vault ID and 'key'.
4. Encrypt the complete JSON account list with the DEK and a different fresh 12-byte nonce and 16-byte tag. AAD binds format, vault ID and 'payload'.
5. Store envelope with format, vault ID, KDF identifier, salt, wrapped key and payload. These public headers, size and file timestamps are visible. The account names, URLs, usernames, passwords, categories, notes and favorite flags are encrypted.
6. Validate sizes, format, salt, tag, nonce and ID before cryptography. 2 MiB encoded vault cap, 1000 account cap, per-field limits. Reject unknown KDF and invalid authenticated payloads. Write a same-directory flushed temporary ciphertext file and rename it into place; ordinary app writes are serialized. This is not a guarantee against all abrupt power failures, filesystem failures or concurrent malicious edits.
7. Backup is the current ciphertext envelope; restore requires successful authenticated password unlock and is create-only, not an overwrite.

## Biometric flow (Android)
- Enabling requires the current master password again and a successful crypto-bound AndroidX BiometricPrompt with BIOMETRIC_STRONG, not merely a success boolean from UI.
- A separate randomly generated, device-bound AndroidKeyStore AES key requires per-use authentication and invalidation on biometric enrollment changes where supported. It wraps the DEK using AES-GCM and binds the vault ID as AAD. The wrapped bytes (IV, ciphertext, tag) are stored in private preferences; the Keystore key is never exported.
- Unlock calls BiometricPrompt with the cipher for DEK decryption; the Flutter side still verifies the vault payload via AES-GCM. Cancellation/authentication failure does not unlock.
- Android supports different strong biometric mechanisms; if enrolled fingerprint is the strong method on the device it can be used. If unavailable or invalidated, use the master password and disable/re-enroll. No PIN or biometric template is stored by the application. Credential fallback is the vault passphrase, not a weaker Android PIN.
- Actual Android Keystore behavior, biometric enrollment invalidation and hardware-backed status have not been validated on a physical device.

## Version 0.2.0 changes
- Master password change verifies the current passphrase, derives a new KEK from a fresh salt, and authenticates a fresh DEK wrap. The AES-GCM payload, vault ID and DEK are unchanged, so format v1 and existing enrolled device biometrics remain compatible. The entire updated ciphertext envelope is atomically replaced only on success.
- This is a password **change**, not full DEK rotation or revocation of previously copied vaults. Existing backups keep their previous password and data. Create a new encrypted backup after a change; never assume old copies are invalidated.
- After three failed master-password unlocks a short exponential delay (2–30 seconds) applies within the running UI session. A successful unlock resets it. This is a usability guard only: restart or changes in wall clock can bypass it; attackers with the file can guess offline. Biometric prompts retain Android's own controls.
- Weak/reuse filters run locally on unlocked records; they are not breach lookups. All account fields suppress suggestions/autocorrect where supported, but malicious keyboards still remain outside the threat model.
- No change to native Keystore, clipboard, picker, FLAG_SECURE, Android application ID or underlying format. Device behavior must be tested.
 
## Version 0.3.0: user-selected encrypted backup
- Export sends only the authenticated encrypted v1 envelope to Android's system document picker. The selected provider may synchronize it to cloud storage; the app does not sign in, request a Google token, know which provider was selected, or transmit plaintext.
- Timestamped UTC filename contains no account names, vault ID or passwords. File size and timestamp are visible to the provider. A successful provider write does not prove the file reached cloud storage; check in the provider and verify the downloaded copy.
- Verification requires the backup's own master password and authenticates all records without saving them. Restore refuses existing local vaults, uses create-only persistence and never overwrites or merges them. The backup may be older than the current vault; no freshness guarantee.
- The document picker returns bounded bytes; file I/O is moved off the Android UI thread. The operation remains busy until completion, and cancellation writes no file through the app's restore path. Provider-side behavior, interruption, upload and restore are still device-test requirements.
- Password dialogs are dismissed and input cleared on background. Clipboard, Keystore and cipher format are unchanged.

## Version 0.4.0: optional account identity
- Firebase Auth/Google Sign-In are independent of VaultSession, VaultStore and VaultCrypto; no vault data is passed to that layer. The app begins on the existing local vault page. Opening the separate account screen locks/unmounts the vault; returning never unlocks it.
- FirebaseOptions come from build configuration, not user-entered endpoints. SDK initialization is deferred to account screen entry and does not occur with missing config. Default CI preview is unconfigured. No Analytics or database/storage service is explicitly configured. SDKs may persist login sessions and contact their services; review their data handling before release.
- Password fields obscure text, suppress suggestions and clear on background/operation completion. Recovery email responses do not intentionally disclose account existence. SDK exceptions are not displayed or logged by app code. A request started by the user may finish after returning to local mode; operations on the same gateway are serialized.
- Login, logout, account password reset, switching identities and verification do not create, decrypt, delete, link or modify a local vault. There is no remote vault or automatic sync; do not mistake email verification for vault authorization. No custom account merger is implemented.
- Real Firebase configuration, project restrictions, native provider sign-in, signing key management, session revocation, device behavior, dependency review and independent audit remain required.

## Version 0.4.1: stable test signing in CI
- Main-branch manual dispatch with opt-in `cloud_auth` uses Firebase client configuration (not admin credentials). Automatic push builds remain unconfigured. The signing key and password are scoped to the final signing step; the key file lives in a private temporary directory and is removed on exit. No secrets are logged intentionally or stored in Git/artifacts. Secrets are accessible to workflows with authorized access: review every change and restrict collaborators. Using hosted CI means trusting GitHub, the runner, workflow and build chain with test signing material.
- Verify the generated APK matches the expected public certificate SHA-256 and rejects multiple signers. This is not a security audit or a guarantee of production integrity. No real-key material is bundled. CI and real-device validation remain necessary.

## Version 0.5.0: optional encrypted snapshot sync
- On-demand foreground action only, with preview of verified account, direction and scope, and a local master password check. Account sign-in remains independent of vault unlock. HTTP(S) REST transport is restricted to the Firestore service; no redirect following, no raw provider errors, bounded response/time, no automatic retry of uncertain writes. ID tokens are obtained fresh; no administrative credentials.
- A local stamp binds UID, Firebase project, vault ID and the last shared ciphertext digest. Unknown baseline, differing account/vault ID, concurrent divergence or deletion of a previously synced remote snapshot stop rather than silently overwrite. Existing local downloads require the same authenticated DEK and unchanged local envelope; new device restore is create-only. A confirmed in-flight write can finish after app background; before protected local writes the UI checks active session, and after import the vault locks.
- Firestore rules are deny-by-default, owner and email-verified only, fixed field set and version increment. Cloud commit carries a server update-time/nonexistence precondition. A malicious tenant can write bad bytes in their own document; the app authenticates/validates its contents before local use. Rules cannot prove that data is encrypted. Deny list and client delete. No automatic background synchronization, merging, account rebind or in-app remote deletion.
- Snapshot cap 750,000 UTF-8 bytes; cloud sees time, size, UID, vault ID and revision. A copied ciphertext envelope enables offline guesses. Stale snapshots and rollback from a malicious service/admin are not reliably detectable. Master password change does not rotate the DEK or revoke old copies. No production availability, security, or zero-knowledge guarantees. See SYNC_AR.md.

## Version 0.6.0: Play testing preparation
- Account settings opens a fixed HTTPS privacy/deletion resource without passing user information, tokens or vault contents. Verified manual support requests are fulfilled by the developer using admin access. Firestore deny-by-default rules include an admin-only temporary UID deletion block; existing client access is otherwise unchanged. Local data is not deleted by cloud account deletion. See PLAY_AR.md for operator procedure, token expiry and temporary-block cleanup. The page and support must be operational before submission.
- The dedicated Play AAB workflow never automatically publishes. A separate upload key signs after build; CI verifies certificate, structure/API/16 KiB alignment. Play App Signing must preserve the original app-signing identity for existing-device upgrades; check Play certificate fingerprints in Firebase separately. APK test workflow remains separate.

## Limitations requiring review
- Rooted/compromised device, malicious accessibility/keyboard services, malware, unlocked app, OS capture or physical coercion are outside the guarantees of this prototype.
- FLAG_SECURE and clipboard sensitive flags are OS-dependent. Clearing the clipboard after 30 seconds is best effort; Android may block reads or kill the process. Other apps, clipboard history and keyboard may still retain copied text.
- Memory zeroization is best effort for mutable byte buffers; Dart strings, VM copies, rendering buffers and platform channels cannot be guaranteed wiped. Use of a password manager centralizes risk.
- GCM protects integrity, not rollback: replacing the entire vault with an older authentic copy is not detected. Atomic rename is not full filesystem durability assurance.
- No online brute-force throttling is claimed (an attacker with the file can attempt guesses offline). Choose a strong unique master passphrase and keep it and encrypted backups safe. No vault reset or recovery service; account-password recovery is separate.
- App backup disabled in the manifest and data-extraction rules; OEM/OS behavior needs device testing. v0.4.1 Google sign-in on the owner’s device was reported successful; real Firebase sync and two-device behavior still require testing.
- No production signing, dependency security audit, penetration test, performance benchmark on GALAL's phone or production security assurance.
