import 'package:flutter/foundation.dart';

import 'investment.dart';

enum InvestmentMovementKind {
  stockBuy,
  stockSell,
  depositPayout,
  depositInterest;

  bool get isDeposit => this == depositPayout || this == depositInterest;
}

/// The asset side of a transaction recorded in a bank account or RDN.
@immutable
class InvestmentMovement {
  const InvestmentMovement({
    required this.kind,
    required this.investmentId,
    required this.grossAmount,
    this.fee = 0,
    this.realizedResult,
    this.previousPosition,
    this.remainingShares,
    this.remainingUnitCost,
    this.matchedExisting = false,
    this.isEstimated = false,
  });

  final InvestmentMovementKind kind;
  final String investmentId;
  final double grossAmount;
  final double fee;
  final double? realizedResult;
  final Investment? previousPosition;
  final double? remainingShares;
  final double? remainingUnitCost;
  final bool matchedExisting;
  final bool isEstimated;

  Map<String, dynamic> toJson() => {
        'kind': kind.name,
        'investmentId': investmentId,
        'grossAmount': grossAmount,
        if (fee != 0) 'fee': fee,
        if (realizedResult != null) 'realizedResult': realizedResult,
        if (previousPosition != null)
          'previousPosition': previousPosition!.toJson(),
        if (remainingShares != null) 'remainingShares': remainingShares,
        if (remainingUnitCost != null) 'remainingUnitCost': remainingUnitCost,
        if (matchedExisting) 'matchedExisting': true,
        if (isEstimated) 'isEstimated': true,
      };

  factory InvestmentMovement.fromJson(Map<String, dynamic> json) =>
      InvestmentMovement(
        kind: InvestmentMovementKind.values.byName(json['kind'] as String),
        investmentId: json['investmentId'] as String,
        grossAmount: (json['grossAmount'] as num).toDouble(),
        fee: (json['fee'] as num?)?.toDouble() ?? 0,
        realizedResult: (json['realizedResult'] as num?)?.toDouble(),
        previousPosition: switch (json['previousPosition']) {
          final Map<String, dynamic> position => Investment.fromJson(position),
          _ => null,
        },
        remainingShares: (json['remainingShares'] as num?)?.toDouble(),
        remainingUnitCost: (json['remainingUnitCost'] as num?)?.toDouble(),
        matchedExisting: json['matchedExisting'] == true,
        isEstimated: json['isEstimated'] == true,
      );
}
