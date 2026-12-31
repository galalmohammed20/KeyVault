import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:keyvault/account.dart';
import 'package:keyvault/account_screen.dart';
import 'package:keyvault/main.dart';

class FakeGateway implements AccountGateway {
  @override
  bool configured = true;
  @override
  bool googleConfigured = true;
  CloudProfile? profile;
  int opened = 0,
      registered = 0,
      signedIn = 0,
      google = 0,
      reset = 0,
      verify = 0,
      signout = 0;
  bool fail = false;
  Completer<CloudProfile?>? pending;
  @override
  Future<CloudProfile?> open() async {
    opened++;
    return pending != null ? await pending!.future : profile;
  }

  @override
  Future<CloudProfile?> emailSignIn(String email, String password) async {
    signedIn++;
    if (fail) throw Exception('Sensitive fake SDK error');
    return profile = CloudProfile(email, true);
  }

  @override
  Future<CloudProfile?> register(String email, String password) async {
    registered++;
    return profile = CloudProfile(email, false);
  }

  @override
  Future<CloudProfile?> googleSignIn() async {
    google++;
    return profile = const CloudProfile('google@example.test', true);
  }

  @override
  Future<void> sendVerification() async {
    verify++;
  }

  @override
  Future<void> resetPassword(String email) async {
    reset++;
  }

  @override
  Future<CloudProfile?> refresh() async =>
      profile = CloudProfile(profile!.email, true);
  @override
  Future<void> signOut() async {
    signout++;
    profile = null;
  }
}

Future<void> show(
  WidgetTester t,
  FakeGateway gateway,
  VoidCallback close,
) async {
  await t.pumpWidget(
    MaterialApp(
      home: AccountScreen(arabic: false, gateway: gateway, onClose: close),
    ),
  );
  await t.pump();
}

Future<void> tap(WidgetTester t, String label) async {
  final f = find.text(label);
  await t.ensureVisible(f);
  await t.tap(f);
  await t.pumpAndSettle();
}

Future<void> enter(WidgetTester t, String pass) async {
  await t.enterText(find.byType(TextField).first, 'alice@example.test');
  await t.ensureVisible(find.byType(TextField).last);
  await t.enterText(find.byType(TextField).last, pass);
  FocusManager.instance.primaryFocus?.unfocus();
  await t.pumpAndSettle();
}

void main() {
  testWidgets('privacy and deletion request is accessible while signed out', (
    t,
  ) async {
    final gateway = FakeGateway()..configured = false;
    MethodCall? call;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (value) async {
          call = value;
          return true;
        });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null),
    );
    await show(t, gateway, () {});
    await t.pumpAndSettle();
    await tap(t, 'Privacy and account/data deletion request');
    expect(call?.method, 'openPrivacy');
    expect(call?.arguments, isNull);
    expect(gateway.opened, 0);
  });

  test(
    'cloud config requires complete Firebase configuration and separate web client ID',
    () {
      expect(const CloudConfig().configured, false);
      expect(
        const CloudConfig(
          googleClientId: 'example.apps.googleusercontent.com',
        ).googleConfigured,
        false,
      );
      const config = CloudConfig(
        apiKey: 'a',
        projectId: 'p',
        appId: 'app',
        messagingSenderId: 'sender',
      );
      expect(config.configured, true);
      expect(config.googleConfigured, false);
    },
  );
  testWidgets(
    'unconfigured account never initializes SDK; offline return available',
    (t) async {
      final gateway = FakeGateway()..configured = false;
      var closed = false;
      await show(t, gateway, () => closed = true);
      await t.pumpAndSettle();
      expect(gateway.opened, 0);
      expect(find.byType(TextField), findsNothing);
      await tap(t, 'Return to vault (Offline)');
      expect(closed, true);
    },
  );
  testWidgets('offline return available during account connection', (t) async {
    final gateway = FakeGateway()..pending = Completer<CloudProfile?>();
    var closed = false;
    await show(t, gateway, () => closed = true);
    await t.tap(find.byTooltip('Return to vault'));
    expect(closed, true);
    gateway.pending!.complete(null);
    await t.pumpAndSettle();
  });
  testWidgets(
    'registration validates password, account verification, refresh and logout',
    (t) async {
      final gateway = FakeGateway();
      await show(t, gateway, () {});
      await t.pumpAndSettle();
      await enter(t, 'short');
      await tap(t, 'Create account');
      expect(gateway.registered, 0);
      await enter(t, 'synthetic-test-passphrase');
      await tap(t, 'Create account');
      expect(gateway.registered, 1);
      expect(find.textContaining('Unverified'), findsOneWidget);
      await tap(t, 'Send verification email');
      expect(gateway.verify, 1);
      await tap(t, 'Refresh status');
      expect(find.textContaining('Verified'), findsOneWidget);
      await tap(t, 'Sign out');
      expect(gateway.signout, 1);
      expect(find.byType(TextField), findsNWidgets(2));
    },
  );
  testWidgets(
    'SDK error is sanitized and password cleared; reset and Google use account gateway',
    (t) async {
      final gateway = FakeGateway()..fail = true;
      await show(t, gateway, () {});
      await t.pumpAndSettle();
      await enter(t, 'fake account passphrase');
      await tap(t, 'Sign in with email');
      expect(gateway.signedIn, 1);
      expect(find.textContaining('Sensitive fake SDK error'), findsNothing);
      expect(
        t.widget<TextField>(find.byType(TextField).last).controller!.text,
        isEmpty,
      );
      await tap(t, 'Forgot account password?');
      expect(gateway.reset, 1);
      expect(
        find.textContaining('does not recover the vault password'),
        findsOneWidget,
      );
      await tap(t, 'Continue with Google');
      expect(gateway.google, 1);
      expect(find.textContaining('google@example.test'), findsWidgets);
    },
  );
  testWidgets(
    'default app account screen does not retain input or unlock local vault',
    (t) async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            if (call.method == 'directory') {
              return '/tmp/keyvault-empty-widget-account-test';
            }
            if (call.method == 'bioHas') return false;
            throw PlatformException(code: 'mock');
          });
      await t.pumpWidget(const KeyVaultApp());
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 100)));
      await t.pumpAndSettle();
      await t.tap(find.text('EN'));
      await t.pumpAndSettle();
      await t.enterText(
        find.byType(TextField).first,
        'synthetic master secret',
      );
      await t.tap(find.byTooltip('Optional account'));
      await t.pumpAndSettle();
      expect(find.text('SitrKey account'), findsOneWidget);
      expect(find.text('synthetic master secret'), findsNothing);
      await t.tap(find.byTooltip('Return to vault'));
      await t.pump();
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 100)));
      await t.pumpAndSettle();
      expect(find.text('Create your vault'), findsOneWidget);
      expect(
        t.widget<TextField>(find.byType(TextField).first).controller!.text,
        isEmpty,
      );
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    },
  );
}
