import 'package:flutter/foundation.dart';

import '../core/formatters.dart';
import '../data/app_state.dart';
import '../l10n/app_localizations.dart';
import '../models/debt.dart';
import '../models/investment_movement.dart';
import '../models/transaction.dart';

enum ReportMode {
  cashFlow,
  spending;

  String label(AppLocalizations l10n) => switch (this) {
        cashFlow => l10n.reportCashFlowMode,
        spending => l10n.reportSpendingMode,
      };
}

/// A report row can represent either a movement in a cash account or a
/// purchase booked on a credit card. It does not affect the ledger.
@immutable
class ReportRow {
  const ReportRow({
    required this.date,
    required this.type,
    required this.amount,
    required this.category,
    this.source = '',
    this.note = '',
    this.investment,
  });

  factory ReportRow.fromTransaction(
    Transaction tx, {
    String? category,
    String source = '',
    String? note,
  }) =>
      ReportRow(
        date: tx.date,
        type: tx.type,
        amount: tx.amount,
        category: category ?? tx.category,
        source: source,
        note: note ?? tx.note,
        investment: tx.investmentMovement,
      );

  final DateTime date;
  final TxType type;
  final double amount;
  final String category;
  final String source;
  final String note;
  final InvestmentMovement? investment;

  double get signedAmount => type == TxType.income ? amount : -amount;
}

typedef ReportPeriod = ({
  List<ReportRow> rows,
  MonthlySummary summary,
  List<CategorySlice> categories,
  double? depositResult,
});

/// Ringkasan arus kas untuk satu bulan.
@immutable
class MonthlySummary {
  const MonthlySummary({
    required this.month,
    required this.income,
    required this.expense,
  });

  /// Bulan yang diringkas (hari diabaikan).
  final DateTime month;
  final double income;
  final double expense;

  /// Selisih = pemasukan - pengeluaran.
  double get net => income - expense;
}

/// Porsi satu kategori pada breakdown pengeluaran.
@immutable
class CategorySlice {
  const CategorySlice({required this.label, required this.amount});
  final String label;
  final double amount;
}

/// Kumpulan perhitungan laporan dari daftar transaksi.
///
/// Transfer antar akun **tidak** dihitung sebagai pemasukan/pengeluaran
/// karena hanya memindahkan uang milik sendiri.
class Report {
  Report._();

  static List<ReportRow> rows(
      AppState state, ReportMode mode, AppLocalizations l10n) {
    final names = {
      for (final account in state.accounts) account.id: account.name
    };
    final cardGroups = {
      for (final debt in state.debts)
        if (debt.type == DebtType.creditCard) debt.id: debt,
    };
    final cardNames = {
      for (final group in cardGroups.values)
        for (final card in group.cardSettings?.cards ?? const [])
          (group.id, card.id): card.identity.name,
    };
    final entries = <ReportRow>[];
    for (final tx in state.transactions) {
      final cardPayment =
          tx.isCardPayment || cardGroups.containsKey(tx.linkedDebtId);
      final investment = tx.investmentMovement != null ||
          tx.category == 'Beli Saham' ||
          tx.category == 'Jual Saham';
      if (mode == ReportMode.spending &&
          (tx.type != TxType.expense || cardPayment || investment)) {
        continue;
      }
      final source = names[tx.accountId] ?? '-';
      final movement = tx.investmentMovement;
      final deposit = movement?.kind.isDeposit ?? false;
      final result = movement?.realizedResult;
      entries.add(ReportRow.fromTransaction(
        tx,
        category: cardPayment
            ? l10n.reportCardPaymentCategory
            : investment
                ? l10n.tabInvestments
                : null,
        source: tx.type == TxType.transfer
            ? '$source -> ${names[tx.toAccountId] ?? '-'}'
            : source,
        note: movement == null
            ? tx.note
            : [
                if (tx.note.isNotEmpty) tx.note,
                if (movement.grossAmount != 0)
                  '${deposit ? l10n.depositPrincipal : l10n.tradeGrossAmount} ${Fmt.rupiah(movement.grossAmount)}',
                if (movement.fee != 0)
                  '${l10n.tradeBrokerFee} ${Fmt.rupiah(movement.fee)}',
                if (result != null)
                  '${deposit ? l10n.reportDepositResult : l10n.investmentRealizedResult} ${Fmt.rupiahSigned(result)}',
              ].join(' · '),
      ));
    }
    if (mode == ReportMode.spending) {
      for (final purchase in state.cardPurchases) {
        final category = purchase.category.trim();
        entries.add(ReportRow(
          date: purchase.date,
          type: TxType.expense,
          amount: purchase.principal.toDouble(),
          category: category.isEmpty ? l10n.creditCards : category,
          source: cardNames[(purchase.cardId, purchase.physicalCardId)] ??
              cardGroups[purchase.cardId]?.name ??
              l10n.creditCards,
          note: purchase.merchant,
        ));
      }
    }
    return entries;
  }

  static bool _sameMonth(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month;

  static ReportPeriod periodFor(
      List<ReportRow> rows, DateTime month, String categoryFallback) {
    final selected = rows.where((row) => _sameMonth(row.date, month)).toList()
      ..sort((a, b) => b.date.compareTo(a.date));
    double? depositResult;
    for (final row in selected) {
      final movement = row.investment;
      if (movement?.kind.isDeposit == true &&
          movement!.realizedResult != null) {
        depositResult = (depositResult ?? 0) + movement.realizedResult!;
      }
    }
    return (
      rows: selected,
      summary: _summarize(selected, month),
      categories: _categories(selected, categoryFallback),
      depositResult: depositResult,
    );
  }

  /// Ringkasan pemasukan & pengeluaran untuk [month].
  static MonthlySummary forMonth(
    List<Transaction> txns,
    DateTime month,
  ) =>
      _summarize(
        txns
            .where((tx) => _sameMonth(tx.date, month))
            .map(ReportRow.fromTransaction),
        month,
      );

  static MonthlySummary _summarize(Iterable<ReportRow> rows, DateTime month) {
    double income = 0;
    double expense = 0;
    for (final t in rows) {
      if (t.type == TxType.income) income += t.amount;
      if (t.type == TxType.expense) expense += t.amount;
    }
    return MonthlySummary(
      month: DateTime(month.year, month.month),
      income: income,
      expense: expense,
    );
  }

  /// Breakdown pengeluaran per kategori pada [month], urut dari terbesar.
  /// Transaksi tanpa kategori dikelompokkan sebagai 'Lainnya'.
  static List<CategorySlice> expenseByCategory(
    List<Transaction> txns,
    DateTime month, {
    String categoryFallback = 'Lainnya',
  }) =>
      _categories(
        txns
            .where((tx) => _sameMonth(tx.date, month))
            .map(ReportRow.fromTransaction),
        categoryFallback,
      );

  static List<CategorySlice> _categories(
      Iterable<ReportRow> rows, String categoryFallback) {
    final map = <String, double>{};
    for (final t in rows) {
      if (t.type != TxType.expense) continue;
      final key =
          t.category.trim().isEmpty ? categoryFallback : t.category.trim();
      map[key] = (map[key] ?? 0) + t.amount;
    }
    final slices = [
      for (final e in map.entries) CategorySlice(label: e.key, amount: e.value),
    ]..sort((a, b) => b.amount.compareTo(a.amount));
    return slices;
  }

  /// Seri ringkasan [count] bulan terakhir hingga [anchor] (inklusif),
  /// urut dari paling lama ke paling baru.
  static List<MonthlySummary> lastMonths(
    List<Transaction> txns,
    DateTime anchor, {
    int count = 6,
  }) =>
      monthlySeries(
        txns.map(ReportRow.fromTransaction).toList(),
        anchor,
        count: count,
      );

  static List<MonthlySummary> monthlySeries(
    List<ReportRow> rows,
    DateTime anchor, {
    int count = 6,
  }) {
    final result = <MonthlySummary>[];
    for (var i = count - 1; i >= 0; i--) {
      final m = DateTime(anchor.year, anchor.month - i);
      result.add(_summarize(rows.where((row) => _sameMonth(row.date, m)), m));
    }
    return result;
  }

  /// Daftar bulan yang punya transaksi, urut terbaru dulu (untuk pemilih bulan).
  static List<DateTime> monthsWithData(List<Transaction> txns) {
    final set = <String, DateTime>{};
    for (final t in txns) {
      final m = DateTime(t.date.year, t.date.month);
      set['${m.year}-${m.month}'] = m;
    }
    final list = set.values.toList()..sort((a, b) => b.compareTo(a));
    return list;
  }
}
