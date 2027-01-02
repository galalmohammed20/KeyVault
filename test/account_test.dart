import 'dart:async';
import 'package:firebase_auth/firebase_auth.dart';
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
  Object? failure;
  Completer<CloudProfile?>? pending;
  @override
  Future<CloudProfile?> open() async {
    opened++;
    return pending != null ? await pending!.future : profile;
  }

  @override
  Future<CloudProfile?> emailSignIn(String email, String password) async {
    signedIn++;
    if (failure != null) throw failure!;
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

Future<void> enter(WidgetTester t, String pass, {String? confirm}) async {
  await t.enterText(
    find.byKey(const ValueKey('account-email')),
    'alice@example.test',
  );
  final field = find.byKey(const ValueKey('account-password'));
  await t.ensureVisible(field);
  await t.enterText(field, pass);
  if (confirm != null) {
    final confirmField = find.byKey(const ValueKey('account-confirm-password'));
    await t.ensureVisible(confirmField);
    await t.enterText(confirmField, confirm);
  }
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
      await tap(t, 'Register');
      expect(find.text('Sign in with email'), findsNothing);
      expect(find.byType(TextField), findsNWidgets(3));
      await enter(t, 'short', confirm: 'short');
      await tap(t, 'Create account');
      expect(gateway.registered, 0);
      await enter(
        t,
        'synthetic-test-passphrase',
        confirm: 'mismatch-test-passphrase',
      );
      await tap(t, 'Create account');
      expect(gateway.registered, 0);
      expect(find.text('Passwords do not match.'), findsOneWidget);
      await enter(
        t,
        'synthetic-test-passphrase',
        confirm: 'synthetic-test-passphrase',
      );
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
      expect(find.byType(TextField), findsOneWidget);
      await tap(t, 'Send recovery link');
      expect(gateway.reset, 1);
      expect(
        find.textContaining('does not recover the vault password'),
        findsOneWidget,
      );
      await tap(t, 'Back to sign in');
      await tap(t, 'Continue with Google');
      expect(gateway.google, 1);
      expect(find.textContaining('google@example.test'), findsWidgets);
    },
  );
  testWidgets('Arabic registration choice is visible on a compact phone', (
    t,
  ) async {
    t.view.physicalSize = const Size(360, 640);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final gateway = FakeGateway();
    await t.pumpWidget(
      MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: AccountScreen(arabic: true, gateway: gateway, onClose: () {}),
        ),
      ),
    );
    await t.pumpAndSettle();
    final register = find.text('إنشاء حساب');
    expect(register.hitTestable(), findsOneWidget);
    await t.tap(register);
    await t.pumpAndSettle();
    expect(find.text('تأكيد كلمة المرور'), findsOneWidget);
    expect(find.text('تسجيل الدخول بالبريد'), findsNothing);
    expect(t.takeException(), isNull);
  });

  testWidgets(
    'mode switch clears secrets, preserves email and does not register',
    (t) async {
      final gateway = FakeGateway();
      await show(t, gateway, () {});
      await t.pumpAndSettle();
      await enter(t, 'synthetic-secret');
      await tap(t, 'Register');
      expect(
        t
            .widget<TextField>(find.byKey(const ValueKey('account-email')))
            .controller!
            .text,
        'alice@example.test',
      );
      expect(
        t
            .widget<TextField>(find.byKey(const ValueKey('account-password')))
            .controller!
            .text,
        isEmpty,
      );
      expect(gateway.registered, 0);
      await enter(t, 'new-account-secret', confirm: 'new-account-secret');
      await tap(t, 'Sign in');
      expect(
        find.byKey(const ValueKey('account-confirm-password')),
        findsNothing,
      );
      expect(
        t
            .widget<TextField>(find.byKey(const ValueKey('account-password')))
            .controller!
            .text,
        isEmpty,
      );
      expect(gateway.registered, 0);
    },
  );

  testWidgets(
    'known Firebase errors are useful without exposing raw messages',
    (t) async {
      final gateway = FakeGateway()
        ..failure = FirebaseAuthException(
          code: 'operation-not-allowed',
          message: 'secret provider diagnostic',
        );
      await show(t, gateway, () {});
      await t.pumpAndSettle();
      await enter(t, 'synthetic-secret');
      await tap(t, 'Sign in with email');
      expect(
        find.textContaining('This sign-in method is not enabled'),
        findsOneWidget,
      );
      expect(find.textContaining('secret provider diagnostic'), findsNothing);
      gateway.failure = FirebaseAuthException(
        code: 'wrong-password',
        message: 'raw email',
      );
      await enter(t, 'synthetic-secret');
      await tap(t, 'Sign in with email');
      expect(
        find.textContaining('Account details could not be used'),
        findsOneWidget,
      );
      expect(find.textContaining('raw email'), findsNothing);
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
