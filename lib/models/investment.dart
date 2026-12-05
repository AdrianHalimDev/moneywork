import 'dart:math' as math;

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

enum DepositRenewalMode { nonAro, aro, aroPlus }

enum DepositEventKind { interest, renewal }

@immutable
class DepositEvent {
  const DepositEvent({
    required this.date,
    required this.kind,
    required this.interest,
    required this.principalBefore,
    required this.principalAfter,
    this.transactionId,
    this.isEstimated = true,
  });

  final DateTime date;
  final DepositEventKind kind;
  final double interest;
  final double principalBefore;
  final double principalAfter;
  final String? transactionId;
  final bool isEstimated;

  DepositEvent copyWith({double? interest, bool? isEstimated}) => DepositEvent(
        date: date,
        kind: kind,
        interest: interest ?? this.interest,
        principalBefore: principalBefore,
        principalAfter: principalAfter,
        transactionId: transactionId,
        isEstimated: isEstimated ?? this.isEstimated,
      );

  Map<String, dynamic> toJson() => {
        'date': date.toIso8601String(),
        'kind': kind.name,
        'interest': interest,
        'principalBefore': principalBefore,
        'principalAfter': principalAfter,
        if (transactionId != null) 'transactionId': transactionId,
        'isEstimated': isEstimated,
      };

  factory DepositEvent.fromJson(Map<String, dynamic> json) => DepositEvent(
        date: DateTime.parse(json['date'] as String),
        kind: DepositEventKind.values.byName(json['kind'] as String),
        interest: (json['interest'] as num).toDouble(),
        principalBefore: (json['principalBefore'] as num).toDouble(),
        principalAfter: (json['principalAfter'] as num).toDouble(),
        transactionId: json['transactionId'] as String?,
        isEstimated: json['isEstimated'] != false,
      );
}

@immutable
class DepositTerms {
  const DepositTerms({
    required this.startDate,
    required this.maturityDate,
    required this.annualRate,
    required this.taxRate,
    this.payout,
    this.renewalMode,
    this.payoutAccountId,
    this.tenorMonths,
    this.monthlyInterest = false,
    this.renewalDay,
    this.events = const [],
  });

  final DateTime startDate;
  final DateTime maturityDate;
  final double annualRate;
  final double taxRate;
  final DepositPayout? payout;
  final DepositRenewalMode? renewalMode;
  final String? payoutAccountId;
  final int? tenorMonths;
  final bool monthlyInterest;
  final int? renewalDay;
  final List<DepositEvent> events;

  DepositTerms withPayout(DepositPayout? value) =>
      copyWith(payout: value, clearPayout: value == null);

  DepositTerms copyWith({
    DateTime? startDate,
    DateTime? maturityDate,
    double? annualRate,
    double? taxRate,
    DepositPayout? payout,
    bool clearPayout = false,
    DepositRenewalMode? renewalMode,
    bool clearRenewalMode = false,
    String? payoutAccountId,
    bool clearPayoutAccount = false,
    int? tenorMonths,
    bool clearTenorMonths = false,
    bool? monthlyInterest,
    int? renewalDay,
    bool clearRenewalDay = false,
    List<DepositEvent>? events,
  }) =>
      DepositTerms(
        startDate: startDate ?? this.startDate,
        maturityDate: maturityDate ?? this.maturityDate,
        annualRate: annualRate ?? this.annualRate,
        taxRate: taxRate ?? this.taxRate,
        payout: clearPayout ? null : payout ?? this.payout,
        renewalMode: clearRenewalMode ? null : renewalMode ?? this.renewalMode,
        payoutAccountId:
            clearPayoutAccount ? null : payoutAccountId ?? this.payoutAccountId,
        tenorMonths: clearTenorMonths ? null : tenorMonths ?? this.tenorMonths,
        monthlyInterest: monthlyInterest ?? this.monthlyInterest,
        renewalDay: clearRenewalDay ? null : renewalDay ?? this.renewalDay,
        events: events ?? this.events,
      );

  static DateTime _calendarDay(DateTime date) =>
      DateTime.utc(date.year, date.month, date.day);

  bool isBeforeMaturity(DateTime day) =>
      _calendarDay(day).isBefore(_calendarDay(maturityDate));

  static int _daysInMonth(int year, int month) =>
      DateTime.utc(year, month + 1, 0).day;

  /// Retain the original day when a shorter month clamps a due date.
  int get anchorDay {
    final maxDay = _daysInMonth(maturityDate.year, maturityDate.month);
    return renewalDay ??
        (maturityDate.day == math.min(startDate.day, maxDay)
            ? startDate.day
            : maturityDate.day);
  }

  DateTime _monthAfter(DateTime date, int months) {
    final month = DateTime(date.year, date.month + months);
    return DateTime(month.year, month.month,
        math.min(anchorDay, _daysInMonth(month.year, month.month)));
  }

  DateTime? _creditedThrough({DateTime? through}) {
    final start = _calendarDay(startDate);
    final maturity = _calendarDay(maturityDate);
    final cutoff = through == null ? maturity : _calendarDay(through);
    DateTime? credited;
    for (final event in events) {
      final day = _calendarDay(event.date);
      if (event.kind == DepositEventKind.interest &&
          day.isAfter(start) &&
          day.isBefore(maturity) &&
          !day.isAfter(cutoff) &&
          (credited == null || day.isAfter(credited))) {
        credited = day;
      }
    }
    return credited;
  }

  DateTime? get nextEventDate {
    if (renewalMode == null || payout != null) return null;
    final maturity = DateUtils.dateOnly(maturityDate);
    if (renewalMode == DepositRenewalMode.aro && monthlyInterest) {
      final monthlyDue = _monthAfter(_creditedThrough() ?? startDate, 1);
      if (monthlyDue.isBefore(maturity)) return monthlyDue;
    }
    return maturity;
  }

  DateTime followingMaturity() {
    final months = tenorMonths;
    if (months == null || months < 1) {
      throw StateError('Tenor perpanjangan deposito belum diatur.');
    }
    return _monthAfter(maturityDate, months);
  }

  bool get isValid =>
      _calendarDay(maturityDate).isAfter(_calendarDay(startDate)) &&
      annualRate.isFinite &&
      annualRate >= 0 &&
      annualRate <= 100 &&
      taxRate.isFinite &&
      taxRate >= 0 &&
      taxRate <= 100 &&
      (renewalDay == null || (renewalDay! >= 1 && renewalDay! <= 31)) &&
      ((renewalMode != DepositRenewalMode.nonAro &&
              renewalMode != DepositRenewalMode.aro) ||
          (payoutAccountId?.trim().isNotEmpty ?? false)) &&
      ((renewalMode != DepositRenewalMode.aro &&
              renewalMode != DepositRenewalMode.aroPlus) ||
          (tenorMonths != null && tenorMonths! >= 1));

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

  /// Subtract the estimate through the last booked payment, even when that
  /// payment was later corrected to the actual amount received from the bank.
  double interestDue(double principal, DateTime day) {
    final net = estimate(principal, day).net;
    final credited = _creditedThrough(through: day);
    if (credited == null) return net;
    return math.max(0.0, net - estimate(principal, credited).net);
  }

  Map<String, dynamic> toJson() => {
        'startDate': startDate.toIso8601String(),
        'maturityDate': maturityDate.toIso8601String(),
        'annualRate': annualRate,
        'taxRate': taxRate,
        if (payout != null) 'payout': payout!.toJson(),
        if (renewalMode != null) 'renewalMode': renewalMode!.name,
        if (payoutAccountId != null) 'payoutAccountId': payoutAccountId,
        if (tenorMonths != null) 'tenorMonths': tenorMonths,
        if (monthlyInterest) 'monthlyInterest': true,
        if (renewalDay != null) 'renewalDay': renewalDay,
        if (events.isNotEmpty)
          'events': events.map((event) => event.toJson()).toList(),
      };

  factory DepositTerms.fromJson(Map<String, dynamic> json) => DepositTerms(
        startDate: DateTime.parse(json['startDate'] as String),
        maturityDate: DateTime.parse(json['maturityDate'] as String),
        annualRate: (json['annualRate'] as num).toDouble(),
        taxRate: (json['taxRate'] as num).toDouble(),
        payout: switch (json['payout']) {
          final Map<String, dynamic> value => DepositPayout.fromJson(value),
          _ => null,
        },
        renewalMode: DepositRenewalMode.values
            .where((mode) => mode.name == json['renewalMode'])
            .firstOrNull,
        payoutAccountId: json['payoutAccountId'] as String?,
        tenorMonths: (json['tenorMonths'] as num?)?.toInt(),
        monthlyInterest: json['monthlyInterest'] == true,
        renewalDay: (json['renewalDay'] as num?)?.toInt(),
        events: List.unmodifiable(((json['events'] as List?) ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(DepositEvent.fromJson)),
      );
}

@immutable
class DepositPayout {
  const DepositPayout(
      {required this.transactionId,
      required this.date,
      required this.amount,
      this.isEstimated = false});

  final String transactionId;
  final DateTime date;
  final double amount;
  final bool isEstimated;

  DepositPayout copyWith({double? amount, bool? isEstimated}) => DepositPayout(
        transactionId: transactionId,
        date: date,
        amount: amount ?? this.amount,
        isEstimated: isEstimated ?? this.isEstimated,
      );

  Map<String, dynamic> toJson() => {
        'transactionId': transactionId,
        'date': date.toIso8601String(),
        'amount': amount,
        if (isEstimated) 'isEstimated': true,
      };

  factory DepositPayout.fromJson(Map<String, dynamic> json) => DepositPayout(
        transactionId: json['transactionId'] as String,
        date: DateTime.parse(json['date'] as String),
        amount: (json['amount'] as num).toDouble(),
        isEstimated: json['isEstimated'] == true,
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
  bool get isRedeemed => deposit?.payout != null;

  /// Simbol untuk pembaruan harga otomatis.
  /// Crypto: id CoinGecko (mis. "bitcoin"). Saham: kode (mis. "BBCA").
  /// Kosong = harga diisi manual.
  final String ticker;
  final DateTime updatedAt;

  /// Modal awal = unit × harga beli.
  double get cost => quantity * buyPrice;

  /// Deposito memakai bunga bersih berjalan. Aset lain memakai harga terakhir.
  double get marketValue => valueOn(DateTime.now());

  double valueOn(DateTime day) {
    if (isRedeemed) return 0;
    final terms = deposit;
    return terms == null
        ? quantity * currentPrice
        : cost + terms.interestDue(cost, day);
  }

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
        'currentPrice': isRedeemed ? 0 : currentPrice,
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
