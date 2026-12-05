import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moneywork/data/app_controller.dart';
import 'package:moneywork/data/app_state.dart';
import 'package:moneywork/firebase/record_codec.dart';
import 'package:moneywork/models/account.dart';
import 'package:moneywork/models/recurring_transaction.dart';
import 'package:moneywork/models/transaction.dart';
import 'package:moneywork/models/wishlist_item.dart';
import 'package:moneywork/services/cash_flow_forecast_service.dart';

import 'helpers.dart';

void main() {
  final january = DateTime(2026, 1, 4);
  final february = DateTime(2026, 2, 4);
  final bank = Account(
    id: 'bank',
    name: 'Bank',
    type: AccountType.bank,
    balance: 1000,
    createdAt: january,
  );
  final recurring = RecurringTransaction(
    id: 'internet',
    label: 'Internet',
    type: TxType.expense,
    amount: 100,
    accountId: bank.id,
    dueDay: 7,
    createdAt: january,
  );
  final wish = WishlistItem(
    id: 'wish',
    name: 'Laptop',
    price: 300,
    createdAt: january,
  );

  Future<ProviderContainer> load(AppState seed) async {
    final container = ProviderContainer(overrides: [
      storageProvider.overrideWithValue(InMemoryStorage(seed)),
    ]);
    addTearDown(container.dispose);
    await container.read(appStateProvider.future);
    return container;
  }

  test('bulk recording uses a stable monthly ID and skips repeat runs',
      () async {
    final seed = AppState(accounts: [bank], recurring: [recurring]);
    final first = await load(seed);
    final second = await load(seed);
    final ctrl = first.read(appStateProvider.notifier);

    expect((await ctrl.runAllRecurring(date: january)).created, 1);
    final januaryId =
        first.read(appStateProvider).requireValue.transactions.single.id;
    final again = await ctrl.runAllRecurring(date: DateTime(2026, 1, 14));
    expect(again.created, 0);
    expect(again.alreadyRecorded, 1);
    expect(
        first.read(appStateProvider).requireValue.accounts.single.balance, 900);

    await second.read(appStateProvider.notifier).runAllRecurring(date: january);
    expect(second.read(appStateProvider).requireValue.transactions.single.id,
        januaryId);

    expect(
        await ctrl.recordRecurring(recurring.id,
            additional: true, date: january),
        isNull);
    expect((await ctrl.runAllRecurring(date: february)).created, 1);
    var state = first.read(appStateProvider).requireValue;
    expect(state.transactions.map((tx) => tx.id).toSet(), hasLength(3));
    expect(state.accounts.single.balance, 700);

    for (final tx in state.transactions.where((tx) => tx.date.month == 1)) {
      await ctrl.deleteTransaction(tx.id);
    }
    expect((await ctrl.runAllRecurring(date: january)).created, 1);
    state = first.read(appStateProvider).requireValue;
    expect(state.transactions.where((tx) => tx.date.month == 1).single.id,
        januaryId);
    expect(state.accounts.single.balance, 800);
  });

  test('legacy matching changes no balance and survives template edits',
      () async {
    final tx = Transaction(
      id: 'legacy',
      type: TxType.expense,
      amount: 100,
      accountId: bank.id,
      note: 'Internet',
      date: january,
    );
    final container = await load(AppState(
      accounts: [bank.copyWith(balance: 900)],
      transactions: [tx],
      recurring: [recurring],
    ));
    final ctrl = container.read(appStateProvider.notifier);
    final review = await ctrl.runAllRecurring(date: january);
    expect(review.created, 0);
    expect(review.needsReview, 1);
    expect(
        await ctrl.matchRecurringTransaction(recurring.id, tx.id,
            month: january),
        isNull);
    await ctrl.updateRecurring(
        recurring.copyWith(label: 'Internet rumah', amount: 200));

    final state = container.read(appStateProvider).requireValue;
    expect(state.accounts.single.balance, 900);
    expect(state.transactions.single.recurringId, recurring.id);
    expect((await ctrl.runAllRecurring(date: january)).alreadyRecorded, 1);
    final forecast =
        CashFlowForecastService.build(state, asOf: january, days: 10);
    expect(forecast.events, isEmpty);
    expect(forecast.matchedPostedCount, 1);
  });

  test('deleting a linked setoran reverses cash and automatic completion',
      () async {
    final container = await load(AppState(accounts: [bank], wishlist: [wish]));
    final ctrl = container.read(appStateProvider.notifier);
    expect(
        await ctrl.contributeToWish(wish.id, 100, accountId: bank.id), isNull);
    expect(
        await ctrl.contributeToWish(wish.id, 300, accountId: bank.id), isNull);

    final state = RecordCodec.decode(
        RecordCodec.encode(container.read(appStateProvider).requireValue));
    final firstSetoran =
        state.transactions.singleWhere((tx) => tx.amount == 100);
    expect(firstSetoran.linkedWishId, wish.id);
    expect(state.accounts.single.balance, 700);
    expect(state.wishlist.single.savedAmount, 300);
    expect(state.wishlist.single.purchasedAutomatically, isTrue);

    await ctrl.deleteTransaction(firstSetoran.id);
    final corrected = container.read(appStateProvider).requireValue;
    expect(corrected.accounts.single.balance, 800);
    expect(corrected.wishlist.single.savedAmount, 200);
    expect(corrected.wishlist.single.purchased, isFalse);
    expect(corrected.wishlist.single.purchasedAutomatically, isFalse);
  });

  test('legacy wishlist rollback requires the user to choose a matching target',
      () async {
    final tx = Transaction(
      id: 'savings',
      type: TxType.expense,
      amount: 100,
      accountId: bank.id,
      category: 'Nabung',
      note: wish.name,
      date: january,
    );
    final seed = AppState(
      accounts: [bank.copyWith(balance: 900)],
      wishlist: [wish.copyWith(savedAmount: 100, purchased: true)],
      transactions: [tx],
    );
    final ordinary = await load(seed);
    await ordinary.read(appStateProvider.notifier).deleteTransaction(tx.id);
    expect(
        ordinary
            .read(appStateProvider)
            .requireValue
            .wishlist
            .single
            .savedAmount,
        100);

    final confirmed = await load(seed);
    final ctrl = confirmed.read(appStateProvider.notifier);
    expect(ctrl.legacyWishlistMatches(tx).map((item) => item.id), [wish.id]);
    await expectLater(ctrl.deleteTransaction(tx.id, legacyWishId: 'missing'),
        throwsStateError);
    await ctrl.deleteTransaction(tx.id, legacyWishId: wish.id);
    final corrected = confirmed.read(appStateProvider).requireValue;
    expect(corrected.accounts.single.balance, 1000);
    expect(corrected.wishlist.single.savedAmount, 0);
    expect(corrected.wishlist.single.purchased, isTrue); // Origin is unknown.
  });
}
