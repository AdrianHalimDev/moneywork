import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:moneywork/l10n/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/formatters.dart';
import '../core/theme.dart';
import '../data/app_controller.dart';
import '../data/app_state.dart';
import '../data/display_preferences.dart';
import '../models/account.dart';
import '../models/investment.dart';
import '../widgets/common.dart';
import '../widgets/responsive_layout.dart';
import '../widgets/display_order_sheet.dart';
import '../widgets/sync_indicator.dart';
import '../widgets/display_controls.dart';
import '../widgets/dialogs/investment_movement_dialogs.dart';

/// Layar Investasi: portofolio saham/reksadana/crypto/emas dengan untung-rugi.
class InvestmentsScreen extends ConsumerWidget {
  const InvestmentsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(appStateProvider);
    return Scaffold(
      appBar: AppBar(
        title: Row(mainAxisSize: MainAxisSize.min, children: [
          Text(AppLocalizations.of(context)!.assetsTitle),
          const SizedBox(width: 8),
          const SyncIndicator(),
        ]),
        actions: [
          const AmountVisibilityButton(),
          async.maybeWhen(
            data: (state) {
              final priceSvc = ref.read(priceServiceProvider);
              final autoCount = state.investments
                  .where((i) =>
                      i.ticker.trim().isNotEmpty &&
                      priceSvc.supportsAuto(i.type))
                  .length;
              return Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (autoCount > 0)
                    IconButton(
                      icon: const Icon(Icons.sync),
                      tooltip:
                          '${AppLocalizations.of(context)!.tooltipUpdatePrices} ($autoCount)',
                      onPressed: () => _refreshAll(context, ref),
                    ),
                  IconButton(
                    icon: const Icon(Icons.candlestick_chart_outlined),
                    tooltip: AppLocalizations.of(context)!.tooltipStockTrade,
                    onPressed: () => showStockTradeDialog(context, ref, state),
                  ),
                ],
              );
            },
            orElse: () => const SizedBox.shrink(),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => showInvestmentDialog(context, ref),
        icon: const Icon(Icons.add),
        label: Text(AppLocalizations.of(context)!.fabInvestment),
      ),
      body: async.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(
            child: Text('${AppLocalizations.of(context)!.snackFailed} $e')),
        data: (state) => _Body(state: state),
      ),
    );
  }
}

/// Ambil harga semua aset yang mendukung harga otomatis sekaligus.
Future<void> _refreshAll(BuildContext context, WidgetRef ref) async {
  final l10n = AppLocalizations.of(context)!;
  final messenger = ScaffoldMessenger.of(context);
  messenger.showSnackBar(SnackBar(
      content: Text(l10n.snackUpdatingPrices),
      duration: const Duration(seconds: 1)));
  final r = await ref.read(appStateProvider.notifier).refreshAllPrices(l10n);
  final msg = r.total == 0
      ? l10n.snackNoAutoPrices
      : r.failed == 0
          ? '${r.updated} ${l10n.snackPricesUpdated}'
          : '${r.updated} ${l10n.snackPricesUpdateFailed1} ${r.failed} ${l10n.snackPricesUpdateFailed2} ${r.total}.';
  messenger.showSnackBar(SnackBar(content: Text(msg)));
}

class _Body extends ConsumerWidget {
  const _Body({required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (state.investments.isEmpty) {
      return EmptyState(
        icon: Icons.show_chart,
        title: AppLocalizations.of(context)!.emptyInvestmentTitle,
        subtitle: AppLocalizations.of(context)!.emptyInvestmentSubtitle,
      );
    }

    final totalValue = state.totalInvestment;
    final active = state.orderedInvestments;
    final redeemed = state.investments.where((item) => item.isRedeemed).toList()
      ..sort(
          (a, b) => b.deposit!.payout!.date.compareTo(a.deposit!.payout!.date));
    final totalCost = active.fold<double>(0, (s, i) => s + i.cost);
    final totalGain = totalValue - totalCost;
    final gainPct = totalCost == 0 ? 0.0 : (totalGain / totalCost) * 100;
    final l10n = AppLocalizations.of(context)!;

    return ResponsiveCenter(
      child: LayoutBuilder(
          builder: (context, constraints) => ListView(
                padding: EdgeInsets.fromLTRB(
                    constraints.maxWidth >= 720 ? 28 : 16,
                    20,
                    constraints.maxWidth >= 720 ? 28 : 16,
                    100),
                children: [
                  Text(l10n.personalFinance.toUpperCase(),
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          letterSpacing: 1.2,
                          color:
                              Theme.of(context).colorScheme.onSurfaceVariant)),
                  const SizedBox(height: 8),
                  Text(l10n.myAssetsTitle,
                      style: Theme.of(context)
                          .textTheme
                          .headlineMedium
                          ?.copyWith(fontWeight: FontWeight.w600)),
                  const SizedBox(height: 20),
                  if (constraints.maxWidth >= 900)
                    Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                              flex: 3,
                              child: _PortfolioCard(
                                  value: totalValue,
                                  gain: totalGain,
                                  gainPct: gainPct)),
                          const SizedBox(width: 14),
                          Expanded(
                              flex: 2,
                              child: _InvestmentAllocation(state: state)),
                        ])
                  else
                    _PortfolioCard(
                      value: totalValue,
                      gain: totalGain,
                      gainPct: gainPct,
                    ),
                  const SizedBox(height: 20),
                  if (active.isNotEmpty)
                    Card(
                        child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Wrap(
                                alignment: WrapAlignment.spaceBetween,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                spacing: 16,
                                children: [
                                  Text(l10n.manualAssetOrder,
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleSmall),
                                  TextButton.icon(
                                      key: const ValueKey('reorder-assets'),
                                      onPressed: () => showInvestmentOrderSheet(
                                          context, state),
                                      icon: const Icon(Icons.tune, size: 18),
                                      label: Text(l10n.reorderAssets)),
                                ]),
                            const SizedBox(height: 12),
                            if (constraints.maxWidth >= 760 &&
                                MediaQuery.textScalerOf(context).scale(14) <=
                                    18)
                              _InvestmentTable(state: state)
                            else
                              for (final inv in state.orderedInvestments)
                                _InvestmentTile(inv: inv),
                            const SizedBox(height: 12),
                            Text(l10n.assetOrderSyncHint,
                                style: Theme.of(context)
                                    .textTheme
                                    .bodySmall
                                    ?.copyWith(
                                        color: Theme.of(context)
                                            .colorScheme
                                            .onSurfaceVariant)),
                          ]),
                    )),
                  if (redeemed.isNotEmpty)
                    Card(
                        child: ExpansionTile(
                      leading: const Icon(Icons.history),
                      title: Text(l10n.redeemedDeposits),
                      children: [
                        for (final item in redeemed)
                          ListTile(
                            title: Text(item.name),
                            subtitle:
                                Text(Fmt.date(item.deposit!.payout!.date)),
                            trailing: Text(formatVisibleMoney(
                                ref, item.deposit!.payout!.amount)),
                            onTap: () =>
                                showInvestmentDetails(context, item.id),
                          ),
                      ],
                    )),
                ],
              )),
    );
  }
}

class _PortfolioCard extends ConsumerWidget {
  const _PortfolioCard({
    required this.value,
    required this.gain,
    required this.gainPct,
  });
  final double value;
  final double gain;
  final double gainPct;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final hidden = ref.watch(amountsHiddenProvider);
    final positive = gain >= 0;
    const color = AppTheme.heroForeground;
    return Card(
      color: AppTheme.heroBackground(context),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(AppLocalizations.of(context)!.totalPortfolioValue,
                style: theme.textTheme.labelLarge
                    ?.copyWith(color: color.withValues(alpha: .85))),
            const SizedBox(height: 6),
            Text(formatVisibleMoney(ref, value),
                style: theme.textTheme.headlineSmall
                    ?.copyWith(fontWeight: FontWeight.w600, color: color)),
            const SizedBox(height: 8),
            Row(
              children: [
                Icon(
                    hidden
                        ? Icons.insights_outlined
                        : positive
                            ? Icons.trending_up
                            : Icons.trending_down,
                    color: color,
                    size: 18),
                const SizedBox(width: 4),
                Flexible(
                    child: Text(
                  _visibleGain(ref, gain, gainPct),
                  style: theme.textTheme.titleSmall
                      ?.copyWith(color: color, fontWeight: FontWeight.w600),
                )),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _InvestmentAllocation extends ConsumerWidget {
  const _InvestmentAllocation({required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final hidden = ref.watch(amountsHiddenProvider);
    final groups = <InvestmentType, double>{};
    for (final asset in state.orderedInvestments) {
      groups.update(asset.type, (value) => value + asset.marketValue,
          ifAbsent: () => asset.marketValue);
    }
    final total = state.totalInvestment;
    final entries = groups.entries.toList();
    final primary = Theme.of(context).colorScheme.primary;
    return Card(
        child: Padding(
      padding: const EdgeInsets.all(20),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(l10n.assetDistribution,
            style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 20),
        if (total > 0 && !hidden)
          ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: SizedBox(
                  height: 12,
                  child: Row(children: [
                    for (var i = 0; i < entries.length; i++)
                      if (entries[i].value > 0)
                        Expanded(
                            flex: (entries[i].value / total * 10000)
                                .round()
                                .clamp(1, 10000),
                            child: Container(
                                margin: const EdgeInsets.only(right: 2),
                                color: primary.withValues(alpha: 1 - i * .14))),
                  ]))),
        const SizedBox(height: 16),
        Wrap(spacing: 14, runSpacing: 12, children: [
          for (var i = 0; i < entries.length; i++)
            Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(mainAxisSize: MainAxisSize.min, children: [
                    Container(
                        width: 8,
                        height: 8,
                        color: primary.withValues(alpha: 1 - i * .14)),
                    const SizedBox(width: 5),
                    Text(entries[i].key.label(l10n),
                        style: Theme.of(context).textTheme.bodySmall),
                  ]),
                  const SizedBox(height: 4),
                  Text(
                      hidden
                          ? formatVisibleMoney(ref, entries[i].value)
                          : '${formatVisibleMoney(ref, entries[i].value, compact: true)} · '
                              '${(total <= 0 ? 0 : entries[i].value / total * 100).toStringAsFixed(1)}%',
                      style: Theme.of(context).textTheme.labelSmall),
                ]),
        ]),
      ]),
    ));
  }
}

class _InvestmentTile extends ConsumerWidget {
  const _InvestmentTile({required this.inv});
  final Investment inv;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final hidden = ref.watch(amountsHiddenProvider);
    final positive = inv.gain >= 0;
    final color = hidden
        ? Theme.of(context).colorScheme.onSurfaceVariant
        : positive
            ? Theme.of(context).colorScheme.primary
            : Theme.of(context).colorScheme.error;
    // Saham ditampilkan dalam lot, jenis lain dalam unit.
    final qtyLabel = hidden
        ? '••••••'
        : inv.type.tradedInLots
            ? '${Fmt.number(inv.lots)} ${l10n.qtyLot}'
            : '${Fmt.number(inv.quantity)} ${l10n.qtyUnit}';
    final deposit = inv.deposit;
    return InkWell(
      key: ValueKey('investment-${inv.id}'),
      onTap: () => showInvestmentDetails(context, inv.id),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(inv.type.icon,
                size: 20, color: Theme.of(context).colorScheme.primary),
            const SizedBox(width: 10),
            Expanded(
                child: Text(inv.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w600))),
            const SizedBox(width: 8),
            Icon(Icons.chevron_right,
                color: Theme.of(context).colorScheme.onSurfaceVariant),
          ]),
          const SizedBox(height: 6),
          Text(
              deposit == null
                  ? '${inv.type.label(l10n)} · $qtyLabel'
                  : '${_depositListLabel(deposit, l10n)} · ${l10n.depositMaturity} ${Fmt.date(deposit.maturityDate)}',
              style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 8),
          Wrap(spacing: 12, runSpacing: 4, children: [
            Text(formatVisibleMoney(ref, inv.marketValue),
                style: const TextStyle(fontWeight: FontWeight.w600)),
            Text(_visibleGain(ref, inv.gain, inv.gainPercent),
                style: TextStyle(color: color, fontSize: 12)),
          ]),
          const SizedBox(height: 4),
          if (deposit == null)
            Text(
                '${l10n.updatedAtLabel} ${Fmt.date(inv.updatedAt)} · '
                '@ ${formatVisibleMoney(ref, inv.currentPrice)}',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant)),
          const SizedBox(height: 12),
          const Divider(height: 1),
        ]),
      ),
    );
  }
}

class _InvestmentTable extends ConsumerWidget {
  const _InvestmentTable({required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final hidden = ref.watch(amountsHiddenProvider);
    final assets = state.orderedInvestments;
    return SizedBox(
      width: double.infinity,
      child: DataTable(
        key: const ValueKey('investment-table'),
        showCheckboxColumn: false,
        horizontalMargin: 8,
        columnSpacing: 18,
        dataRowMinHeight: 78,
        dataRowMaxHeight: 88,
        columns: [
          DataColumn(label: Text(l10n.orderLabel)),
          DataColumn(label: Text(l10n.assetName)),
          DataColumn(label: Text(l10n.marketValue), numeric: true),
          DataColumn(label: Text(l10n.profitLoss), numeric: true)
        ],
        rows: [
          for (var i = 0; i < assets.length; i++)
            DataRow(
                key: ValueKey('investment-${assets[i].id}'),
                onSelectChanged: (_) =>
                    showInvestmentDetails(context, assets[i].id),
                cells: [
                  DataCell(Text('${i + 1}'.padLeft(2, '0'))),
                  DataCell(SizedBox(
                      width: 150,
                      child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(assets[i].name,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                    fontWeight: FontWeight.w600)),
                            Text(
                                assets[i].deposit == null
                                    ? assets[i].type.label(l10n)
                                    : '${_depositListLabel(assets[i].deposit!, l10n)} · ${Fmt.date(assets[i].deposit!.maturityDate)}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.bodySmall),
                          ]))),
                  DataCell(
                      Text(formatVisibleMoney(ref, assets[i].marketValue))),
                  DataCell(Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                            formatVisibleMoney(ref, assets[i].gain,
                                signed: true),
                            style: TextStyle(
                                color: hidden
                                    ? Theme.of(context)
                                        .colorScheme
                                        .onSurfaceVariant
                                    : assets[i].gain >= 0
                                        ? Theme.of(context).colorScheme.primary
                                        : Theme.of(context).colorScheme.error)),
                        Text(
                            hidden
                                ? '••••••'
                                : '${assets[i].gainPercent.toStringAsFixed(1)}%',
                            style: Theme.of(context).textTheme.bodySmall),
                      ])),
                ]),
        ],
      ),
    );
  }
}

String _visibleGain(WidgetRef ref, double gain, double percentage) {
  final amount = formatVisibleMoney(ref, gain, signed: true);
  if (ref.watch(amountsHiddenProvider)) return amount;
  return '$amount (${percentage > 0 ? '+' : ''}${percentage.toStringAsFixed(1)}%)';
}

String _depositModeLabel(DepositRenewalMode? mode, AppLocalizations l10n) =>
    switch (mode) {
      null => l10n.depositManualMode,
      DepositRenewalMode.nonAro => 'Non-ARO',
      DepositRenewalMode.aro => 'ARO',
      DepositRenewalMode.aroPlus => 'ARO+',
    };

String _depositListLabel(DepositTerms deposit, AppLocalizations l10n) =>
    deposit.renewalMode == null
        ? l10n.depositType
        : _depositModeLabel(deposit.renewalMode, l10n);

/// Resolve the asset by ID on every update so details follow edits and prices.
Future<void> showInvestmentDetails(BuildContext context, String investmentId) {
  return Navigator.of(context, rootNavigator: true).push<void>(
    MaterialPageRoute<void>(
      builder: (_) => _InvestmentDetailScreen(investmentId: investmentId),
    ),
  );
}

class _InvestmentDetailScreen extends ConsumerWidget {
  const _InvestmentDetailScreen({required this.investmentId});
  final String investmentId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final async = ref.watch(appStateProvider);
    final investment = async.valueOrNull?.investments
        .firstWhereOrNull((item) => item.id == investmentId);
    return Scaffold(
      key: ValueKey('investment-detail-$investmentId'),
      appBar: AppBar(
        title: Text(l10n.focusAssetDetailsTitle),
        actions: [
          const AmountVisibilityButton(),
          if (investment != null && !investment.isRedeemed)
            IconButton(
              key: const ValueKey('edit-asset-detail'),
              tooltip: l10n.editInvestment,
              onPressed: () =>
                  showInvestmentDialog(context, ref, existing: investment),
              icon: const Icon(Icons.edit_outlined),
            ),
        ],
      ),
      body: async.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => Center(child: Text('${l10n.snackFailed} $error')),
        data: (_) => investment == null
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child:
                      Text(l10n.focusAssetMissing, textAlign: TextAlign.center),
                ),
              )
            : _InvestmentDetailBody(investment: investment),
      ),
    );
  }
}

class _InvestmentDetailBody extends ConsumerWidget {
  const _InvestmentDetailBody({required this.investment});
  final Investment investment;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final hidden = ref.watch(amountsHiddenProvider);
    final updatedAt = investment.updatedAt.toLocal();
    final deposit = investment.deposit;
    final payout = deposit?.payout;
    final state = ref.watch(appStateProvider).valueOrNull;
    final recipient = state?.orderedAccounts
        .firstWhereOrNull((account) => account.id == deposit?.payoutAccountId);
    final payoutTransaction = state?.transactions.firstWhereOrNull(
        (transaction) => transaction.id == payout?.transactionId);
    final needsRecipient = payout == null &&
        (deposit?.renewalMode == DepositRenewalMode.aro ||
            deposit?.renewalMode == DepositRenewalMode.nonAro);
    final interestDate = deposit?.nextEventDate;
    final now = DateTime.now();
    final pendingAutoEntry = interestDate != null &&
        !DateUtils.dateOnly(interestDate).isAfter(DateUtils.dateOnly(now));
    final accrued = deposit?.estimate(investment.cost, now);
    final maturityValue = deposit == null
        ? null
        : investment.cost +
            deposit.interestDue(investment.cost, deposit.maturityDate);
    final updatedTime = MaterialLocalizations.of(context).formatTimeOfDay(
        TimeOfDay.fromDateTime(updatedAt),
        alwaysUse24HourFormat: true);
    final quantity = hidden
        ? '••••••'
        : investment.type.tradedInLots
            ? '${Fmt.number(investment.lots)} ${l10n.qtyLot} '
                '(${Fmt.number(investment.quantity)} ${l10n.qtyUnit})'
            : '${Fmt.number(investment.quantity)} ${l10n.qtyUnit}';
    final values = payout != null
        ? <(String, String)>[
            (l10n.depositPrincipal, formatVisibleMoney(ref, investment.cost)),
            (l10n.depositPayoutDate, Fmt.date(payout.date)),
            (
              l10n.investmentRealizedResult,
              formatVisibleMoney(ref, payout.amount - investment.cost,
                  signed: true)
            ),
          ]
        : deposit != null && accrued != null && maturityValue != null
            ? <(String, String)>[
                (
                  l10n.depositPrincipal,
                  formatVisibleMoney(ref, investment.cost)
                ),
                (l10n.depositStart, Fmt.date(deposit.startDate)),
                (l10n.depositMaturity, Fmt.date(deposit.maturityDate)),
                if (needsRecipient && recipient != null)
                  (l10n.depositPayoutAccount, recipient.name),
                if (deposit.renewalMode == DepositRenewalMode.aro)
                  (
                    l10n.depositInterestTiming,
                    deposit.monthlyInterest
                        ? l10n.depositInterestMonthly
                        : l10n.depositInterestAtMaturity,
                  ),
                if (interestDate != null &&
                    deposit.monthlyInterest &&
                    !DateUtils.isSameDay(interestDate, deposit.maturityDate))
                  (l10n.depositNextInterestDate, Fmt.date(interestDate)),
                (l10n.depositRate, '${Fmt.number(deposit.annualRate)}%'),
                (l10n.depositGross, formatVisibleMoney(ref, accrued.gross)),
                (
                  '${l10n.depositTax} (${Fmt.number(deposit.taxRate)}%)',
                  formatVisibleMoney(ref, accrued.tax)
                ),
                (l10n.depositNet, formatVisibleMoney(ref, accrued.net)),
                switch (deposit.renewalMode) {
                  DepositRenewalMode.aro => (
                      l10n.depositNextInterest,
                      formatVisibleMoney(
                          ref,
                          deposit.interestDue(investment.cost,
                              interestDate ?? deposit.maturityDate)),
                    ),
                  DepositRenewalMode.aroPlus => (
                      l10n.depositNextPrincipal,
                      formatVisibleMoney(ref, maturityValue),
                    ),
                  _ => (
                      l10n.depositPayout,
                      formatVisibleMoney(ref, maturityValue)
                    ),
                },
              ]
            : <(String, String)>[
                (l10n.portfolioCost, formatVisibleMoney(ref, investment.cost)),
                (
                  l10n.profitLoss,
                  _visibleGain(ref, investment.gain, investment.gainPercent)
                ),
                (
                  investment.type.tradedInLots
                      ? l10n.qtyLotLabel
                      : l10n.qtyUnitLabel,
                  quantity
                ),
                (
                  investment.type.tradedInLots
                      ? l10n.buyLotLabel
                      : l10n.buyUnitLabel,
                  formatVisibleMoney(ref, investment.buyPrice)
                ),
                (
                  investment.type.tradedInLots
                      ? l10n.nowLotLabel
                      : l10n.nowUnitLabel,
                  formatVisibleMoney(ref, investment.currentPrice)
                ),
                (l10n.updatedAtLabel, '${Fmt.date(updatedAt)} · $updatedTime'),
              ];
    return ResponsiveCenter(
      maxWidth: 860,
      child: ListView(
        key: const ValueKey('asset-detail-scroll'),
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
        children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            CircleAvatar(
                backgroundColor: theme.colorScheme.primaryContainer,
                foregroundColor: theme.colorScheme.onPrimaryContainer,
                child: Icon(investment.type.icon)),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(investment.name,
                      style: theme.textTheme.headlineSmall
                          ?.copyWith(fontWeight: FontWeight.w600)),
                  const SizedBox(height: 4),
                  Text(deposit?.renewalMode != null
                      ? '${l10n.depositType} · ${_depositModeLabel(deposit!.renewalMode, l10n)}'
                      : investment.ticker.trim().isEmpty
                          ? investment.type.label(l10n)
                          : '${investment.type.label(l10n)} · ${investment.ticker}'),
                ],
              ),
            ),
          ]),
          const SizedBox(height: 24),
          Card(
            color: AppTheme.heroBackground(context),
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                        payout != null
                            ? payout.isEstimated
                                ? l10n.depositRecordedPayout
                                : l10n.depositActualPayout
                            : deposit == null
                                ? l10n.marketValue
                                : l10n.depositValue,
                        style: theme.textTheme.labelLarge
                            ?.copyWith(color: AppTheme.heroForeground)),
                    const SizedBox(height: 8),
                    Text(
                        formatVisibleMoney(
                            ref, payout?.amount ?? investment.marketValue),
                        key: const ValueKey('asset-detail-market-value'),
                        style: theme.textTheme.headlineMedium?.copyWith(
                            color: AppTheme.heroForeground,
                            fontWeight: FontWeight.w600)),
                  ]),
            ),
          ),
          const SizedBox(height: 16),
          LayoutBuilder(builder: (context, constraints) {
            final columns = constraints.maxWidth >= 600 &&
                    MediaQuery.textScalerOf(context).scale(14) <= 18
                ? 2
                : 1;
            final width = (constraints.maxWidth - (columns - 1) * 12) / columns;
            return Wrap(spacing: 12, runSpacing: 12, children: [
              for (final value in values)
                SizedBox(
                  width: width,
                  child: Card(
                    margin: EdgeInsets.zero,
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(value.$1,
                                style: theme.textTheme.bodySmall?.copyWith(
                                    color: theme.colorScheme.onSurfaceVariant)),
                            const SizedBox(height: 8),
                            Text(value.$2,
                                style: theme.textTheme.titleMedium
                                    ?.copyWith(fontWeight: FontWeight.w600)),
                          ]),
                    ),
                  ),
                ),
            ]);
          }),
          const SizedBox(height: 16),
          if (payout == null)
            Text(
                deposit == null
                    ? l10n.focusAssetValueHint
                    : l10n.depositEstimateHint,
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
          if (deposit != null) ...[
            const SizedBox(height: 16),
            if (needsRecipient && recipient == null)
              Card(
                child: ListTile(
                  leading: const Icon(Icons.account_balance_wallet_outlined),
                  title: Text(l10n.depositChangePayoutAccount),
                  subtitle: Text(l10n.depositAutoAccountNeeded),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () =>
                      showInvestmentDialog(context, ref, existing: investment),
                ),
              )
            else if (pendingAutoEntry)
              Card(
                child: ListTile(
                  leading: const Icon(Icons.schedule_outlined),
                  title: Text(l10n.depositAutoPending),
                ),
              ),
            if (deposit.events.isNotEmpty) _DepositHistory(deposit: deposit),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: payout == null
                  ? FilledButton.icon(
                      icon: const Icon(Icons.account_balance_wallet_outlined),
                      label: Text(l10n.redeemDeposit),
                      onPressed: !DateUtils.dateOnly(deposit.startDate)
                                  .isAfter(DateUtils.dateOnly(now)) &&
                              (state?.orderedAccounts.isNotEmpty ?? false)
                          ? () => showDepositPayoutDialog(context, investment)
                          : null,
                    )
                  : Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        if (payoutTransaction?.investmentMovement != null)
                          TextButton.icon(
                            icon: const Icon(Icons.receipt_long_outlined),
                            label: Text(l10n.detailsLabel),
                            onPressed: () => showInvestmentMovementDetails(
                                context, payoutTransaction!),
                          ),
                        OutlinedButton.icon(
                          icon: const Icon(Icons.undo),
                          label: Text(l10n.depositUndoPayout),
                          onPressed: () => _undoPayout(context, ref, l10n),
                        ),
                      ],
                    ),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _undoPayout(
      BuildContext context, WidgetRef ref, AppLocalizations l10n) async {
    final approved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.depositUndoPayout),
        content: Text([
          l10n.depositUndoPayoutHint,
          if (investment.deposit?.renewalMode != null) l10n.depositAutoUndoHint,
        ].join('\n\n')),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text(l10n.cancelButton)),
          FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(l10n.depositUndoPayout)),
        ],
      ),
    );
    if (approved != true || !context.mounted) return;
    try {
      await ref
          .read(appStateProvider.notifier)
          .undoDepositPayout(investment.id);
    } on StateError catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.message)));
      }
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(l10n.snackFailed)));
      }
    }
  }
}

class _DepositHistory extends ConsumerWidget {
  const _DepositHistory({required this.deposit});

  final DepositTerms deposit;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final transactions = ref.watch(appStateProvider).valueOrNull?.transactions;
    return Card(
      child: ExpansionTile(
        title: Text(l10n.depositHistory),
        leading: const Icon(Icons.history),
        children: [
          for (final event in deposit.events.reversed)
            ListTile(
              title: Text(event.kind == DepositEventKind.renewal
                  ? l10n.depositRenewedEvent
                  : l10n.depositInterestEvent),
              subtitle: Text([
                Fmt.date(event.date),
                if (event.isEstimated) l10n.depositAutoEstimateTag,
                if (event.kind == DepositEventKind.renewal)
                  '${l10n.depositPrincipal} ${formatVisibleMoney(ref, event.principalAfter)}',
              ].join(' · ')),
              trailing:
                  Text(formatVisibleMoney(ref, event.interest, signed: true)),
              onTap: event.transactionId == null
                  ? null
                  : () {
                      final tx = transactions?.firstWhereOrNull(
                          (item) => item.id == event.transactionId);
                      if (tx?.investmentMovement != null) {
                        showInvestmentMovementDetails(context, tx!);
                      }
                    },
            ),
        ],
      ),
    );
  }
}

// ============================================================================
// Dialog: tambah/edit investasi
// ============================================================================

Future<void> showInvestmentDialog(
  BuildContext context,
  WidgetRef ref, {
  Investment? existing,
}) async {
  final current = ref.read(appStateProvider).valueOrNull;
  final activeAccounts = current?.orderedAccounts ?? const <Account>[];
  final previousTerms = existing?.deposit;
  final nameCtrl = TextEditingController(text: existing?.name ?? '');
  // Saham diinput dalam lot; jenis lain dalam unit/lembar.
  final qtyCtrl = TextEditingController(
      text: existing == null
          ? ''
          : _trim(
              existing.type.tradedInLots ? existing.lots : existing.quantity));
  final buyCtrl = TextEditingController(
      text: existing != null ? _trim(existing.buyPrice) : '');
  final nowCtrl = TextEditingController(
      text: existing != null ? _trim(existing.currentPrice) : '');
  final tickerCtrl = TextEditingController(text: existing?.ticker ?? '');
  final depositPrincipal = TextEditingController(
      text: existing?.deposit == null ? '' : Fmt.groupInput(existing!.cost));
  final depositRate = TextEditingController(
      text: existing?.deposit == null
          ? ''
          : _trim(existing!.deposit!.annualRate));
  final depositTax = TextEditingController(
      text:
          existing?.deposit == null ? '20' : _trim(existing!.deposit!.taxRate));
  var depositStart =
      existing?.deposit?.startDate ?? DateUtils.dateOnly(DateTime.now());
  var depositMaturity =
      existing?.deposit?.maturityDate ?? _nextDepositMonth(depositStart);
  var renewalMode = previousTerms?.renewalMode;
  var payoutAccountId = activeAccounts
      .firstWhereOrNull(
          (account) => account.id == previousTerms?.payoutAccountId)
      ?.id;
  var monthlyInterest = previousTerms?.monthlyInterest ?? false;
  var tenorEdited = previousTerms?.tenorMonths != null;
  final tenorCtrl = TextEditingController(
    text: (previousTerms?.tenorMonths ??
            _depositTermMonths(depositStart, depositMaturity))
        .toString(),
  );
  var type = existing?.type ?? InvestmentType.stock;
  var fetching = false;
  var saving = false;
  final isEdit = existing != null;
  final hasDepositEvents = previousTerms?.events.isNotEmpty ?? false;
  final hasTradeHistory = isEdit &&
      (current?.transactions.any(
            (tx) => tx.investmentMovement?.investmentId == existing.id,
          ) ??
          false);
  final hasHistory = hasTradeHistory || hasDepositEvents;
  final formKey = GlobalKey<FormState>();

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) {
        final l10n = AppLocalizations.of(context)!;
        final isDeposit = type == InvestmentType.deposit;
        final renews = renewalMode == DepositRenewalMode.aro ||
            renewalMode == DepositRenewalMode.aroPlus;
        final receivesCash = renewalMode == DepositRenewalMode.nonAro ||
            renewalMode == DepositRenewalMode.aro;
        Future<void> pickDepositDate({required bool start}) async {
          final date = await showDatePicker(
            context: context,
            initialDate: start ? depositStart : depositMaturity,
            firstDate: start
                ? DateTime(1900)
                : DateUtils.addDaysToDate(depositStart, 1),
            lastDate: DateTime(2200, 12, start ? 30 : 31),
          );
          if (date == null || !context.mounted) return;
          setState(() {
            if (start) {
              depositStart = date;
              if (!depositMaturity.isAfter(date)) {
                final next = _nextDepositMonth(date);
                depositMaturity =
                    next.year > 2200 ? DateTime(2200, 12, 31) : next;
              }
            } else {
              depositMaturity = date;
            }
            if (!tenorEdited) {
              tenorCtrl.text =
                  _depositTermMonths(depositStart, depositMaturity).toString();
            }
          });
        }

        return SingleChildScrollView(
          padding: EdgeInsets.only(
            left: 20,
            right: 20,
            top: 8,
            bottom: MediaQuery.viewInsetsOf(context).bottom + 20,
          ),
          child: Form(
            key: formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(isEdit ? l10n.editInvestment : l10n.addInvestment,
                    style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 16),
                TextFormField(
                  controller: nameCtrl,
                  autofocus: !isEdit,
                  decoration: InputDecoration(
                      labelText: l10n.nameLabel, hintText: l10n.nameHint),
                  validator: (v) =>
                      (v == null || v.trim().isEmpty) ? 'Wajib diisi' : null,
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<InvestmentType>(
                  isExpanded: true,
                  initialValue: type,
                  decoration: InputDecoration(labelText: l10n.typeLabel),
                  items: [
                    for (final t in InvestmentType.values)
                      DropdownMenuItem(
                          value: t,
                          child: Row(children: [
                            Icon(t.icon, size: 18),
                            const SizedBox(width: 8),
                            Expanded(
                                child: Text(
                                    t.label(AppLocalizations.of(context)!),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis)),
                          ])),
                  ],
                  onChanged: saving || hasHistory
                      ? null
                      : (v) => setState(() => type = v ?? type),
                ),
                if (isDeposit) ...[
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: depositPrincipal,
                    readOnly: hasHistory,
                    keyboardType: TextInputType.number,
                    inputFormatters: [ThousandsInputFormatter()],
                    decoration: InputDecoration(
                        labelText: l10n.depositPrincipal, prefixText: 'Rp '),
                    validator: (value) {
                      final amount = Fmt.tryParseInput(value ?? '');
                      return amount == null || !amount.isFinite || amount <= 0
                          ? l10n.invalidNumber
                          : null;
                    },
                  ),
                  const SizedBox(height: 12),
                  for (final (controller, label) in [
                    (depositRate, l10n.depositRate),
                    (depositTax, l10n.depositTaxRate),
                  ]) ...[
                    TextFormField(
                      controller: controller,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration:
                          InputDecoration(labelText: label, suffixText: '%'),
                      validator: (value) {
                        final rate = _depositPercent(value ?? '');
                        return rate == null ||
                                !rate.isFinite ||
                                rate < 0 ||
                                rate > 100
                            ? l10n.invalidNumber
                            : null;
                      },
                    ),
                    const SizedBox(height: 12),
                  ],
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    OutlinedButton.icon(
                      onPressed: saving || hasDepositEvents
                          ? null
                          : () => pickDepositDate(start: true),
                      icon: const Icon(Icons.event_outlined),
                      label: Text(
                          '${l10n.depositStart} · ${Fmt.date(depositStart)}'),
                    ),
                    OutlinedButton.icon(
                      onPressed: saving || hasDepositEvents
                          ? null
                          : () => pickDepositDate(start: false),
                      icon: const Icon(Icons.event_available_outlined),
                      label: Text(
                          '${l10n.depositMaturity} · ${Fmt.date(depositMaturity)}'),
                    ),
                  ]),
                  const SizedBox(height: 8),
                  Text(l10n.depositTaxHint,
                      style: Theme.of(context).textTheme.bodySmall),
                  const SizedBox(height: 16),
                  DropdownButtonFormField<String>(
                    key: const ValueKey('deposit-renewal-mode'),
                    initialValue: renewalMode?.name ?? 'manual',
                    isExpanded: true,
                    decoration:
                        InputDecoration(labelText: l10n.depositRenewalMode),
                    items: [
                      DropdownMenuItem(
                          value: 'manual', child: Text(l10n.depositManualMode)),
                      for (final mode in DepositRenewalMode.values)
                        DropdownMenuItem(
                            value: mode.name,
                            child: Text(_depositModeLabel(mode, l10n))),
                    ],
                    onChanged: saving
                        ? null
                        : (value) => setState(() => renewalMode =
                            value == null || value == 'manual'
                                ? null
                                : DepositRenewalMode.values.byName(value)),
                  ),
                  if (renewalMode != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      switch (renewalMode!) {
                        DepositRenewalMode.nonAro => l10n.depositNonAroHint,
                        DepositRenewalMode.aro => l10n.depositAroHint,
                        DepositRenewalMode.aroPlus => l10n.depositAroPlusHint,
                      },
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    if (receivesCash) ...[
                      const SizedBox(height: 12),
                      DropdownButtonFormField<String>(
                        key: const ValueKey('deposit-payout-account'),
                        initialValue: payoutAccountId,
                        isExpanded: true,
                        decoration: InputDecoration(
                            labelText: l10n.depositPayoutAccount),
                        items: [
                          for (final account in activeAccounts)
                            DropdownMenuItem(
                                value: account.id,
                                child: Text(account.name,
                                    overflow: TextOverflow.ellipsis)),
                        ],
                        validator: (value) => value == null
                            ? l10n.depositPickPayoutAccount
                            : null,
                        onChanged: saving
                            ? null
                            : (value) =>
                                setState(() => payoutAccountId = value),
                      ),
                    ],
                    if (renews) ...[
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: tenorCtrl,
                        decoration: InputDecoration(
                            labelText: l10n.depositRenewalTenor),
                        keyboardType: TextInputType.number,
                        onChanged: (_) => tenorEdited = true,
                        validator: (value) {
                          final months = int.tryParse(value?.trim() ?? '');
                          return months == null || months < 1
                              ? l10n.invalidNumber
                              : null;
                        },
                      ),
                    ],
                    if (renewalMode == DepositRenewalMode.aro) ...[
                      const SizedBox(height: 12),
                      DropdownButtonFormField<bool>(
                        key: const ValueKey('deposit-interest-timing'),
                        initialValue: monthlyInterest,
                        isExpanded: true,
                        decoration: InputDecoration(
                            labelText: l10n.depositInterestTiming),
                        items: [
                          DropdownMenuItem(
                              value: false,
                              child: Text(l10n.depositInterestAtMaturity)),
                          DropdownMenuItem(
                              value: true,
                              child: Text(l10n.depositInterestMonthly)),
                        ],
                        onChanged: saving
                            ? null
                            : (value) => setState(
                                () => monthlyInterest = value ?? false),
                      ),
                    ],
                    const SizedBox(height: 8),
                    Text(l10n.depositAutoRecordHint,
                        style: Theme.of(context).textTheme.bodySmall),
                  ],
                ] else ...[
                  // Ticker untuk harga otomatis (crypto & saham).
                  if (type == InvestmentType.crypto ||
                      type == InvestmentType.stock) ...[
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: tickerCtrl,
                      textCapitalization: type == InvestmentType.stock
                          ? TextCapitalization.characters
                          : TextCapitalization.none,
                      decoration: InputDecoration(
                        labelText: type == InvestmentType.crypto
                            ? l10n.tickerCryptoLabel
                            : l10n.tickerStockLabel,
                        hintText: type == InvestmentType.crypto
                            ? l10n.tickerCryptoHint
                            : l10n.tickerStockHint,
                        helperText: type == InvestmentType.crypto
                            ? l10n.tickerCryptoHelper
                            : l10n.tickerStockHelper,
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: qtyCtrl,
                    readOnly: hasTradeHistory,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(
                      labelText: type.tradedInLots
                          ? l10n.qtyLotLabel
                          : l10n.qtyUnitLabel,
                      hintText: type.tradedInLots
                          ? l10n.qtyLotHint
                          : l10n.qtyUnitHint,
                      helperText: type.tradedInLots
                          ? l10n.qtyLotHelper(sharesPerLot.toString())
                          : null,
                    ),
                    validator: _numValidator,
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: buyCtrl,
                    readOnly: hasTradeHistory,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(
                        labelText: type.tradedInLots
                            ? l10n.buyLotLabel
                            : l10n.buyUnitLabel,
                        prefixText: 'Rp '),
                    validator: _numValidator,
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: nowCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(
                      labelText: type.tradedInLots
                          ? l10n.nowLotLabel
                          : l10n.nowUnitLabel,
                      prefixText: 'Rp ',
                      suffixIcon: (type == InvestmentType.crypto ||
                              type == InvestmentType.stock)
                          ? (fetching
                              ? const Padding(
                                  padding: EdgeInsets.all(12),
                                  child: SizedBox(
                                      width: 16,
                                      height: 16,
                                      child: CircularProgressIndicator(
                                          strokeWidth: 2)),
                                )
                              : IconButton(
                                  icon: const Icon(Icons.refresh),
                                  tooltip: l10n.tooltipFetchPrice,
                                  onPressed: () async {
                                    final ticker = tickerCtrl.text.trim();
                                    final messenger =
                                        ScaffoldMessenger.of(context);
                                    if (ticker.isEmpty) {
                                      messenger.showSnackBar(SnackBar(
                                          content:
                                              Text(l10n.snackTickerEmpty)));
                                      return;
                                    }
                                    setState(() => fetching = true);
                                    final service =
                                        ref.read(priceServiceProvider);
                                    final result = await service.fetch(
                                      Investment(
                                        id: 'tmp',
                                        name: nameCtrl.text.trim(),
                                        type: type,
                                        quantity: 0,
                                        buyPrice: 0,
                                        currentPrice: 0,
                                        ticker: ticker,
                                        updatedAt: DateTime.now(),
                                      ),
                                      AppLocalizations.of(context)!,
                                    );
                                    setState(() => fetching = false);
                                    if (result.ok) {
                                      nowCtrl.text = _trim(result.price);
                                      messenger.showSnackBar(SnackBar(
                                          content: Text(
                                              '${l10n.snackPriceUpdated} ${Fmt.rupiah(result.price)}')));
                                    } else {
                                      messenger.showSnackBar(SnackBar(
                                          content: Text(result.error ??
                                              l10n.snackFailed)));
                                    }
                                  },
                                ))
                          : null,
                    ),
                    validator: _numValidator,
                  ),
                ],
                const SizedBox(height: 20),
                Wrap(
                  alignment: WrapAlignment.end,
                  spacing: 12,
                  runSpacing: 8,
                  children: [
                    if (isEdit && !hasHistory)
                      TextButton.icon(
                        onPressed: saving
                            ? null
                            : () async {
                                Navigator.pop(context);
                                await ref
                                    .read(appStateProvider.notifier)
                                    .deleteInvestment(existing.id);
                              },
                        icon: Icon(Icons.delete_outline,
                            color: Theme.of(context).colorScheme.error),
                        label: Text(l10n.deleteLabel,
                            style: TextStyle(
                                color: Theme.of(context).colorScheme.error)),
                      ),
                    FilledButton(
                      onPressed: saving
                          ? null
                          : () async {
                              if (!formKey.currentState!.validate()) return;
                              final terms = isDeposit
                                  ? DepositTerms(
                                      startDate: depositStart,
                                      maturityDate: depositMaturity,
                                      annualRate:
                                          _depositPercent(depositRate.text)!,
                                      taxRate:
                                          _depositPercent(depositTax.text)!,
                                      renewalMode: renewalMode,
                                      payoutAccountId:
                                          receivesCash ? payoutAccountId : null,
                                      tenorMonths: renews
                                          ? int.parse(tenorCtrl.text.trim())
                                          : null,
                                      monthlyInterest: renewalMode ==
                                              DepositRenewalMode.aro &&
                                          monthlyInterest,
                                      renewalDay: hasDepositEvents
                                          ? previousTerms?.renewalDay
                                          : null,
                                      events: previousTerms?.events ?? const [],
                                    )
                                  : null;
                              if (terms?.isValid == false) return;
                              final qtyInput = isDeposit
                                  ? 1.0
                                  : double.parse(qtyCtrl.text.trim());
                              // Saham diinput dalam lot; simpan sebagai lembar.
                              final qty = hasTradeHistory
                                  ? existing.quantity
                                  : type.tradedInLots
                                      ? qtyInput * sharesPerLot
                                      : qtyInput;
                              final buy = hasHistory && existing != null
                                  ? existing.buyPrice
                                  : isDeposit
                                      ? Fmt.tryParseInput(
                                          depositPrincipal.text)!
                                      : double.parse(buyCtrl.text.trim());
                              final now = terms == null
                                  ? double.parse(nowCtrl.text.trim())
                                  : buy +
                                      terms.interestDue(buy, DateTime.now());
                              final ticker =
                                  isDeposit ? '' : tickerCtrl.text.trim();
                              final ctrl = ref.read(appStateProvider.notifier);
                              setState(() => saving = true);
                              try {
                                if (isEdit) {
                                  await ctrl.updateInvestment(existing.copyWith(
                                    name: nameCtrl.text.trim(),
                                    type: type,
                                    quantity: qty,
                                    buyPrice: buy,
                                    currentPrice: now,
                                    ticker: ticker,
                                    deposit: terms,
                                    updatedAt: DateTime.now(),
                                  ));
                                } else {
                                  await ctrl.addInvestment(
                                    name: nameCtrl.text.trim(),
                                    type: type,
                                    quantity: qty,
                                    buyPrice: buy,
                                    currentPrice: now,
                                    ticker: ticker,
                                    deposit: terms,
                                  );
                                }
                                if (context.mounted) Navigator.pop(context);
                              } catch (_) {
                                if (!context.mounted) return;
                                setState(() => saving = false);
                                ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(content: Text(l10n.snackFailed)));
                              }
                            },
                      child: Text(isEdit ? l10n.saveButton : l10n.addButton),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}

double? _depositPercent(String text) =>
    double.tryParse(text.trim().replaceAll(',', '.'));

int _depositTermMonths(DateTime start, DateTime maturity) {
  final months =
      (maturity.year - start.year) * 12 + maturity.month - start.month;
  return months < 1 ? 1 : months;
}

DateTime _nextDepositMonth(DateTime date) {
  final next = DateTime(date.year, date.month + 1);
  final lastDay = DateUtils.getDaysInMonth(next.year, next.month);
  return DateTime(
      next.year, next.month, date.day > lastDay ? lastDay : date.day);
}

String _trim(double v) =>
    v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString();

String? _numValidator(String? v) {
  final n = double.tryParse((v ?? '').trim());
  if (n == null || n < 0) return 'Angka tidak valid';
  return null;
}

// ============================================================================
// Dialog: transaksi saham (beli/jual) via RDN
// ============================================================================

Future<void> showStockTradeDialog(
  BuildContext context,
  WidgetRef ref,
  AppState state,
) async {
  final l10n = AppLocalizations.of(context)!;
  final rdnAccounts =
      state.orderedAccounts.where((a) => a.type == AccountType.rdn).toList();
  if (rdnAccounts.isEmpty) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(l10n.snackNoRdn)));
    return;
  }
  final stocks =
      state.investments.where((i) => i.type == InvestmentType.stock).toList();

  var isBuy = true;
  var rdnId = rdnAccounts.first.id;
  // Untuk beli: null = saham baru. Untuk jual: wajib pilih saham.
  String? stockId = stocks.isNotEmpty ? stocks.first.id : null;
  final nameCtrl = TextEditingController();
  final tickerCtrl = TextEditingController();
  final lotCtrl = TextEditingController();
  final priceCtrl = TextEditingController();
  final feeAmountCtrl = TextEditingController();
  final feePercentCtrl = TextEditingController();
  var feeIsPercent = false;
  var saving = false;
  final formKey = GlobalKey<FormState>();

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) {
        // Saham baru hanya opsi saat beli.
        final newStockSelected = isBuy && stockId == null;
        final selectedStock = stockId == null
            ? null
            : stocks.where((s) => s.id == stockId).firstOrNull;
        final lots = double.tryParse(lotCtrl.text.trim()) ?? 0;
        final price = double.tryParse(priceCtrl.text.trim()) ?? 0;
        final gross = lots * sharesPerLot * price;
        final feeInput =
            feeIsPercent ? feePercentCtrl.text : feeAmountCtrl.text;
        final feeValue = (feeIsPercent
                ? _depositPercent(feeInput)
                : Fmt.tryParseInput(feeInput)) ??
            0;
        final fee = feeIsPercent && gross.isFinite && feeValue.isFinite
            ? (gross * (feeValue / 100)).roundToDouble()
            : feeValue;
        final total = isBuy ? gross + fee : gross - fee;

        return SingleChildScrollView(
          padding: EdgeInsets.only(
            left: 20,
            right: 20,
            top: 8,
            bottom: MediaQuery.viewInsetsOf(context).bottom + 20,
          ),
          child: Form(
            key: formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(l10n.tradeStockTitle,
                    style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 16),
                SegmentedButton<bool>(
                  segments: [
                    ButtonSegment(value: true, label: Text(l10n.buyLabel)),
                    ButtonSegment(value: false, label: Text(l10n.sellLabel)),
                  ],
                  selected: {isBuy},
                  onSelectionChanged: saving
                      ? null
                      : (s) => setState(() {
                            isBuy = s.first;
                            // Saat pindah ke jual, pastikan ada saham terpilih.
                            if (!isBuy &&
                                stockId == null &&
                                stocks.isNotEmpty) {
                              stockId = stocks.first.id;
                            }
                          }),
                ),
                const SizedBox(height: 16),
                // Pilih saham (untuk jual: wajib; untuk beli: bisa baru).
                if (!isBuy && stocks.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(l10n.noStockToSell),
                  )
                else
                  DropdownButtonFormField<String?>(
                    isExpanded: true,
                    initialValue: stockId,
                    decoration:
                        InputDecoration(labelText: l10n.stockDropdownLabel),
                    items: [
                      if (isBuy)
                        DropdownMenuItem(
                            value: null,
                            child: Text(l10n.newStockOption,
                                maxLines: 1, overflow: TextOverflow.ellipsis)),
                      for (final s in stocks)
                        DropdownMenuItem(
                            value: s.id,
                            child: Text('${s.name} (${Fmt.number(s.lots)} lot)',
                                maxLines: 1, overflow: TextOverflow.ellipsis)),
                    ],
                    onChanged: (v) => setState(() => stockId = v),
                  ),
                if (newStockSelected) ...[
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: nameCtrl,
                    decoration: InputDecoration(
                        labelText: l10n.stockNameLabel,
                        hintText: l10n.stockNameHint),
                    validator: (v) =>
                        newStockSelected && (v == null || v.trim().isEmpty)
                            ? 'Wajib diisi'
                            : null,
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: tickerCtrl,
                    textCapitalization: TextCapitalization.characters,
                    decoration: InputDecoration(
                        labelText: l10n.stockCodeLabel,
                        hintText: l10n.stockNameHint),
                  ),
                ],
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  initialValue: rdnId,
                  decoration: InputDecoration(labelText: l10n.rdnAccountLabel),
                  items: [
                    for (final a in rdnAccounts)
                      DropdownMenuItem(
                          value: a.id,
                          child: Text('${a.name} · ${Fmt.rupiah(a.balance)}',
                              maxLines: 1, overflow: TextOverflow.ellipsis)),
                  ],
                  onChanged: (v) => setState(() => rdnId = v ?? rdnId),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: lotCtrl,
                        keyboardType: TextInputType.number,
                        decoration: InputDecoration(
                          labelText: l10n.qtyLotLabel,
                          helperText: selectedStock != null && !isBuy
                              ? l10n.lotQtyHelperSell(
                                  Fmt.number(selectedStock.lots))
                              : l10n.qtyLotHelper(sharesPerLot.toString()),
                        ),
                        onChanged: (_) => setState(() {}),
                        validator: (v) {
                          final n = double.tryParse((v ?? '').trim());
                          if (n == null || !n.isFinite || n <= 0) {
                            return l10n.invalidNumber;
                          }
                          if (!isBuy &&
                              selectedStock != null &&
                              n > selectedStock.lots) {
                            return l10n
                                .maxLotError(Fmt.number(selectedStock.lots));
                          }
                          return null;
                        },
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextFormField(
                        controller: priceCtrl,
                        keyboardType: TextInputType.number,
                        decoration: InputDecoration(
                            labelText: l10n.pricePerShareLabel,
                            prefixText: 'Rp '),
                        onChanged: (_) => setState(() {}),
                        validator: (v) {
                          final n = double.tryParse((v ?? '').trim());
                          if (n == null ||
                              !n.isFinite ||
                              n <= 0 ||
                              !gross.isFinite) {
                            return l10n.invalidNumber;
                          }
                          return null;
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(children: [
                  Expanded(
                    child: TextFormField(
                      key: ValueKey(feeIsPercent),
                      controller: feeIsPercent ? feePercentCtrl : feeAmountCtrl,
                      keyboardType: TextInputType.numberWithOptions(
                          decimal: feeIsPercent),
                      enabled: !saving,
                      inputFormatters:
                          feeIsPercent ? null : [ThousandsInputFormatter()],
                      decoration:
                          InputDecoration(labelText: l10n.tradeBrokerFee),
                      onChanged: (_) => setState(() {}),
                      validator: (value) {
                        final input = value?.trim() ?? '';
                        if (input.isEmpty) return null;
                        final number = feeIsPercent
                            ? _depositPercent(input)
                            : Fmt.tryParseInput(input);
                        if (number == null ||
                            !number.isFinite ||
                            number < 0 ||
                            (feeIsPercent && number > 100) ||
                            !total.isFinite ||
                            (!isBuy && fee >= gross)) {
                          return l10n.invalidNumber;
                        }
                        return null;
                      },
                    ),
                  ),
                  const SizedBox(width: 12),
                  SegmentedButton<bool>(
                    segments: const [
                      ButtonSegment(value: false, label: Text('Rp')),
                      ButtonSegment(value: true, label: Text('%')),
                    ],
                    selected: {feeIsPercent},
                    onSelectionChanged: saving
                        ? null
                        : (selection) =>
                            setState(() => feeIsPercent = selection.first),
                  ),
                ]),
                const SizedBox(height: 12),
                Text(
                    '${l10n.tradeGrossAmount} · ${Fmt.rupiah(gross.isFinite ? gross : 0)}'),
                if (fee > 0 && fee.isFinite)
                  Text('${l10n.tradeBrokerFee} · ${Fmt.rupiah(fee)}'),
                const SizedBox(height: 8),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: (isBuy
                            ? Theme.of(context).colorScheme.error
                            : Theme.of(context).colorScheme.primary)
                        .withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    spacing: 16,
                    runSpacing: 8,
                    children: [
                      Text(isBuy ? l10n.totalPayLabel : l10n.totalReceiveLabel),
                      Text(Fmt.rupiah(total.isFinite ? total : 0),
                          style: TextStyle(
                              fontWeight: FontWeight.bold,
                              color: isBuy
                                  ? Theme.of(context).colorScheme.error
                                  : Theme.of(context).colorScheme.primary)),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: saving
                        ? null
                        : () async {
                            if (!formKey.currentState!.validate()) return;
                            if (!isBuy && stockId == null) return;
                            final messenger = ScaffoldMessenger.of(context);
                            final navigator = Navigator.of(context);
                            final ctrl = ref.read(appStateProvider.notifier);
                            final lotsVal = double.parse(lotCtrl.text.trim());
                            final priceVal =
                                double.parse(priceCtrl.text.trim());
                            final String? error;
                            setState(() => saving = true);
                            try {
                              error = isBuy
                                  ? await ctrl.buyStock(
                                      investmentId: stockId,
                                      name: nameCtrl.text.trim(),
                                      ticker: tickerCtrl.text.trim(),
                                      rdnAccountId: rdnId,
                                      lots: lotsVal,
                                      pricePerShare: priceVal,
                                      brokerFee: fee,
                                    )
                                  : await ctrl.sellStock(
                                      investmentId: stockId!,
                                      rdnAccountId: rdnId,
                                      lots: lotsVal,
                                      pricePerShare: priceVal,
                                      brokerFee: fee,
                                    );
                            } on StateError catch (failure) {
                              if (!context.mounted) return;
                              messenger.showSnackBar(
                                  SnackBar(content: Text(failure.message)));
                              setState(() => saving = false);
                              return;
                            } catch (_) {
                              if (!context.mounted) return;
                              messenger.showSnackBar(
                                  SnackBar(content: Text(l10n.snackFailed)));
                              setState(() => saving = false);
                              return;
                            }
                            if (!context.mounted) return;
                            if (error != null) {
                              messenger
                                  .showSnackBar(SnackBar(content: Text(error)));
                              setState(() => saving = false);
                              return;
                            }
                            navigator.pop();
                            messenger.showSnackBar(SnackBar(
                                content: Text(isBuy
                                    ? l10n.snackBuySuccess
                                    : l10n.snackSellSuccess)));
                          },
                    child: Text(isBuy ? l10n.buyLabel : l10n.sellLabel),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}
