import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:moneywork/data/app_controller.dart';
import 'package:moneywork/data/app_state.dart';
import 'package:moneywork/firebase/record_codec.dart';
import 'package:moneywork/models/account.dart';
import 'package:moneywork/models/credit_card.dart';
import 'package:moneywork/models/debt.dart';

import 'helpers.dart';

void main() {
  setUpAll(() => initializeDateFormatting('id_ID', null));
  final date = DateTime(2026, 1, 15);
  final group = Debt(
    id: 'group',
    name: 'Limit bersama',
    type: DebtType.creditCard,
    remaining: 0,
    createdAt: date,
    cardSettings: CreditCardSettings(
      limit: 1000000,
      closingDay: 20,
      dueDay: 5,
      openingBalance: 0,
      openingMonth: DateTime(2026, 1),
      cards: const [
        PhysicalCreditCard('card',
            (name: 'Kartu', design: CardDesign.slate, lastFour: '1234')),
      ],
    ),
  );
  final initial = AppState(debts: [
    group
  ], accounts: [
    Account(
        id: 'bank',
        name: 'Bank',
        type: AccountType.bank,
        balance: 500000,
        createdAt: date),
    Account(
        id: 'rdn',
        name: 'RDN',
        type: AccountType.rdn,
        balance: 2000000,
        createdAt: date),
  ]);

  Future<ProviderContainer> start() async {
    final scope = ProviderContainer(overrides: [
      storageProvider.overrideWithValue(InMemoryStorage(initial)),
    ]);
    addTearDown(scope.dispose);
    await scope.read(appStateProvider.future);
    return scope;
  }

  Future<String?> charge(AppController ctrl,
          {int amount = 300000, String card = 'card'}) =>
      ctrl.splitBillCardPayment(
        cardId: group.id,
        physicalCardId: card,
        amount: amount,
        shares: [
          (name: 'Teman A', amount: 150000),
          (name: 'Teman B', amount: 50000)
        ],
        ownerShare: 100000,
        date: date,
      );

  test('one card purchase funds the full bill and creates friend receivables',
      () async {
    final scope = await start();
    expect(await charge(scope.read(appStateProvider.notifier)), isNull);
    final state = scope.read(appStateProvider).requireValue;
    final purchase = state.cardPurchases.single;
    expect(purchase.principal, 300000);
    expect(purchase.physicalCardId, 'card');
    expect(purchase.firstBill, DateTime(2026, 2));
    expect(state.totalCash, initial.totalCash);
    expect(state.transactions, isEmpty);
    expect(state.debts.single.remaining, 300000);
    expect(state.totalReceivable, 200000);
    expect(state.netWorth, initial.netWorth - 100000);
    expect(state.receivables.map((item) => item.linkedCardPurchaseId),
        [purchase.id, purchase.id]);
    final restored = RecordCodec.decode(RecordCodec.encode(state));
    expect(restored.receivables.map((item) => item.linkedCardPurchaseId),
        [purchase.id, purchase.id]);
    expect(restored.netWorth, state.netWorth);
  });

  test('rejects a non-reconciled or invalid source before changing the ledger',
      () async {
    final scope = await start();
    final ctrl = scope.read(appStateProvider.notifier);
    expect(await charge(ctrl, amount: 320000), isNotNull);
    expect(await charge(ctrl, card: 'moved'), isNotNull);
    expect(
        await ctrl.splitBillPayment(
          fundingAccountId: 'rdn',
          shares: [(name: 'Teman A', amount: 200000)],
          ownerShare: 100000,
        ),
        isNotNull);
    final state = scope.read(appStateProvider).requireValue;
    expect(state.cardPurchases, isEmpty);
    expect(state.receivables, isEmpty);
    expect(state.netWorth, initial.netWorth);
  });

  test(
      'deleting an unpaid card charge removes its claims after undoing collections',
      () async {
    final scope = await start();
    final ctrl = scope.read(appStateProvider.notifier);
    AppState state() => scope.read(appStateProvider).requireValue;
    expect(await charge(ctrl), isNull);
    final purchase = state().cardPurchases.single;
    expect(
        await ctrl.collectReceivable(
            receivableId: state().receivables.first.id,
            accountId: 'bank',
            amount: 50000,
            date: date),
        isNull);
    expect(await ctrl.deleteCardPurchase(purchase), isNotNull);
    expect(state().totalCash, initial.totalCash + 50000);
    await ctrl.deleteTransaction(state().transactions.single.id);
    expect(await ctrl.deleteCardPurchase(purchase), isNull);
    expect(state().cardPurchases, isEmpty);
    expect(state().receivables, isEmpty);
    expect(state().debts.single.remaining, 0);
    expect(state().netWorth, initial.netWorth);
  });

  test('removing a card group keeps the receivable history independently',
      () async {
    final scope = await start();
    final ctrl = scope.read(appStateProvider.notifier);
    AppState state() => scope.read(appStateProvider).requireValue;
    expect(await charge(ctrl), isNull);
    expect(await ctrl.deleteCreditCardGroup(state().debts.single), isTrue);
    expect(state().cardPurchases, isEmpty);
    expect(state().debts, isEmpty);
    expect(state().totalReceivable, 200000);
    expect(
        state().receivables.every((item) => item.linkedCardPurchaseId == null),
        isTrue);
  });
}
