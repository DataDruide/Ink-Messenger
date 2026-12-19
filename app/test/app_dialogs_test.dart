import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shadowspeak_app/widgets/app_dialogs.dart';

void main() {
  testWidgets('confirmation dialogs return only an explicit user choice',
      (tester) async {
    bool? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () async {
                  result = await AppDialogs.confirm(
                    context,
                    title: 'Einstellung ändern?',
                    message: 'Diese Änderung wirkt sich auf den Chat aus.',
                    confirmLabel: 'Ändern',
                  );
                },
                child: const Text('Dialog öffnen'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Dialog öffnen'));
    await tester.pumpAndSettle();
    expect(find.text('Einstellung ändern?'), findsOneWidget);

    await tester.tap(find.text('Abbrechen'));
    await tester.pumpAndSettle();
    expect(result, isFalse);

    await tester.tap(find.text('Dialog öffnen'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ändern'));
    await tester.pumpAndSettle();
    expect(result, isTrue);
  });

  testWidgets('message dialogs show their title and full message',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => AppDialogs.showMessage(
                  context,
                  title: 'Verbindung fehlgeschlagen',
                  message: 'Prüfe die Verbindung und versuche es erneut.',
                  tone: AppDialogTone.error,
                ),
                child: const Text('Meldung öffnen'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Meldung öffnen'));
    await tester.pumpAndSettle();

    expect(find.text('Verbindung fehlgeschlagen'), findsOneWidget);
    expect(
      find.text('Prüfe die Verbindung und versuche es erneut.'),
      findsOneWidget,
    );

    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.text('Verbindung fehlgeschlagen'), findsNothing);
  });
}
