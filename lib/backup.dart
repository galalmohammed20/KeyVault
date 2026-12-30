import 'dart:convert';
import 'dart:typed_data';

import 'vault.dart';

/// The backup always contains the existing authenticated ciphertext envelope.
/// It does not include plaintext entries, the master password or Keystore data.
class EncryptedBackup {
  static String filename(DateTime now) {
    final t = now.toUtc();
    String two(int n) => n.toString().padLeft(2, '0');
    final date =
        '${t.year.toString().padLeft(4, '0')}${two(t.month)}${two(t.day)}';
    final time = '${two(t.hour)}${two(t.minute)}${two(t.second)}';
    return 'keyvault-backup-$date-${time}Z.kv';
  }

  static Uint8List encode(VaultEnvelope envelope) {
    final bytes = Uint8List.fromList(utf8.encode(envelope.encode()));
    if (bytes.isEmpty || bytes.length > maxVaultBytes) {
      throw const VaultFailure('Invalid backup size');
    }
    return bytes;
  }

  static VaultEnvelope decode(Uint8List bytes) {
    if (bytes.isEmpty || bytes.length > maxVaultBytes) {
      throw const FormatException('Invalid backup size');
    }
    return VaultEnvelope.decode(utf8.decode(bytes));
  }

  /// Authenticate and validate all records without writing or retaining them.
  static Future<int> verify(VaultEnvelope envelope, String password) async {
    final checked = await VaultCrypto.unlock(envelope, password);
    try {
      return checked.entries.length;
    } finally {
      checked.lock();
    }
  }

  /// Never replaces an existing vault, even if the backup password is correct.
  static Future<VaultEnvelope> restore(
    VaultStore store,
    VaultEnvelope envelope,
    String password,
  ) async {
    if (await store.exists()) {
      throw const VaultFailure('Vault already exists');
    }
    await verify(envelope, password);
    await store.persist(envelope, createOnly: true);
    return envelope;
  }
}
