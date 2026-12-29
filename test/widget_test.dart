import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:keyvault/main.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('generator screen supports generate and use', (tester) async {
    String? received;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: GeneratorPanel(arabic: false, onUse: (p) => received = p),
        ),
      ),
    );
    expect(find.text('Password generator'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Use password'), 150);
    await tester.tap(find.text('Use password'));
    await tester.pump();
    expect(received?.length, 24);
  });
  testWidgets('app opens to locked/creation screen and switches language', (
    tester,
  ) async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'directory') {
            return '/tmp/keyvault-empty-widget-test';
          }
          if (call.method == 'bioHas') return false;
          throw PlatformException(code: 'mock');
        });
    await tester.pumpWidget(const KeyVaultApp());
    await tester.runAsync(
      () => Future.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pumpAndSettle();
    expect(find.text('KeyVault'), findsOneWidget);
    expect(find.text('أنشئ خزنتك'), findsOneWidget);
    await tester.tap(find.text('EN'));
    await tester.pumpAndSettle();
    expect(find.text('Create your vault'), findsOneWidget);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });
}
