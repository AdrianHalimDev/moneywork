import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moneywork/l10n/app_localizations.dart';
import 'package:moneywork/widgets/common.dart';

void main() {
  testWidgets('item deletion requires confirmation and can be retried',
      (tester) async {
    var attempts = 0;
    final l10n = lookupAppLocalizations(const Locale('id'));
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('id'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Builder(
          builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () => showDialog<void>(
                      context: context,
                      builder: (editorContext) => AlertDialog(
                            title: const Text('Edit utang'),
                            actions: [
                              TextButton(
                                onPressed: () => deleteItemWithConfirmation(
                                    editorContext,
                                    name: 'Utang uji', delete: () async {
                                  if (++attempts == 1) {
                                    throw StateError('Retry');
                                  }
                                }),
                                child: Text(l10n.deleteLabel),
                              )
                            ],
                          )),
                  child: const Text('Buka editor'),
                ),
              )),
    ));
    await tester.tap(find.text('Buka editor'));
    await tester.pumpAndSettle();
    final deleteButton = find.widgetWithText(TextButton, l10n.deleteLabel);
    final confirmButton = find.widgetWithText(FilledButton, l10n.deleteLabel);

    await tester.tap(deleteButton);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, l10n.cancelButton));
    await tester.pumpAndSettle();
    expect(attempts, 0);
    expect(find.text('Edit utang'), findsOneWidget);

    await tester.tap(deleteButton);
    await tester.pumpAndSettle();
    await tester.tap(confirmButton);
    await tester.pumpAndSettle();
    expect(attempts, 1);
    expect(confirmButton, findsOneWidget);

    await tester.tap(confirmButton);
    await tester.pumpAndSettle();
    expect(attempts, 2);
    expect(find.byType(AlertDialog), findsNothing);
  });
}
