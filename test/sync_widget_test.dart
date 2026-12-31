import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:keyvault/main.dart';
import 'package:keyvault/sync.dart';
import 'package:keyvault/vault.dart';

class ReadOnlyTestTransport implements SyncTransport {
  final RemoteSnapshot? snapshot;
  int reads = 0, writes = 0;
  ReadOnlyTestTransport(this.snapshot);
  @override
  Future<RemoteSnapshot?> read(SyncIdentity identity) async {
    reads++;
    return snapshot;
  }

  @override
  Future<RemoteSnapshot> write(
    SyncIdentity identity,
    VaultEnvelope envelope,
    RemoteSnapshot? expected,
  ) async {
    writes++;
    throw StateError('Unexpected write');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('offline build never starts cloud sync; button is disabled', (
    t,
  ) async {
    final path = Directory.systemTemp.createTempSync('sitrkey-offline-ui-');
    final transport = ReadOnlyTestTransport(null);
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'directory') return path.path;
      if (call.method == 'bioHas') return false;
      throw PlatformException(code: 'mock');
    });
    try {
      await t.pumpWidget(
        MaterialApp(
          home: VaultHome(
            arabic: false,
            onLanguage: () {},
            syncTransport: transport,
          ),
        ),
      );
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 100)));
      await t.pumpAndSettle();
      expect(
        find.text('Unavailable in this unconfigured build.'),
        findsOneWidget,
      );
      final button = t.widget<FilledButton>(
        find.ancestor(
          of: find.text('Restore from cloud'),
          matching: find.byWidgetPredicate((w) => w is FilledButton),
        ),
      );
      expect(button.onPressed, isNull);
      expect(transport.reads, 0);
      expect(transport.writes, 0);
    } finally {
      await t.pumpWidget(const SizedBox());
      messenger.setMockMethodCallHandler(channel, null);
      path.deleteSync(recursive: true);
    }
  });

  testWidgets(
    'configured sync is explicit; cancel preview does not create a vault',
    (t) async {
      final path = Directory.systemTemp.createTempSync('sitrkey-cloud-ui-');
      final seed = await t.runAsync(
        () => VaultCrypto.create('dummy-master-for-widget'),
      );
      final remote = RemoteSnapshot(seed!.envelope, '2026-12-30T12:00:01Z', 1);
      seed.lock();
      final transport = ReadOnlyTestTransport(remote);
      var identities = 0;
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'directory') return path.path;
        if (call.method == 'bioHas') return false;
        throw PlatformException(code: 'mock');
      });
      try {
        await t.pumpWidget(
          MaterialApp(
            home: VaultHome(
              arabic: false,
              onLanguage: () {},
              syncIdentity: () async {
                identities++;
                return SyncIdentity(
                  'sample-project',
                  'alice',
                  'alice@example.test',
                  'fake-token',
                );
              },
              syncTransport: transport,
            ),
          ),
        );
        await t.runAsync(
          () => Future.delayed(const Duration(milliseconds: 100)),
        );
        await t.pumpAndSettle();
        expect(identities, 0);
        expect(transport.reads, 0);
        final restore = find.text('Restore from cloud');
        await t.ensureVisible(restore);
        await t.tap(restore);
        await t.pump();
        await t.runAsync(
          () => Future.delayed(const Duration(milliseconds: 200)),
        );
        await t.pump(const Duration(milliseconds: 400));
        expect(find.text('Confirm optional sync'), findsOneWidget);
        expect(find.textContaining('alice@example.test'), findsOneWidget);
        expect(transport.writes, 0);
        await t.tap(find.text('Cancel'));
        await t.pumpAndSettle();
        expect(File('${path.path}/vault.kv').existsSync(), false);
        expect(File('${path.path}/sitrkey-sync-v1.json').existsSync(), false);
        expect(transport.writes, 0);
      } finally {
        await t.pumpWidget(const SizedBox());
        messenger.setMockMethodCallHandler(channel, null);
        path.deleteSync(recursive: true);
      }
    },
  );
}
