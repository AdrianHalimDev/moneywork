import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:moneywork/data/app_controller.dart';
import 'package:moneywork/data/app_state.dart';
import 'package:moneywork/firebase/record_codec.dart';
import 'package:moneywork/l10n/app_localizations.dart';
import 'package:moneywork/models/account.dart';
import 'package:moneywork/models/investment.dart';
import 'package:moneywork/screens/investments_screen.dart';

import 'helpers.dart';

void main() {
  setUpAll(() => initializeDateFormatting('id_ID', null));

  test('calculates net day accrual, caps maturity and syncs deposit terms', () {
    final terms = DepositTerms(
      startDate: DateTime(2026, 3, 1),
      maturityDate: DateTime(2026, 3, 31),
      annualRate: 5,
      taxRate: 20,
    );
    final investment = Investment(
      id: 'deposit',
      name: 'Deposito uji',
      type: InvestmentType.deposit,
      quantity: 1,
      buyPrice: 10000000,
      currentPrice: 10000000,
      deposit: terms,
      updatedAt: DateTime(2026, 3, 1),
    );
    expect(investment.valueOn(DateTime(2026, 2, 28)), 10000000);
    expect(investment.valueOn(DateTime(2026, 3, 16)), 10016438);
    expect(terms.estimate(investment.cost, terms.maturityDate),
        (gross: 41096.0, tax: 8219.0, net: 32877.0, value: 10032877.0));
    final app = AppState(investments: [investment]);
    final records = RecordCodec.encode(app);
    expect(records['investments/deposit']!['type'], 'other');
    expect(records['investments/deposit']!.containsKey('deposit'), isFalse);
    expect(records['depositTerms/deposit']!['taxRate'], 20);
    final synced = RecordCodec.decode(records).investments.single;
    expect(synced.type, InvestmentType.deposit);
    expect(synced.valueOn(DateTime(2026, 5)), 10032877);
    expect(AppState.fromJson(app.toJson()).investments.single.type,
        InvestmentType.deposit);
    expect(investment.copyWith(type: InvestmentType.other).deposit, isNull);
  });

  testWidgets('creates a deposit from investments and shows maturity details',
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
        home: InvestmentsScreen(),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FloatingActionButton, 'Investasi'));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Nama'), 'Deposito uji');
    await tester.tap(find.byType(DropdownButtonFormField<InvestmentType>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Deposito').last);
    await tester.pumpAndSettle();
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Pokok deposito'), '10000000');
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Bunga per tahun'), '5,5');
    final save = find.widgetWithText(FilledButton, 'Tambah');
    await tester.ensureVisible(save);
    await tester.pumpAndSettle();
    await tester.tap(save);
    await tester.pumpAndSettle();
    final saved = scope.read(appStateProvider).requireValue.investments.single;
    expect(saved.deposit!.annualRate, 5.5);
    expect(saved.cost, 10000000);
    final asset = find.text('Deposito uji');
    await tester.ensureVisible(asset);
    await tester.pumpAndSettle();
    await tester.tap(asset);
    await tester.pumpAndSettle();
    expect(find.text('Estimasi nilai hari ini'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Estimasi pencairan'), 200);
    expect(find.text('Estimasi pencairan'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('sets an active payout account and monthly interest for ARO',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 840);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final date = DateTime(2027, 1, 31);
    final scope = ProviderContainer(overrides: [
      storageProvider.overrideWithValue(InMemoryStorage(AppState(
        accounts: [
          Account(
              id: 'bca',
              name: 'BCA utama',
              type: AccountType.bank,
              createdAt: date),
          Account(
              id: 'archived',
              name: 'BCA arsip',
              type: AccountType.bank,
              createdAt: date,
              archived: true),
        ],
        investments: [
          Investment(
            id: 'deposit',
            name: 'Deposito ARO uji',
            type: InvestmentType.deposit,
            quantity: 1,
            buyPrice: 10000000,
            currentPrice: 10000000,
            updatedAt: date,
            deposit: DepositTerms(
                startDate: date,
                maturityDate: DateTime(2027, 4, 30),
                annualRate: 5,
                taxRate: 20),
          ),
        ],
      ))),
    ]);
    addTearDown(scope.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: scope,
      child: const MaterialApp(
        locale: Locale('id'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: InvestmentsScreen(),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Deposito ARO uji'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('edit-asset-detail')));
    await tester.pumpAndSettle();

    Future<void> choose(String key, String label) async {
      final dropdown = find.byKey(ValueKey(key));
      await tester.ensureVisible(dropdown);
      await tester.pumpAndSettle();
      await tester.tap(dropdown);
      await tester.pumpAndSettle();
      expect(find.text('BCA arsip'), findsNothing);
      await tester.tap(find.text(label).last);
      await tester.pumpAndSettle();
    }

    await choose('deposit-renewal-mode', 'ARO');
    await choose('deposit-payout-account', 'BCA utama');
    await choose('deposit-interest-timing', 'Setiap bulan (BCA)');
    final save = find.widgetWithText(FilledButton, 'Simpan');
    await tester.ensureVisible(save);
    await tester.pumpAndSettle();
    await tester.tap(save);
    await tester.pumpAndSettle();
    final terms =
        scope.read(appStateProvider).requireValue.investments.single.deposit!;
    expect(terms.renewalMode, DepositRenewalMode.aro);
    expect(terms.monthlyInterest, isTrue);
    expect(terms.payoutAccountId, 'bca');
    expect(terms.tenorMonths, 3);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
