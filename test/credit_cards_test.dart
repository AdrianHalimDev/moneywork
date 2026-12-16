import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:moneywork/data/app_controller.dart';
import 'package:moneywork/data/app_state.dart';
import 'package:moneywork/firebase/record_codec.dart';
import 'package:moneywork/l10n/app_localizations.dart';
import 'package:moneywork/models/account.dart';
import 'package:moneywork/models/credit_card.dart';
import 'package:moneywork/models/credit_card_catalog.dart';
import 'package:moneywork/models/debt.dart';
import 'package:moneywork/models/transaction.dart';
import 'package:moneywork/screens/accounts_screen.dart';
import 'package:moneywork/screens/credit_cards_screen.dart';
import 'package:moneywork/widgets/credit_card_artwork.dart';
import 'package:moneywork/screens/tagihan_screen.dart';
import 'package:moneywork/services/cash_flow_forecast_service.dart';
import 'package:moneywork/widgets/institution_logo.dart';

import 'helpers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => initializeDateFormatting('id_ID', null));

  test('catalog designs are unique, bundled, and keep the original BCA IDs',
      () async {
    expect(creditCardProductsById.length, creditCardProducts.length);
    expect(creditCardProducts.map((product) => product.asset).toSet(),
        hasLength(creditCardProducts.length));
    for (final id in [CardDesign.bcaEveryday.id, CardDesign.bcaVisaBatman.id]) {
      expect(creditCardProductsById[id]!.issuer, 'BCA');
    }
    for (final product in creditCardProducts) {
      expect(
          (await rootBundle.load(product.asset)).lengthInBytes, greaterThan(0));
    }
  });

  testWidgets('searches the catalog and uses the chosen issuer for a new group',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 840);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final scope = ProviderContainer(overrides: [
      storageProvider.overrideWithValue(InMemoryStorage()),
    ]);
    addTearDown(scope.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: scope,
      child: const MaterialApp(
        locale: Locale('id'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: CreditCardsPage(),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Tambah kartu'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('credit-card-design-picker')));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.widgetWithText(TextField, 'Cari bank atau nama kartu'),
        'tokopedia bri');
    await tester.pumpAndSettle();
    expect(find.text('Tokopedia Card'), findsOneWidget);
    expect(find.text('Visa Batman'), findsNothing);
    await tester.tap(find.text('Tokopedia Card'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Simpan'));
    await tester.pumpAndSettle();
    expect(find.text('Buat grup limit baru'), findsOneWidget);
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Limit bersama'), '5000000');
    await tester.tap(find.text('Simpan'));
    await tester.pumpAndSettle();
    final group = scope.read(appStateProvider).requireValue.debts.single;
    expect(group.name, 'BRI');
    expect(group.cardSettings!.cards.single.identity.design.id,
        'bri-tokopedia-card');
    expect(find.text('BRI Tokopedia Card'), findsOneWidget);
    expect(find.text('Ilustrasi produk'), findsNothing);

    final deleteGroup = find.byTooltip('Hapus grup limit');
    final dialog = find.byType(AlertDialog);
    await tester.tap(deleteGroup);
    await tester.pumpAndSettle();
    expect(find.text('Hapus grup limit ini?'), findsOneWidget);
    final labels = MaterialLocalizations.of(tester.element(dialog));
    await tester.tap(find.widgetWithText(TextButton, labels.cancelButtonLabel));
    await tester.pumpAndSettle();
    expect(scope.read(appStateProvider).requireValue.debts, hasLength(1));

    await tester.tap(find.text('BRI'));
    await tester.pumpAndSettle();
    await tester.tap(deleteGroup);
    await tester.pumpAndSettle();
    expect(find.textContaining('Semua kartu dan saldo awal'), findsOneWidget);
    await tester
        .tap(find.descendant(of: dialog, matching: find.byType(FilledButton)));
    await tester.pumpAndSettle();
    expect(scope.read(appStateProvider).requireValue.debts, isEmpty);
    expect(find.byType(CreditCardsPage), findsOneWidget);
    expect(find.text('BRI Tokopedia Card'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  test('billing follows closing date, due month and short months', () {
    final card = CreditCardSettings(
      limit: 3000000,
      closingDay: 20,
      dueDay: 5,
      openingBalance: 0,
      openingMonth: DateTime(2026, 12),
    );
    expect(
        card.firstBillFor(DateTime(2026, 11, 20, 23, 59)), DateTime(2026, 12));
    expect(card.firstBillFor(DateTime(2026, 11, 21)), DateTime(2027, 1));
    expect(card.closingDate(DateTime(2027, 1)), DateTime(2026, 12, 20));
    final shortMonth = CreditCardSettings(
      limit: 3000000,
      closingDay: 30,
      dueDay: 31,
      openingBalance: 0,
      openingMonth: DateTime(2027, 2),
    );
    expect(shortMonth.closingDate(DateTime(2027, 2)), DateTime(2027, 2, 28));
    expect(shortMonth.dueDate(DateTime(2027, 2)), DateTime(2027, 2, 28));
    expect(shortMonth.firstBillFor(DateTime(2027, 2, 28)), DateTime(2027, 2));
  });

  test('reconciles the BCA cycle and excludes items posted after closing', () {
    final settings = CreditCardSettings(
      limit: 5000000,
      closingDay: 16,
      dueDay: 2,
      openingBalance: 810498,
      openingMonth: DateTime(2026, 11),
    );
    final december = DateTime(2026, 12);
    final finalTwoInstallments = CardPurchase(
      id: 'plan',
      cardId: 'bca',
      merchant: 'Cicilan',
      principal: 554990,
      date: DateTime(2026, 11, 12),
      firstBill: december,
      installments: 2,
      installmentAmount: 277498,
      paidBeforeTracking: 10,
    );
    final latePosting = CardPurchase(
      id: 'late',
      cardId: 'bca',
      merchant: 'Belanja',
      principal: 25000,
      date: DateTime(2026, 11, 16),
      postingDate: DateTime(2026, 11, 17),
      firstBill: settings.firstBillFor(DateTime(2026, 11, 17)),
    );
    Transaction payment(String id, double amount, DateTime date) => Transaction(
        id: id,
        type: TxType.expense,
        amount: amount,
        accountId: 'bank',
        date: date);
    final payments = [
      payment('visa', 533000, DateTime(2026, 10, 28)),
      payment('everyday', 277498, DateTime(2026, 10, 28)),
      payment('after-close', 100000, DateTime(2026, 11, 18)),
    ];
    final billing =
        CardBilling(settings, [finalTwoInstallments, latePosting], 479990);
    final statement = billing.statementFor(december, payments);
    expect(settings.closingDate(december), DateTime(2026, 11, 16));
    expect(settings.dueDate(december), DateTime(2026, 12, 2));
    expect(statement.previous, 810498);
    expect(statement.payments, 810498);
    expect(statement.charges, 277498);
    expect(statement.bill, 277498);
    expect(statement.futureInstallments, 277492);
    expect(statement.availableLimit, 4445010);
    expect(billing.statementLinesFor(december).single.purchase?.id, 'plan');
    expect(
        billing.statementLinesFor(DateTime(2027, 1)).map((row) => row.amount),
        unorderedEquals([277492.0, 25000.0]));
    expect(finalTwoInstallments.installmentNumber(0), 11);
    expect(finalTwoInstallments.installmentTotal, 12);
    expect(billing.dueThrough(december), 177498);
    expect(billing.statementFor(DateTime(2027, 1), payments).bill, 479990);
    expect(CardPurchase.fromJson(finalTwoInstallments.toJson()).chargeAt(1),
        277492);
    expect(CardPurchase.fromJson(latePosting.toJson()).bookedOn,
        DateTime(2026, 11, 17));
  });

  test('installment payments keep their exact slot across other payments',
      () async {
    final now = DateTime.now();
    final started = DateTime(now.year, now.month - 2, 1);
    final bank = Account(
        id: 'bank',
        name: 'Bank',
        type: AccountType.bank,
        balance: 1000000,
        createdAt: started);
    final scope = ProviderContainer(overrides: [
      storageProvider
          .overrideWithValue(InMemoryStorage(AppState(accounts: [bank]))),
    ]);
    addTearDown(scope.dispose);
    await scope.read(appStateProvider.future);
    final controller = scope.read(appStateProvider.notifier);
    AppState state() => scope.read(appStateProvider).requireValue;
    expect(
        await controller.configureCreditCard(
            name: 'BCA', limit: 5000000, closingDay: 16, dueDay: 2),
        isNull);
    final group = state().debts.single;
    final billMonth = group.cardSettings!.firstBillFor(started);
    expect(
        await controller.saveCardPurchase(
            cardId: group.id,
            merchant: 'Belanja reguler',
            amount: 200000,
            date: DateTime(started.year, started.month - 1, 1)),
        isNull);
    expect(
        await controller.saveCardPurchase(
            cardId: group.id,
            merchant: 'Cicilan lama',
            amount: 554990,
            date: started,
            plan: (
              count: 2,
              fee: 0,
              firstBill: billMonth,
              paidBeforeTracking: 10,
              installmentAmount: 277498,
            )),
        isNull);
    final plan = state().cardPurchases.singleWhere((row) => row.isInstallment);
    final first = (purchaseId: plan.id, index: 0);
    final second = (purchaseId: plan.id, index: 1);
    CardBilling billing() => CardBilling(group.cardSettings!,
        state().purchasesFor(group.id), state().debts.single.remaining,
        payments: state().paymentsFor(group.id));
    Future<String?> pay(double amount, {CardInstallmentTarget? target}) =>
        controller.payDebt(
            debtId: group.id,
            accountId: bank.id,
            amount: amount,
            date: started,
            installment: target);
    expect(billing().progressFor(plan).paid, 10);
    expect(await pay(100000, target: first), isNull);
    expect(billing().progressFor(plan).nextAmount, 177498);
    expect(await pay(177499, target: first), isNotNull);
    expect(await pay(200000), isNull);
    final general =
        state().transactions.singleWhere((tx) => tx.cardInstallment == null);
    expect(billing().progressFor(plan).nextAmount, 177498);
    expect(await pay(177498, target: first), isNull);
    expect(billing().progressFor(plan).paid, 11);
    expect(billing().progressFor(plan).next?.index, 1);
    expect(billing().progressFor(plan).nextAmount, 277492);
    expect(await pay(277492, target: second), isNull);
    expect(billing().progressFor(plan).paid, 12);
    await controller.deleteTransaction(general.id);
    expect(billing().progressFor(plan).paid, 12);
    expect(billing().progressFor(plan).next, isNull);
    expect(billing().dueThrough(billMonth), 200000);
    final snapshot =
        billing().statementFor(billMonth, state().paymentsFor(group.id));
    expect(snapshot.bill, 200000);
    expect(snapshot.advancePayments, 277492);
    expect(snapshot.futureInstallments, 0);
    final records = RecordCodec.encode(state());
    final persisted = RecordCodec.decode(records)
        .transactions
        .singleWhere((tx) => tx.cardInstallment == second);
    expect(persisted.amount, 277492);
    expect(
        RecordCodec.affectedCardKeys(
            records, records, ['transactions/${persisted.id}']),
        {'debts/${group.id}'});
    await controller.deleteTransaction(persisted.id);
    expect(billing().progressFor(plan).paid, 11);
    expect(billing().progressFor(plan).next?.index, 1);
    expect(billing().progressFor(plan).nextAmount, 277492);
  });

  test('forecast counts only the unpaid scheduled installment on each due date',
      () {
    final settings = CreditCardSettings(
      limit: 3000000,
      closingDay: 20,
      dueDay: 5,
      openingBalance: 50000,
      openingMonth: DateTime(2026, 11),
    );
    final card = Debt(
        id: 'card',
        name: 'Kartu BCA',
        type: DebtType.creditCard,
        remaining: 302000,
        createdAt: DateTime(2026, 11),
        cardSettings: settings);
    final purchase = CardPurchase(
        id: 'purchase',
        cardId: card.id,
        merchant: 'Toko',
        principal: 320000,
        fee: 10001,
        date: DateTime(2026, 11, 11),
        firstBill: DateTime(2026, 12),
        installments: 3);
    final billing = CardBilling(settings, [purchase], card.remaining);
    expect(billing.dueThrough(DateTime(2026, 12)), 82000);
    expect(billing.paidIn(DateTime(2026, 12)), 28001);
    expect(billing.dueThrough(DateTime(2027, 1)), 192000);
    expect(billing.dueThrough(DateTime(2027, 2)), 302000);
    final forecast = CashFlowForecastService.build(
      AppState(debts: [card], cardPurchases: [purchase]),
      asOf: DateTime(2026, 12, 2),
      days: 40,
    );
    expect(forecast.events.map((event) => event.date), [
      DateTime(2026, 12, 5),
      DateTime(2027, 1, 5),
    ]);
    expect(forecast.events.map((event) => event.amount), [82000, 110000]);
  });

  test(
      'converting a legacy card preserves debt, schedules fees once and reverses payments',
      () async {
    final day = DateTime.now();
    final legacy = Debt(
        id: 'card',
        name: 'BCA',
        type: DebtType.creditCard,
        remaining: 100000,
        monthlyPayment: 25000,
        dueDate: day,
        createdAt: day);
    final bank = Account(
        id: 'bank',
        name: 'Gaji',
        type: AccountType.bank,
        institutionId: 'bca',
        balance: 1000000,
        createdAt: day);
    final backend =
        InMemoryStorage(AppState(debts: [legacy], accounts: [bank]));
    final container = ProviderContainer(
        overrides: [storageProvider.overrideWithValue(backend)]);
    addTearDown(container.dispose);
    await container.read(appStateProvider.future);
    final controller = container.read(appStateProvider.notifier);
    AppState state() => container.read(appStateProvider).requireValue;

    expect(
        await controller.configureCreditCard(
            id: legacy.id,
            name: legacy.name,
            limit: 1000000,
            closingDay: 20,
            dueDay: 5),
        isNull);
    expect(state().debts.single.remaining, 100000);
    expect(state().debts.single.cardSettings!.openingBalance, 100000);
    expect(
        await controller.saveCardPurchase(
            cardId: legacy.id, merchant: 'Toko', amount: 300000, date: day),
        isNull);
    final purchase = state().cardPurchases.single;
    expect(state().accounts.single.balance, 1000000);
    expect(state().totalDebt, 400000);
    expect(state().transactions, isEmpty);
    await expectLater(controller.deleteDebt(legacy.id), throwsStateError);
    expect(state().cardPurchases.single.id, purchase.id);

    expect(
        await controller.setCardInstallments(purchase,
            count: 3, fee: 10001, firstBill: purchase.regularBill),
        isNull);
    final converted = state().cardPurchases.single;
    expect(converted.id, purchase.id);
    expect(state().totalDebt, 410001);
    expect([for (var index = 0; index < 3; index++) converted.chargeAt(index)],
        [103334, 103334, 103333]);
    expect(
        await controller.setCardInstallments(purchase,
            count: 4, fee: 0, firstBill: purchase.regularBill),
        isNotNull);
    expect(state().totalDebt, 410001);

    final records = RecordCodec.encode(state());
    expect(records['debts/card']!.containsKey('cardSettings'), isFalse);
    expect(RecordCodec.isCardRecord('cardSettings/card'), isTrue);
    expect(
        RecordCodec.affectedCardKeys(
            {}, records, ['cardPurchases/${purchase.id}']),
        {'debts/card'});
    final decoded = RecordCodec.decode(records);
    expect(decoded.debts.single.cardSettings!.openingBalance, 100000);
    expect(decoded.cardPurchases.single.fee, 10001);
    expect(Institution.forAccount(decoded.accounts.single), Institution.bca);

    expect(
        await controller.payDebt(
            debtId: legacy.id, accountId: bank.id, amount: 110000),
        isNull);
    expect(state().accounts.single.balance, 890000);
    expect(state().totalDebt, 300001);
    expect(
        await controller.setCardInstallments(converted,
            count: 1, fee: 0, firstBill: purchase.regularBill),
        isNull);
    expect(state().cardPurchases.single.firstBill, purchase.regularBill);
    expect(state().totalDebt, 290000);
    expect(state().accounts.single.balance, 890000);
    await controller.deleteTransaction(state().transactions.single.id);
    expect(state().accounts.single.balance, 1000000);
    expect(state().totalDebt, 400000);
  });

  test(
      'institution recognition disambiguates blu and reads existing e-wallet names',
      () {
    expect(Institution.fromName('blu by BCA Digital', wallet: false),
        Institution.blu);
    expect(Institution.fromName('BCA 534', wallet: false), Institution.bca);
    expect(
        Institution.fromName('Go-Pay Utama', wallet: true), Institution.gopay);
    expect(Institution.fromName('OVO Pribadi', wallet: true), Institution.ovo);
    expect(Institution.fromName('Cadangan', wallet: true), isNull);
  });

  testWidgets(
      'cards with one limit have separate histories and share remaining credit',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 840);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final now = DateTime.now();
    final chargeDate = DateTime(now.year, now.month - 1);
    final scope = ProviderContainer(overrides: [
      storageProvider.overrideWithValue(InMemoryStorage()),
    ]);
    addTearDown(scope.dispose);
    await scope.read(appStateProvider.future);
    final controller = scope.read(appStateProvider.notifier);
    AppState state() => scope.read(appStateProvider).requireValue;
    const everyday = (
      name: 'BCA Everyday Card',
      design: CardDesign.bcaEveryday,
      lastFour: '1234'
    );
    const batman = (
      name: 'BCA Visa Batman',
      design: CardDesign.bcaVisaBatman,
      lastFour: ''
    );
    const other = (name: 'Mandiri', design: CardDesign.emerald, lastFour: '');
    expect(
        await controller.configureCreditCard(
            name: 'BCA',
            limit: 5000000,
            closingDay: 20,
            dueDay: 5,
            firstCard: everyday),
        isNull);
    final bca = state().debts.single.id;
    expect(await controller.savePhysicalCard(bca, batman), isNull);
    expect(
        await controller.configureCreditCard(
            name: 'Mandiri',
            limit: 7000000,
            closingDay: 20,
            dueDay: 5,
            firstCard: other),
        isNull);
    final mandiri = state().debts.last;
    final bcaCards = state().debts.first.cardSettings!.cards;
    expect(
        await controller.saveCardPurchase(
            cardId: bca,
            physicalCardId: mandiri.cardSettings!.cards.single.id,
            merchant: 'Salah grup',
            amount: 100000,
            date: now),
        isNotNull);
    expect(
        await controller.saveCardPurchase(
            cardId: bca,
            physicalCardId: bcaCards.first.id,
            merchant: 'Belanja Supermarket',
            amount: 600000,
            date: chargeDate),
        isNull);
    expect(
        await controller.saveCardPurchase(
            cardId: bca,
            physicalCardId: bcaCards.last.id,
            merchant: 'Tiket Bioskop',
            amount: 300000,
            date: chargeDate),
        isNull);
    final ticket = state()
        .purchasesFor(bca)
        .singleWhere((row) => row.merchant == 'Tiket Bioskop');
    expect(
        await controller.setCardInstallments(ticket,
            count: 3, fee: 0, firstBill: ticket.firstBill),
        isNull);
    final restored = RecordCodec.decode(RecordCodec.encode(state()));
    final bcaGroup = restored.debts.firstWhere((group) => group.id == bca);
    expect(bcaGroup.remaining, 900000);
    expect(restored.totalDebt, 900000);
    expect(
        restored.debts.firstWhere((group) => group.id == mandiri.id).remaining,
        0);
    expect(
        restored
            .purchasesFor(bca)
            .firstWhere((row) => row.id == ticket.id)
            .physicalCardId,
        bcaCards.last.id);
    final billing = CardBilling(
        bcaGroup.cardSettings!, restored.purchasesFor(bca), bcaGroup.remaining);
    expect(billing.dueThrough(ticket.firstBill), 700000);
    expect(
        billing.dueThrough(ticket.firstBill, physicalCardId: bcaCards.first.id),
        600000);
    expect(
        billing.dueThrough(ticket.firstBill, physicalCardId: bcaCards.last.id),
        100000);
    expect(
        await controller.removePhysicalCard(bca, bcaCards.last.id), isNotNull);

    await tester.pumpWidget(UncontrolledProviderScope(
        container: scope,
        child: const MaterialApp(
          locale: Locale('id'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: AccountsScreen(),
        )));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Kartu Kredit'));
    await tester.pumpAndSettle();
    expect(find.byType(CreditCardArtwork), findsWidgets);
    await tester.tap(find.text('BCA Everyday Card'));
    await tester.pumpAndSettle();
    expect(find.text('Belanja Supermarket'), findsOneWidget);
    expect(find.text('Tiket Bioskop'), findsNothing);
    expect(find.text('Rp 4.100.000'), findsOneWidget);
    await tester.tap(find.byTooltip('Bulan berikutnya'));
    await tester.pumpAndSettle();
    expect(find.text('Belanja Supermarket'), findsNothing);
    expect(find.text('Belum ada belanja atau cicilan di bulan tagihan ini.'),
        findsOneWidget);
    final physicalDelete =
        MaterialLocalizations.of(tester.element(find.byType(AppBar)))
            .deleteButtonTooltip;
    expect(find.byTooltip(physicalDelete), findsNothing);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('BCA Visa Batman'));
    await tester.tap(find.text('BCA Visa Batman'));
    await tester.pumpAndSettle();
    expect(find.text('Tiket Bioskop'), findsOneWidget);
    expect(find.text('Belanja Supermarket'), findsNothing);
    expect(find.text('Rp 4.100.000'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('billing month isolates its purchases and pays its installment',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(420, 1020);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final now = DateTime.now();
    final nextMonth = DateTime(now.year, now.month + 1);
    final purchaseDate = DateTime(now.year, now.month - 1, 12);
    final settings = CreditCardSettings(
      limit: 1000000,
      closingDay: 16,
      dueDay: 2,
      openingBalance: 0,
      openingMonth: billingMonth(now),
    );
    final plan = CardPurchase(
      id: 'plan',
      cardId: 'card',
      merchant: 'Cicilan A',
      principal: 200000,
      installments: 2,
      installmentAmount: 90000,
      date: purchaseDate,
      firstBill: settings.firstBillFor(purchaseDate),
    );
    final regular = CardPurchase(
      id: 'regular',
      cardId: 'card',
      merchant: 'Belanja bulan sebelumnya',
      principal: 50000,
      date: purchaseDate,
      firstBill: settings.firstBillFor(purchaseDate),
    );
    final group = Debt(
        id: 'card',
        name: 'BCA Uji',
        type: DebtType.creditCard,
        remaining: 250000,
        createdAt: purchaseDate,
        cardSettings: settings);
    final account = Account(
        id: 'test',
        name: 'Rekening',
        type: AccountType.bank,
        balance: 1000000,
        createdAt: purchaseDate);
    final scope = ProviderContainer(overrides: [
      storageProvider.overrideWithValue(InMemoryStorage(AppState(
        debts: [group],
        cardPurchases: [plan, regular],
        accounts: [account],
      ))),
    ]);
    addTearDown(scope.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: scope,
      child: MaterialApp(
        locale: const Locale('id'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: CreditCardDetails(cardId: group.id, initialMonth: nextMonth),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Cicilan A'), findsOneWidget);
    expect(find.text('Belanja bulan sebelumnya'), findsNothing);
    expect(find.textContaining('Cicilan ke-2/2 · Rp 110.000'), findsOneWidget);
    await tester.tap(find.byTooltip('Bulan sebelumnya'));
    await tester.pumpAndSettle();
    expect(find.text('Belanja bulan sebelumnya'), findsOneWidget);
    expect(find.textContaining('Cicilan ke-1/2 · Rp 90.000'), findsOneWidget);
    await tester.tap(find.byTooltip('Bulan berikutnya'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Kelola belanja'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bayar cicilan'));
    await tester.pumpAndSettle();
    expect(find.text('Cicilan A · Cicilan ke-2/2'), findsOneWidget);
    final payButton = find.descendant(
        of: find.byType(BottomSheet),
        matching: find.widgetWithText(FilledButton, 'Catat pembayaran'));
    await tester.ensureVisible(payButton);
    await tester.pumpAndSettle();
    await tester.tap(payButton);
    await tester.pumpAndSettle();
    final saved = scope.read(appStateProvider).requireValue.transactions.single;
    expect(saved.cardInstallment, (purchaseId: plan.id, index: 1));
    expect(saved.amount, 110000);
    expect(find.textContaining('Cicilan ke-2/2 · Rp 110.000 · Lunas'),
        findsOneWidget);
    await tester.tap(find.byTooltip('Bulan berikutnya'));
    await tester.pumpAndSettle();
    expect(find.text('Cicilan A'), findsNothing);
    expect(find.text('Belum ada belanja atau cicilan di bulan tagihan ini.'),
        findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('edits and deletes purchases and payments from Tagihan',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 840);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final date = DateTime.now();
    final card = Debt(
        id: 'card',
        name: 'BCA Belanja',
        type: DebtType.creditCard,
        remaining: 0,
        createdAt: date,
        cardSettings: CreditCardSettings(
            limit: 1000000,
            closingDay: 20,
            dueDay: 5,
            openingBalance: 0,
            openingMonth: billingMonth(date)));
    final account = Account(
      id: 'bank',
      name: 'Rekening utama',
      type: AccountType.bank,
      balance: 1000000,
      createdAt: date,
    );
    final backend =
        InMemoryStorage(AppState(debts: [card], accounts: [account]));
    final scope = ProviderContainer(
        overrides: [storageProvider.overrideWithValue(backend)]);
    addTearDown(scope.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
        container: scope,
        child: const MaterialApp(
          locale: Locale('id'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: TagihanScreen(),
        )));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(Tab, 'Kartu Kredit'));
    await tester.pumpAndSettle();
    expect(find.byType(InstitutionLogo), findsOneWidget);
    await tester.tap(find.text('BCA Belanja'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Catat belanja'));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Toko atau keterangan'),
        'Toko Kopi');
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Jumlah'), '300000');
    final installmentMode = find.widgetWithText(ChoiceChip, 'Cicilan');
    await tester.ensureVisible(installmentMode);
    await tester.pumpAndSettle();
    await tester.tap(installmentMode);
    await tester.pumpAndSettle();
    expect(find.text('Tenor dalam bulan (2–60)'), findsOneWidget);
    await tester.tap(find.text('Simpan'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Toko Kopi'), 150);
    final purchaseMenu = find.byTooltip('Kelola belanja');
    final saved = scope.read(appStateProvider).requireValue;
    expect(saved.cardPurchases.single.installments, 3);
    expect(saved.totalDebt, 300000);
    expect(saved.transactions, isEmpty);
    final deleteGroup = find.byTooltip('Hapus grup limit');
    final groupDialog = find.byType(AlertDialog);
    await tester.tap(deleteGroup);
    await tester.pumpAndSettle();
    expect(find.text('Hapus grup limit ini?'), findsOneWidget);
    expect(find.textContaining('Sisa tagihan grup ini juga'), findsOneWidget);
    final labels = MaterialLocalizations.of(tester.element(groupDialog));
    await tester.tap(find.widgetWithText(TextButton, labels.cancelButtonLabel));
    await tester.pumpAndSettle();
    expect(scope.read(appStateProvider).requireValue.debts.single.id, card.id);

    await tester.tap(purchaseMenu);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ubah belanja'));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Jumlah'), '350000');
    await tester.tap(find.text('Simpan'));
    await tester.pumpAndSettle();
    AppState state() => scope.read(appStateProvider).requireValue;
    final edited = state().cardPurchases.single;
    expect(edited.id, saved.cardPurchases.single.id);
    expect(edited.firstBill, saved.cardPurchases.single.firstBill);
    expect(edited.installments, 3);
    expect(state().totalDebt, 350000);

    final controller = scope.read(appStateProvider.notifier);
    await tester.ensureVisible(purchaseMenu);
    await tester.pumpAndSettle();
    await tester.tap(purchaseMenu);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bayar cicilan'));
    await tester.pumpAndSettle();
    final paymentSheet = find.byType(BottomSheet);
    final payLabels = AppLocalizations.of(tester.element(paymentSheet))!;
    await tester.enterText(
        find.widgetWithText(TextFormField, payLabels.payAmountLabel), '100000');
    final payButton = find.descendant(
        of: paymentSheet,
        matching: find.widgetWithText(FilledButton, 'Catat pembayaran'));
    await tester.ensureVisible(payButton);
    await tester.pumpAndSettle();
    await tester.tap(payButton);
    await tester.pumpAndSettle();
    expect(state().transactions.single.cardInstallment,
        (purchaseId: edited.id, index: 0));
    expect(find.textContaining('Terbayar 0/3 cicilan'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Toko Kopi'));
    await tester.pumpAndSettle();
    expect(
        find.textContaining('mengubah keterangan dan kartu'), findsOneWidget);
    expect(find.widgetWithText(TextFormField, 'Jumlah'), findsNothing);
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Toko atau keterangan'),
        'Kopi Kantor');
    await tester.tap(find.text('Simpan'));
    await tester.pumpAndSettle();
    expect(state().cardPurchases.single.merchant, 'Kopi Kantor');
    expect(state().totalDebt, 250000);

    final payments = find.text('Pembayaran tercatat');
    await tester.scrollUntilVisible(payments, 120);
    await tester.ensureVisible(payments);
    await tester.pumpAndSettle();
    await tester.tap(payments);
    await tester.pumpAndSettle();
    final paymentMenu = find.byTooltip('Kelola pembayaran');
    await tester.ensureVisible(paymentMenu);
    await tester.pumpAndSettle();
    await tester.tap(paymentMenu);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ubah pembayaran'));
    await tester.pumpAndSettle();
    final l10n = AppLocalizations.of(tester.element(find.byType(AlertDialog)))!;
    await tester.enterText(
        find.widgetWithText(TextFormField, l10n.payAmountLabel), '110000');
    await tester.tap(find.text('Simpan'));
    await tester.pumpAndSettle();
    expect(state().transactions.single.amount, 110000);
    expect(state().transactions.single.cardInstallment,
        (purchaseId: edited.id, index: 0));
    expect(state().totalDebt, 240000);
    expect(state().accounts.single.balance, 890000);

    Future<void> confirmDelete(Finder menu, String dialogTitle) async {
      await tester.ensureVisible(menu);
      await tester.pumpAndSettle();
      await tester.tap(menu);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Hapus'));
      await tester.pumpAndSettle();
      expect(find.text(dialogTitle), findsOneWidget);
      await tester.tap(find.descendant(
          of: find.byType(AlertDialog), matching: find.byType(FilledButton)));
      await tester.pumpAndSettle();
    }

    await tester.ensureVisible(purchaseMenu);
    await tester.pumpAndSettle();
    await tester.tap(purchaseMenu);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Atur cicilan'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Pembayaran yang tercatat tetap ada'),
        findsOneWidget);
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Total biaya dan bunga'), '10000');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Simpan'));
    await tester.pumpAndSettle();
    expect(state().cardPurchases.single.fee, 10000);
    expect(state().transactions.single.cardInstallment,
        (purchaseId: edited.id, index: 0));
    expect(state().totalDebt, 250000);
    expect(state().accounts.single.balance, 890000);

    final paid = state().transactions.single;
    await confirmDelete(purchaseMenu, 'Hapus catatan belanja?');
    expect(state().cardPurchases, isEmpty);
    expect(state().totalDebt, 0);
    expect(state().totalCardCredit, 110000);
    expect(state().netWorth, 1000000);
    expect(state().transactions.single.id, paid.id);
    expect(state().transactions.single.linkedDebtId, card.id);
    expect(state().transactions.single.cardInstallment, isNull);
    expect(state().accounts.single.balance, 890000);
    final reloaded = RecordCodec.decode(RecordCodec.encode(state()));
    expect(reloaded.totalCardCredit, 110000);
    expect(reloaded.transactions.single.cardInstallment, isNull);
    await tester.scrollUntilVisible(find.text('Kelebihan pembayaran'), -140);
    expect(find.text('Kelebihan pembayaran'), findsOneWidget);

    expect(
        await controller.saveCardPurchase(
            cardId: card.id,
            merchant: 'Belanja berikutnya',
            amount: 150000,
            date: date),
        isNull);
    await tester.pumpAndSettle();
    final nextPurchase = state().cardPurchases.single;
    final billing = CardBilling(state().debts.single.cardSettings!,
        [nextPurchase], state().debts.single.remaining,
        payments: state().paymentsFor(card.id));
    expect(billing.unpaidFor(nextPurchase), 40000);
    expect(state().totalCardCredit, 0);
    expect(await controller.deleteCardPurchase(nextPurchase), isNull);
    await tester.pumpAndSettle();

    await confirmDelete(paymentMenu, 'Hapus catatan pembayaran?');
    expect(state().transactions, isEmpty);
    expect(state().totalCardCredit, 0);
    expect(state().accounts.single.balance, 1000000);

    expect(
        await controller.saveCardPurchase(
            cardId: card.id, merchant: 'Sudah lunas', amount: 11, date: date),
        isNull);
    expect(
        await controller.payDebt(
            debtId: card.id, accountId: account.id, amount: 11),
        isNull);
    expect(await controller.deleteCreditCardGroup(card), isFalse);
    await tester.pumpAndSettle();
    final payment = state().transactions.single;
    final records = RecordCodec.encode(state());
    expect(state().totalDebt, 0);
    await tester.tap(deleteGroup);
    await tester.pumpAndSettle();
    expect(
        find.textContaining('tetap ada sebagai pengeluaran'), findsOneWidget);
    expect(find.textContaining('Sisa tagihan grup ini juga'), findsNothing);
    await tester.tap(
        find.descendant(of: groupDialog, matching: find.byType(FilledButton)));
    await tester.pumpAndSettle();
    final after = RecordCodec.encode(state());
    expect(state().debts, isEmpty);
    expect(state().cardPurchases, isEmpty);
    expect(state().transactions.single.id, payment.id);
    expect(state().transactions.single.amount, 11);
    expect(state().transactions.single.linkedDebtId, isNull);
    expect(state().accounts.single.balance, 999989);
    expect(after['accounts/${account.id}'], records['accounts/${account.id}']);
    expect(RecordCodec.decode(after).accounts.single.balance, 999989);
    expect(find.byType(TagihanScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
