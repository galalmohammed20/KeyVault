import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:keyvault/backup.dart';
import 'package:keyvault/vault.dart';

void main() {
  const password = 'synthetic integration passphrase';
  final original = File('test/fixtures/v010.json').readAsStringSync();
  final originalBytes = Uint8List.fromList(utf8.encode(original));
  final originalEnvelope = VaultEnvelope.decode(original);

  test('backup filename is portable UTC timestamp with no sensitive ID', () {
    expect(
      EncryptedBackup.filename(DateTime.parse('2026-12-29T20:41:09+03:00')),
      'keyvault-backup-20261229-174109Z.kv',
    );
  });

  test(
    'export contains exact authenticated encrypted envelope, no plaintext',
    () {
      final bytes = EncryptedBackup.encode(originalEnvelope);
      expect(utf8.decode(bytes), original);
      expect(utf8.decode(bytes), isNot(contains(password)));
      expect(utf8.decode(bytes), isNot(contains('fictional password only')));
      expect(EncryptedBackup.decode(bytes).encode(), original);
    },
  );

  test(
    'malformed, empty and oversized documents rejected before decryption',
    () {
      expect(() => EncryptedBackup.decode(Uint8List(0)), throwsFormatException);
      expect(
        () => EncryptedBackup.decode(Uint8List(maxVaultBytes + 1)),
        throwsFormatException,
      );
      expect(
        () => EncryptedBackup.decode(Uint8List.fromList([255, 254])),
        throwsFormatException,
      );
      expect(
        () => EncryptedBackup.decode(Uint8List.fromList(utf8.encode('{}'))),
        throwsFormatException,
      );
    },
  );

  test(
    'verification authenticates old backup, wrong password and tampering reject',
    () async {
      final bytesBefore = originalBytes.toList();
      expect(
        await EncryptedBackup.verify(
          EncryptedBackup.decode(originalBytes),
          password,
        ),
        1,
      );
      await expectLater(
        EncryptedBackup.verify(originalEnvelope, 'wrong password'),
        throwsA(isA<VaultFailure>()),
      );
      final obj = jsonDecode(original) as Map<String, dynamic>;
      final data = obj['data'] as Map<String, dynamic>;
      final ciphertext = base64Decode(data['c'] as String);
      ciphertext[0] ^= 1;
      data['c'] = base64Encode(ciphertext);
      await expectLater(
        EncryptedBackup.verify(VaultEnvelope.decode(jsonEncode(obj)), password),
        throwsA(isA<VaultFailure>()),
      );
      expect(originalBytes, bytesBefore);
    },
  );

  test(
    'restore only into empty storage; wrong password leaves no file',
    () async {
      final dir = await Directory.systemTemp.createTemp(
        'keyvault-backup-test-',
      );
      final store = VaultStore(File('${dir.path}/vault.kv'));
      try {
        await expectLater(
          EncryptedBackup.restore(store, originalEnvelope, 'wrong password'),
          throwsA(isA<VaultFailure>()),
        );
        expect(await store.exists(), false);
        await EncryptedBackup.restore(store, originalEnvelope, password);
        expect((await store.load()).encode(), original);
        final verified = await VaultCrypto.unlock(await store.load(), password);
        expect(verified.entries.single.title, 'Fixture site');
        verified.lock();
        await expectLater(
          EncryptedBackup.restore(store, originalEnvelope, password),
          throwsA(isA<VaultFailure>()),
        );
        expect((await store.load()).encode(), original);
      } finally {
        await dir.delete(recursive: true);
      }
    },
  );
}
