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

  Future<ProviderContainer> openReceipt(
      WidgetTester tester, AppState state) async {
    final scope = ProviderContainer(overrides: [
      storageProvider.overrideWithValue(InMemoryStorage(state)),
    ]);
    addTearDown(scope.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: scope,
      child: const MaterialApp(
        locale: Locale('id'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: ReceiptReviewScreen(initialData: _receipt),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Simpan sbg Transaksi'));
    await tester.pumpAndSettle();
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
    await openReceipt(tester,
        AppState(accounts: [rdn, cash], accountOrder: const ['rdn', 'cash']));
    final source = find.byKey(const ValueKey('transaction-source-cash'));
    expect(source, findsOneWidget);
    await tester.ensureVisible(source);
    await tester.tap(source);
    await tester.pumpAndSettle();
    expect(find.text('RDN tes'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
