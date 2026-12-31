import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:keyvault/sync.dart';
import 'package:keyvault/vault.dart';

const pass = 'fictional vault passphrase 2026';
final identity = SyncIdentity(
  'sample-project',
  'alice',
  'alice@example.test',
  'fake-token',
);
final other = SyncIdentity(
  'sample-project',
  'bob',
  'bob@example.test',
  'fake-other-token',
);

class FakeTransport implements SyncTransport {
  RemoteSnapshot? snapshot;
  int writes = 0, reads = 0;
  bool failWrite = false, commitThenFail = false;
  void Function()? beforeRead;
  @override
  Future<RemoteSnapshot?> read(SyncIdentity identity) async {
    reads++;
    beforeRead?.call();
    return snapshot;
  }

  @override
  Future<RemoteSnapshot> write(
    SyncIdentity identity,
    VaultEnvelope envelope,
    RemoteSnapshot? expected,
  ) async {
    if (failWrite || !await SyncPlanner.unchangedRemote(expected, snapshot)) {
      throw const SyncFailure('conflict');
    }
    writes++;
    snapshot = RemoteSnapshot(
      envelope,
      '2026-12-30T12:00:${writes.toString().padLeft(2, '0')}Z',
      (snapshot?.revision ?? 0) + 1,
    );
    if (commitThenFail) throw const SyncFailure('connection');
    return snapshot!;
  }
}

VaultEntry entry(String title) => VaultEntry(
  id: newId(),
  title: title,
  url: 'https://example.test',
  username: 'fake',
  password: 'fictional-account-password',
  category: '',
  notes: '',
);

void main() {
  late VaultSession opened;
  late VaultEnvelope baseline, a, b;
  late String baselineDigest;
  late Directory dir;
  late VaultStore store;
  late SyncStampStore stamps;
  late FakeTransport transport;
  late SyncExecutor executor;

  RemoteSnapshot remote(VaultEnvelope env, [int rev = 1]) =>
      RemoteSnapshot(env, '2026-12-30T12:00:0${rev}Z', rev);
  SyncStamp stamp([String? digest]) =>
      SyncStamp(identity.projectId, identity.uid, baseline.id, digest);
  Future<SyncPlan> plan(VaultEnvelope? local, {SyncIdentity? who}) async =>
      SyncPlanner.preview(
        identity: who ?? identity,
        local: local,
        stamp: await stamps.load(),
        remote: transport.snapshot,
      );
  Future<SyncAction> apply(
    SyncPlan p, {
    String password = pass,
    bool Function()? active,
    VaultSession? session,
    SyncIdentity? who,
  }) => executor.apply(
    identity: who ?? identity,
    plan: p,
    password: password,
    localSession: session,
    isActive: active ?? () => true,
    onLocalPersisted: (_) {},
  );

  setUpAll(() async {
    opened = await VaultCrypto.create(pass);
    baseline = opened.envelope;
    a = await opened.encryptEntries([entry('local change')]);
    b = await opened.encryptEntries([entry('remote change')]);
    baselineDigest = await envelopeDigest(baseline);
  });
  tearDownAll(() => opened.lock());
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('sitrkey-sync-test-');
    store = VaultStore(File('${dir.path}/vault.kv'));
    stamps = SyncStampStore(File('${dir.path}/sync.json'));
    transport = FakeTransport();
    executor = SyncExecutor(transport, store, stamps);
  });
  tearDown(() => dir.delete(recursive: true));

  test(
    'initial upload verifies local password, binds UID, never changes local ciphertext',
    () async {
      await store.persist(baseline);
      final p = await plan(baseline);
      expect(p.action, SyncAction.upload);
      await expectLater(
        apply(p, password: 'wrong'),
        throwsA(isA<VaultFailure>()),
      );
      expect(transport.writes, 0);
      expect(await stamps.load(), isNull);
      expect(await apply(p, session: opened), SyncAction.upload);
      expect(transport.writes, 1);
      expect((await stamps.load())!.digest, baselineDigest);
      expect((await store.load()).encode(), baseline.encode());
      final repeat = await plan(baseline);
      expect(repeat.action, SyncAction.unchanged);
      await apply(repeat, session: opened);
      expect(transport.writes, 1);
    },
  );

  test(
    'new device restores only an authenticated encrypted snapshot',
    () async {
      transport.snapshot = remote(a);
      final p = await plan(null);
      expect(p.action, SyncAction.restore);
      await expectLater(
        apply(p, password: 'wrong'),
        throwsA(isA<VaultFailure>()),
      );
      expect(await store.exists(), false);
      await apply(p);
      final verified = await VaultCrypto.unlock(await store.load(), pass);
      expect(verified.entries.single.title, 'local change');
      verified.lock();
      expect((await stamps.load())!.digest, await envelopeDigest(a));
    },
  );

  test('local-only change uploads using common baseline', () async {
    await store.persist(a);
    await stamps.save(stamp(baselineDigest));
    transport.snapshot = remote(baseline);
    final p = await plan(a);
    expect(p.action, SyncAction.upload);
    await apply(p, session: opened);
    expect(transport.snapshot!.envelope.encode(), a.encode());
    expect(transport.snapshot!.revision, 2);
  });

  test(
    'cloud-only change replaces unchanged local vault after current master verification',
    () async {
      await store.persist(baseline);
      await stamps.save(stamp(baselineDigest));
      transport.snapshot = remote(b, 2);
      final p = await plan(baseline);
      expect(p.action, SyncAction.download);
      await apply(p, session: opened);
      expect((await store.load()).encode(), b.encode());
      expect(transport.writes, 0);
      expect((await stamps.load())!.digest, await envelopeDigest(b));
    },
  );

  test(
    'different account and concurrent divergence are never synchronized',
    () async {
      await store.persist(a);
      await stamps.save(stamp(baselineDigest));
      transport.snapshot = remote(b, 2);
      expect((await plan(a)).action, SyncAction.conflict);
      expect((await plan(a, who: other)).action, SyncAction.conflict);
      await expectLater(apply(await plan(a)), throwsA(isA<SyncFailure>()));
      expect((await store.load()).encode(), a.encode());
      expect(transport.snapshot!.envelope.encode(), b.encode());
    },
  );

  test(
    'deleted remote snapshot and unrelated local vault are not recreated or merged',
    () async {
      await store.persist(a);
      await stamps.save(stamp(baselineDigest));
      expect((await plan(a)).action, SyncAction.conflict);
      final foreign = await VaultCrypto.create(pass);
      try {
        transport.snapshot = remote(foreign.envelope);
        expect((await plan(a)).action, SyncAction.conflict);
      } finally {
        foreign.lock();
      }
    },
  );

  test(
    'no trusted common baseline means conflict; identical ciphertext can recover a lost stamp',
    () async {
      await store.persist(a);
      transport.snapshot = remote(b);
      expect((await plan(a)).action, SyncAction.conflict);
      transport.snapshot = remote(a);
      expect((await plan(a)).action, SyncAction.unchanged);
      await apply(await plan(a), session: opened);
      expect((await stamps.load())!.digest, await envelopeDigest(a));
    },
  );

  test(
    'concurrent change after preview is rejected before local writes',
    () async {
      await store.persist(baseline);
      await stamps.save(stamp(baselineDigest));
      transport.snapshot = remote(a, 2);
      final p = await plan(baseline);
      transport.snapshot = remote(b, 3);
      await expectLater(apply(p, session: opened), throwsA(isA<SyncFailure>()));
      expect((await store.load()).encode(), baseline.encode());
      expect(transport.writes, 0);
    },
  );

  test('cancellation after preview leaves local and cloud unchanged', () async {
    await store.persist(baseline);
    final p = await plan(baseline);
    await expectLater(
      apply(p, active: () => false),
      throwsA(isA<SyncFailure>()),
    );
    expect((await store.load()).encode(), baseline.encode());
    expect(transport.writes, 0);
    expect(await stamps.load(), isNull);
  });

  test(
    'uncertain write binds owner and recovers equal snapshot, never cross-account uploads',
    () async {
      await store.persist(baseline);
      transport.commitThenFail = true;
      await expectLater(
        apply(await plan(baseline), session: opened),
        throwsA(isA<SyncFailure>()),
      );
      expect(transport.writes, 1);
      final pending = await stamps.load();
      expect(pending!.uid, identity.uid);
      expect(pending.digest, isNull);
      expect((await plan(baseline, who: other)).action, SyncAction.conflict);
      expect((await plan(baseline)).action, SyncAction.unchanged);
      transport.commitThenFail = false;
      await apply(await plan(baseline), session: opened);
      expect(transport.writes, 1);
      expect((await stamps.load())!.digest, baselineDigest);
    },
  );

  test('strict metadata and remote constraints fail closed', () async {
    expect(
      () => SyncStamp.decode('{"version":1,"digest":"bad"}'),
      throwsA(isA<SyncFailure>()),
    );
    expect(
      () => RemoteSnapshot(baseline, 'not a timestamp', 1),
      throwsA(isA<SyncFailure>()),
    );
    expect(
      () =>
          SyncIdentity('sample-project', 'bad/uid', 'x@example.test', 'token'),
      throwsA(isA<SyncFailure>()),
    );
    final encoded = baseline.encode();
    expect(encoded, isNot(contains(pass)));
    expect(stamp(baselineDigest).encode(), isNot(contains('fake-token')));
  });
}
