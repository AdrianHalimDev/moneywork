import 'dart:typed_data';

import 'package:excel/excel.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';
import '../core/formatters.dart';
import '../data/app_state.dart';
import '../models/credit_card.dart';
import '../models/transaction.dart';
import 'package:moneywork/l10n/app_localizations.dart';
import 'report.dart';

class ExportService {
  ExportService._();

  /// Menghasilkan file PDF dari daftar transaksi dan membuka sistem Share/Save.
  static Future<void> exportTransactionsToPDF({
    required ReportPeriod report,
    required ReportMode mode,
    required String periodName,
    required AppLocalizations l10n,
  }) async {
    final pdf = pw.Document();
    final summary = report.summary;
    final categories = report.categories;
    final cashFlow = mode == ReportMode.cashFlow;

    final headers = [
      l10n.excelHeaderDate,
      l10n.excelHeaderType,
      l10n.excelHeaderCategory,
      l10n.excelHeaderAmount,
      l10n.reportSourceLabel,
      l10n.excelHeaderNote
    ];

    final data = [
      for (final t in report.rows)
        [
          Fmt.dateFull(t.date),
          t.type.label(l10n),
          t.category.isEmpty ? '-' : t.category,
          Fmt.rupiahSigned(t.signedAmount),
          t.source,
          t.note.isEmpty ? '-' : t.note,
        ],
    ];

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(32),
        build: (context) => [
          pw.Header(
            level: 0,
            child: pw.Text(
              l10n.reportTitle(periodName),
              style: pw.TextStyle(
                fontSize: 20,
                fontWeight: pw.FontWeight.bold,
              ),
            ),
          ),
          pw.Text(mode.label(l10n)),
          pw.SizedBox(height: 16),
          pw.Text(
            l10n.reportPrintedAt(Fmt.dateFull(DateTime.now())),
            style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey700),
          ),
          pw.SizedBox(height: 24),
          pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Expanded(
                child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text(
                          cashFlow
                              ? l10n.reportCashflowSummary
                              : mode.label(l10n),
                          style: pw.TextStyle(
                              fontSize: 14, fontWeight: pw.FontWeight.bold)),
                      pw.SizedBox(height: 8),
                      if (cashFlow)
                        pw.Text(l10n.reportIncome(Fmt.rupiah(summary.income)),
                            style:
                                const pw.TextStyle(color: PdfColors.green700)),
                      pw.Text(l10n.reportExpense(Fmt.rupiah(summary.expense)),
                          style: const pw.TextStyle(color: PdfColors.red700)),
                      if (cashFlow) ...[
                        pw.Divider(),
                        pw.Text(l10n.reportNet(Fmt.rupiahSigned(summary.net)),
                            style:
                                pw.TextStyle(fontWeight: pw.FontWeight.bold)),
                      ],
                      if (report.depositResult case final result?)
                        pw.Text(
                            '${l10n.reportDepositResult} ${Fmt.rupiahSigned(result)}'),
                    ]),
              ),
              pw.SizedBox(width: 20),
              if (summary.income > 0 || summary.expense > 0)
                pw.SizedBox(
                  width: 120,
                  height: 120,
                  child: pw.Chart(
                    grid: pw.PieGrid(),
                    datasets: [
                      if (summary.income > 0)
                        pw.PieDataSet(
                          value: summary.income,
                          color: PdfColors.green,
                          legend: l10n.legendIncome,
                        ),
                      if (summary.expense > 0)
                        pw.PieDataSet(
                          value: summary.expense,
                          color: PdfColors.red,
                          legend: l10n.legendExpense,
                        ),
                    ],
                  ),
                ),
            ],
          ),
          pw.SizedBox(height: 24),
          if (categories.isNotEmpty) ...[
            pw.Text(l10n.reportExpenseByCategory,
                style:
                    pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold)),
            pw.SizedBox(height: 8),
            pw.Wrap(
              spacing: 16,
              runSpacing: 8,
              children: categories
                  .map((c) => pw.Text('${c.label}: ${Fmt.rupiah(c.amount)}'))
                  .toList(),
            ),
            pw.SizedBox(height: 24),
          ],
          pw.Text(l10n.reportTxDetail,
              style:
                  pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold)),
          pw.SizedBox(height: 8),
          if (data.isEmpty)
            pw.Center(
              child: pw.Text(
                l10n.noTransactionPeriod,
                style: const pw.TextStyle(fontSize: 12),
              ),
            )
          else
            pw.TableHelper.fromTextArray(
              headers: headers,
              data: data,
              border: pw.TableBorder.all(width: 0.5, color: PdfColors.grey),
              headerStyle: pw.TextStyle(
                fontWeight: pw.FontWeight.bold,
                color: PdfColors.white,
                fontSize: 11,
              ),
              headerDecoration:
                  const pw.BoxDecoration(color: PdfColors.teal800),
              cellAlignment: pw.Alignment.centerLeft,
              cellStyle: const pw.TextStyle(fontSize: 10),
              cellPadding: const pw.EdgeInsets.all(6),
              oddRowDecoration:
                  const pw.BoxDecoration(color: PdfColors.grey100),
            ),
        ],
      ),
    );

    final bytes = await pdf.save();

    await Printing.sharePdf(
      bytes: bytes,
      filename: 'MoneyWork_${mode.label(l10n)}_$periodName.pdf',
    );
  }

  /// Menghasilkan file Excel (XLSX) dari daftar transaksi dan membuka sistem Share.
  static Future<void> exportTransactionsToExcel({
    required ReportPeriod report,
    required ReportMode mode,
    required String periodName,
    required AppLocalizations l10n,
  }) =>
      _shareExcel(
        buildMonthlyExcel(report, mode, periodName, l10n),
        'MoneyWork_${mode.label(l10n)}_$periodName.xlsx',
        l10n.shareReportText(periodName),
      );

  static Excel buildMonthlyExcel(ReportPeriod report, ReportMode mode,
      String periodName, AppLocalizations l10n) {
    final excel = Excel.createExcel();
    final sheet = excel[l10n.excelSheetTransactions];

    // Header
    sheet.appendRow([
      TextCellValue(l10n.excelHeaderDate),
      TextCellValue(l10n.excelHeaderType),
      TextCellValue(l10n.excelHeaderCategory),
      TextCellValue(l10n.excelHeaderAmount),
      TextCellValue(l10n.reportSourceLabel),
      TextCellValue(l10n.excelHeaderNote),
    ]);

    for (final t in report.rows) {
      sheet.appendRow([
        TextCellValue(Fmt.dateFull(t.date)),
        TextCellValue(t.type.label(l10n)),
        TextCellValue(t.category.isEmpty ? '-' : t.category),
        DoubleCellValue(t.signedAmount),
        TextCellValue(t.source),
        TextCellValue(t.note.isEmpty ? '-' : t.note),
      ]);
    }

    final summary = excel[mode.label(l10n)];
    summary.appendRow([TextCellValue(periodName)]);
    if (mode == ReportMode.cashFlow) {
      summary.appendRow([
        TextCellValue(l10n.summaryIncome),
        DoubleCellValue(report.summary.income),
      ]);
    }
    summary.appendRow([
      TextCellValue(l10n.summaryExpense),
      DoubleCellValue(report.summary.expense),
    ]);
    if (mode == ReportMode.cashFlow) {
      summary.appendRow([
        TextCellValue(l10n.summaryNet),
        DoubleCellValue(report.summary.net),
      ]);
    }
    if (report.depositResult case final result?) {
      summary.appendRow([
        TextCellValue(l10n.reportDepositResult),
        DoubleCellValue(result),
      ]);
    }
    if (report.categories.isNotEmpty) {
      summary.appendRow([TextCellValue(l10n.reportExpenseByCategory)]);
      for (final category in report.categories) {
        summary.appendRow([
          TextCellValue(category.label),
          DoubleCellValue(category.amount),
        ]);
      }
    }
    excel.delete('Sheet1');
    excel.setDefaultSheet(mode.label(l10n));
    return excel;
  }

  /// Menghasilkan file Excel (XLSX) berisi semua data aplikasi (Backup Data).
  static Future<void> exportAllToExcel(AppState state, AppLocalizations l10n) {
    final dateStr = DateTime.now().toIso8601String().split('T').first;
    return _shareExcel(
      buildAllExcel(state, l10n),
      'MoneyWork_Backup_AllData_$dateStr.xlsx',
      l10n.shareBackupText(dateStr),
    );
  }

  static Excel buildAllExcel(AppState state, AppLocalizations l10n) {
    final excel = Excel.createExcel();

    String getAccountName(String id) {
      final match = state.accounts.where((a) => a.id == id);
      return match.isEmpty ? '-' : match.first.name;
    }

    // 1. Akun
    final sheetAkun = excel[l10n.excelSheetAccounts];
    sheetAkun.appendRow([
      TextCellValue('ID'),
      TextCellValue(l10n.labelAccountName),
      TextCellValue(l10n.excelHeaderType),
      TextCellValue(l10n.excelHeaderBalance),
      TextCellValue(l10n.excelHeaderBankNo),
      TextCellValue(l10n.excelHeaderCreatedAt),
      TextCellValue(l10n.excelHeaderStatus),
    ]);
    for (final a in state.accounts) {
      sheetAkun.appendRow([
        TextCellValue(a.id),
        TextCellValue(a.name),
        TextCellValue(a.type.label(l10n)),
        DoubleCellValue(a.balance),
        TextCellValue(a.accountNumber),
        TextCellValue(Fmt.dateFull(a.createdAt)),
        TextCellValue(
            a.archived ? l10n.archivedAccountStatus : l10n.statusActive),
      ]);
    }

    // 2. Transaksi
    final sheetTx = excel[l10n.excelSheetTransactions];
    sheetTx.appendRow([
      TextCellValue('ID'),
      TextCellValue(l10n.excelHeaderDate),
      TextCellValue(l10n.excelHeaderType),
      TextCellValue(l10n.excelHeaderCategory),
      TextCellValue(l10n.excelHeaderAmount),
      TextCellValue(l10n.excelHeaderAccount),
      TextCellValue(l10n.excelHeaderNote),
      TextCellValue(l10n.creditGroup),
      TextCellValue(l10n.reportPurchaseId),
      TextCellValue(l10n.creditInstallment),
      TextCellValue(l10n.tradeGrossAmount),
      TextCellValue(l10n.tradeBrokerFee),
      TextCellValue(l10n.investmentRealizedResult),
    ]);
    final cardGroups = {
      for (final debt in state.debts)
        if (debt.cardSettings != null) debt.id: debt.name,
    };
    final purchases = {
      for (final purchase in state.cardPurchases) purchase.id: purchase
    };
    for (final t in state.transactions) {
      final accStr = t.type == TxType.transfer
          ? '${getAccountName(t.accountId)} -> ${getAccountName(t.toAccountId ?? '')}'
          : getAccountName(t.accountId);
      sheetTx.appendRow([
        TextCellValue(t.id),
        TextCellValue(Fmt.dateFull(t.date)),
        TextCellValue(t.type.label(l10n)),
        TextCellValue(t.category),
        DoubleCellValue(t.signedAmount),
        TextCellValue(accStr),
        TextCellValue(t.note),
        TextCellValue(cardGroups[t.linkedDebtId] ?? ''),
        TextCellValue(t.cardInstallment?.purchaseId ?? ''),
        if (t.cardInstallment case final target?)
          IntCellValue(
              purchases[target.purchaseId]?.installmentNumber(target.index) ??
                  target.index + 1)
        else
          null,
        if (t.investmentMovement case final movement?) ...[
          DoubleCellValue(movement.grossAmount),
          DoubleCellValue(movement.fee),
          if (movement.realizedResult case final result?)
            DoubleCellValue(result),
        ],
      ]);
    }

    // 3. Utang
    final sheetUtang = excel[l10n.excelSheetDebts];
    sheetUtang.appendRow([
      TextCellValue('ID'),
      TextCellValue(l10n.excelHeaderLender),
      TextCellValue(l10n.excelHeaderType),
      TextCellValue(l10n.excelHeaderDebtRemaining),
      TextCellValue(l10n.excelHeaderMonthlyPayment),
      TextCellValue(l10n.excelHeaderDueDate)
    ]);
    for (final d in state.debts) {
      sheetUtang.appendRow([
        TextCellValue(d.id),
        TextCellValue(d.name),
        TextCellValue(d.type.name),
        DoubleCellValue(d.remaining),
        DoubleCellValue(d.monthlyPayment),
        TextCellValue(d.dueDate != null ? Fmt.dateFull(d.dueDate!) : '-')
      ]);
    }

    // 4. Piutang
    final sheetPiutang = excel[l10n.excelSheetReceivables];
    sheetPiutang.appendRow([
      TextCellValue('ID'),
      TextCellValue(l10n.excelHeaderBorrower),
      TextCellValue(l10n.excelHeaderRecNote),
      TextCellValue(l10n.excelHeaderRecRemaining),
      TextCellValue(l10n.excelHeaderDueDate)
    ]);
    for (final r in state.receivables) {
      sheetPiutang.appendRow([
        TextCellValue(r.id),
        TextCellValue(r.personName),
        TextCellValue(r.note),
        DoubleCellValue(r.remaining),
        TextCellValue(r.dueDate != null ? Fmt.dateFull(r.dueDate!) : '-')
      ]);
    }

    // 5. Investasi
    final sheetInvestasi = excel[l10n.excelSheetInvestments];
    sheetInvestasi.appendRow([
      TextCellValue('ID'),
      TextCellValue(l10n.excelHeaderAssetName),
      TextCellValue(l10n.excelHeaderType),
      TextCellValue(l10n.excelHeaderTicker),
      TextCellValue(l10n.excelHeaderQuantity),
      TextCellValue(l10n.excelHeaderBuyPrice),
      TextCellValue(l10n.excelHeaderCurrentPrice),
      TextCellValue(l10n.excelHeaderTotalCost),
      TextCellValue(l10n.excelHeaderTotalMarket),
      TextCellValue(l10n.excelHeaderReturn),
      TextCellValue(l10n.depositPayoutDate),
      TextCellValue(l10n.depositActualPayout),
    ]);
    for (final i in state.investments) {
      sheetInvestasi.appendRow([
        TextCellValue(i.id),
        TextCellValue(i.name),
        TextCellValue(i.type.name),
        TextCellValue(i.ticker),
        DoubleCellValue(i.quantity),
        DoubleCellValue(i.buyPrice),
        DoubleCellValue(i.currentPrice),
        DoubleCellValue(i.cost),
        DoubleCellValue(i.marketValue),
        if (i.isRedeemed) null else DoubleCellValue(i.gainPercent),
        if (i.deposit?.payout case final payout?) ...[
          TextCellValue(Fmt.dateFull(payout.date)),
          DoubleCellValue(payout.amount),
        ],
      ]);
    }

    // 6. Wishlist
    final sheetWishlist = excel['Wishlist'];
    sheetWishlist.appendRow([
      TextCellValue('ID'),
      TextCellValue(l10n.excelHeaderItemName),
      TextCellValue(l10n.excelHeaderTargetPrice),
      TextCellValue(l10n.excelHeaderSaved),
      TextCellValue(l10n.excelHeaderPriority),
      TextCellValue(l10n.excelHeaderStatus),
      TextCellValue(l10n.excelHeaderTargetDate)
    ]);
    for (final w in state.wishlist) {
      sheetWishlist.appendRow([
        TextCellValue(w.id),
        TextCellValue(w.name),
        DoubleCellValue(w.price),
        DoubleCellValue(w.savedAmount),
        TextCellValue(w.priority.name),
        TextCellValue(
            w.purchased ? l10n.statusPurchased : l10n.statusNotPurchased),
        TextCellValue(w.targetDate != null ? Fmt.dateFull(w.targetDate!) : '-')
      ]);
    }

    // 7. Rutin
    final sheetRutin = excel[l10n.excelSheetRecurring];
    sheetRutin.appendRow([
      TextCellValue('ID'),
      TextCellValue(l10n.excelHeaderLabel),
      TextCellValue(l10n.excelHeaderType),
      TextCellValue(l10n.excelHeaderCategory),
      TextCellValue(l10n.excelHeaderNominal),
      TextCellValue(l10n.excelHeaderAccount),
      TextCellValue(l10n.excelHeaderActiveStatus)
    ]);
    for (final r in state.recurring) {
      sheetRutin.appendRow([
        TextCellValue(r.id),
        TextCellValue(r.label),
        TextCellValue(r.type.label(l10n)),
        TextCellValue(r.category),
        DoubleCellValue(r.amount),
        TextCellValue(getAccountName(r.accountId)),
        TextCellValue(r.enabled ? l10n.statusActive : l10n.statusInactive)
      ]);
    }

    _addCreditCardSheets(excel, state, l10n);
    excel.delete('Sheet1');
    return excel;
  }

  static void _addCreditCardSheets(
      Excel excel, AppState state, AppLocalizations l10n) {
    final groupById = {
      for (final debt in state.debts)
        if (debt.cardSettings != null) debt.id: debt,
    };
    final cardNames = {
      for (final group in groupById.values)
        for (final card in group.cardSettings!.cards)
          (group.id, card.id): card.identity.name,
    };
    String cardName(CardPurchase purchase) =>
        cardNames[(purchase.cardId, purchase.physicalCardId)] ?? '';

    final purchaseSheet = excel[l10n.reportCardPurchasesSheet];
    purchaseSheet.appendRow([
      TextCellValue(l10n.reportPurchaseId),
      TextCellValue(l10n.creditGroup),
      TextCellValue(l10n.creditCards),
      TextCellValue(l10n.creditPurchaseDate),
      TextCellValue(l10n.creditPostingDate),
      TextCellValue(l10n.creditMerchant),
      TextCellValue(l10n.excelHeaderCategory),
      TextCellValue(l10n.excelHeaderAmount),
      TextCellValue(l10n.creditPlanFee),
      TextCellValue(l10n.creditFirstBill),
      TextCellValue(l10n.creditPlanMonths),
      TextCellValue(l10n.creditPreviouslyPaid),
    ]);

    for (final purchase in state.cardPurchases) {
      purchaseSheet.appendRow([
        TextCellValue(purchase.id),
        TextCellValue(groupById[purchase.cardId]?.name ?? ''),
        TextCellValue(cardName(purchase)),
        TextCellValue(Fmt.dateFull(purchase.date)),
        TextCellValue(Fmt.dateFull(purchase.bookedOn)),
        TextCellValue(purchase.merchant),
        TextCellValue(
            purchase.category.isEmpty ? l10n.creditCards : purchase.category),
        IntCellValue(purchase.principal),
        IntCellValue(purchase.fee),
        TextCellValue(Fmt.monthYear(purchase.firstBill)),
        IntCellValue(purchase.installmentTotal),
        IntCellValue(purchase.paidBeforeTracking),
      ]);
    }

    final scheduleSheet = excel[l10n.reportInstallmentsSheet];
    scheduleSheet.appendRow([
      TextCellValue(l10n.reportPurchaseId),
      TextCellValue(l10n.creditGroup),
      TextCellValue(l10n.creditCards),
      TextCellValue(l10n.creditMerchant),
      TextCellValue(l10n.creditInstallment),
      TextCellValue(l10n.excelHeaderDueDate),
      TextCellValue(l10n.reportInstallmentCharged),
      TextCellValue(l10n.reportInstallmentPaidAmount),
      TextCellValue(l10n.creditInstallmentRemaining),
    ]);

    for (final group in groupById.values) {
      final settings = group.cardSettings!;
      final billing = CardBilling(
        settings,
        state.purchasesFor(group.id),
        group.remaining,
        payments: state.paymentsFor(group.id),
      );
      for (final slot in billing.installmentSchedule) {
        final line = slot.line;
        final purchase = line.purchase!;
        scheduleSheet.appendRow([
          TextCellValue(purchase.id),
          TextCellValue(group.name),
          TextCellValue(cardName(purchase)),
          TextCellValue(purchase.merchant),
          TextCellValue(l10n.creditInstallmentNumber(
              purchase.installmentNumber(line.index),
              purchase.installmentTotal)),
          TextCellValue(Fmt.dateFull(settings.dueDate(line.month))),
          DoubleCellValue(line.amount),
          DoubleCellValue(line.amount - slot.remaining),
          DoubleCellValue(slot.remaining),
        ]);
      }
    }
  }

  static Future<void> _shareExcel(
      Excel excel, String filename, String text) async {
    final fileBytes = excel.save();
    if (fileBytes == null) return;
    await SharePlus.instance.share(ShareParams(
      files: [
        XFile.fromData(
          Uint8List.fromList(fileBytes),
          mimeType:
              'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
        ),
      ],
      fileNameOverrides: [filename],
      text: text,
    ));
  }
}
