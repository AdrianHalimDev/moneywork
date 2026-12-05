import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:moneywork/core/formatters.dart';
import 'package:moneywork/data/app_controller.dart';
import 'package:moneywork/data/app_state.dart';
import 'package:moneywork/firebase/record_codec.dart';
import 'package:moneywork/l10n/app_localizations.dart';
import 'package:moneywork/models/account.dart';
import 'package:moneywork/models/investment.dart';
import 'package:moneywork/models/transaction.dart';
import 'package:moneywork/screens/investments_screen.dart';
import 'package:moneywork/widgets/dialogs/investment_movement_dialogs.dart';

import 'helpers.dart';

void main() {
  setUpAll(() => initializeDateFormatting('id_ID', null));
  final day = DateTime(2026, 3, 31);
  final account = Account(
    id: 'rdn',
    name: 'RDN',
    type: AccountType.rdn,
    balance: 2000000,
    createdAt: day,
  );
  final deposit = Investment(
    id: 'deposit',
    name: 'Deposito',
    type: InvestmentType.deposit,
    quantity: 1,
    buyPrice: 10000000,
    currentPrice: 10000000,
    updatedAt: day,
    deposit: DepositTerms(
      startDate: DateTime(2026, 3, 1),
      maturityDate: day,
      annualRate: 5,
      taxRate: 20,
    ),
  );

  Future<ProviderContainer> start(AppState state) async {
    final container = ProviderContainer(overrides: [
      storageProvider.overrideWithValue(InMemoryStorage(state)),
    ]);
    addTearDown(container.dispose);
    await container.read(appStateProvider.future);
    return container;
  }

  test('broker fees change RDN and basis, and stock reversal restores both',
      () async {
    final scope = await start(AppState(accounts: [account]));
    final controller = scope.read(appStateProvider.notifier);
    AppState state() => scope.read(appStateProvider).requireValue;
    expect(
        await controller.buyStock(
          name: 'Saham',
          rdnAccountId: account.id,
          lots: 1,
          pricePerShare: 10000,
          brokerFee: 2000,
        ),
        isNull);
    final id = state().investments.single.id;
    final buyId = state().transactions.single.id;
    expect(state().accounts.single.balance, 998000);
    expect(state().investments.single.buyPrice, 10020);
    expect(
        await controller.sellStock(
          investmentId: id,
          rdnAccountId: account.id,
          lots: 1,
          pricePerShare: 11000,
          brokerFee: 3000,
        ),
        isNull);
    expect(state().investments, isEmpty);
    expect(state().accounts.single.balance, 2095000);
    final sale = state().transactions.first;
    expect(sale.investmentMovement!.grossAmount, 1100000);
    expect(sale.investmentMovement!.realizedResult, 95000);
    await expectLater(controller.deleteTransaction(buyId), throwsStateError);
    await controller.deleteTransaction(sale.id);
    expect(state().investments.single.quantity, 100);
    expect(state().accounts.single.balance, 998000);
    await controller.deleteTransaction(buyId);
    expect(state().investments, isEmpty);
    expect(state().accounts.single.balance, account.balance);
  });

  test('redeemed deposit leaves active portfolio and restores once on undo',
      () async {
    final scope =
        await start(AppState(accounts: [account], investments: [deposit]));
    final controller = scope.read(appStateProvider.notifier);
    AppState state() => scope.read(appStateProvider).requireValue;
    Future<String?> redeem() => controller.redeemDeposit(
          investmentId: deposit.id,
          accountId: account.id,
          date: day,
          amount: 10050000,
        );
    expect(await redeem(), isNull);
    expect(await redeem(), isNotNull);
    expect(state().accounts.single.balance, 12050000);
    expect(state().totalInvestment, 0);
    expect(state().orderedInvestments, isEmpty);
    final synced = RecordCodec.decode(RecordCodec.encode(state()));
    expect(synced.netWorth, 12050000);
    expect(synced.investments.single.deposit!.payout!.amount, 10050000);
    expect(
        synced.transactions.single.investmentMovement!.realizedResult, 50000);
    await controller.undoDepositPayout(deposit.id);
    expect(state().accounts.single.balance, account.balance);
    expect(state().orderedInvestments.single.id, deposit.id);
    expect(state().transactions, isEmpty);
  });

  test('linking a payout or undoing its link keeps the existing cash entry',
      () async {
    final cash = Transaction(
      id: 'statement',
      type: TxType.income,
      accountId: account.id,
      amount: 10050000,
      date: day,
      statementImportKey: 'test',
    );
    final scope = await start(AppState(
      accounts: [account.copyWith(balance: account.balance + cash.amount)],
      investments: [deposit],
      transactions: [cash],
    ));
    final controller = scope.read(appStateProvider.notifier);
    AppState state() => scope.read(appStateProvider).requireValue;
    expect(
        await controller.redeemDeposit(
          investmentId: deposit.id,
          accountId: account.id,
          date: day,
          amount: cash.amount,
          existingTransactionId: cash.id,
        ),
        isNull);
    expect(state().accounts.single.balance, account.balance + cash.amount);
    expect(state().transactions.single.id, cash.id);
    await controller.undoDepositPayout(deposit.id);
    expect(state().transactions.single.statementImportKey,
        cash.statementImportKey);
    expect(state().transactions.single.investmentMovement, isNull);
    expect(state().accounts.single.balance, account.balance + cash.amount);
  });

  testWidgets('early payout offers paid interest or last-placement principal',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(395, 844);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final today = DateTime.now();
    final startDate = DateTime(today.year, today.month - 1);
    final maturity = DateTime(today.year, today.month, 0);
    final early = DateTime(startDate.year, startDate.month, 15);
    final creditedDate = DateTime(startDate.year, startDate.month, 10);
    final terms = DepositTerms(
      startDate: startDate,
      maturityDate: maturity,
      annualRate: 5,
      taxRate: 20,
    );
    final creditedAmount = terms.estimate(deposit.cost, creditedDate).net;
    final asset = deposit.copyWith(
      deposit: terms.copyWith(events: [
        DepositEvent(
          date: creditedDate,
          kind: DepositEventKind.interest,
          interest: creditedAmount,
          principalBefore: deposit.cost,
          principalAfter: deposit.cost,
        ),
      ]),
    );
    final scope =
        await start(AppState(accounts: [account], investments: [asset]));
    await tester.pumpWidget(UncontrolledProviderScope(
      container: scope,
      child: MaterialApp(
        locale: const Locale('id'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: Scaffold(body: Builder(builder: (context) {
          return TextButton(
            onPressed: () => showDepositPayoutDialog(context, asset),
            child: const Text('Buka'),
          );
        })),
      ),
    ));
    await tester.tap(find.text('Buka'));
    await tester.pumpAndSettle();
    expect(find.text('Bunga tidak dibayar'), findsNothing);
    await tester.tap(find.widgetWithText(
        OutlinedButton, 'Tanggal pencairan · ${Fmt.date(maturity)}'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('15'));
    final picker = tester.element(find.byType(DatePickerDialog));
    await tester.tap(find.text(MaterialLocalizations.of(picker).okButtonLabel));
    await tester.pumpAndSettle();

    final amount = find.descendant(
      of: find.widgetWithText(TextFormField, 'Dana aktual diterima'),
      matching: find.byType(EditableText),
    );
    final paid = find.widgetWithText(ChoiceChip, 'Bunga dibayar');
    final unpaid = find.widgetWithText(ChoiceChip, 'Bunga tidak dibayar');
    final estimated =
        terms.estimate(deposit.cost, early).value - creditedAmount;
    expect(tester.widget<ChoiceChip>(paid).selected, isTrue);
    expect(tester.widget<EditableText>(amount).controller.text,
        Fmt.groupInput(estimated));
    await tester.tap(unpaid);
    await tester.pumpAndSettle();
    expect(tester.widget<ChoiceChip>(unpaid).selected, isTrue);
    expect(tester.widget<EditableText>(amount).readOnly, isTrue);
    expect(tester.widget<EditableText>(amount).controller.text,
        Fmt.groupInput(deposit.cost));
    await tester.tap(paid);
    await tester.pumpAndSettle();
    expect(tester.widget<EditableText>(amount).readOnly, isFalse);
    expect(tester.widget<EditableText>(amount).controller.text,
        Fmt.groupInput(estimated));
  });

  testWidgets('percent broker fee appears in the buy preview and debit',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(395, 844);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final scope = await start(AppState(accounts: [account]));
    await tester.pumpWidget(UncontrolledProviderScope(
      container: scope,
      child: MaterialApp(
        locale: const Locale('id'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: Scaffold(body: Consumer(builder: (context, ref, _) {
          return TextButton(
            onPressed: () => showStockTradeDialog(
                context, ref, scope.read(appStateProvider).requireValue),
            child: const Text('Buka'),
          );
        })),
      ),
    ));
    await tester.tap(find.text('Buka'));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Nama saham'), 'Saham uji');
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Jumlah lot'), '1');
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Harga/lembar'), '10000');
    final percent = find.text('%');
    await tester.ensureVisible(percent);
    await tester.tap(percent);
    await tester.pumpAndSettle();
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Biaya broker'), '0,2');
    await tester.pumpAndSettle();
    final submit = find.widgetWithText(FilledButton, 'Beli');
    await tester.ensureVisible(submit);
    expect(find.text('Rp 1.002.000'), findsOneWidget);
    await tester.tap(submit);
    await tester.pumpAndSettle();
    final updated = scope.read(appStateProvider).requireValue;
    expect(updated.accounts.single.balance, 998000);
    expect(updated.transactions.single.investmentMovement!.fee, 2000);
  });
}
