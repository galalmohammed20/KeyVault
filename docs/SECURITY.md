# Threat model and security design

This is an educational local-password-vault prototype, not a verified secure product. Test with fictional inputs only.

## Goals and boundaries
- Protect data at rest if the encrypted vault file is copied while the app is locked.
- Require a master passphrase or an explicitly enrolled, strong biometric to unlock.
- Prevent silent acceptance of modified ciphertext or a substituted vault ID.
- Do not transmit account data or provide AI access to it. Release manifest has no INTERNET permission; Flutter debug/profile tool manifests may have it for development. File picker destinations are user-selected and may be cloud providers.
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

## Limitations requiring review
- Rooted/compromised device, malicious accessibility/keyboard services, malware, unlocked app, OS capture or physical coercion are outside the guarantees of this prototype.
- FLAG_SECURE and clipboard sensitive flags are OS-dependent. Clearing the clipboard after 30 seconds is best effort; Android may block reads or kill the process. Other apps, clipboard history and keyboard may still retain copied text.
- Memory zeroization is best effort for mutable byte buffers; Dart strings, VM copies, rendering buffers and platform channels cannot be guaranteed wiped. Use of a password manager centralizes risk.
- GCM protects integrity, not rollback: replacing the entire vault with an older authentic copy is not detected. Atomic rename is not full filesystem durability assurance.
- No online brute-force throttling is claimed (an attacker with the file can attempt guesses offline). Choose a strong unique master passphrase and keep it and encrypted backups safe. No reset or recovery service.
- App backup disabled in the manifest and data-extraction rules; OEM/OS behavior needs device testing. No cloud sync or real account access.
- No production signing, dependency security audit, penetration test, performance benchmark on GALAL's phone or production security assurance.
