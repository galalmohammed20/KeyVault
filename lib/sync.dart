import 'dart:convert';
import 'dart:io';
import 'package:cryptography/cryptography.dart';
import 'vault.dart';

// One ciphertext snapshot per verified Firebase user. No plaintext entries,
// password, DEK, provider token, or biometric material is persisted as sync metadata.
const int maxSyncBytes = 750000;
final _idPattern = RegExp(r'^[A-Za-z0-9_-]{24}$');
final _digestPattern = RegExp(r'^[0-9a-f]{64}$');

enum SyncAction { upload, download, restore, unchanged, conflict, empty }

class SyncFailure implements Exception {
  final String code;
  const SyncFailure(this.code);
}

class SyncIdentity {
  final String projectId, uid, email, token;
  SyncIdentity(this.projectId, this.uid, this.email, this.token) {
    if (!RegExp(r'^[a-z][a-z0-9-]{4,62}$').hasMatch(projectId) ||
        uid.isEmpty ||
        uid.length > 128 ||
        uid.contains('/') ||
        uid == '.' ||
        uid == '..' ||
        uid.contains(RegExp(r'[\x00-\x1f]')) ||
        email.isEmpty ||
        token.isEmpty) {
      throw const SyncFailure('identity');
    }
  }
  bool sameAccount(SyncIdentity other) =>
      projectId == other.projectId && uid == other.uid;
}

Future<String> envelopeDigest(VaultEnvelope envelope) async {
  final hash = await Sha256().hash(utf8.encode(envelope.encode()));
  return hash.bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
}

class SyncStamp {
  final String projectId, uid, vaultId;
  final String? digest;
  const SyncStamp(this.projectId, this.uid, this.vaultId, this.digest);
  bool matches(SyncIdentity identity, String id) =>
      projectId == identity.projectId && uid == identity.uid && vaultId == id;
  String encode() => jsonEncode({
    'version': 1,
    'project': projectId,
    'uid': uid,
    'vault': vaultId,
    'digest': digest,
  });
  factory SyncStamp.decode(String text) {
    if (text.length > 4096) throw const SyncFailure('metadata');
    final v = jsonDecode(text);
    if (v is! Map<String, dynamic> ||
        v['version'] != 1 ||
        v['project'] is! String ||
        v['uid'] is! String ||
        v['vault'] is! String ||
        !_idPattern.hasMatch(v['vault'] as String) ||
        (v['digest'] != null &&
            (v['digest'] is! String ||
                !_digestPattern.hasMatch(v['digest'] as String)))) {
      throw const SyncFailure('metadata');
    }
    return SyncStamp(
      v['project'] as String,
      v['uid'] as String,
      v['vault'] as String,
      v['digest'] as String?,
    );
  }
}

class SyncStampStore {
  final File file;
  SyncStampStore(this.file);
  Future<SyncStamp?> load() async {
    if (!await file.exists()) return null;
    if (await file.length() > 4096) throw const SyncFailure('metadata');
    return SyncStamp.decode(await file.readAsString());
  }

  Future<void> save(SyncStamp stamp) async {
    await file.parent.create(recursive: true);
    final tmp = File('${file.path}.tmp-${newId()}');
    try {
      await tmp.writeAsString(stamp.encode(), flush: true);
      await tmp.rename(file.path);
    } finally {
      if (await tmp.exists()) await tmp.delete();
    }
  }
}

class RemoteSnapshot {
  final VaultEnvelope envelope;
  final String updateTime;
  final int revision;
  RemoteSnapshot(this.envelope, this.updateTime, this.revision) {
    if (revision < 1 ||
        revision > 1000000000 ||
        !RegExp(
          r'^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(\.\d{1,9})?Z$',
        ).hasMatch(updateTime) ||
        utf8.encode(envelope.encode()).length > maxSyncBytes) {
      throw const SyncFailure('remote');
    }
  }
}

abstract interface class SyncTransport {
  Future<RemoteSnapshot?> read(SyncIdentity identity);
  Future<RemoteSnapshot> write(
    SyncIdentity identity,
    VaultEnvelope envelope,
    RemoteSnapshot? expected,
  );
}

// A default browser/SDK offline cache is intentionally avoided: each operation
// reads the authoritative document, and every write is conditional on its
// observed version (or nonexistence). Never retry an uncertain write blindly.
class FirestoreSyncTransport implements SyncTransport {
  Uri _uri(SyncIdentity identity) => Uri(
    scheme: 'https',
    host: 'firestore.googleapis.com',
    pathSegments: [
      'v1',
      'projects',
      identity.projectId,
      'databases',
      '(default)',
      'documents',
      'sitrkeyVaults',
      identity.uid,
    ],
  );
  Uri _commitUri(SyncIdentity identity) => Uri(
    scheme: 'https',
    host: 'firestore.googleapis.com',
    pathSegments: [
      'v1',
      'projects',
      identity.projectId,
      'databases',
      '(default)',
      'documents:commit',
    ],
  );
  String _name(SyncIdentity i) =>
      'projects/${i.projectId}/databases/(default)/documents/sitrkeyVaults/${i.uid}';

  Future<(int, Object?)> _request(
    SyncIdentity identity,
    String method,
    Uri uri, [
    Map<String, Object?>? body,
  ]) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 12);
    const timeout = Duration(seconds: 15);
    try {
      final request = await client.openUrl(method, uri).timeout(timeout);
      request.followRedirects = false;
      request.headers.set(
        HttpHeaders.authorizationHeader,
        'Bearer ${identity.token}',
      );
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      if (body != null) {
        request.headers.contentType = ContentType.json;
        request.write(jsonEncode(body));
      }
      final response = await request.close().timeout(timeout);
      // Do not decode or expose server error text (may include private config).
      if (response.statusCode != 200) {
        return (response.statusCode, null);
      }
      final bytes = <int>[];
      await response
          .timeout(timeout)
          .forEach((chunk) {
            if (bytes.length + chunk.length > 1200000) {
              throw const SyncFailure('remote');
            }
            bytes.addAll(chunk);
          })
          .timeout(timeout);
      return (200, jsonDecode(utf8.decode(bytes)));
    } on SyncFailure {
      rethrow;
    } catch (_) {
      throw const SyncFailure('connection');
    } finally {
      client.close(force: true);
    }
  }

  RemoteSnapshot _parse(SyncIdentity identity, Object? obj) {
    if (obj is! Map<String, dynamic> ||
        obj['name'] != _name(identity) ||
        obj['updateTime'] is! String ||
        obj['fields'] is! Map<String, dynamic>) {
      throw const SyncFailure('remote');
    }
    final fields = obj['fields'] as Map<String, dynamic>;
    Object? value(String field, String kind) {
      final value = fields[field];
      if (value is! Map<String, dynamic> || value.length != 1) {
        throw const SyncFailure('remote');
      }
      return value[kind];
    }

    final encoded = value('envelope', 'stringValue');
    final id = value('vaultId', 'stringValue');
    final revision = int.tryParse(value('revision', 'integerValue').toString());
    if (fields.length != 4 ||
        value('schema', 'integerValue').toString() != '1' ||
        encoded is! String ||
        id is! String ||
        revision == null ||
        utf8.encode(encoded).length > maxSyncBytes) {
      throw const SyncFailure('remote');
    }
    final env = VaultEnvelope.decode(encoded);
    if (env.id != id || env.encode() != encoded) {
      throw const SyncFailure('remote');
    }
    return RemoteSnapshot(env, obj['updateTime'] as String, revision);
  }

  @override
  Future<RemoteSnapshot?> read(SyncIdentity identity) async {
    final (status, data) = await _request(identity, 'GET', _uri(identity));
    // A missing document may also mean a missing database; a conditional create
    // still cannot bypass deny-by-default security rules or fail open.
    if (status == 404) return null;
    if (status != 200) {
      throw SyncFailure(
        status == 401 || status == 403 ? 'access' : 'connection',
      );
    }
    return _parse(identity, data);
  }

  @override
  Future<RemoteSnapshot> write(
    SyncIdentity identity,
    VaultEnvelope envelope,
    RemoteSnapshot? expected,
  ) async {
    final encoded = envelope.encode();
    if (utf8.encode(encoded).length > maxSyncBytes) {
      throw const SyncFailure('size');
    }
    if (expected != null &&
        (expected.envelope.id != envelope.id ||
            expected.revision >= 1000000000)) {
      throw const SyncFailure('conflict');
    }
    final revision = (expected?.revision ?? 0) + 1;
    final (status, data) = await _request(
      identity,
      'POST',
      _commitUri(identity),
      {
        'writes': [
          {
            'update': {
              'name': _name(identity),
              'fields': {
                'schema': {'integerValue': '1'},
                'revision': {'integerValue': '$revision'},
                'vaultId': {'stringValue': envelope.id},
                'envelope': {'stringValue': encoded},
              },
            },
            'currentDocument': {
              if (expected == null) 'exists': false,
              if (expected != null) 'updateTime': expected.updateTime,
            },
          },
        ],
      },
    );
    if (status == 409 || status == 412 || status == 400) {
      throw const SyncFailure('conflict');
    }
    if (status != 200) {
      throw SyncFailure(
        status == 401 || status == 403 ? 'access' : 'connection',
      );
    }
    if (data is! Map<String, dynamic> ||
        data['writeResults'] is! List ||
        (data['writeResults'] as List).length != 1) {
      throw const SyncFailure('remote');
    }
    final acknowledgement = (data['writeResults'] as List).single;
    if (acknowledgement is! Map<String, dynamic> ||
        acknowledgement['updateTime'] is! String) {
      throw const SyncFailure('remote');
    }
    return RemoteSnapshot(
      envelope,
      acknowledgement['updateTime'] as String,
      revision,
    );
  }
}

class SyncPlan {
  final SyncAction action;
  final String? localDigest, remoteDigest;
  final RemoteSnapshot? remote;
  const SyncPlan(this.action, this.localDigest, this.remoteDigest, this.remote);
}

class SyncPlanner {
  static Future<SyncPlan> preview({
    required SyncIdentity identity,
    required VaultEnvelope? local,
    required SyncStamp? stamp,
    required RemoteSnapshot? remote,
  }) async {
    final localDigest = local == null ? null : await envelopeDigest(local);
    final remoteDigest = remote == null
        ? null
        : await envelopeDigest(remote.envelope);
    SyncPlan result(SyncAction action) =>
        SyncPlan(action, localDigest, remoteDigest, remote);
    final vaultId = local?.id ?? remote?.envelope.id;
    if (stamp != null &&
        (vaultId == null || !stamp.matches(identity, vaultId))) {
      return result(SyncAction.conflict);
    }
    if (local == null) {
      return result(remote == null ? SyncAction.empty : SyncAction.restore);
    }
    if (remote == null) {
      return result(
        stamp?.digest == null ? SyncAction.upload : SyncAction.conflict,
      );
    }
    if (local.id != remote.envelope.id) return result(SyncAction.conflict);
    if (localDigest == remoteDigest) return result(SyncAction.unchanged);
    // Without a common baseline, even two matching vault IDs may have diverged.
    if (stamp?.digest == null) return result(SyncAction.conflict);
    if (remoteDigest == stamp!.digest) return result(SyncAction.upload);
    if (localDigest == stamp.digest) return result(SyncAction.download);
    return result(SyncAction.conflict);
  }

  static Future<bool> unchangedRemote(
    RemoteSnapshot? expected,
    RemoteSnapshot? current,
  ) async {
    if (expected == null || current == null) return expected == current;
    return expected.updateTime == current.updateTime &&
        expected.revision == current.revision &&
        await envelopeDigest(expected.envelope) ==
            await envelopeDigest(current.envelope);
  }
}

/// Requires the open local session to share the same DEK before accepting a
/// remote change. This preserves enrolled device biometrics and stops foreign
/// vault keys even if an external document reuses a local vault ID.
Future<void> verifySyncPassword(
  VaultEnvelope envelope,
  String password, {
  VaultSession? localSession,
}) async {
  final verified = await VaultCrypto.unlock(envelope, password);
  try {
    if (localSession != null) {
      final a = verified.keyForBiometrics();
      try {
        final b = localSession.keyForBiometrics();
        try {
          var different = a.length ^ b.length;
          for (var i = 0; i < a.length && i < b.length; i++) {
            different |= a[i] ^ b[i];
          }
          if (different != 0) throw const SyncFailure('conflict');
        } finally {
          wipe(b);
        }
      } finally {
        wipe(a);
      }
    }
  } finally {
    verified.lock();
  }
}

/// Execute one explicit, previewed operation. No background network activity,
/// no last-writer-wins, and no automatic rebinding to a different account.
class SyncExecutor {
  final SyncTransport transport;
  final VaultStore vaultStore;
  final SyncStampStore stampStore;
  SyncExecutor(this.transport, this.vaultStore, this.stampStore);

  Future<SyncAction> apply({
    required SyncIdentity identity,
    required SyncPlan plan,
    required String password,
    required bool Function() isActive,
    required void Function(VaultEnvelope) onLocalPersisted,
    VaultSession? localSession,
  }) async {
    void active() {
      if (!isActive()) throw const SyncFailure('cancelled');
    }

    if (plan.action == SyncAction.conflict || plan.action == SyncAction.empty) {
      throw const SyncFailure('conflict');
    }
    active();
    final local = await vaultStore.exists() ? await vaultStore.load() : null;
    final remote = await transport.read(identity);
    final stamp = await stampStore.load();
    active();
    final now = await SyncPlanner.preview(
      identity: identity,
      local: local,
      stamp: stamp,
      remote: remote,
    );
    if (now.action != plan.action ||
        now.localDigest != plan.localDigest ||
        now.remoteDigest != plan.remoteDigest ||
        !await SyncPlanner.unchangedRemote(plan.remote, remote)) {
      throw const SyncFailure('conflict');
    }
    final toVerify =
        now.action == SyncAction.download || now.action == SyncAction.restore
        ? remote!.envelope
        : local!;
    await verifySyncPassword(toVerify, password, localSession: localSession);
    active();
    // Detect changes after the password KDF and before any write.
    final latestLocal = await vaultStore.exists()
        ? await vaultStore.load()
        : null;
    if ((latestLocal == null ? null : await envelopeDigest(latestLocal)) !=
        now.localDigest) {
      throw const SyncFailure('conflict');
    }
    final latestRemote = await transport.read(identity);
    if (!await SyncPlanner.unchangedRemote(remote, latestRemote)) {
      throw const SyncFailure('conflict');
    }
    active();
    if (now.action == SyncAction.upload) {
      // Persist account binding before the first attempted write. If the
      // connection fails after commit, the next check recognizes identical
      // ciphertext; it will not upload this vault to a different account.
      if (stamp == null) {
        await stampStore.save(
          SyncStamp(identity.projectId, identity.uid, local!.id, null),
        );
      }
      active();
      await transport.write(identity, local!, latestRemote);
      await stampStore.save(
        SyncStamp(identity.projectId, identity.uid, local.id, now.localDigest),
      );
    } else if (now.action == SyncAction.download ||
        now.action == SyncAction.restore) {
      final next = latestRemote!.envelope;
      // Bind the selected account before replacing local data. A failed local
      // write leaves the prior file untouched; a stale stamp is conservative.
      if (stamp == null) {
        await stampStore.save(
          SyncStamp(identity.projectId, identity.uid, next.id, null),
        );
      }
      active();
      await vaultStore.persist(
        next,
        createOnly: now.action == SyncAction.restore,
      );
      onLocalPersisted(next);
      await stampStore.save(
        SyncStamp(identity.projectId, identity.uid, next.id, now.remoteDigest),
      );
    } else {
      await stampStore.save(
        SyncStamp(identity.projectId, identity.uid, local!.id, now.localDigest),
      );
    }
    return now.action;
  }
}
