import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moneywork/data/app_controller.dart';
import 'package:moneywork/data/app_state.dart';
import 'package:moneywork/firebase/record_codec.dart';
import 'package:moneywork/models/account.dart';
import 'package:moneywork/models/investment.dart';
import 'package:moneywork/models/transaction.dart';
import 'package:moneywork/widgets/sync_on_resume.dart';

import 'helpers.dart';

void main() {
  final jan31 = DateTime(2026, 1, 31);
  final feb28 = DateTime(2026, 2, 28);
  final mar31 = DateTime(2026, 3, 31);
  final apr30 = DateTime(2026, 4, 30);
  const principal = 10000000.0;
  const firstNetInterest = 30685.0;
  final bank = Account(
    id: 'bank',
    name: 'Bank',
    type: AccountType.bank,
    balance: 2000000,
    createdAt: jan31,
  );

  Investment deposit({
    DepositRenewalMode? mode,
    DateTime? maturity,
    bool monthlyInterest = false,
    int? tenorMonths,
  }) {
    final payoutAccountId = switch (mode) {
      DepositRenewalMode.nonAro || DepositRenewalMode.aro => bank.id,
      _ => null,
    };
    return Investment(
      id: 'deposit',
      name: 'Deposito uji',
      type: InvestmentType.deposit,
      quantity: 1,
      buyPrice: principal,
      currentPrice: principal,
      updatedAt: jan31,
      deposit: DepositTerms(
        startDate: jan31,
        maturityDate: maturity ?? feb28,
        annualRate: 5,
        taxRate: 20,
        renewalMode: mode,
        payoutAccountId: payoutAccountId,
        tenorMonths: tenorMonths,
        monthlyInterest: monthlyInterest,
      ),
    );
  }

  Future<ProviderContainer> start(Investment investment,
      {Account? account, List<Transaction> transactions = const []}) async {
    final container = ProviderContainer(overrides: [
      storageProvider.overrideWithValue(InMemoryStorage(AppState(
        accounts: [account ?? bank],
        investments: [investment],
        transactions: transactions,
      ))),
    ]);
    addTearDown(container.dispose);
    await container.read(appStateProvider.future);
    return container;
  }

  AppState state(ProviderContainer container) =>
      container.read(appStateProvider).requireValue;

  test('manual deposits stay active and unposted after maturity', () async {
    final scope = await start(deposit());
    final controller = scope.read(appStateProvider.notifier);

    expect(await controller.processDueDeposits(now: mar31), 0);
    expect(state(scope).accounts.single.balance, bank.balance);
    expect(state(scope).transactions, isEmpty);
    expect(state(scope).orderedInvestments.single.valueOn(mar31),
        principal + firstNetInterest);
  });

  test('Non-ARO records one dated payout and removes the active value',
      () async {
    final scope = await start(deposit(mode: DepositRenewalMode.nonAro));
    final controller = scope.read(appStateProvider.notifier);

    expect(await controller.processDueDeposits(now: jan31), 0);
    expect(await controller.processDueDeposits(now: mar31), 1);
    expect(await controller.processDueDeposits(now: mar31), 0);
    final recorded = state(scope);
    final payout = recorded.transactions.single;
    expect(payout.type, TxType.income);
    expect(payout.date, feb28);
    expect(payout.amount, principal + firstNetInterest);
    expect(recorded.accounts.single.balance, bank.balance + payout.amount);
    expect(recorded.orderedInvestments, isEmpty);
    expect(recorded.totalInvestment, 0);
    expect(recorded.netWorth, bank.balance + payout.amount);
    expect(
        recorded.investments.single.deposit!.payout!.transactionId, payout.id);
    expect(recorded.investments.single.deposit!.payout!.isEstimated, isTrue);

    final restored = RecordCodec.decode(RecordCodec.encode(recorded));
    expect(restored.transactions.single.id, payout.id);
    expect(restored.investments.single.isRedeemed, isTrue);
    expect(restored.netWorth, recorded.netWorth);

    await controller.undoDepositPayout(recorded.investments.single.id);
    expect(state(scope).accounts.single.balance, bank.balance);
    expect(state(scope).investments.single.deposit!.renewalMode, isNull);
    expect(await controller.processDueDeposits(now: mar31), 0);
  });

  test('ARO renews principal and independently produces the same receipt ID',
      () async {
    final investment = deposit(mode: DepositRenewalMode.aro, tenorMonths: 1);
    final phone = await start(investment);
    final web = await start(investment);

    final phoneController = phone.read(appStateProvider.notifier);
    final posted = await Future.wait([
      phoneController.processDueDeposits(now: feb28),
      phoneController.processDueDeposits(now: feb28),
      web.read(appStateProvider.notifier).processDueDeposits(now: feb28),
    ]);

    expect(posted, [1, 0, 1]);
    final phoneState = state(phone);
    final webState = state(web);
    final renewed = phoneState.orderedInvestments.single;
    expect(renewed.cost, principal);
    expect(renewed.deposit!.startDate, feb28);
    expect(renewed.deposit!.maturityDate, mar31);
    expect(renewed.valueOn(feb28), principal);
    expect(phoneState.accounts.single.balance, bank.balance + firstNetInterest);
    expect(phoneState.transactions.single.amount, firstNetInterest);
    expect(phoneState.transactions.single.id, webState.transactions.single.id);
    expect(renewed.deposit!.events.single.transactionId,
        phoneState.transactions.single.id);
    final restored = RecordCodec.decode(RecordCodec.encode(phoneState));
    expect(restored.investments.single.deposit!.maturityDate, mar31);
    expect(restored.transactions.single.amount, firstNetInterest);
  });

  test('ARO+ catches up whole terms and compounds net interest only', () async {
    final scope =
        await start(deposit(mode: DepositRenewalMode.aroPlus, tenorMonths: 1));
    final controller = scope.read(appStateProvider.notifier);

    expect(await controller.processDueDeposits(now: mar31), 2);
    expect(await controller.processDueDeposits(now: mar31), 0);
    final recorded = state(scope);
    final renewed = recorded.orderedInvestments.single;
    expect(renewed.deposit!.startDate, mar31);
    expect(renewed.deposit!.maturityDate, apr30);
    expect(renewed.cost, principal + firstNetInterest + 34077);
    expect(renewed.deposit!.events.map((event) => event.date), [feb28, mar31]);
    expect(recorded.accounts.single.balance, bank.balance);
    expect(recorded.transactions, isEmpty);
  });

  test('early no-interest redemption uses the exact renewed principal',
      () async {
    const fractionalPart = 0.125;
    final scope = await start(
      deposit(mode: DepositRenewalMode.aroPlus, tenorMonths: 1)
          .copyWith(buyPrice: principal + fractionalPart),
    );
    final controller = scope.read(appStateProvider.notifier);
    expect(await controller.processDueDeposits(now: feb28), 1);
    final renewed = state(scope).investments.single;
    final early = DateTime(2026, 3, 15);
    expect(renewed.cost, principal + firstNetInterest + fractionalPart);
    expect(renewed.valueOn(early), greaterThan(renewed.cost));

    Future<String?> redeem(double amount) => controller.redeemDeposit(
          investmentId: renewed.id,
          accountId: bank.id,
          date: early,
          amount: amount,
          includeEarlyInterest: false,
        );

    expect(await redeem(renewed.valueOn(early)), isNotNull);
    expect(state(scope).transactions, isEmpty);
    expect(state(scope).accounts.single.balance, bank.balance);

    expect(await redeem(renewed.cost), isNull);
    final redeemed = state(scope);
    final payout = redeemed.transactions.single;
    expect(payout.investmentMovement!.realizedResult, 0);
    expect(payout.amount, renewed.cost);
    expect(redeemed.accounts.single.balance, bank.balance + renewed.cost);
    expect(redeemed.investments.single.deposit!.payout!.amount, renewed.cost);
  });

  test(
      'monthly ARO credits each interval without counting credited interest twice',
      () async {
    final scope = await start(deposit(
      mode: DepositRenewalMode.aro,
      maturity: apr30,
      monthlyInterest: true,
      tenorMonths: 3,
    ));
    final controller = scope.read(appStateProvider.notifier);

    expect(await controller.processDueDeposits(now: feb28), 1);
    expect(state(scope).investments.single.deposit!.maturityDate, apr30);
    expect(state(scope).investments.single.valueOn(feb28), principal);
    expect(
        state(scope).accounts.single.balance, bank.balance + firstNetInterest);
    final firstId = state(scope).transactions.single.id;
    expect(await controller.correctDepositReceipt(firstId, 30000), isNull);
    final firstEvent = state(scope).investments.single.deposit!.events.single;
    expect(firstEvent.interest, 30000);
    expect(firstEvent.isEstimated, isFalse);
    expect(state(scope).investments.single.valueOn(feb28), principal);

    expect(await controller.processDueDeposits(now: apr30), 2);
    expect(await controller.processDueDeposits(now: apr30), 0);
    final recorded = state(scope);
    expect(recorded.transactions.map((tx) => tx.date), [apr30, mar31, feb28]);
    expect(recorded.transactions.map((tx) => tx.amount), [32876, 33973, 30000]);
    expect(recorded.accounts.single.balance, bank.balance + 96849);
    expect(recorded.investments.single.cost, principal);
    expect(recorded.investments.single.deposit!.maturityDate,
        DateTime(2026, 7, 31));
  });

  test('a due cash receipt waits until its payout account is active', () async {
    final scope = await start(
      deposit(mode: DepositRenewalMode.nonAro),
      account: bank.copyWith(archived: true, balance: 0),
    );
    final controller = scope.read(appStateProvider.notifier);

    expect(await controller.processDueDeposits(now: mar31), 0);
    expect(state(scope).transactions, isEmpty);
    expect(state(scope).investments.single.isRedeemed, isFalse);
    await controller.setAccountArchived(bank.id, false);
    expect(await controller.processDueDeposits(now: mar31), 1);
    expect(state(scope).accounts.single.balance, principal + firstNetInterest);
  });

  test('auto payout uses the uniquely identified receipt already in history',
      () async {
    final priorReceipt = Transaction(
      id: 'statement-receipt',
      type: TxType.income,
      amount: principal + firstNetInterest,
      accountId: bank.id,
      date: feb28,
      note: 'Pencairan Deposito uji',
      statementImportKey: 'example',
    );
    final scope = await start(
      deposit(mode: DepositRenewalMode.nonAro),
      account: bank.copyWith(balance: bank.balance + priorReceipt.amount),
      transactions: [priorReceipt],
    );
    final controller = scope.read(appStateProvider.notifier);

    expect(await controller.processDueDeposits(now: mar31), 1);
    final recorded = state(scope);
    expect(recorded.transactions.single.id, priorReceipt.id);
    expect(
        recorded.accounts.single.balance, bank.balance + priorReceipt.amount);
    final payout = recorded.investments.single.deposit!.payout!;
    expect(payout.transactionId, priorReceipt.id);
    expect(payout.isEstimated, isFalse);
  });

  test('ambiguous prior deposit receipts wait without adding cash entries',
      () async {
    final receipts = [
      for (final id in ['first', 'second'])
        Transaction(
          id: id,
          type: TxType.income,
          amount: principal + firstNetInterest,
          accountId: bank.id,
          date: feb28,
          category: 'Bunga deposito',
        ),
    ];
    final balance = bank.balance + 2 * receipts.first.amount;
    final scope = await start(
      deposit(mode: DepositRenewalMode.nonAro),
      account: bank.copyWith(balance: balance),
      transactions: receipts,
    );
    final controller = scope.read(appStateProvider.notifier);

    expect(await controller.processDueDeposits(now: mar31), 0);
    expect(state(scope).transactions.map((tx) => tx.id),
        unorderedEquals(receipts.map((tx) => tx.id)));
    expect(state(scope).accounts.single.balance, balance);
    expect(state(scope).orderedInvestments.single.isRedeemed, isFalse);
  });

  test(
      'correcting a projected payout updates cash and linked realized interest',
      () async {
    final scope = await start(deposit(mode: DepositRenewalMode.nonAro));
    final controller = scope.read(appStateProvider.notifier);
    expect(await controller.processDueDeposits(now: mar31), 1);
    final id = state(scope).transactions.single.id;
    const actual = principal + 30000;

    expect(await controller.correctDepositReceipt(id, actual), isNull);
    final recorded = state(scope);
    final payout = recorded.investments.single.deposit!.payout!;
    expect(payout.amount, actual);
    expect(payout.isEstimated, isFalse);
    expect(recorded.accounts.single.balance, bank.balance + actual);
    expect(recorded.transactions.single.amount, actual);
    expect(
        recorded.transactions.single.investmentMovement!.realizedResult, 30000);
    expect(await controller.processDueDeposits(now: mar31), 0);
  });

  testWidgets('opening the app records an already-due automatic deposit',
      (tester) async {
    final opened = DateTime(2020, 3, 1);
    final due = DateTime(2020, 3, 31);
    final oldAccount = Account(
      id: bank.id,
      name: bank.name,
      type: bank.type,
      balance: bank.balance,
      createdAt: opened,
    );
    final scope = await start(
      deposit(mode: DepositRenewalMode.nonAro).copyWith(
        deposit: DepositTerms(
          startDate: opened,
          maturityDate: due,
          annualRate: 5,
          taxRate: 20,
          renewalMode: DepositRenewalMode.nonAro,
          payoutAccountId: oldAccount.id,
        ),
        updatedAt: opened,
      ),
      account: oldAccount,
    );
    expect(state(scope).transactions, isEmpty);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: scope,
      child: const SyncOnResume(child: SizedBox.shrink()),
    ));
    await tester.pumpAndSettle();

    expect(state(scope).transactions.single.amount, principal + 32877);
    expect(state(scope).transactions.single.date, due);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
