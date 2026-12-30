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
    await tester.ensureVisible(find.text('Use password'));
    await tester.pumpAndSettle();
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
  testWidgets('generated password prepopulates a new account editor', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: EntryEditor(arabic: false, generated: 'Example-Synthetic-123!'),
      ),
    );
    final field = find.byType(TextFormField).at(3);
    await tester.scrollUntilVisible(
      field,
      150,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(field);
    final input = tester.widget<TextFormField>(field);
    expect(input.controller!.text, 'Example-Synthetic-123!');
  });

  testWidgets('password change dialog refuses mismatched confirmation', (
    tester,
  ) async {
    (String, String)? chosen;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: FilledButton(
              onPressed: () async {
                chosen = await showDialog<(String, String)>(
                  context: context,
                  builder: (_) => const MasterPasswordDialog(arabic: false),
                );
              },
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), 'old dummy master passphrase');
    await tester.enterText(fields.at(1), 'different dummy master phrase');
    await tester.ensureVisible(fields.at(2));
    await tester.enterText(fields.at(2), 'not matching');
    await tester.tap(find.text('Change'));
    await tester.pumpAndSettle();
    expect(find.text('Does not match'), findsOneWidget);
    expect(chosen, isNull);
    await tester.enterText(fields.at(2), 'different dummy master phrase');
    await tester.tap(find.text('Change'));
    await tester.pumpAndSettle();
    expect(chosen, (
      'old dummy master passphrase',
      'different dummy master phrase',
    ));
  });
  testWidgets(
    'backup center distinguishes manual backup and restore controls',
    (tester) async {
      var exported = 0, verified = 0, restored = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: BackupCenter(
                arabic: false,
                busy: false,
                onExport: () => exported++,
                onVerify: () => verified++,
              ),
            ),
          ),
        ),
      );
      expect(find.text('Manual backup • No automatic sync'), findsOneWidget);
      expect(find.text('Restore encrypted backup'), findsNothing);
      await tester.tap(find.text('Create encrypted backup'));
      await tester.tap(find.text('Verify encrypted backup'));
      expect(exported, 1);
      expect(verified, 1);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: BackupCenter(
                arabic: false,
                busy: false,
                onRestore: () => restored++,
                onVerify: () => verified++,
              ),
            ),
          ),
        ),
      );
      expect(find.text('Create encrypted backup'), findsNothing);
      await tester.tap(find.text('Restore encrypted backup'));
      expect(restored, 1);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: BackupCenter(
                arabic: false,
                busy: true,
                onVerify: () => verified++,
              ),
            ),
          ),
        ),
      );
      final button = tester.widget<OutlinedButton>(
        find.ancestor(
          of: find.text('Verify encrypted backup'),
          matching: find.byWidgetPredicate((w) => w is OutlinedButton),
        ),
      );
      expect(button.onPressed, isNull);
    },
  );

  testWidgets(
    'password verification dialog keeps credential hidden and cancellation returns null',
    (tester) async {
      String? answer = 'not returned';
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: FilledButton(
                onPressed: () async {
                  answer = await showDialog<String>(
                    context: context,
                    builder: (_) => const ConfirmPasswordDialog(
                      arabic: false,
                      title: 'Verify backup',
                    ),
                  );
                },
                child: const Text('Verify'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Verify'));
      await tester.pumpAndSettle();
      final field = find.byType(TextField);
      expect(tester.widget<TextField>(field).obscureText, true);
      await tester.enterText(field, 'dummy passphrase');
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(answer, isNull);
    },
  );
}
