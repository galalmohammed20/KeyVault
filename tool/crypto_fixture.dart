// Generates synthetic data only for independent crypto-format validation.
import 'dart:io';
import 'package:keyvault/vault.dart';

Future<void> main() async {
  final session = await VaultCrypto.create('synthetic integration passphrase');
  final envelope = await session.encryptEntries([
    VaultEntry(
      id: newId(),
      title: 'Fixture site',
      url: 'https://example.invalid',
      username: 'fixture@example.invalid',
      password: 'fictional password only',
      category: 'Test',
      notes: 'synthetic',
      favorite: false,
    ),
  ]);
  stdout.write(envelope.encode());
  session.lock();
}
