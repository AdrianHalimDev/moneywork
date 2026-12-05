import 'package:excel/excel.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:moneywork/data/app_state.dart';
import 'package:moneywork/l10n/app_localizations_id.dart';
import 'package:moneywork/models/account.dart';
import 'package:moneywork/models/credit_card.dart';
import 'package:moneywork/models/debt.dart';
import 'package:moneywork/models/investment_movement.dart';
import 'package:moneywork/models/transaction.dart';
import 'package:moneywork/services/export_service.dart';
import 'package:moneywork/services/report.dart';

void main() {
  final l10n = AppLocalizationsId();
  final january = DateTime(2026, 1);
  final february = DateTime(2026, 2);
  final march = DateTime(2026, 3);
  final april = DateTime(2026, 4);
  setUpAll(() => initializeDateFormatting('id_ID'));

  CardPurchase purchase({
    int principal = 1200000,
    int installments = 3,
    int paidBeforeTracking = 0,
    String category = 'Elektronik',
  }) =>
      CardPurchase(
        id: 'purchase',
        cardId: 'credit',
        physicalCardId: 'physical',
        merchant: 'Toko',
        principal: principal,
        date: DateTime(2026, 1, 29),
        postingDate: february,
        firstBill: february,
        installments: installments,
        paidBeforeTracking: paidBeforeTracking,
        category: category,
      );

  Transaction payment(DateTime date, double amount, int index) => Transaction(
        id: 'payment-$index',
        type: TxType.expense,
        amount: amount,
        accountId: 'bank',
        linkedDebtId: 'credit',
        cardInstallment: (purchaseId: 'purchase', index: index),
        date: date,
      );

  Debt group(double remaining) => Debt(
        id: 'credit',
        name: 'Grup',
        type: DebtType.creditCard,
        remaining: remaining,
        cardSettings: CreditCardSettings(
          limit: 5000000,
          closingDay: 20,
          dueDay: 28,
          openingBalance: 0,
          openingMonth: january,
          cards: const [
            PhysicalCreditCard('physical',
                (name: 'Kartu', design: CardDesign.slate, lastFour: '1234')),
          ],
        ),
        createdAt: january,
      );

  ReportPeriod period(List<ReportRow> rows, DateTime month) =>
      Report.periodFor(rows, month, l10n.categoryOther);

  test('spending counts one full purchase on its original date', () {
    final state = AppState(
      debts: [group(0)],
      cardPurchases: [purchase()],
      transactions: [
        payment(february, 400000, 0),
        payment(march, 400000, 1),
        payment(april, 400000, 2),
      ],
    );
    final spending = Report.rows(state, ReportMode.spending, l10n);
    expect(period(spending, january).summary.expense, 1200000);
    expect(period(spending, january).categories.single.label, 'Elektronik');
    expect(period(spending, january).rows.single.source, 'Kartu');
    expect(spending.single.date, DateTime(2026, 1, 29));
    expect(period(spending, february).summary.expense, 0);

    final cash = Report.rows(state, ReportMode.cashFlow, l10n);
    expect(period(cash, january).summary.expense, 0);
    for (final month in [february, march, april]) {
      expect(period(cash, month).summary.expense, 400000);
      expect(period(cash, month).categories.single.label,
          l10n.reportCardPaymentCategory);
    }
  });

  test(
      'investment cash affects cash flow and reports deposit return separately',
      () {
    final state = AppState(transactions: [
      Transaction(
        id: 'deposit-payout',
        type: TxType.income,
        amount: 10050000,
        accountId: 'bank',
        date: january,
        investmentMovement: const InvestmentMovement(
          investmentId: 'deposit',
          kind: InvestmentMovementKind.depositPayout,
          grossAmount: 10000000,
          realizedResult: 50000,
        ),
      ),
      Transaction(
        id: 'old-stock-buy',
        type: TxType.expense,
        amount: 200000,
        accountId: 'bank',
        date: january,
        category: 'Beli Saham',
      ),
      Transaction(
          id: 'old-card-group-payment',
          type: TxType.expense,
          amount: 100000,
          accountId: 'bank',
          date: january,
          isCardPayment: true),
    ]);
    final cash = period(Report.rows(state, ReportMode.cashFlow, l10n), january);
    expect(cash.summary.income, 10050000);
    expect(cash.depositResult, 50000);
    expect(cash.summary.expense, 300000);
    expect(cash.categories.map((category) => category.label),
        containsAll([l10n.tabInvestments, l10n.reportCardPaymentCategory]));
    expect(Report.rows(state, ReportMode.spending, l10n), isEmpty);
  });

  test('monthly export uses the selected month for detail and summary', () {
    final state = AppState(
      accounts: [
        Account(
          id: 'bank',
          name: 'Rekening lama',
          type: AccountType.bank,
          archived: true,
          createdAt: january,
        )
      ],
      debts: [group(800000)],
      cardPurchases: [purchase()],
      transactions: [payment(february, 400000, 0)],
    );
    final cash = Report.rows(state, ReportMode.cashFlow, l10n);
    final workbook = ExportService.buildMonthlyExcel(
        period(cash, february), ReportMode.cashFlow, 'Februari 2026', l10n);
    final detail = workbook[l10n.excelSheetTransactions].rows;
    expect(detail, hasLength(2));
    expect(detail.last[3]?.value, DoubleCellValue(-400000));
    expect(detail.last[4]?.value, TextCellValue('Rekening lama'));
    final summary = workbook[l10n.reportCashFlowMode].rows;
    expect(summary.first.first?.value, TextCellValue('Februari 2026'));
    expect(summary[2][1]?.value, DoubleCellValue(400000));
    expect(workbook.save(), isNotEmpty);
  });

  test('full workbook reports remaining legacy principal and partial payments',
      () {
    final old = purchase(
        principal: 800000,
        installments: 2,
        paidBeforeTracking: 10,
        category: '');
    final state = AppState(
      debts: [group(600000)],
      cardPurchases: [old],
      transactions: [payment(february, 200000, 0)],
    );
    final workbook = ExportService.buildAllExcel(state, l10n);
    final purchases = workbook[l10n.reportCardPurchasesSheet].rows;
    expect(purchases.last[6]?.value, TextCellValue(l10n.creditCards));
    expect(purchases.last[7]?.value, IntCellValue(800000));
    expect(purchases.last[10]?.value, IntCellValue(12));
    expect(purchases.last[11]?.value, IntCellValue(10));
    final schedule = workbook[l10n.reportInstallmentsSheet].rows;
    expect(schedule, hasLength(3));
    expect(schedule[1][4]?.value,
        TextCellValue(l10n.creditInstallmentNumber(11, 12)));
    expect(schedule[1][7]?.value, DoubleCellValue(200000));
    expect(schedule[1][8]?.value, DoubleCellValue(200000));
    expect(schedule[2][8]?.value, DoubleCellValue(400000));
    expect(workbook.save(), isNotEmpty);
    expect(
        period(Report.rows(state, ReportMode.spending, l10n), january)
            .summary
            .expense,
        800000);
  });

  test('adjusting an installment or its card keeps the purchase category', () {
    final original = purchase();
    final updated = original
        .withInstallments(count: 2, fee: 0, firstBill: february)
        .withPhysicalCard('another');
    expect(CardPurchase.fromJson(updated.toJson()).category, original.category);
  });
}
