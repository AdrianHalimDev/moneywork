import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moneywork/data/app_controller.dart';
import 'package:moneywork/data/app_state.dart';
import 'package:moneywork/models/account.dart';
import 'package:moneywork/models/debt.dart';
import 'package:moneywork/models/investment_movement.dart';
import 'package:moneywork/models/transaction.dart';
import 'package:moneywork/services/bank_statement_import_service.dart';

import 'helpers.dart';

void main() {
  final date = DateTime(2026, 10, 5);
  final debit = StatementTransactionDraft(
    date: date,
    type: TxType.expense,
    amount: 10000,
    note: 'Transfer pribadi',
    importKey: 'a' * 64,
  );
  final transfer = Transaction(
    id: 'transfer',
    type: TxType.transfer,
    amount: 10000,
    accountId: 'bank',
    toAccountId: 'wallet',
    date: date,
    note: 'Transfer pribadi',
  );
  final bank = Account(
    id: 'bank',
    name: 'Bank',
    type: AccountType.bank,
    balance: 60000,
    createdAt: date,
  );
  final wallet = Account(
    id: 'wallet',
    name: 'Wallet',
    type: AccountType.ewallet,
    balance: 40000,
    createdAt: date,
  );

  Future<ProviderContainer> mount(AppState state) async {
    final container = ProviderContainer(overrides: [
      storageProvider.overrideWithValue(InMemoryStorage(state)),
    ]);
    addTearDown(container.dispose);
    await container.read(appStateProvider.future);
    return container;
  }

  test('review lists near-date candidates and prioritizes the matching note',
      () {
    final candidate = transfer.copyWith(note: 'Other transfer');
    final sameLabel = transfer.copyWith(note: 'TRANSFER PRIBADI');
    final later = transfer.copyWith(date: date.add(const Duration(days: 2)));
    final tooFar = transfer.copyWith(date: date.add(const Duration(days: 8)));
    final wrongAmount = transfer.copyWith(amount: 10000.05);
    final checked = BankStatementImportService.reviewDuplicates(
      accountId: 'bank',
      imported: [debit],
      existing: [later, candidate, tooFar, sameLabel, wrongAmount],
    ).single;
    expect(checked.possibleDuplicate, isTrue);
    expect(checked.candidates, [sameLabel, candidate, later]);
  });

  test('matches each transfer leg independently and keeps both through edits',
      () async {
    final container = await mount(AppState(
      accounts: [bank, wallet],
      transactions: [transfer],
    ));
    final controller = container.read(appStateProvider.notifier);
    AppState state() => container.read(appStateProvider).requireValue;
    final credit = debit.copyWith(type: TxType.income, importKey: 'b' * 64);
    Future<StatementImportResult> match(
            String accountId, StatementTransactionDraft row) =>
        controller.importStatementTransactions(StatementImportApproval(
          accountId: accountId,
          rows: const [],
          applyToBalance: true,
          matches: [
            StatementImportMatch(
                draft: row, transaction: state().transactions.single)
          ],
        ));

    expect((await match('bank', debit)).matchedCount, 1);
    expect((await match('wallet', credit)).matchedCount, 1);
    expect((await match('wallet', credit)).skippedCount, 1);
    expect(state().accounts.map((a) => a.balance), [60000, 40000]);

    final error = await controller.updateTransaction(
      id: transfer.id,
      type: transfer.type,
      amount: transfer.amount,
      accountId: transfer.accountId,
      toAccountId: transfer.toAccountId,
      note: 'Description corrected',
    );
    expect(error, isNull);
    final restored = Transaction.fromJson(state().transactions.single.toJson());
    expect(restored.statementMatchKeys,
        {'bank': debit.importKey, 'wallet': credit.importKey});
    expect(state().accounts.map((a) => a.balance), [60000, 40000]);
  });

  test(
      'matching card repayment and deposit payout leaves financial data intact',
      () async {
    final payment = Transaction(
      id: 'payment',
      type: TxType.expense,
      amount: 10000,
      accountId: bank.id,
      date: date,
      linkedDebtId: 'card',
      cardInstallment: (purchaseId: 'purchase', index: 1),
      isCardPayment: true,
    );
    final payout = Transaction(
      id: 'payout',
      type: TxType.income,
      amount: 105000,
      accountId: bank.id,
      date: date,
      investmentMovement: const InvestmentMovement(
        kind: InvestmentMovementKind.depositPayout,
        investmentId: 'deposit',
        grossAmount: 100000,
        realizedResult: 5000,
      ),
    );
    final debt = Debt(
      id: 'card',
      name: 'Card',
      type: DebtType.creditCard,
      remaining: 30000,
      createdAt: date,
    );
    final container = await mount(AppState(
      accounts: [bank],
      transactions: [payment, payout],
      debts: [debt],
    ));
    final result = await container
        .read(appStateProvider.notifier)
        .importStatementTransactions(StatementImportApproval(
          accountId: bank.id,
          applyToBalance: true,
          rows: const [],
          matches: [
            StatementImportMatch(draft: debit, transaction: payment),
            StatementImportMatch(
              draft: debit.copyWith(
                  type: TxType.income, amount: 105000, importKey: 'b' * 64),
              transaction: payout,
            ),
          ],
        ));
    final state = container.read(appStateProvider).requireValue;
    expect(result.error, isNull);
    expect(result.matchedCount, 2);
    expect(state.accounts.single.balance, bank.balance);
    expect(state.debts.single, same(debt));
    expect(state.transactions, hasLength(2));
    expect(
        state.transactions
            .firstWhere((tx) => tx.id == 'payment')
            .cardInstallment,
        payment.cardInstallment);
    expect(
        state.transactions
            .firstWhere((tx) => tx.id == 'payout')
            .investmentMovement,
        same(payout.investmentMovement));
  });

  test('stale and repeated matches are rejected without applying new rows',
      () async {
    final container = await mount(
        AppState(accounts: [bank, wallet], transactions: [transfer]));
    final controller = container.read(appStateProvider.notifier);
    for (final matches in [
      [
        StatementImportMatch(
            draft: debit, transaction: transfer.copyWith(note: 'Old note'))
      ],
      [
        StatementImportMatch(draft: debit, transaction: transfer),
        StatementImportMatch(
            draft: debit.copyWith(importKey: 'b' * 64), transaction: transfer),
      ],
    ]) {
      final result =
          await controller.importStatementTransactions(StatementImportApproval(
        accountId: bank.id,
        applyToBalance: true,
        rows: [debit.copyWith(amount: 15000, importKey: 'c' * 64)],
        matches: matches,
      ));
      expect(result.error, isNotNull);
      final state = container.read(appStateProvider).requireValue;
      expect(state.transactions.single.statementMatchKeys, isEmpty);
      expect(state.accounts.first.balance, bank.balance);
    }
  });
}
