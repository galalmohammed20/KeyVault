import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';
import 'package:cryptography/cryptography.dart';

const int maxVaultBytes = 2 * 1024 * 1024;
const int maxEntries = 1000;
const int _memory = 32768;
const int _rounds = 3;
final _random = Random.secure();
Uint8List randomBytes(int n) =>
    Uint8List.fromList(List.generate(n, (_) => _random.nextInt(256)));
String newId() => base64UrlEncode(randomBytes(18));
void wipe(Uint8List b) => b.fillRange(0, b.length, 0);

class VaultEntry {
  final String id, title, url, username, password, category, notes;
  final bool favorite;
  const VaultEntry({
    required this.id,
    required this.title,
    required this.url,
    required this.username,
    required this.password,
    required this.category,
    required this.notes,
    this.favorite = false,
  });
  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'url': url,
    'username': username,
    'password': password,
    'category': category,
    'notes': notes,
    'favorite': favorite,
  };
  factory VaultEntry.parse(Object? value) {
    if (value is! Map<String, dynamic>) throw const FormatException('Entry');
    String field(String key, int max) {
      final v = value[key];
      if (v is! String || v.length > max) {
        throw const FormatException('Entry field');
      }
      return v;
    }

    final id = field('id', 24);
    final title = field('title', 200);
    final password = field('password', 1024);
    if (!RegExp(r'^[A-Za-z0-9_-]{24}$').hasMatch(id) ||
        title.trim().isEmpty ||
        password.isEmpty ||
        value['favorite'] is! bool) {
      throw const FormatException('Entry value');
    }
    return VaultEntry(
      id: id,
      title: title,
      url: field('url', 500),
      username: field('username', 500),
      password: password,
      category: field('category', 80),
      notes: field('notes', 2000),
      favorite: value['favorite'] as bool,
    );
  }
}

class PasswordOptions {
  final int length;
  final bool lower, upper, digits, symbols, excludeAmbiguous;
  const PasswordOptions({
    this.length = 24,
    this.lower = true,
    this.upper = true,
    this.digits = true,
    this.symbols = true,
    this.excludeAmbiguous = false,
  });
}

String generatePassword(PasswordOptions options) {
  String clean(String group) => options.excludeAmbiguous
      ? group.split('').where((c) => !'Il1O0o'.contains(c)).join()
      : group;
  final groups = <String>[
    if (options.lower) clean('abcdefghijklmnopqrstuvwxyz'),
    if (options.upper) clean('ABCDEFGHIJKLMNOPQRSTUVWXYZ'),
    if (options.digits) clean('0123456789'),
    if (options.symbols) clean('!@#%^&*()-_=+[]{}:,.?'),
  ];
  if (groups.isEmpty || options.length < 12 || options.length > 128) {
    throw ArgumentError('Choose length 12–128 and at least one set');
  }
  final alphabet = groups.join();
  // Rejection sampling: every accepted string is equally likely within the allowed set.
  while (true) {
    final s = String.fromCharCodes(
      List.generate(
        options.length,
        (_) => alphabet.codeUnitAt(_random.nextInt(alphabet.length)),
      ),
    );
    if (groups.every((g) => s.split('').any(g.contains))) return s;
  }
}

bool appearsWeak(String p) {
  // A conservative local heuristic, not a comprehensive strength estimator.
  return p.length < 12 ||
      p.toLowerCase().contains('password') ||
      p.contains('123456') ||
      p.split('').toSet().length < 5;
}

enum AuditFilter { all, weak, reused }

Set<String> reusedEntryIds(List<VaultEntry> entries) {
  final counts = <String, int>{};
  for (final entry in entries) {
    counts.update(entry.password, (v) => v + 1, ifAbsent: () => 1);
  }
  return {
    for (final e in entries)
      if (counts[e.password]! > 1) e.id,
  };
}

Map<String, int> auditEntries(List<VaultEntry> entries) => {
  'weak': entries.where((e) => appearsWeak(e.password)).length,
  'reused': reusedEntryIds(entries).length,
};

/// UI-only delay. Offline password guesses are not affected by this guard.
class UnlockThrottle {
  int _failures = 0;
  DateTime? _until;
  int remainingSeconds(DateTime now) {
    final ms = _until?.difference(now).inMilliseconds ?? 0;
    return ms <= 0 ? 0 : (ms + 999) ~/ 1000;
  }

  void failure(DateTime now) {
    _failures++;
    if (_failures >= 3) {
      final seconds = min(30, 1 << min(5, _failures - 2));
      _until = now.add(Duration(seconds: seconds));
    }
  }

  void success() {
    _failures = 0;
    _until = null;
  }
}

class VaultFailure implements Exception {
  final String message;
  const VaultFailure(this.message);
}

class VaultEnvelope {
  final String id;
  final Uint8List salt;
  final SecretBox wrappedKey, payload;
  VaultEnvelope(this.id, this.salt, this.wrappedKey, this.payload);
  static Map<String, String> _pack(SecretBox b) => {
    'n': base64Encode(b.nonce),
    'c': base64Encode(b.cipherText),
    't': base64Encode(b.mac.bytes),
  };
  String encode() => jsonEncode({
    'format': 'keyvault-v1',
    'id': id,
    'kdf': 'argon2id-32768-3-1',
    'salt': base64Encode(salt),
    'key': _pack(wrappedKey),
    'data': _pack(payload),
  });
  factory VaultEnvelope.decode(String text) {
    if (utf8.encode(text).length > maxVaultBytes) {
      throw const FormatException('Size');
    }
    final obj = jsonDecode(text);
    if (obj is! Map<String, dynamic> ||
        obj['format'] != 'keyvault-v1' ||
        obj['kdf'] != 'argon2id-32768-3-1' ||
        obj['id'] is! String ||
        !RegExp(r'^[A-Za-z0-9_-]{24}$').hasMatch(obj['id'] as String)) {
      throw const FormatException('Vault format');
    }
    Uint8List bytes(Object? v, int min, int max) {
      if (v is! String || v.length > ((max + 2) ~/ 3) * 4) {
        throw const FormatException('Encoding');
      }
      final b = base64Decode(v);
      if (b.length < min || b.length > max) {
        throw const FormatException('Length');
      }
      return b;
    }

    SecretBox box(Object? v, int min, int max) {
      if (v is! Map<String, dynamic>) throw const FormatException('Cipher');
      return SecretBox(
        bytes(v['c'], min, max),
        nonce: bytes(v['n'], 12, 12),
        mac: Mac(bytes(v['t'], 16, 16)),
      );
    }

    return VaultEnvelope(
      obj['id'] as String,
      bytes(obj['salt'], 16, 16),
      box(obj['key'], 32, 32),
      box(obj['data'], 2, maxVaultBytes),
    );
  }
}

final _aes = AesGcm.with256bits();
List<int> _aad(String id, String kind) => utf8.encode('keyvault-v1|$id|$kind');
Future<Uint8List> _derive(String password, Uint8List salt) async {
  if (password.length > 1024) throw const VaultFailure('Invalid password');
  return Isolate.run(() async {
    final key = await Argon2id(
      parallelism: 1,
      memory: _memory,
      iterations: _rounds,
      hashLength: 32,
    ).deriveKeyFromPassword(password: password, nonce: salt);
    final bytes = Uint8List.fromList(await key.extractBytes());
    key.destroy();
    return bytes;
  });
}

Future<SecretBox> _encrypt(
  List<int> data,
  Uint8List key,
  String id,
  String context,
) async {
  final secret = SecretKeyData(
    Uint8List.fromList(key),
    overwriteWhenDestroyed: true,
  );
  try {
    return await _aes.encrypt(
      data,
      secretKey: secret,
      nonce: randomBytes(12),
      aad: _aad(id, context),
    );
  } finally {
    secret.destroy();
  }
}

Future<Uint8List> _decrypt(
  SecretBox box,
  Uint8List key,
  String id,
  String context,
) async {
  final secret = SecretKeyData(
    Uint8List.fromList(key),
    overwriteWhenDestroyed: true,
  );
  try {
    return Uint8List.fromList(
      await _aes.decrypt(box, secretKey: secret, aad: _aad(id, context)),
    );
  } finally {
    secret.destroy();
  }
}

class VaultSession {
  VaultEnvelope envelope;
  final Uint8List _key;
  List<VaultEntry> entries;
  bool _locked = false;
  VaultSession._(this.envelope, this._key, this.entries);
  Uint8List keyForBiometrics() {
    if (_locked) throw const VaultFailure('Locked');
    return Uint8List.fromList(_key);
  }

  void lock() {
    _locked = true;
    wipe(_key);
    entries = const [];
  }

  Future<VaultEnvelope> encryptEntries(List<VaultEntry> next) async {
    if (_locked) throw const VaultFailure('Locked');
    if (next.length > maxEntries ||
        next.map((e) => e.id).toSet().length != next.length) {
      throw const VaultFailure('Too many or duplicate entries');
    }
    for (final e in next) {
      VaultEntry.parse(e.toJson());
    }
    final plain = Uint8List.fromList(
      utf8.encode(jsonEncode(next.map((e) => e.toJson()).toList())),
    );
    try {
      final payload = await _encrypt(plain, _key, envelope.id, 'payload');
      final result = VaultEnvelope(
        envelope.id,
        envelope.salt,
        envelope.wrappedKey,
        payload,
      );
      if (utf8.encode(result.encode()).length > maxVaultBytes) {
        throw const VaultFailure('Vault is full');
      }
      return result;
    } finally {
      wipe(plain);
    }
  }
}

class VaultCrypto {
  static Future<VaultSession> create(String password) async {
    if (password.length < 14 || password.length > 1024) {
      throw const VaultFailure('Use at least 14 characters');
    }
    final id = newId(), salt = randomBytes(16), key = randomBytes(32);
    Uint8List? kek;
    try {
      kek = await _derive(password, salt);
      final wrap = await _encrypt(key, kek, id, 'key');
      final payload = await _encrypt(utf8.encode('[]'), key, id, 'payload');
      return VaultSession._(VaultEnvelope(id, salt, wrap, payload), key, []);
    } catch (_) {
      wipe(key);
      rethrow;
    } finally {
      if (kek != null) wipe(kek);
    }
  }

  static Future<VaultSession> unlock(
    VaultEnvelope envelope,
    String password,
  ) async {
    Uint8List? kek, key;
    try {
      kek = await _derive(password, envelope.salt);
      key = await _decrypt(envelope.wrappedKey, kek, envelope.id, 'key');
      return await unlockWithKey(envelope, key);
    } catch (_) {
      throw const VaultFailure('Incorrect password or damaged vault');
    } finally {
      if (kek != null) wipe(kek);
      if (key != null) wipe(key);
    }
  }

  /// Rewrap the existing DEK with a fresh salt and the new password.
  /// The ciphertext format and enrolled biometric key remain compatible.
  static Future<VaultEnvelope> changePassword(
    VaultEnvelope envelope,
    String current,
    String replacement,
  ) async {
    if (replacement.length < 14 ||
        replacement.length > 1024 ||
        current == replacement) {
      throw const VaultFailure('Choose a different long master password');
    }
    VaultSession? verified;
    Uint8List? key, kek;
    try {
      verified = await unlock(envelope, current);
      key = verified.keyForBiometrics();
      final salt = randomBytes(16);
      kek = await _derive(replacement, salt);
      final wrapped = await _encrypt(key, kek, envelope.id, 'key');
      return VaultEnvelope(envelope.id, salt, wrapped, envelope.payload);
    } finally {
      verified?.lock();
      if (key != null) wipe(key);
      if (kek != null) wipe(kek);
    }
  }

  static Future<VaultSession> unlockWithKey(
    VaultEnvelope envelope,
    Uint8List key,
  ) async {
    if (key.length != 32) throw const VaultFailure('Invalid key');
    Uint8List? plain;
    try {
      plain = await _decrypt(envelope.payload, key, envelope.id, 'payload');
      final data = jsonDecode(utf8.decode(plain));
      if (data is! List || data.length > maxEntries) {
        throw const FormatException('Payload');
      }
      final entries = data.map(VaultEntry.parse).toList();
      if (entries.map((e) => e.id).toSet().length != entries.length) {
        throw const FormatException('Duplicate ID');
      }
      return VaultSession._(envelope, Uint8List.fromList(key), entries);
    } catch (_) {
      throw const VaultFailure('Incorrect key or damaged vault');
    } finally {
      if (plain != null) wipe(plain);
    }
  }
}

class VaultStore {
  final File file;
  VaultStore(this.file);
  Future<bool> exists() => file.exists();
  Future<VaultEnvelope> load() async {
    if (await file.length() > maxVaultBytes) {
      throw const FormatException('Vault too large');
    }
    return VaultEnvelope.decode(await file.readAsString());
  }

  Future<void> persist(
    VaultEnvelope envelope, {
    bool createOnly = false,
  }) async {
    final text = envelope.encode();
    if (utf8.encode(text).length > maxVaultBytes) {
      throw const VaultFailure('Vault too large');
    }
    await file.parent.create(recursive: true);
    if (createOnly && await file.exists()) {
      throw const VaultFailure('Vault already exists');
    }
    final temp = File('${file.path}.tmp-${newId()}');
    try {
      await temp.writeAsString(text, flush: true);
      await temp.rename(file.path);
    } finally {
      if (await temp.exists()) await temp.delete();
    }
  }
}
