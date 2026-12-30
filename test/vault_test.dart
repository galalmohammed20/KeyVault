import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:keyvault/vault.dart';

void main() {
  const pass = 'example-only long master phrase';
  late VaultEnvelope original;
  late VaultEntry entry;
  setUpAll(() async {
    final s = await VaultCrypto.create(pass);
    entry = VaultEntry(
      id: newId(),
      title: 'Example Synthetic Site',
      url: 'https://example.invalid',
      username: 'demo@example.invalid',
      password: 'SYNTHETIC-ONLY: not credentials',
      category: 'Study',
      notes: 'fake note',
      favorite: true,
    );
    original = await s.encryptEntries([entry]);
    s.lock();
  });
  test('generator respects all selected sets and length', () {
    for (var i = 0; i < 50; i++) {
      final p = generatePassword(const PasswordOptions());
      expect(p.length, 24);
      expect(p, contains(RegExp('[a-z]')));
      expect(p, contains(RegExp('[A-Z]')));
      expect(p, contains(RegExp('[0-9]')));
      expect(p, contains(RegExp(r'[^a-zA-Z0-9]')));
    }
  });
  test('generator digits only', () {
    expect(
      generatePassword(
        const PasswordOptions(
          length: 32,
          lower: false,
          upper: false,
          digits: true,
          symbols: false,
        ),
      ),
      matches(RegExp(r'^\d{32}$')),
    );
  });
  test('invalid options rejected', () {
    expect(
      () => generatePassword(const PasswordOptions(length: 11)),
      throwsArgumentError,
    );
    expect(
      () => generatePassword(
        const PasswordOptions(
          lower: false,
          upper: false,
          digits: false,
          symbols: false,
        ),
      ),
      throwsArgumentError,
    );
  });
  test('vault has no plaintext site, user, password or note', () {
    final text = original.encode();
    for (final part in [
      pass,
      entry.title,
      entry.url,
      entry.username,
      entry.password,
      entry.notes,
    ]) {
      expect(text, isNot(contains(part)));
    }
  });
  test('correct master password opens authenticated data', () async {
    final open = await VaultCrypto.unlock(
      VaultEnvelope.decode(original.encode()),
      pass,
    );
    expect(open.entries.single.toJson(), entry.toJson());
    open.lock();
    expect(open.entries, isEmpty);
    expect(() => open.keyForBiometrics(), throwsA(isA<VaultFailure>()));
  });
  test('wrong master password rejects', () async {
    await expectLater(
      VaultCrypto.unlock(original, 'not the correct password'),
      throwsA(isA<VaultFailure>()),
    );
  });
  test('tampering payload or ID is rejected', () async {
    for (final field in ['data', 'key']) {
      final json = jsonDecode(original.encode()) as Map<String, dynamic>;
      final box = json[field] as Map<String, dynamic>;
      final ciphertext = base64Decode(box['c'] as String);
      ciphertext[0] ^= 1;
      box['c'] = base64Encode(ciphertext);
      await expectLater(
        VaultCrypto.unlock(VaultEnvelope.decode(jsonEncode(json)), pass),
        throwsA(isA<VaultFailure>()),
      );
    }
    final json = jsonDecode(original.encode()) as Map<String, dynamic>;
    json['id'] = newId();
    await expectLater(
      VaultCrypto.unlock(VaultEnvelope.decode(jsonEncode(json)), pass),
      throwsA(isA<VaultFailure>()),
    );
  });
  test('invalid format and unexpected KDF rejected before work', () {
    final json = jsonDecode(original.encode()) as Map<String, dynamic>;
    json['kdf'] = 'argon2id-huge';
    expect(() => VaultEnvelope.decode(jsonEncode(json)), throwsFormatException);
    expect(() => VaultEnvelope.decode('not a vault'), throwsFormatException);
  });
  test('missing biometric key cannot unlock, correct data key can', () async {
    final s = await VaultCrypto.unlock(original, pass);
    final key = s.keyForBiometrics();
    s.lock();
    final opened = await VaultCrypto.unlockWithKey(original, key);
    expect(opened.entries.single.id, entry.id);
    opened.lock();
    wipe(key);
    await expectLater(
      VaultCrypto.unlockWithKey(original, randomBytes(32)),
      throwsA(isA<VaultFailure>()),
    );
  });
  test('each update has fresh nonce and duplicate IDs rejected', () async {
    final s = await VaultCrypto.unlock(original, pass);
    final a = await s.encryptEntries([entry]),
        b = await s.encryptEntries([entry]);
    expect(a.payload.nonce, isNot(b.payload.nonce));
    await expectLater(
      s.encryptEntries([entry, entry]),
      throwsA(isA<VaultFailure>()),
    );
    s.lock();
  });
  test(
    'store round trip, create-only refuses overwrite, backup remains encrypted',
    () async {
      final dir = await Directory.systemTemp.createTemp('keyvault-test-');
      try {
        final store = VaultStore(File('${dir.path}/vault.kv'));
        await store.persist(original, createOnly: true);
        expect((await store.load()).encode(), original.encode());
        await expectLater(
          store.persist(original, createOnly: true),
          throwsA(isA<VaultFailure>()),
        );
        expect(
          await store.file.readAsString(),
          isNot(contains(entry.password)),
        );
        final open = await VaultCrypto.unlock(await store.load(), pass);
        final changed = await open.encryptEntries([]);
        await store.persist(changed);
        open.lock();
        final restored = await VaultCrypto.unlock(await store.load(), pass);
        expect(restored.entries, isEmpty);
        restored.lock();
      } finally {
        await dir.delete(recursive: true);
      }
    },
  );
  test('dashboard counts reuse and obvious weak strings', () {
    final list = [
      for (var i = 0; i < 2; i++)
        VaultEntry(
          id: newId(),
          title: 'Test $i',
          url: '',
          username: '',
          password: '123456',
          category: '',
          notes: '',
        ),
    ];
    expect(auditEntries(list), {'weak': 2, 'reused': 2});
  });
  test('master password minimum length enforced', () async {
    await expectLater(
      VaultCrypto.create('too short'),
      throwsA(isA<VaultFailure>()),
    );
  });
  test(
    'ambiguous-character option keeps chosen sets and excludes lookalikes',
    () {
      for (var i = 0; i < 30; i++) {
        final p = generatePassword(
          const PasswordOptions(length: 32, excludeAmbiguous: true),
        );
        expect(p.length, 32);
        expect(p, isNot(contains(RegExp('[Il1O0o]'))));
        expect(p, contains(RegExp('[a-z]')));
        expect(p, contains(RegExp('[A-Z]')));
        expect(p, contains(RegExp('[0-9]')));
        expect(p, contains(RegExp(r'[^a-zA-Z0-9]')));
      }
    },
  );

  test('throttle starts after third failure, caps and resets', () {
    final delay = UnlockThrottle();
    final now = DateTime.utc(2026, 1, 1);
    delay.failure(now);
    delay.failure(now);
    expect(delay.remainingSeconds(now), 0);
    delay.failure(now);
    expect(delay.remainingSeconds(now), 2);
    expect(
      delay.remainingSeconds(now.add(const Duration(milliseconds: 1001))),
      1,
    );
    expect(delay.remainingSeconds(now.add(const Duration(seconds: 2))), 0);
    for (var i = 0; i < 30; i++) {
      delay.failure(now);
    }
    expect(delay.remainingSeconds(now), 30);
    delay.success();
    expect(delay.remainingSeconds(now), 0);
  });

  test(
    'password change rewraps old format and persists without losing records',
    () async {
      const replacement = 'synthetic only replacement phrase';
      final dir = await Directory.systemTemp.createTemp('keyvault-change-');
      final store = VaultStore(File('${dir.path}/vault.kv'));
      try {
        await store.persist(original, createOnly: true);
        final old = await VaultCrypto.unlock(await store.load(), pass);
        final key = old.keyForBiometrics();
        old.lock();
        try {
          final next = await VaultCrypto.changePassword(
            await store.load(),
            pass,
            replacement,
          );
          expect(next.id, original.id);
          expect(next.salt, isNot(original.salt));
          expect(next.wrappedKey.nonce, isNot(original.wrappedKey.nonce));
          expect(next.payload.cipherText, original.payload.cipherText);
          await store.persist(next);
          final changed = await VaultCrypto.unlock(
            await store.load(),
            replacement,
          );
          expect(changed.entries.single.toJson(), entry.toJson());
          changed.lock();
          await expectLater(
            VaultCrypto.unlock(await store.load(), pass),
            throwsA(isA<VaultFailure>()),
          );
          final device = await VaultCrypto.unlockWithKey(
            await store.load(),
            key,
          );
          expect(device.entries.single.toJson(), entry.toJson());
          device.lock();
          final oldBackup = await VaultCrypto.unlock(original, pass);
          expect(oldBackup.entries.single.toJson(), entry.toJson());
          oldBackup.lock();
        } finally {
          wipe(key);
        }
      } finally {
        await dir.delete(recursive: true);
      }
    },
  );

  test(
    'incorrect current or invalid replacement cannot change vault',
    () async {
      final before = original.encode();
      await expectLater(
        VaultCrypto.changePassword(
          original,
          'incorrect synthetic passphrase',
          'replacement synthetic phrase',
        ),
        throwsA(isA<VaultFailure>()),
      );
      await expectLater(
        VaultCrypto.changePassword(original, pass, 'short'),
        throwsA(isA<VaultFailure>()),
      );
      await expectLater(
        VaultCrypto.changePassword(original, pass, pass),
        throwsA(isA<VaultFailure>()),
      );
      expect(original.encode(), before);
    },
  );

  test('reusedEntryIds flags matching entries, not unique ones', () {
    VaultEntry record(String password) => VaultEntry(
      id: newId(),
      title: 'Sample',
      url: '',
      username: '',
      password: password,
      category: '',
      notes: '',
    );
    final first = record('synthetic duplicate');
    final second = record('synthetic duplicate');
    final third = record('unique synthetic password');
    expect(reusedEntryIds([first, second, third]), {first.id, second.id});
  });
  test('actual v0.1.0 synthetic export is readable after upgrade', () async {
    final envelope = VaultEnvelope.decode(
      await File('test/fixtures/v010.json').readAsString(),
    );
    final session = await VaultCrypto.unlock(
      envelope,
      'synthetic integration passphrase',
    );
    expect(session.entries.single.title, 'Fixture site');
    expect(session.entries.single.password, 'fictional password only');
    session.lock();
  });
}
