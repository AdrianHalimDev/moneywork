import 'package:flutter/material.dart';

import 'package:moneywork/l10n/app_localizations.dart';

/// Kelas aset investasi.
enum InvestmentType {
  stock,
  mutualFund,
  crypto,
  gold,
  deposit,
  other;

  String label(AppLocalizations l10n) => switch (this) {
        InvestmentType.stock => l10n.invTypeStock,
        InvestmentType.mutualFund => l10n.invTypeMutualFund,
        InvestmentType.crypto => l10n.invTypeCrypto,
        InvestmentType.gold => l10n.invTypeGold,
        InvestmentType.deposit => l10n.depositType,
        InvestmentType.other => l10n.invTypeOther,
      };

  /// Saham IDX diperdagangkan per lot (1 lot = 100 lembar).
  bool get tradedInLots => this == InvestmentType.stock;

  IconData get icon => switch (this) {
        InvestmentType.stock => Icons.show_chart,
        InvestmentType.mutualFund => Icons.pie_chart_outline,
        InvestmentType.crypto => Icons.currency_bitcoin,
        InvestmentType.gold => Icons.diamond_outlined,
        InvestmentType.deposit => Icons.lock_clock_outlined,
        InvestmentType.other => Icons.savings_outlined,
      };
}

/// Investasi: saham, reksadana, crypto, emas.
///
/// Menyimpan jumlah unit, harga rata-rata beli, dan harga sekarang
/// untuk menghitung nilai & keuntungan/kerugian.
/// Jumlah lembar saham dalam satu lot di Bursa Efek Indonesia.
const int sharesPerLot = 100;

@immutable
class DepositTerms {
  const DepositTerms({
    required this.startDate,
    required this.maturityDate,
    required this.annualRate,
    required this.taxRate,
  });

  final DateTime startDate;
  final DateTime maturityDate;
  final double annualRate;
  final double taxRate;

  static DateTime _calendarDay(DateTime date) =>
      DateTime.utc(date.year, date.month, date.day);

  bool get isValid =>
      _calendarDay(maturityDate).isAfter(_calendarDay(startDate)) &&
      annualRate.isFinite &&
      annualRate >= 0 &&
      annualRate <= 100 &&
      taxRate.isFinite &&
      taxRate >= 0 &&
      taxRate <= 100;

  ({double gross, double tax, double net, double value}) estimate(
      double principal, DateTime through) {
    final start = _calendarDay(startDate);
    final maturity = _calendarDay(maturityDate);
    final day = _calendarDay(through);
    final end = day.isAfter(maturity) ? maturity : day;
    final days = end.isBefore(start) ? 0 : end.difference(start).inDays;
    final rawInterest = principal * (annualRate / 100) * (days / 365);
    final gross = rawInterest.roundToDouble();
    final tax = (rawInterest * (taxRate / 100)).roundToDouble();
    final net = gross - tax;
    return (gross: gross, tax: tax, net: net, value: principal + net);
  }

  Map<String, dynamic> toJson() => {
        'startDate': startDate.toIso8601String(),
        'maturityDate': maturityDate.toIso8601String(),
        'annualRate': annualRate,
        'taxRate': taxRate,
      };

  factory DepositTerms.fromJson(Map<String, dynamic> json) => DepositTerms(
        startDate: DateTime.parse(json['startDate'] as String),
        maturityDate: DateTime.parse(json['maturityDate'] as String),
        annualRate: (json['annualRate'] as num).toDouble(),
        taxRate: (json['taxRate'] as num).toDouble(),
      );
}

@immutable
class Investment {
  const Investment({
    required this.id,
    required this.name,
    required this.type,
    required this.quantity,
    required this.buyPrice,
    required this.currentPrice,
    this.ticker = '',
    this.deposit,
    required this.updatedAt,
  });

  final String id;
  final String name;
  final InvestmentType type;
  final double quantity;
  final double buyPrice;
  final double currentPrice;
  final DepositTerms? deposit;

  /// Simbol untuk pembaruan harga otomatis.
  /// Crypto: id CoinGecko (mis. "bitcoin"). Saham: kode (mis. "BBCA").
  /// Kosong = harga diisi manual.
  final String ticker;
  final DateTime updatedAt;

  /// Modal awal = unit × harga beli.
  double get cost => quantity * buyPrice;

  /// Deposito memakai bunga bersih berjalan. Aset lain memakai harga terakhir.
  double get marketValue => valueOn(DateTime.now());

  double valueOn(DateTime day) =>
      deposit?.estimate(cost, day).value ?? quantity * currentPrice;

  /// Keuntungan/kerugian dalam Rupiah.
  double get gain => marketValue - cost;

  /// Keuntungan/kerugian dalam persen.
  double get gainPercent => cost == 0 ? 0 : (gain / cost) * 100;

  /// Jumlah lot untuk saham (1 lot = [sharesPerLot] lembar).
  /// [quantity] selalu disimpan dalam lembar agar perhitungan nilai konsisten.
  double get lots => quantity / sharesPerLot;

  Investment copyWith({
    String? name,
    InvestmentType? type,
    double? quantity,
    double? buyPrice,
    double? currentPrice,
    String? ticker,
    DepositTerms? deposit,
    DateTime? updatedAt,
  }) {
    final nextType = type ?? this.type;
    return Investment(
      id: id,
      name: name ?? this.name,
      type: nextType,
      quantity: quantity ?? this.quantity,
      buyPrice: buyPrice ?? this.buyPrice,
      currentPrice: currentPrice ?? this.currentPrice,
      ticker: ticker ?? this.ticker,
      deposit:
          nextType == InvestmentType.deposit ? deposit ?? this.deposit : null,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        // Older builds can still load the base investment and its saved value.
        'type': type == InvestmentType.deposit
            ? InvestmentType.other.name
            : type.name,
        'quantity': quantity,
        'buyPrice': buyPrice,
        'currentPrice': currentPrice,
        'ticker': ticker,
        if (deposit != null) 'deposit': deposit!.toJson(),
        'updatedAt': updatedAt.toIso8601String(),
      };

  factory Investment.fromJson(Map<String, dynamic> json) => Investment(
        id: json['id'] as String,
        name: json['name'] as String,
        type: json['deposit'] is Map<String, dynamic>
            ? InvestmentType.deposit
            : InvestmentType.values.byName(json['type'] as String),
        quantity: (json['quantity'] as num).toDouble(),
        buyPrice: (json['buyPrice'] as num).toDouble(),
        currentPrice: (json['currentPrice'] as num).toDouble(),
        ticker: json['ticker'] as String? ?? '',
        deposit: switch (json['deposit']) {
          final Map<String, dynamic> terms => DepositTerms.fromJson(terms),
          _ => null,
        },
        updatedAt: DateTime.parse(json['updatedAt'] as String),
      );
}
