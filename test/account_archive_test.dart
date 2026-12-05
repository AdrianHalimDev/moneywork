import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moneywork/data/app_controller.dart';
import 'package:moneywork/data/app_state.dart';
import 'package:moneywork/firebase/record_codec.dart';
import 'package:moneywork/models/account.dart';
import 'package:moneywork/models/transaction.dart';

import 'helpers.dart';

Account _account(String id, {double balance = 0, bool archived = false}) =>
    Account(
      id: id,
      name: id,
      type: AccountType.bank,
      balance: balance,
      archived: archived,
      createdAt: DateTime(2026, 10),
    );

void main() {
  test('archived account status round-trips and is excluded from totals', () {
    final state = AppState(accounts: [
      _account('active', balance: 24000),
      _account('archived', archived: true, balance: 2000),
    ]);
    final restored = RecordCodec.decode(RecordCodec.encode(state));
    expect(restored.orderedAccounts.single.id, 'active');
    expect(restored.archivedAccounts.single.id, 'archived');
    expect(restored.netWorth, 24000);
    expect(Account.fromJson(_account('old').toJson()).archived, isFalse);
  });

  test('archives only empty accounts without changing transfers or ordering',
      () async {
    final transfer = Transaction(
      id: 'transfer',
      type: TxType.transfer,
      amount: 10000,
      accountId: 'old',
      toAccountId: 'active',
      date: DateTime(2026, 10, 2),
    );
    final container = ProviderContainer(overrides: [
      storageProvider.overrideWithValue(InMemoryStorage(AppState(
        accounts: [
          _account('empty'),
          _account('old'),
          _account('active', balance: 20000),
        ],
        accountOrder: const ['active', 'old', 'empty'],
        transactions: [transfer],
      )))
    ]);
    addTearDown(container.dispose);
    await container.read(appStateProvider.future);
    final controller = container.read(appStateProvider.notifier);
    AppState state() => container.read(appStateProvider).requireValue;

    await expectLater(
        controller.setAccountArchived('active', true), throwsStateError);
    await controller.setAccountArchived('old', true);
    await expectLater(controller.deleteAccount('old'), throwsStateError);
    await expectLater(
        controller.deleteTransaction('transfer'), throwsStateError);
    expect(
        await controller.addTransaction(
            type: TxType.income, amount: 1000, accountId: 'old'),
        isNotNull);
    expect(
        await controller.addTransaction(
          type: TxType.transfer,
          amount: 1000,
          accountId: 'active',
          toAccountId: 'old',
        ),
        isNotNull);

    expect(state().transactions, [transfer]);
    expect(state().totalCash, 20000);
    await controller.setAccountOrder(['empty', 'active']);
    await controller.setAccountArchived('old', false);
    expect(
        state().orderedAccounts.map((a) => a.id), ['empty', 'old', 'active']);
    await controller.deleteAccount('empty');
    expect(state().orderedAccounts.map((a) => a.id), ['old', 'active']);
  });
}
