import 'package:flutter/foundation.dart';

import '../models/account.dart';
import '../models/credit_card.dart';
import '../models/debt.dart';
import '../models/investment.dart';
import '../models/receivable.dart';
import '../models/recurring_transaction.dart';
import '../models/transaction.dart';
import '../models/wishlist_item.dart';

/// Snapshot seluruh data aplikasi pada satu waktu.
///
/// Immutable: setiap perubahan menghasilkan [AppState] baru lewat [copyWith].
@immutable
class AppState {
  const AppState({
    this.accounts = const [],
    this.accountOrder = const [],
    this.transactions = const [],
    this.investments = const [],
    this.investmentOrder = const [],
    this.debts = const [],
    this.cardPurchases = const [],
    this.receivables = const [],
    this.wishlist = const [],
    this.recurring = const [],
    this.themeMode = 'system',
    this.locale = 'system',
    this.reminderHour = 20,
    this.reminderMinute = 0,
  });

  final List<Account> accounts;
  final List<String> accountOrder;

  Iterable<Account> get activeAccounts => accounts.where((a) => !a.archived);

  List<Account> get orderedAccounts =>
      List.unmodifiable(orderedAllAccounts.where((a) => !a.archived));

  List<Account> get archivedAccounts =>
      List.unmodifiable(orderedAllAccounts.where((a) => a.archived));

  /// Preferensi tampilan berdasarkan ID; rekening baru ditambahkan di akhir.
  List<Account> get orderedAllAccounts {
    final remaining = {for (final account in accounts) account.id: account};
    return List.unmodifiable([
      for (final id in accountOrder)
        if (remaining.containsKey(id)) remaining.remove(id)!,
      ...remaining.values,
    ]);
  }

  Iterable<RecurringTransaction> activeRecurringForAccount(String id) =>
      recurring.where(
          (r) => r.enabled && (r.accountId == id || r.toAccountId == id));

  bool canDeleteAccount(Account account) =>
      account.hasZeroBalance &&
      !transactions.any(
          (t) => t.accountId == account.id || t.toAccountId == account.id) &&
      !recurring.any(
          (r) => r.accountId == account.id || r.toAccountId == account.id) &&
      !wishlist.any((w) => w.savingAccountId == account.id) &&
      !investments.any((item) =>
          !item.isRedeemed &&
          item.deposit?.renewalMode != null &&
          item.deposit?.payoutAccountId == account.id);

  bool usesArchivedAccount(Transaction tx) => accounts.any(
      (a) => a.archived && (a.id == tx.accountId || a.id == tx.toAccountId));

  final List<Transaction> transactions;
  final List<Investment> investments;

  /// ID aset sesuai urutan pilihan pengguna; tersinkron dan ikut cadangan.
  final List<String> investmentOrder;

  /// Abaikan ID yang dihapus/duplikat, lalu tampilkan aset baru di akhir.
  List<Investment> get orderedInvestments {
    final remaining = {
      for (final item in investments)
        if (!item.isRedeemed) item.id: item,
    };
    return List.unmodifiable([
      for (final id in investmentOrder)
        if (remaining.containsKey(id)) remaining.remove(id)!,
      ...remaining.values,
    ]);
  }

  final List<Debt> debts;
  final List<CardPurchase> cardPurchases;

  Iterable<CardPurchase> purchasesFor(String cardId) =>
      cardPurchases.where((purchase) => purchase.cardId == cardId);

  Iterable<Transaction> paymentsFor(String cardId) =>
      transactions.where((transaction) => transaction.linkedDebtId == cardId);

  bool hasCreditCardHistory(String groupId) =>
      purchasesFor(groupId).isNotEmpty || paymentsFor(groupId).isNotEmpty;

  final List<Receivable> receivables;
  final List<WishlistItem> wishlist;
  final List<RecurringTransaction> recurring;

  /// Preferensi tema: 'system', 'light', atau 'dark'. Tersinkron per akun.
  final String themeMode;

  /// Preferensi bahasa: 'system', 'id', 'en', atau 'zh'.
  final String locale;

  /// Jam & menit pengingat harian "catat transaksi" (default 20:00).
  final int reminderHour;
  final int reminderMinute;

  // --- Ringkasan kekayaan bersih ---

  /// Total saldo rekening aktif.
  double get totalCash => activeAccounts.fold(0, (sum, a) => sum + a.balance);

  /// Total nilai pasar seluruh investasi.
  double get totalInvestment =>
      investments.fold(0, (sum, i) => sum + i.marketValue);

  /// Total sisa utang.
  double get totalDebt => debts.fold(
      0,
      (sum, d) =>
          d.cardSettings != null && d.remaining < 0 ? sum : sum + d.remaining);

  /// Kelebihan pembayaran yang tersedia untuk tagihan kartu berikutnya.
  double get totalCardCredit => debts
      .where((d) => d.cardSettings != null && d.remaining < 0)
      .fold(0, (sum, d) => sum - d.remaining);

  /// Total piutang (uang yang dipinjam orang lain ke kita).
  double get totalReceivable =>
      receivables.fold(0, (sum, r) => sum + r.remaining);

  /// Kekayaan bersih = aset - utang.
  double get netWorth => totalAssets - totalDebt;

  /// Total aset (tanpa dikurangi utang).
  double get totalAssets =>
      totalCash + totalInvestment + totalReceivable + totalCardCredit;

  AppState copyWith({
    List<Account>? accounts,
    List<String>? accountOrder,
    List<Transaction>? transactions,
    List<Investment>? investments,
    List<String>? investmentOrder,
    List<Debt>? debts,
    List<CardPurchase>? cardPurchases,
    List<Receivable>? receivables,
    List<WishlistItem>? wishlist,
    List<RecurringTransaction>? recurring,
    String? themeMode,
    String? locale,
    int? reminderHour,
    int? reminderMinute,
  }) {
    return AppState(
      accounts: accounts ?? this.accounts,
      accountOrder: accountOrder ?? this.accountOrder,
      transactions: transactions ?? this.transactions,
      investments: investments ?? this.investments,
      investmentOrder: investmentOrder ?? this.investmentOrder,
      debts: debts ?? this.debts,
      cardPurchases: cardPurchases ?? this.cardPurchases,
      receivables: receivables ?? this.receivables,
      wishlist: wishlist ?? this.wishlist,
      recurring: recurring ?? this.recurring,
      themeMode: themeMode ?? this.themeMode,
      locale: locale ?? this.locale,
      reminderHour: reminderHour ?? this.reminderHour,
      reminderMinute: reminderMinute ?? this.reminderMinute,
    );
  }

  Map<String, dynamic> toJson() => {
        'accounts': accounts.map((e) => e.toJson()).toList(),
        'accountOrder': accountOrder,
        'transactions': transactions.map((e) => e.toJson()).toList(),
        'investments': investments.map((e) => e.toJson()).toList(),
        'investmentOrder': investmentOrder,
        'debts': debts.map((e) => e.toJson()).toList(),
        'cardPurchases': cardPurchases.map((e) => e.toJson()).toList(),
        'receivables': receivables.map((e) => e.toJson()).toList(),
        'wishlist': wishlist.map((e) => e.toJson()).toList(),
        'recurring': recurring.map((e) => e.toJson()).toList(),
        'themeMode': themeMode,
        'locale': locale,
        'reminderHour': reminderHour,
        'reminderMinute': reminderMinute,
      };

  factory AppState.fromJson(Map<String, dynamic> json) {
    return AppState(
      accounts: _parseList(json['accounts'], Account.fromJson),
      accountOrder: (json['accountOrder'] as List<dynamic>?)
              ?.whereType<String>()
              .toList(growable: false) ??
          const [],
      transactions: _parseList(json['transactions'], Transaction.fromJson),
      investments: _parseList(json['investments'], Investment.fromJson),
      investmentOrder: (json['investmentOrder'] as List<dynamic>?)
              ?.whereType<String>()
              .toList(growable: false) ??
          const [],
      debts: _parseList(json['debts'], Debt.fromJson),
      cardPurchases: _parseList(json['cardPurchases'], CardPurchase.fromJson),
      receivables: _parseList(json['receivables'], Receivable.fromJson),
      wishlist: _parseList(json['wishlist'], WishlistItem.fromJson),
      recurring: _parseList(json['recurring'], RecurringTransaction.fromJson),
      themeMode: json['themeMode'] as String? ?? 'system',
      locale: json['locale'] as String? ?? 'system',
      reminderHour: (json['reminderHour'] as num?)?.toInt() ?? 20,
      reminderMinute: (json['reminderMinute'] as num?)?.toInt() ?? 0,
    );
  }
}

/// Helper top-level untuk mem-parsing list JSON menjadi list model.
///
/// Sengaja diletakkan di luar factory constructor: fungsi generic yang
/// di-nest dalam constructor memicu bug pada compiler dev web (DDC).
List<T> _parseList<T>(
  dynamic raw,
  T Function(Map<String, dynamic>) fromJson,
) {
  final list = raw as List<dynamic>? ?? const [];
  return list
      .map((e) => fromJson(e as Map<String, dynamic>))
      .toList(growable: false);
}
