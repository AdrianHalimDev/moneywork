import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:moneywork/data/app_controller.dart';
import 'package:moneywork/data/app_state.dart';
import 'package:moneywork/firebase/record_codec.dart';
import 'package:moneywork/l10n/app_localizations.dart';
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
}
