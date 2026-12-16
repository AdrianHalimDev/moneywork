import 'package:flutter/material.dart';

import 'package:moneywork/l10n/app_localizations.dart';

import 'investment_movement.dart';

/// Jenis transaksi arus kas.
enum TxType {
  income,
  expense,
  transfer;

  String label(AppLocalizations l10n) => switch (this) {
        TxType.income => l10n.segmentIncome,
        TxType.expense => l10n.segmentExpense,
        TxType.transfer => l10n.segmentTransfer,
      };
}

typedef CardInstallmentTarget = ({String purchaseId, int index});

/// Transaksi: pemasukan, pengeluaran, atau transfer antar akun.
///
/// - income/expense memakai [accountId].
/// - transfer memakai [accountId] (sumber) dan [toAccountId] (tujuan).
@immutable
class Transaction {
  const Transaction({
    required this.id,
    required this.type,
    required this.amount,
    required this.accountId,
    this.toAccountId,
    this.category = '',
    this.note = '',
    this.linkedDebtId,
    this.cardInstallment,
    this.isCardPayment = false,
    this.linkedReceivableId,
    this.linkedTransferId,
    this.linkedWishId,
    this.recurringId,
    this.balanceApplied = true,
    this.statementImportKey,
    this.statementMatchKeys = const {},
    this.investmentMovement,
    required this.date,
  });

  final String id;
  final TxType type;
  final double amount;
  final String accountId;
  final String? toAccountId;
  final String category;
  final String note;

  /// Jika transaksi ini adalah pembayaran utang, menyimpan id utang terkait
  /// agar penghapusan transaksi bisa mengembalikan sisa utang.
  final String? linkedDebtId;
  final CardInstallmentTarget? cardInstallment;

  /// Retains the cash movement's meaning after its card group is removed.
  final bool isCardPayment;

  /// Jika transaksi ini adalah penerimaan piutang, menyimpan id piutang
  /// terkait agar penghapusan transaksi bisa mengembalikan sisa piutang.
  final String? linkedReceivableId;

  /// Jika transaksi ini adalah biaya admin sebuah transfer, menyimpan id
  /// transfer terkait. Admin dicatat sebagai pengeluaran terpisah (kategori
  /// "Biaya Admin") agar tetap tertracking, dan ikut terhapus bila transfernya
  /// dihapus.
  final String? linkedTransferId;

  /// Links a withdrawal to the wishlist progress it funded.
  final String? linkedWishId;

  /// The monthly template that produced this transaction.
  final String? recurringId;

  /// False for imported historical statement rows already included in the
  /// account's current balance. Editing or deleting them must not move cash.
  final bool balanceApplied;

  /// Identitas baris PDF, disimpan terenkripsi bersama transaksi. Tetap
  /// dipertahankan saat catatan dikoreksi agar impor ulang tidak menggandakannya.
  final String? statementImportKey;

  /// Identitas baris yang diperiksa terhadap transaksi yang sudah tercatat.
  /// Transfer dapat diperiksa secara terpisah dari rekening sumber dan tujuan.
  final Map<String, String> statementMatchKeys;

  String? statementKeyFor(String id) =>
      statementMatchKeys[id] ?? (accountId == id ? statementImportKey : null);

  final InvestmentMovement? investmentMovement;
  final DateTime date;

  /// Dampak ke saldo akun [accountId].
  /// income: +, expense: -, transfer: - (keluar dari sumber).
  double get signedAmount => switch (type) {
        TxType.income => amount,
        TxType.expense => -amount,
        TxType.transfer => -amount,
      };

  Transaction copyWith({
    TxType? type,
    double? amount,
    String? accountId,
    String? toAccountId,
    String? category,
    String? note,
    String? linkedDebtId,
    bool clearLinkedDebtId = false,
    CardInstallmentTarget? cardInstallment,
    bool clearCardInstallment = false,
    bool? isCardPayment,
    String? linkedReceivableId,
    String? linkedTransferId,
    String? linkedWishId,
    String? recurringId,
    bool? balanceApplied,
    String? statementImportKey,
    Map<String, String>? statementMatchKeys,
    InvestmentMovement? investmentMovement,
    bool clearInvestmentMovement = false,
    DateTime? date,
  }) {
    return Transaction(
      id: id,
      type: type ?? this.type,
      amount: amount ?? this.amount,
      accountId: accountId ?? this.accountId,
      toAccountId: toAccountId ?? this.toAccountId,
      category: category ?? this.category,
      note: note ?? this.note,
      linkedDebtId:
          clearLinkedDebtId ? null : linkedDebtId ?? this.linkedDebtId,
      cardInstallment: clearLinkedDebtId || clearCardInstallment
          ? null
          : cardInstallment ?? this.cardInstallment,
      isCardPayment: isCardPayment ?? this.isCardPayment,
      linkedReceivableId: linkedReceivableId ?? this.linkedReceivableId,
      linkedTransferId: linkedTransferId ?? this.linkedTransferId,
      linkedWishId: linkedWishId ?? this.linkedWishId,
      recurringId: recurringId ?? this.recurringId,
      balanceApplied: balanceApplied ?? this.balanceApplied,
      statementImportKey: statementImportKey ?? this.statementImportKey,
      statementMatchKeys: statementMatchKeys ?? this.statementMatchKeys,
      investmentMovement: clearInvestmentMovement
          ? null
          : investmentMovement ?? this.investmentMovement,
      date: date ?? this.date,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'type': type.name,
        'amount': amount,
        'accountId': accountId,
        'toAccountId': toAccountId,
        'category': category,
        'note': note,
        'linkedDebtId': linkedDebtId,
        if (isCardPayment) 'isCardPayment': true,
        if (cardInstallment case final target?)
          'cardInstallment': {
            'purchaseId': target.purchaseId,
            'index': target.index
          },
        'linkedReceivableId': linkedReceivableId,
        'linkedTransferId': linkedTransferId,
        if (linkedWishId != null) 'linkedWishId': linkedWishId,
        if (recurringId != null) 'recurringId': recurringId,
        'balanceApplied': balanceApplied,
        if (statementImportKey != null)
          'statementImportKey': statementImportKey,
        if (statementMatchKeys.isNotEmpty)
          'statementMatchKeys': statementMatchKeys,
        if (investmentMovement != null)
          'investmentMovement': investmentMovement!.toJson(),
        'date': date.toIso8601String(),
      };

  factory Transaction.fromJson(Map<String, dynamic> json) => Transaction(
        id: json['id'] as String,
        type: TxType.values.byName(json['type'] as String),
        amount: (json['amount'] as num).toDouble(),
        accountId: json['accountId'] as String,
        toAccountId: json['toAccountId'] as String?,
        category: json['category'] as String? ?? '',
        note: json['note'] as String? ?? '',
        linkedDebtId: json['linkedDebtId'] as String?,
        isCardPayment: json['isCardPayment'] as bool? ?? false,
        cardInstallment: switch (json['cardInstallment']) {
          {'purchaseId': final String id, 'index': final int i} => (
              purchaseId: id,
              index: i
            ),
          _ => null,
        },
        linkedReceivableId: json['linkedReceivableId'] as String?,
        linkedTransferId: json['linkedTransferId'] as String?,
        linkedWishId: json['linkedWishId'] as String?,
        recurringId: json['recurringId'] as String?,
        balanceApplied: json['balanceApplied'] as bool? ?? true,
        statementImportKey: json['statementImportKey'] as String?,
        statementMatchKeys: Map.unmodifiable(
            (json['statementMatchKeys'] as Map<String, dynamic>? ?? const {})
                .map((accountId, key) => MapEntry(accountId, key as String))),
        investmentMovement: switch (json['investmentMovement']) {
          final Map<String, dynamic> movement =>
            InvestmentMovement.fromJson(movement),
          _ => null,
        },
        date: DateTime.parse(json['date'] as String),
      );
}
