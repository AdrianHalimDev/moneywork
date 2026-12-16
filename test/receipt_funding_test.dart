import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:moneywork/data/app_controller.dart';
import 'package:moneywork/data/app_state.dart';
import 'package:moneywork/l10n/app_localizations.dart';
import 'package:moneywork/models/account.dart';
import 'package:moneywork/models/credit_card.dart';
import 'package:moneywork/models/debt.dart';
import 'package:moneywork/models/receipt.dart';
import 'package:moneywork/screens/receipt_scanner_screen.dart';
import 'package:moneywork/widgets/expense_funding_picker.dart';

import 'helpers.dart';

const _receipt = ReceiptScanResult(
  items: [ReceiptItem(itemName: 'Kopi', unitPrice: 10000, totalPrice: 10000)],
  subtotal: 10000,
  grandTotal: 10000,
);

void main() {
  setUpAll(() => initializeDateFormatting('id_ID'));
  final rdn = Account(
    id: 'rdn',
    name: 'RDN tes',
    type: AccountType.rdn,
    balance: 1000000,
    createdAt: DateTime(2026),
  );

  Future<ProviderContainer> openReceipt(WidgetTester tester, AppState state,
      {bool openTransaction = true}) async {
    final scope = ProviderContainer(overrides: [
      storageProvider.overrideWithValue(InMemoryStorage(state)),
    ]);
    addTearDown(scope.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: scope,
      child: MaterialApp(
        locale: const Locale('id'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
            builder: (context) => Scaffold(
                  body: TextButton(
                    onPressed: () =>
                        Navigator.of(context).push<void>(MaterialPageRoute(
                      builder: (_) =>
                          const ReceiptReviewScreen(initialData: _receipt),
                    )),
                    child: const Text('Buka struk uji'),
                  ),
                )),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Buka struk uji'));
    await tester.pumpAndSettle();
    if (openTransaction) {
      await tester
          .tap(find.widgetWithText(FilledButton, 'Simpan sbg Transaksi'));
      await tester.pumpAndSettle();
    }
    return scope;
  }

  testWidgets('OCR saves its verified total to a card even with only an RDN',
      (tester) async {
    final group = Debt(
      id: 'group',
      name: 'Grup kartu tes',
      type: DebtType.creditCard,
      remaining: 0,
      createdAt: DateTime(2026),
      cardSettings: CreditCardSettings(
        limit: 1000000,
        closingDay: 18,
        dueDay: 5,
        openingBalance: 0,
        openingMonth: DateTime(2026),
        cards: const [
          PhysicalCreditCard('physical',
              (name: 'Kartu tes', design: CardDesign.slate, lastFour: '1234')),
        ],
      ),
    );
    final scope =
        await openReceipt(tester, AppState(accounts: [rdn], debts: [group]));
    final picker =
        tester.widget<ExpenseFundingPicker>(find.byType(ExpenseFundingPicker));
    expect(picker.sources.single.physicalCard?.id, 'physical');
    expect(picker.sources.single.account, isNull);
    await tester.tap(find.widgetWithText(FilledButton, 'Lanjut'));
    await tester.pumpAndSettle();

    expect(find.text('Catat belanja'), findsOneWidget);
    final amount = find.byWidgetPredicate((widget) =>
        widget is TextField && widget.decoration?.labelText == 'Jumlah');
    expect(tester.widget<TextField>(amount).controller!.text, '10.000');
    final merchant = find.byWidgetPredicate((widget) =>
        widget is TextField &&
        widget.decoration?.labelText == 'Toko atau keterangan');
    await tester.enterText(merchant, 'Warung tes');
    await tester.tap(find.widgetWithText(FilledButton, 'Simpan'));
    await tester.pumpAndSettle();

    final updated = scope.read(appStateProvider).requireValue;
    expect(updated.cardPurchases.single.principal, 10000);
    expect(updated.cardPurchases.single.cardId, group.id);
    expect(updated.cardPurchases.single.physicalCardId, 'physical');
    expect(updated.debts.single.remaining, 10000);
    expect(updated.accounts.single.balance, rdn.balance);
    expect(updated.transactions, isEmpty);
    expect(find.byType(ReceiptReviewScreen), findsNothing);
    expect(find.text('Buka struk uji'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('OCR cash editor skips RDN even when it is the first account',
      (tester) async {
    final cash = Account(
      id: 'cash',
      name: 'Kas tes',
      type: AccountType.cash,
      balance: 30000,
      createdAt: DateTime(2026),
    );
    final scope = await openReceipt(tester,
        AppState(accounts: [rdn, cash], accountOrder: const ['rdn', 'cash']));
    final source = find.byKey(const ValueKey('transaction-source-cash'));
    expect(source, findsOneWidget);
    await tester.ensureVisible(source);
    await tester.tap(source);
    await tester.pumpAndSettle();
    expect(find.text('RDN tes'), findsNothing);
    expect(tester.takeException(), isNull);

    final save = find.byKey(const ValueKey('transaction-save'));
    final navigator = Navigator.of(tester.element(save));
    navigator.pop(); // Close the account picker.
    await tester.pumpAndSettle();
    navigator.pop(); // Cancel the editor.
    await tester.pumpAndSettle();
    expect(find.byType(ReceiptReviewScreen), findsOneWidget);
    expect(scope.read(appStateProvider).requireValue.transactions, isEmpty);

    await tester.tap(find.widgetWithText(FilledButton, 'Simpan sbg Transaksi'));
    await tester.pumpAndSettle();
    final submit = tester.widget<FilledButton>(save).onPressed!;
    submit();
    submit();
    await tester.pumpAndSettle();
    final updated = scope.read(appStateProvider).requireValue;
    expect(updated.transactions.single.amount, 10000);
    expect(updated.transactions.single.accountId, cash.id);
    expect(find.byType(ReceiptReviewScreen), findsNothing);
  });

  testWidgets('OCR closes the review after saving through Split Bill',
      (tester) async {
    final scope =
        await openReceipt(tester, const AppState(), openTransaction: false);
    final l10n = lookupAppLocalizations(const Locale('id'));
    for (final label in [
      l10n.receiptSplitBill,
      l10n.nextStep,
      l10n.nextStep,
      'Person 2',
      l10n.calculateSplit
    ]) {
      await tester.tap(find.widgetWithText(FilledButton, label));
      await tester.pumpAndSettle();
    }
    final save = find.widgetWithText(FilledButton, l10n.saveToReceivablesBtn);
    await tester.scrollUntilVisible(save.hitTestable(), 200,
        scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(save);
    await tester.pumpAndSettle();
    await tester.tap(save);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('split-bill-confirm-save')));
    await tester.pumpAndSettle();
    final saved = scope.read(appStateProvider).requireValue;
    expect(saved.receivables, hasLength(2));
    expect(saved.totalReceivable, 10000);
    expect(find.byType(ReceiptReviewScreen), findsNothing);
    expect(find.text('Buka struk uji'), findsOneWidget);
  });
}
