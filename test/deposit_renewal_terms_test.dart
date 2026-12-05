import 'package:flutter_test/flutter_test.dart';
import 'package:moneywork/models/investment.dart';

void main() {
  const principal = 10000000.0;

  test('legacy single-term deposit stays manual with the same calculation', () {
    final terms = DepositTerms.fromJson({
      'startDate': '2026-01-01T00:00:00.000',
      'maturityDate': '2026-01-31T00:00:00.000',
      'annualRate': 5,
      'taxRate': 20,
    });
    expect(terms.renewalMode, isNull);
    expect(terms.nextEventDate, isNull);
    expect(terms.isValid, isTrue);
    final estimate = terms.estimate(principal, terms.maturityDate);
    expect(estimate.net, 32877);
    expect(terms.interestDue(principal, terms.maturityDate), estimate.net);
    expect(terms.toJson(), isNot(contains('renewalMode')));
  });

  test('clamped maturity preserves the original contractual day', () {
    final terms = DepositTerms(
      startDate: DateTime(2026, 1, 31),
      maturityDate: DateTime(2026, 2, 28),
      annualRate: 5,
      taxRate: 20,
      renewalMode: DepositRenewalMode.aroPlus,
      tenorMonths: 1,
    );
    expect(terms.anchorDay, 31);
    expect(terms.nextEventDate, DateTime(2026, 2, 28));
    expect(terms.followingMaturity(), DateTime(2026, 3, 31));
    final next = terms.copyWith(
      startDate: terms.maturityDate,
      maturityDate: terms.followingMaturity(),
      renewalDay: terms.anchorDay,
    );
    expect(next.followingMaturity(), DateTime(2026, 4, 30));
    expect(DepositTerms.fromJson(next.toJson()).anchorDay, 31);
  });

  test('monthly ARO credits interest once and excludes it from asset value',
      () {
    final terms = DepositTerms(
      startDate: DateTime(2026, 1, 31),
      maturityDate: DateTime(2026, 4, 30),
      annualRate: 5,
      taxRate: 20,
      renewalMode: DepositRenewalMode.aro,
      payoutAccountId: 'bank',
      tenorMonths: 3,
      monthlyInterest: true,
    );
    final due = terms.nextEventDate!;
    expect(due, DateTime(2026, 2, 28));
    final creditedEstimate = terms.interestDue(principal, due);
    final credited = terms.copyWith(events: [
      DepositEvent(
        date: due,
        kind: DepositEventKind.interest,
        interest: creditedEstimate + 1,
        principalBefore: principal,
        principalAfter: principal,
        transactionId: 'interest-credit',
        isEstimated: false,
      ),
    ]);
    final roundTrip = DepositTerms.fromJson(credited.toJson());
    expect(roundTrip.events.single.interest, creditedEstimate + 1);
    expect(roundTrip.events.single.isEstimated, isFalse);
    expect(roundTrip.nextEventDate, DateTime(2026, 3, 31));
    expect(
        roundTrip.interestDue(principal, roundTrip.nextEventDate!),
        terms.estimate(principal, roundTrip.nextEventDate!).net -
            creditedEstimate);
    final asset = Investment(
      id: 'deposit',
      name: 'Deposito',
      type: InvestmentType.deposit,
      quantity: 1,
      buyPrice: principal,
      currentPrice: principal,
      updatedAt: due,
      deposit: roundTrip,
    );
    expect(asset.valueOn(due), principal);
    final before = DateTime(2026, 2, 27);
    expect(asset.valueOn(before), terms.estimate(principal, before).value);
  });

  test('cash modes require a destination and paid deposits stop booking', () {
    final terms = DepositTerms(
      startDate: DateTime(2026, 1, 31),
      maturityDate: DateTime(2026, 2, 28),
      annualRate: 4,
      taxRate: 20,
      renewalMode: DepositRenewalMode.nonAro,
    );
    expect(terms.isValid, isFalse);
    final configured = terms.copyWith(payoutAccountId: 'bank');
    expect(configured.isValid, isTrue);
    expect(configured.nextEventDate, configured.maturityDate);
    final paid = configured.withPayout(DepositPayout(
      transactionId: 'payout',
      date: configured.maturityDate,
      amount: 10024548,
      isEstimated: true,
    ));
    final restored = DepositTerms.fromJson(paid.toJson());
    expect(restored.payout!.isEstimated, isTrue);
    expect(restored.nextEventDate, isNull);
    expect(restored.withPayout(null).payoutAccountId, 'bank');
  });
}
