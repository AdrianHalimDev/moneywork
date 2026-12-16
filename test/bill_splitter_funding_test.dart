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
import 'package:moneywork/screens/bill_splitter_screen.dart';
import 'package:moneywork/screens/receipt_assign_screen.dart';
import 'package:moneywork/services/bill_splitter.dart';
import 'package:moneywork/widgets/expense_funding_picker.dart';

import 'helpers.dart';

class _RecordingStorage extends InMemoryStorage {
  final savedReceivableCounts = <int>[];

  @override
  Future<void> save(AppState state) {
    savedReceivableCounts.add(state.receivables.length);
    return super.save(state);
  }
}

void main() {
  setUpAll(() => initializeDateFormatting('id_ID', null));

  final today = DateTime.now();
  const physicalCard = PhysicalCreditCard('physical-card',
      (name: 'Kartu Uji', design: CardDesign.slate, lastFour: '1234'));
  final initial = AppState(
    accounts: [
      Account(
          id: 'rdn',
          name: 'Rekening Saham',
          type: AccountType.rdn,
          balance: 2000000,
          createdAt: today),
      Account(
          id: 'bank',
          name: 'Bank Uji',
          type: AccountType.bank,
          balance: 500000,
          createdAt: today),
    ],
    debts: [
      Debt(
          id: 'group',
          name: 'Grup Uji',
          type: DebtType.creditCard,
          remaining: 0,
          createdAt: today,
          cardSettings: CreditCardSettings(
            limit: 1000000,
            closingDay: 15,
            dueDay: 25,
            openingBalance: 0,
            openingMonth: billingMonth(today),
            cards: const [physicalCard],
          )),
    ],
  );

  const pickerKey = ValueKey('split-bill-funding');
  const confirmKey = ValueKey('split-bill-confirm-save');

  test(
      'receivables-only rejects a partial batch and saves valid shares together',
      () async {
    final storage = _RecordingStorage();
    final container = ProviderContainer(overrides: [
      storageProvider.overrideWithValue(storage),
    ]);
    addTearDown(container.dispose);
    await container.read(appStateProvider.future);
    final controller = container.read(appStateProvider.notifier);
    expect(
        await controller.saveSplitBillReceivables(shares: [
          (name: 'Teman A', amount: 10000),
          (name: 'Teman B', amount: double.nan),
        ]),
        isNotNull);
    expect(container.read(appStateProvider).requireValue.receivables, isEmpty);
    expect(
        await controller.saveSplitBillReceivables(shares: [
          (name: 'Teman A', amount: 10000),
          (name: 'Teman B', amount: 20000),
        ]),
        isNull);
    await Future<void>.delayed(Duration.zero);
    expect(storage.savedReceivableCounts, [2]);
    expect((await storage.load()).totalReceivable, 30000);
  });

  Future<ProviderContainer> openFunding(WidgetTester tester,
      {bool includeUnnamed = false, bool receivablesOnly = false}) async {
    tester.view.physicalSize = const Size(400, 840);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final container = ProviderContainer(overrides: [
      storageProvider.overrideWithValue(InMemoryStorage(receivablesOnly
          ? initial.copyWith(accounts: [], debts: [])
          : initial)),
    ]);
    addTearDown(container.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        locale: const Locale('id'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
            builder: (context) => Scaffold(
                  body: TextButton(
                    onPressed: () => Navigator.push<void>(
                        context,
                        MaterialPageRoute(
                          builder: (_) => BillSplitterScreen(
                            initialPeople: [
                              PersonAssignment(name: 'Saya', items: const [
                                BillItem(name: 'Makan saya', price: 100000),
                              ]),
                              PersonAssignment(name: 'Teman', items: const [
                                BillItem(name: 'Makan teman', price: 200000),
                              ]),
                              if (includeUnnamed)
                                PersonAssignment(name: '', items: const [
                                  BillItem(name: 'Minuman', price: 50000),
                                ]),
                            ],
                            initialPpn: 0,
                          ),
                        )),
                    child: const Text('Buka Split Bill'),
                  ),
                )),
      ),
    ));
    await tester.tap(find.text('Buka Split Bill'));
    await tester.pumpAndSettle();
    await tester.tap(
        find.widgetWithText(FilterChip, 'Saya (tidak dipiutangkan)').first);
    await tester.pump();

    final save = find.widgetWithText(FilledButton, 'Simpan ke Piutang');
    await tester.scrollUntilVisible(save.hitTestable(), 200,
        scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(save);
    await tester.pumpAndSettle();
    await tester.tap(save);
    await tester.pumpAndSettle();
    return container;
  }

  Future<void> chooseCard(WidgetTester tester) async {
    final picker = find.byKey(pickerKey);
    expect(
        tester.widget<ExpenseFundingPicker>(picker).value?.account?.id, 'bank');
    await tester.tap(picker);
    await tester.pumpAndSettle();
    expect(find.textContaining('Rekening Saham'), findsNothing);
    await tester.tap(find.textContaining('Kartu Uji').last);
    await tester.pumpAndSettle();
  }

  testWidgets(
      'Split Bill charges the whole bill once and creates friend receivables',
      (tester) async {
    final container = await openFunding(tester);
    await chooseCard(tester);

    final sheet = find.byType(BottomSheet);
    Finder inSheet(String text) =>
        find.descendant(of: sheet, matching: find.text(text));
    expect(inSheet('Total belanja kartu'), findsOneWidget);
    expect(inSheet('Rp 300.000'), findsOneWidget);
    expect(inSheet('Total piutang dicatat'), findsOneWidget);
    expect(inSheet('Rp 200.000'), findsNWidgets(2));

    await tester.tap(find.byKey(confirmKey));
    await tester.pumpAndSettle();
    final saved = container.read(appStateProvider).requireValue;
    expect(saved.cardPurchases.single.principal, 300000);
    expect(saved.cardPurchases.single.physicalCardId, physicalCard.id);
    expect(saved.debts.single.remaining, 300000);
    expect(saved.receivables.single.personName, 'Teman');
    expect(saved.receivables.single.remaining, 200000);
    expect(saved.totalCash, initial.totalCash);
    expect(saved.transactions, isEmpty);
    expect(saved.netWorth, initial.netWorth - 100000);
  });

  testWidgets(
      'Split Bill saves a receivables-only confirmation once when tapped twice',
      (tester) async {
    final container = await openFunding(tester, receivablesOnly: true);
    final submit =
        tester.widget<FilledButton>(find.byKey(confirmKey)).onPressed!;
    submit();
    submit();
    await tester.pumpAndSettle();
    final saved = container.read(appStateProvider).requireValue;
    expect(saved.receivables.single.remaining, 200000);
    expect(saved.transactions, isEmpty);
    expect(find.byType(BillSplitterScreen), findsNothing);
  });

  testWidgets(
      'Split Bill prevents a card charge if a positive share is unnamed',
      (tester) async {
    final container = await openFunding(tester, includeUnnamed: true);
    await chooseCard(tester);

    expect(find.textContaining('Isi nama teman'), findsOneWidget);
    expect(
        tester.widget<FilledButton>(find.byKey(confirmKey)).onPressed, isNull);
    expect(
        container.read(appStateProvider).requireValue.cardPurchases, isEmpty);
  });
}
