import 'dart:convert';

import '../data/app_state.dart';

/// Bentuk dokumen Firestore v2 sebelum enkripsi. Setiap entitas memakai satu
/// dokumen, sehingga penambahan transaksi dari dua perangkat mempunyai ID
/// berbeda dan tidak mengganti seluruh AppState.
///
/// Saldo akun disimpan sebagai nilai awal dan dihitung dari transaksi ketika
/// membaca. Sisa utang/piutang disimpan langsung agar dua pembayaran serentak
/// pada kewajiban yang sama dapat dideteksi sebagai konflik revisi.
class RecordCodec {
  static const investmentOrderKey = 'settings/investment-order';
  static const accountOrderKey = 'settings/account-order';
  static const collections = <String>[
    'accounts',
    'transactions',
    'investments',
    'debts',
    'cardPurchases',
    'receivables',
    'wishlist',
    'recurring',
  ];

  static Map<String, Map<String, dynamic>> encode(AppState state) {
    final json = state.toJson();
    final records = <String, Map<String, dynamic>>{};
    final transactions = state.transactions;

    for (final collection in collections) {
      for (final raw in json[collection] as List<dynamic>) {
        final item = Map<String, dynamic>.from(raw as Map);
        final id = item['id'] as String;
        if (collection == 'accounts') {
          final adjustment = transactions.fold<double>(0, (sum, tx) {
            if (!tx.balanceApplied) return sum;
            var delta = tx.accountId == id ? tx.signedAmount : 0.0;
            if (tx.toAccountId == id && tx.type.name == 'transfer') {
              delta += tx.amount;
            }
            return sum + delta;
          });
          item['balance'] = (item['balance'] as num).toDouble() - adjustment;
        }
        if (collection == 'debts') {
          final settings = item.remove('cardSettings');
          if (settings is Map<String, dynamic>) {
            records['cardSettings/$id'] = settings;
          }
        }
        if (collection == 'investments') {
          final terms = item.remove('deposit');
          if (terms is Map<String, dynamic>) {
            records['depositTerms/$id'] = terms;
          }
        }
        records['$collection/$id'] = item;
      }
    }
    records['settings/main'] = {
      'themeMode': json['themeMode'],
      'locale': json['locale'],
      'reminderHour': json['reminderHour'],
      'reminderMinute': json['reminderMinute'],
    };
    records[investmentOrderKey] = {'ids': state.investmentOrder};
    records[accountOrderKey] = {'ids': state.accountOrder};
    return records;
  }

  static AppState decode(Map<String, Map<String, dynamic>> records) {
    final json = <String, dynamic>{
      for (final collection in collections)
        collection: <Map<String, dynamic>>[],
      ...?records['settings/main'],
      'investmentOrder':
          records[investmentOrderKey]?['ids'] ?? const <String>[],
      'accountOrder': records[accountOrderKey]?['ids'] ?? const <String>[],
    };
    for (final entry in records.entries) {
      final parts = entry.key.split('/');
      if (parts.length != 2 || !collections.contains(parts[0])) continue;
      final item = Map<String, dynamic>.from(entry.value);
      if (parts[0] == 'debts') {
        final settings = records['cardSettings/${parts[1]}'];
        if (settings != null) item['cardSettings'] = settings;
      }
      if (parts[0] == 'investments') {
        final terms = records['depositTerms/${parts[1]}'];
        if (terms != null) item['deposit'] = terms;
      }
      (json[parts[0]] as List<Map<String, dynamic>>).add(item);
    }
    final transactions = json['transactions'] as List<Map<String, dynamic>>;
    for (final account in json['accounts'] as List<Map<String, dynamic>>) {
      final id = account['id'];
      var balance = (account['balance'] as num).toDouble();
      for (final tx in transactions) {
        if (tx['balanceApplied'] == false) continue;
        final amount = (tx['amount'] as num).toDouble();
        if (tx['accountId'] == id) {
          balance += tx['type'] == 'income' ? amount : -amount;
        }
        if (tx['type'] == 'transfer' && tx['toAccountId'] == id) {
          balance += amount;
        }
      }
      account['balance'] = balance;
    }
    return AppState.fromJson(json);
  }

  /// Dokumen akun yang diperiksa saat transaksi atau referensi rekening berubah.
  /// Revisi rekening melindungi saldo dan keputusan untuk mengarsipkan rekening.
  static Set<String> affectedAccountKeys(
    Map<String, Map<String, dynamic>> before,
    Map<String, Map<String, dynamic>> after,
    Iterable<String> keys,
  ) {
    final affected = <String>{};
    for (final key in keys) {
      final hasTransferLeg =
          key.startsWith('transactions/') || key.startsWith('recurring/');
      final isWish = key.startsWith('wishlist/');
      if (!hasTransferLeg && !isWish) continue;
      for (final record in [before[key], after[key]]) {
        if (record == null) continue;
        final accountId = record[isWish ? 'savingAccountId' : 'accountId'];
        if (accountId is String) {
          affected.add('accounts/$accountId');
        }
        if (hasTransferLeg &&
            record['type'] == 'transfer' &&
            record['toAccountId'] is String) {
          affected.add('accounts/${record['toAccountId']}');
        }
      }
    }
    return affected;
  }

  /// Changes to installment schedules also conflict with concurrent payments
  /// even when the total card balance stays the same.
  static Set<String> affectedCardKeys(
    Map<String, Map<String, dynamic>> before,
    Map<String, Map<String, dynamic>> after,
    Iterable<String> keys,
  ) {
    final affected = <String>{};
    for (final key in keys) {
      if (key.startsWith('cardSettings/')) {
        affected.add('debts/${key.substring('cardSettings/'.length)}');
      } else if (key.startsWith('cardPurchases/')) {
        for (final record in [before[key], after[key]]) {
          if (record?['cardId'] case final String id) affected.add('debts/$id');
        }
      } else if (key.startsWith('transactions/')) {
        for (final record in [before[key], after[key]]) {
          if (record == null) continue;
          final debtId = record['linkedDebtId'];
          if (record['cardInstallment'] is Map && debtId is String) {
            affected.add('debts/$debtId');
          }
        }
      }
    }
    return affected;
  }

  static bool isCardRecord(String key) =>
      key.startsWith('cardSettings/') || key.startsWith('cardPurchases/');

  static bool isDepositRecord(String key) => key.startsWith('depositTerms/');

  /// Membandingkan bentuk JSON, bukan identitas object Dart.
  static Set<String> changedKeys(
    Map<String, Map<String, dynamic>> before,
    Map<String, Map<String, dynamic>> after,
  ) =>
      {
        for (final key in {...before.keys, ...after.keys})
          if (jsonEncode(before[key]) != jsonEncode(after[key])) key,
      };
}
