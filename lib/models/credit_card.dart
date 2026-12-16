import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import 'transaction.dart';

DateTime billingMonth(DateTime date) => DateTime(date.year, date.month);

DateTime _calendarDay(DateTime date) =>
    DateTime(date.year, date.month, date.day);

int monthsBetween(DateTime first, DateTime last) =>
    (last.year - first.year) * 12 + last.month - first.month;

@immutable
class CardDesign {
  const CardDesign(this.id);

  static const slate = CardDesign('slate');
  static const emerald = CardDesign('emerald');
  static const bcaEveryday = CardDesign('bcaEveryday');
  static const bcaVisaBatman = CardDesign('bcaVisaBatman');

  final String id;

  @override
  bool operator ==(Object other) => other is CardDesign && other.id == id;

  @override
  int get hashCode => id.hashCode;
}

typedef CardIdentity = ({String name, CardDesign design, String lastFour});
typedef CardInstallmentPlan = ({
  int count,
  int fee,
  DateTime firstBill,
  int paidBeforeTracking,
  int? installmentAmount
});

@immutable
class PhysicalCreditCard {
  const PhysicalCreditCard(this.id, this.identity);

  final String id;
  final CardIdentity identity;

  String get label => identity.lastFour.isEmpty
      ? identity.name
      : '${identity.name} •••• ${identity.lastFour}';

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': identity.name,
        'design': identity.design.id,
        if (identity.lastFour.isNotEmpty) 'lastFour': identity.lastFour,
      };

  factory PhysicalCreditCard.fromJson(Map<String, dynamic> json) =>
      PhysicalCreditCard(json['id'] as String, (
        name: json['name'] as String,
        design: CardDesign(json['design'] as String? ?? CardDesign.slate.id),
        lastFour: json['lastFour'] as String? ?? '',
      ));
}

@immutable
class CreditCardSettings {
  const CreditCardSettings({
    required this.limit,
    required this.closingDay,
    required this.dueDay,
    required this.openingBalance,
    required this.openingMonth,
    this.cards = const [],
  });

  final double limit;
  final int closingDay;
  final int dueDay;
  final double openingBalance;
  final DateTime openingMonth;
  final List<PhysicalCreditCard> cards;

  double availableLimitFor(double outstanding) =>
      (limit - outstanding).clamp(0.0, limit).toDouble();

  CreditCardSettings withCards(List<PhysicalCreditCard> cards) =>
      CreditCardSettings(
          limit: limit,
          closingDay: closingDay,
          dueDay: dueDay,
          openingBalance: openingBalance,
          openingMonth: openingMonth,
          cards: List.unmodifiable(cards));

  DateTime _dayInMonth(DateTime month, int day) => DateTime(month.year,
      month.month, math.min(day, DateTime(month.year, month.month + 1, 0).day));

  DateTime dueDate(DateTime month) => _dayInMonth(month, dueDay);

  DateTime closingDate(DateTime dueMonth) => _dayInMonth(
      DateTime(dueMonth.year, dueMonth.month - (dueDay <= closingDay ? 1 : 0)),
      closingDay);

  // Transactions on the closing day are included in that statement.
  DateTime firstBillFor(DateTime purchase) {
    final day = DateTime(purchase.year, purchase.month, purchase.day);
    final close = _dayInMonth(purchase, closingDay);
    return DateTime(
        purchase.year,
        purchase.month +
            (day.isAfter(close) ? 1 : 0) +
            (dueDay <= closingDay ? 1 : 0));
  }

  Map<String, dynamic> toJson() => {
        'limit': limit,
        'closingDay': closingDay,
        'dueDay': dueDay,
        'openingBalance': openingBalance,
        'openingMonth': openingMonth.toIso8601String(),
        if (cards.isNotEmpty)
          'cards': cards.map((card) => card.toJson()).toList(),
      };

  factory CreditCardSettings.fromJson(Map<String, dynamic> json) =>
      CreditCardSettings(
        limit: (json['limit'] as num).toDouble(),
        closingDay: json['closingDay'] as int,
        dueDay: json['dueDay'] as int,
        openingBalance: (json['openingBalance'] as num).toDouble(),
        openingMonth: DateTime.parse(json['openingMonth'] as String),
        cards: List.unmodifiable(
          (json['cards'] as List<dynamic>? ?? const []).map((value) =>
              PhysicalCreditCard.fromJson(value as Map<String, dynamic>)),
        ),
      );
}

@immutable
class CardPurchase {
  const CardPurchase({
    required this.id,
    required this.cardId,
    required this.merchant,
    required this.principal,
    required this.date,
    required this.firstBill,
    DateTime? regularBill,
    this.installments = 1,
    this.fee = 0,
    this.installmentAmount,
    this.paidBeforeTracking = 0,
    this.postingDate,
    this.physicalCardId,
    this.category = '',
  }) : regularBill = regularBill ?? firstBill;

  final String id;
  final String cardId;
  final String merchant;
  final int principal;
  final DateTime date;
  final DateTime firstBill;
  final DateTime regularBill;
  final int installments;
  final int fee;
  final int? installmentAmount;
  final int paidBeforeTracking;
  final DateTime? postingDate;
  final String? physicalCardId;
  final String category;

  DateTime get bookedOn => postingDate ?? date;
  int get total => principal + fee;
  int get installmentTotal => installments + paidBeforeTracking;
  bool get isInstallment => installmentTotal > 1;
  int installmentNumber(int index) => paidBeforeTracking + index + 1;

  // Spread the remainder over the first payments so the exact total is kept.
  int chargeAt(int index) {
    final amount = installmentAmount;
    if (amount != null && installments > 1) {
      return index < installments - 1
          ? amount
          : total - amount * (installments - 1);
    }
    return total ~/ installments + (index < total % installments ? 1 : 0);
  }

  bool get hasValidInstallments =>
      installments >= 1 &&
      paidBeforeTracking >= 0 &&
      installmentTotal <= 60 &&
      fee >= 0 &&
      fee <= 1000000000000 &&
      total >= installments &&
      (isInstallment || (fee == 0 && installmentAmount == null)) &&
      (installmentAmount == null ||
          (installments > 1 &&
              installmentAmount! > 0 &&
              installmentAmount! <= total &&
              chargeAt(installments - 1) > 0));

  CardPurchase withInstallments({
    required int count,
    required int fee,
    required DateTime firstBill,
    int? installmentAmount,
    int paidBeforeTracking = 0,
  }) =>
      CardPurchase(
          id: id,
          cardId: cardId,
          merchant: merchant,
          principal: principal,
          date: date,
          firstBill: firstBill,
          regularBill: regularBill,
          installments: count,
          fee: fee,
          installmentAmount: installmentAmount,
          paidBeforeTracking: paidBeforeTracking,
          postingDate: postingDate,
          physicalCardId: physicalCardId,
          category: category);

  CardPurchase withPhysicalCard(String id) => CardPurchase(
        id: this.id,
        cardId: cardId,
        merchant: merchant,
        principal: principal,
        date: date,
        firstBill: firstBill,
        regularBill: regularBill,
        installments: installments,
        fee: fee,
        installmentAmount: installmentAmount,
        paidBeforeTracking: paidBeforeTracking,
        postingDate: postingDate,
        physicalCardId: id,
        category: category,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'cardId': cardId,
        'merchant': merchant,
        'principal': principal,
        'date': date.toIso8601String(),
        'firstBill': firstBill.toIso8601String(),
        'regularBill': regularBill.toIso8601String(),
        'installments': installments,
        'fee': fee,
        if (installmentAmount != null) 'installmentAmount': installmentAmount,
        if (paidBeforeTracking > 0) 'paidBeforeTracking': paidBeforeTracking,
        if (postingDate != null) 'postingDate': postingDate!.toIso8601String(),
        if (physicalCardId != null) 'physicalCardId': physicalCardId,
        if (category.isNotEmpty) 'category': category,
      };

  factory CardPurchase.fromJson(Map<String, dynamic> json) => CardPurchase(
        id: json['id'] as String,
        cardId: json['cardId'] as String,
        merchant: json['merchant'] as String,
        principal: json['principal'] as int,
        date: DateTime.parse(json['date'] as String),
        firstBill: DateTime.parse(json['firstBill'] as String),
        regularBill: DateTime.tryParse(json['regularBill'] as String? ?? ''),
        installments: json['installments'] as int? ?? 1,
        fee: json['fee'] as int? ?? 0,
        installmentAmount: json['installmentAmount'] as int?,
        paidBeforeTracking: json['paidBeforeTracking'] as int? ?? 0,
        postingDate: DateTime.tryParse(json['postingDate'] as String? ?? ''),
        physicalCardId: json['physicalCardId'] as String?,
        category: json['category'] as String? ?? '',
      );
}

class CardBillLine {
  const CardBillLine(this.month, this.amount, {this.purchase, this.index = 0});
  final DateTime month;
  final double amount;
  final CardPurchase? purchase;
  final int index;
}

/// Allocates recorded payments to the oldest billed amounts first. A purchase
/// appears once per scheduled month and never repeats its original principal
/// alongside the installments.
class CardBilling {
  CardBilling(
      this.settings, Iterable<CardPurchase> purchases, double outstanding,
      {Iterable<Transaction> payments = const []}) {
    final rows = [
      for (final purchase in purchases)
        for (var i = 0; i < purchase.installments; i++)
          CardBillLine(
            DateTime(purchase.firstBill.year, purchase.firstBill.month + i),
            purchase.chargeAt(i).toDouble(),
            purchase: purchase,
            index: i,
          ),
    ];
    final gross =
        rows.fold(settings.openingBalance, (sum, row) => sum + row.amount);
    final opening = settings.openingBalance + math.max(0, outstanding - gross);
    if (opening > 0) rows.add(CardBillLine(settings.openingMonth, opening));
    rows.sort((a, b) {
      final byMonth = a.month.compareTo(b.month);
      if (byMonth != 0) return byMonth;
      final aPurchase = a.purchase;
      final bPurchase = b.purchase;
      if (aPurchase == null) return bPurchase == null ? 0 : -1;
      if (bPurchase == null) return 1;
      final byDate = aPurchase.bookedOn.compareTo(bPurchase.bookedOn);
      return byDate == 0 ? aPurchase.id.compareTo(bPurchase.id) : byDate;
    });
    final earmarked = <CardInstallmentTarget, double>{};
    for (final payment in payments) {
      final target = payment.cardInstallment;
      if (target != null && payment.amount.isFinite && payment.amount > 0) {
        earmarked.update(target, (total) => total + payment.amount,
            ifAbsent: () => payment.amount);
      }
    }
    var paid = _paidTotal = math.max(0.0, gross - outstanding);
    for (final row in rows) {
      final target = (purchaseId: row.purchase?.id ?? '', index: row.index);
      final directed =
          row.purchase?.isInstallment == true ? earmarked[target] ?? 0.0 : 0.0;
      final applied = math.min(paid, math.min(row.amount, directed));
      paid -= applied;
      _unpaid[row] = row.amount - applied;
    }
    for (final row in rows) {
      final balance = _unpaid[row]!;
      final applied = math.min(paid, balance);
      _unpaid[row] = balance - applied;
      paid -= applied;
    }
  }

  final CreditCardSettings settings;
  late final double _paidTotal;
  final _unpaid = <CardBillLine, double>{};

  ({
    double previous,
    double payments,
    double advancePayments,
    double charges,
    double bill,
    double futureInstallments,
    double availableLimit
  }) statementFor(DateTime month, Iterable<Transaction> recordedPayments) {
    final selected = billingMonth(month);
    final close = settings.closingDate(selected);
    final previousClose =
        settings.closingDate(DateTime(selected.year, selected.month - 1));
    // Older payment records may already be part of the migrated opening balance.
    // Only allocate the amount represented by the current card ledger.
    final payments = recordedPayments.toList()
      ..sort((a, b) => b.date.compareTo(a.date));
    var remainingPaid = _paidTotal;
    var previousCredits = 0.0;
    var billedCredits = 0.0;
    var allPaymentsAtClose = 0.0;
    var cyclePayments = 0.0;
    var advancePayments = 0.0;
    final installmentRows = {
      for (final line in _unpaid.keys)
        if (line.purchase case final purchase? when purchase.isInstallment)
          (purchaseId: purchase.id, index: line.index): line,
    };
    final prepaid = <CardBillLine, double>{};
    for (final payment in payments) {
      if (remainingPaid <= 0) break;
      final applied = math.min(remainingPaid, payment.amount);
      remainingPaid -= applied;
      final booked = _calendarDay(payment.date);
      if (booked.isAfter(close)) continue;
      allPaymentsAtClose += applied;
      final inCycle = booked.isAfter(previousClose);
      if (inCycle) cyclePayments += applied;
      final installment = installmentRows[payment.cardInstallment];
      if (installment != null && installment.month.isAfter(selected)) {
        prepaid.update(installment, (amount) => amount + applied,
            ifAbsent: () => applied);
        if (inCycle) advancePayments += applied;
      } else {
        billedCredits += applied;
        if (!inCycle && installment?.month != selected) {
          previousCredits += applied;
        }
      }
    }
    var previousCharges = 0.0;
    var cycleCharges = 0.0;
    var bookedCharges = 0.0;
    var futureInstallments = 0.0;
    for (final line in _unpaid.keys) {
      final purchase = line.purchase;
      if (purchase == null && line.month.isAfter(selected)) continue;
      final booked = _bookedFor(line);
      if (booked.isAfter(close)) continue;
      bookedCharges += line.amount;
      if (line.month.isAfter(selected)) {
        if (purchase?.isInstallment == true) {
          futureInstallments +=
              math.max(0.0, line.amount - (prepaid[line] ?? 0.0));
        }
      } else if (_isCycleCharge(line, selected, booked, previousClose)) {
        cycleCharges += line.amount;
      } else {
        previousCharges += line.amount;
      }
    }
    final previous = previousCharges - previousCredits;
    return (
      previous: previous,
      payments: cyclePayments,
      advancePayments: advancePayments,
      charges: cycleCharges,
      bill: math.max(0.0, previousCharges + cycleCharges - billedCredits),
      futureInstallments: futureInstallments,
      availableLimit:
          settings.availableLimitFor(bookedCharges - allPaymentsAtClose),
    );
  }

  Iterable<CardBillLine> linesFor(DateTime month) =>
      _unpaid.keys.where((row) => row.month == billingMonth(month));

  Iterable<({CardBillLine line, double remaining})> get installmentSchedule =>
      _unpaid.entries
          .where((entry) => entry.key.purchase?.isInstallment == true)
          .map((entry) => (line: entry.key, remaining: entry.value));

  // Match the charges counted in the statement, including older schedules
  // that were booked after their originally assigned closing date.
  Iterable<CardBillLine> statementLinesFor(DateTime month) {
    final selected = billingMonth(month);
    final close = settings.closingDate(selected);
    final previousClose =
        settings.closingDate(DateTime(selected.year, selected.month - 1));
    return _unpaid.keys.where((line) {
      final booked = _bookedFor(line);
      return !line.month.isAfter(selected) &&
          !booked.isAfter(close) &&
          _isCycleCharge(line, selected, booked, previousClose);
    });
  }

  DateTime _bookedFor(CardBillLine line) => line.purchase == null
      ? settings.closingDate(line.month)
      : _calendarDay(line.purchase!.bookedOn);

  bool _isCycleCharge(CardBillLine line, DateTime month, DateTime booked,
          DateTime previousClose) =>
      line.month == month || booked.isAfter(previousClose);

  double carriedInto(DateTime month) =>
      _sum((row) => row.month.isBefore(billingMonth(month)));

  double dueThrough(DateTime month, {String? physicalCardId}) {
    final selectedMonth = billingMonth(month);
    return _sum((row) =>
        !row.month.isAfter(selectedMonth) &&
        (physicalCardId == null ||
            row.purchase?.physicalCardId == physicalCardId));
  }

  double outstandingForCard(String physicalCardId) =>
      _sum((row) => row.purchase?.physicalCardId == physicalCardId);

  double dueIn(DateTime month) =>
      _sum((row) => row.month == billingMonth(month));

  double paidIn(DateTime month) =>
      linesFor(month).fold(0.0, (sum, row) => sum + row.amount - _unpaid[row]!);

  double unpaidFor(CardPurchase purchase) =>
      _sum((row) => row.purchase?.id == purchase.id);

  double unpaidInstallment(CardPurchase purchase, int index) =>
      _sum((row) => row.purchase?.id == purchase.id && row.index == index);

  ({int paid, CardBillLine? next, double nextAmount}) progressFor(
      CardPurchase purchase) {
    var paid = purchase.paidBeforeTracking;
    CardBillLine? next;
    var nextAmount = 0.0;
    for (final entry in _unpaid.entries) {
      if (entry.key.purchase?.id != purchase.id) continue;
      if (entry.value <= 0.000001) {
        paid++;
      } else if (next == null) {
        next = entry.key;
        nextAmount = entry.value;
      }
    }
    return (paid: paid, next: next, nextAmount: nextAmount);
  }

  bool isFullyUnpaid(CardPurchase purchase) =>
      unpaidFor(purchase) >= purchase.total - 0.000001;

  double _sum(bool Function(CardBillLine) include) => _unpaid.entries
      .where((entry) => include(entry.key))
      .fold(0.0, (sum, entry) => sum + entry.value);
}
