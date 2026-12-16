import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/app_controller.dart';
import '../data/app_state.dart';
import '../data/display_preferences.dart';
import '../l10n/app_localizations.dart';
import '../models/credit_card.dart';
import '../models/debt.dart';
import '../models/transaction.dart';
import '../widgets/credit_card_artwork.dart';
import '../widgets/dialogs/credit_card_dialogs.dart';
import '../widgets/dialogs/debt_dialogs.dart';
import '../widgets/display_controls.dart';
import '../widgets/institution_logo.dart';

class CreditCardsPage extends StatelessWidget {
  const CreditCardsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.creditCards), actions: [
        const AmountVisibilityButton(),
        IconButton(
            tooltip: l10n.creditAdd,
            icon: const Icon(Icons.add),
            onPressed: () => showPhysicalCardEditor(context)),
      ]),
      body: const CreditCardsScreen(),
    );
  }
}

class CreditCardsScreen extends ConsumerWidget {
  const CreditCardsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final state = ref.watch(appStateProvider);
    return state.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (_, __) => Center(child: Text(l10n.focusLoadFailed)),
      data: (data) {
        final cards = data.debts
            .where((debt) => debt.type == DebtType.creditCard)
            .toList()
          ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
        if (cards.isEmpty) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.credit_card_outlined, size: 42),
                  const SizedBox(height: 12),
                  Text(l10n.creditEmpty, textAlign: TextAlign.center),
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    onPressed: () => showPhysicalCardEditor(context),
                    icon: const Icon(Icons.add),
                    label: Text(l10n.creditAdd),
                  ),
                ],
              ),
            ),
          );
        }
        return _CardList(
          children: [
            for (final card in cards) ...[
              _CardTile(key: ValueKey(card.id), card: card, data: data),
              const SizedBox(height: 16),
            ],
          ],
        );
      },
    );
  }
}

class _CardTile extends ConsumerWidget {
  const _CardTile({required this.card, required this.data, super.key});
  final Debt card;
  final AppState data;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final settings = card.cardSettings;
    final month = billingMonth(DateTime.now());
    final amount = settings == null
        ? card.remaining
        : CardBilling(settings, data.purchasesFor(card.id), card.remaining,
                payments: data.paymentsFor(card.id))
            .dueThrough(month);
    final label = settings == null ? l10n.creditSetup : l10n.creditEstimate;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Card(
          child: ListTile(
            leading: _CardLogo(card),
            title:
                Text(card.name, maxLines: 2, overflow: TextOverflow.ellipsis),
            subtitle: Text([
              '$label · ${formatVisibleMoney(ref, amount)}',
              if (settings != null)
                '${l10n.creditSharedAvailable} · ${formatVisibleMoney(ref, settings.availableLimitFor(card.remaining))}',
            ].join('\n')),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.chevron_right),
                if (settings != null) _DeleteCreditGroupButton(group: card),
              ],
            ),
            onTap: () => openCreditCard(context, card),
          ),
        ),
        if (settings != null) ...[
          if (settings.cards.isEmpty)
            Padding(
                padding: const EdgeInsets.fromLTRB(10, 6, 10, 2),
                child: Text(l10n.creditNoGroupCards))
          else
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final physical in settings.cards)
                    SizedBox(
                      width: 184,
                      child: Card(
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: () =>
                              _openPhysicalCard(context, card.id, physical.id),
                          child: Padding(
                            padding: const EdgeInsets.all(10),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                CreditCardArtwork(
                                    design: physical.identity.design,
                                    name: card.name),
                                const SizedBox(height: 8),
                                Text(physical.identity.name,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style:
                                        Theme.of(context).textTheme.titleSmall),
                                if (physical.identity.lastFour.isNotEmpty)
                                  Text('•••• ${physical.identity.lastFour}'),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          TextButton.icon(
            onPressed: () => showPhysicalCardEditor(context, group: card),
            icon: const Icon(Icons.add, size: 18),
            label: Text(l10n.creditAdd),
          ),
        ],
      ],
    );
  }
}

void _openPhysicalCard(
    BuildContext context, String groupId, String physicalId) {
  Navigator.of(context, rootNavigator: true).push<void>(MaterialPageRoute(
      builder: (_) =>
          _PhysicalCardDetails(groupId: groupId, physicalId: physicalId)));
}

class _PhysicalCardDetails extends ConsumerStatefulWidget {
  const _PhysicalCardDetails({required this.groupId, required this.physicalId});
  final String groupId;
  final String physicalId;

  @override
  ConsumerState<_PhysicalCardDetails> createState() =>
      _PhysicalCardDetailsState();
}

class _PhysicalCardDetailsState extends ConsumerState<_PhysicalCardDetails> {
  DateTime _month = billingMonth(DateTime.now());

  @override
  Widget build(BuildContext context) {
    final groupId = widget.groupId;
    final physicalId = widget.physicalId;
    final l10n = AppLocalizations.of(context)!;
    final state = ref.watch(appStateProvider).valueOrNull;
    final group = state?.debts.where((debt) => debt.id == groupId).firstOrNull;
    final settings = group?.cardSettings;
    final physical =
        settings?.cards.where((card) => card.id == physicalId).firstOrNull;
    if (state == null ||
        group == null ||
        settings == null ||
        physical == null) {
      return Scaffold(
          appBar: AppBar(title: Text(l10n.creditCards)),
          body: Center(child: Text(l10n.focusLoadFailed)));
    }
    final groupPurchases = state.purchasesFor(groupId);
    final hasPurchases =
        groupPurchases.any((row) => row.physicalCardId == physicalId);
    final billing = CardBilling(settings, groupPurchases, group.remaining,
        payments: state.paymentsFor(groupId));
    final outstanding = billing.outstandingForCard(physicalId);
    final estimate = billing.dueThrough(_month, physicalCardId: physicalId);
    return Scaffold(
      appBar: AppBar(
        title: Text(physical.identity.name, overflow: TextOverflow.ellipsis),
        actions: [
          const AmountVisibilityButton(),
          IconButton(
              tooltip: l10n.creditEditPhysical,
              icon: const Icon(Icons.edit_outlined),
              onPressed: () => showPhysicalCardEditor(context,
                  group: group, existing: physical)),
          if (!hasPurchases)
            IconButton(
              tooltip: MaterialLocalizations.of(context).deleteButtonTooltip,
              icon: const Icon(Icons.delete_outline),
              onPressed: _deletePhysical,
            ),
        ],
      ),
      body: _CardList(
        children: [
          Align(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 280),
              child: CreditCardArtwork(
                  design: physical.identity.design, name: group.name),
            ),
          ),
          if (physical.identity.lastFour.isNotEmpty)
            Center(child: Text('•••• ${physical.identity.lastFour}')),
          const SizedBox(height: 12),
          _ValueRow(l10n.creditGroup, group.name),
          _BillingMonthSelector(
              month: _month,
              onChanged: (month) => setState(() => _month = month)),
          _ValueRow(l10n.creditEstimate, formatVisibleMoney(ref, estimate)),
          _ValueRow(
              l10n.creditCardOutstanding, formatVisibleMoney(ref, outstanding)),
          _ValueRow(
              l10n.creditSharedAvailable,
              formatVisibleMoney(
                  ref, settings.availableLimitFor(group.remaining))),
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 8, children: [
            FilledButton.icon(
              onPressed: () async {
                final month = await showCardPurchase(context, group,
                    physicalCard: physical);
                if (mounted && month != null) setState(() => _month = month);
              },
              icon: const Icon(Icons.add),
              label: Text(l10n.creditPurchase),
            ),
            OutlinedButton.icon(
              onPressed: () => openCreditCard(context, group, month: _month),
              icon: const Icon(Icons.receipt_long_outlined),
              label: Text(l10n.creditGroupDetails),
            ),
          ]),
          const SizedBox(height: 18),
          ..._statementPurchaseHistory(
            context,
            month: _month,
            card: group,
            billing: billing,
            lines: billing
                .statementLinesFor(_month)
                .where((line) => line.purchase?.physicalCardId == physicalId),
          ),
        ],
      ),
    );
  }

  Future<void> _deletePhysical() async {
    final l10n = AppLocalizations.of(context)!;
    if (!await confirmCardRemoval(context, l10n.creditDeleteCard) || !mounted) {
      return;
    }
    final controller = ref.read(appStateProvider.notifier);
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    String? error;
    try {
      error = await controller.removePhysicalCard(
          widget.groupId, widget.physicalId);
    } catch (_) {
      error = l10n.creditSaveError;
    }
    if (!mounted) return;
    if (error == null) {
      navigator.pop();
    } else {
      messenger.showSnackBar(SnackBar(content: Text(error)));
    }
  }
}

void openCreditCard(BuildContext context, Debt card, {DateTime? month}) {
  if (card.cardSettings == null) {
    showCreditCardSettings(context, existing: card);
    return;
  }
  Navigator.of(context, rootNavigator: true).push<void>(
    MaterialPageRoute(
        builder: (_) =>
            CreditCardDetails(cardId: card.id, initialMonth: month)),
  );
}

class CreditCardDetails extends ConsumerStatefulWidget {
  const CreditCardDetails({required this.cardId, this.initialMonth, super.key});
  final String cardId;
  final DateTime? initialMonth;

  @override
  ConsumerState<CreditCardDetails> createState() => _CreditCardDetailsState();
}

class _CreditCardDetailsState extends ConsumerState<CreditCardDetails> {
  late DateTime _month = billingMonth(widget.initialMonth ?? DateTime.now());

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final dates = MaterialLocalizations.of(context);
    final state = ref.watch(appStateProvider);
    final data = state.valueOrNull;
    final card =
        data?.debts.where((item) => item.id == widget.cardId).firstOrNull;
    final settings = card?.cardSettings;
    if (data == null || card == null || settings == null) {
      return Scaffold(
        appBar: AppBar(title: Text(l10n.creditCards)),
        body: Center(
            child: state.isLoading
                ? const CircularProgressIndicator()
                : Text(l10n.focusLoadFailed)),
      );
    }
    final purchases = data.purchasesFor(card.id).toList()
      ..sort((a, b) => b.date.compareTo(a.date));
    final payments = data.paymentsFor(card.id).toList()
      ..sort((a, b) => b.date.compareTo(a.date));
    final billing =
        CardBilling(settings, purchases, card.remaining, payments: payments);
    final monthLines = billing.statementLinesFor(_month).toList();
    final statement = billing.statementFor(_month, payments);
    final estimate = billing.dueThrough(_month);
    final dueNow = billing.dueThrough(DateTime.now());
    final cardLabels = {
      for (final physical in settings.cards) physical.id: physical.label
    };
    final purchasesById = {
      for (final purchase in purchases) purchase.id: purchase
    };
    final colors = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    String money(num value) => formatVisibleMoney(ref, value.toDouble());

    return Scaffold(
      appBar: AppBar(
        title: Text(card.name, overflow: TextOverflow.ellipsis),
        actions: [
          const AmountVisibilityButton(),
          IconButton(
            tooltip: l10n.creditGroupEdit,
            icon: const Icon(Icons.edit_outlined),
            onPressed: () => showCreditCardSettings(context, existing: card),
          ),
          _DeleteCreditGroupButton(
            group: card,
            onDeleted: () {
              if (ModalRoute.of(context)?.isCurrent == true) {
                Navigator.of(context).pop();
              }
            },
          ),
        ],
      ),
      body: _CardList(
        children: [
          Card(
            color: colors.primaryContainer,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      _CardLogo(card),
                      const SizedBox(width: 12),
                      Expanded(
                          child: Text(l10n.creditEstimate,
                              style: text.titleMedium)),
                    ],
                  ),
                  const SizedBox(height: 8),
                  _BillingMonthSelector(
                      month: _month,
                      onChanged: (month) => setState(() => _month = month)),
                  Text(money(estimate), style: text.headlineMedium),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 16,
                    runSpacing: 5,
                    children: [
                      Text(
                          '${l10n.creditClosing} · ${dates.formatCompactDate(settings.closingDate(_month))}'),
                      Text(
                          '${l10n.creditDue} · ${dates.formatCompactDate(settings.dueDate(_month))}'),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          if (card.remaining < 0)
            _ValueRow(l10n.creditOverpayment, money(-card.remaining))
          else
            _ValueRow(l10n.creditOutstanding, money(card.remaining)),
          _ValueRow(l10n.creditSharedLimit, money(settings.limit)),
          _ValueRow(l10n.creditSharedAvailable,
              money(settings.availableLimitFor(card.remaining))),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                onPressed: () async {
                  final month = await showCardPurchase(context, card);
                  if (mounted && month != null) setState(() => _month = month);
                },
                icon: const Icon(Icons.add),
                label: Text(l10n.creditPurchase),
              ),
              OutlinedButton.icon(
                onPressed: card.remaining > 0
                    ? () => showPayDebtDialog(context, ref, card,
                        initialAmount: dueNow > 0 ? dueNow : 0)
                    : null,
                icon: const Icon(Icons.payments_outlined),
                label: Text(l10n.creditRecordPayment),
              ),
              TextButton.icon(
                onPressed: () => showPhysicalCardEditor(context, group: card),
                icon: const Icon(Icons.add_card_outlined),
                label: Text(l10n.creditAdd),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Card(
            child: ExpansionTile(
              title: Text(l10n.creditCycle),
              childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              children: [
                _ValueRow(
                    l10n.creditPreviousStatement, money(statement.previous)),
                _ValueRow(l10n.creditCyclePayments, money(statement.payments)),
                if (statement.advancePayments > 0)
                  _ValueRow(l10n.creditCycleAdvancePayments,
                      money(statement.advancePayments)),
                _ValueRow(l10n.creditCycleCharges, money(statement.charges)),
                _ValueRow(l10n.creditPrintedEstimate, money(statement.bill)),
                _ValueRow(l10n.creditFutureInstallments,
                    money(statement.futureInstallments)),
                _ValueRow(l10n.creditAvailableAtClose,
                    money(statement.availableLimit)),
                const Divider(),
                if (monthLines.isEmpty)
                  Align(
                      alignment: Alignment.centerLeft,
                      child: Text(l10n.creditNoLines)),
                for (final line in monthLines)
                  _ValueRow(
                    line.purchase == null
                        ? l10n.creditOpening
                        : line.purchase!.isInstallment
                            ? '${line.purchase!.merchant} · ${line.purchase!.installmentNumber(line.index)}/${line.purchase!.installmentTotal}'
                            : line.purchase!.merchant,
                    money(line.amount),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          ..._statementPurchaseHistory(
            context,
            month: _month,
            card: card,
            billing: billing,
            lines: monthLines,
            cardLabels: settings.cards.isEmpty ? null : cardLabels,
          ),
          if (payments.isNotEmpty)
            Card(
              child: ExpansionTile(
                title: Text(l10n.creditPayments),
                children: [
                  for (final payment in payments)
                    _CardPaymentTile(
                      key: ValueKey(payment.id),
                      payment: payment,
                      purchase:
                          purchasesById[payment.cardInstallment?.purchaseId],
                      accountName: data.accounts
                              .where(
                                  (account) => account.id == payment.accountId)
                              .firstOrNull
                              ?.name ??
                          payment.note,
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _CardLogo extends StatelessWidget {
  const _CardLogo(this.card);
  final Debt card;

  @override
  Widget build(BuildContext context) =>
      InstitutionLogo(Institution.fromName(card.name, wallet: false),
          fallback: Icons.credit_card);
}

class _DeleteCreditGroupButton extends ConsumerStatefulWidget {
  const _DeleteCreditGroupButton({required this.group, this.onDeleted});

  final Debt group;
  final VoidCallback? onDeleted;

  @override
  ConsumerState<_DeleteCreditGroupButton> createState() =>
      _DeleteCreditGroupButtonState();
}

class _DeleteCreditGroupButtonState
    extends ConsumerState<_DeleteCreditGroupButton> {
  bool _deleting = false;

  Future<void> _delete() async {
    final l10n = AppLocalizations.of(context)!;
    final group = widget.group;
    final data = ref.read(appStateProvider).valueOrNull;
    if (data == null) return;
    final purchaseIds =
        data.purchasesFor(group.id).map((item) => item.id).toSet();
    final hasSplitReceivables = data.receivables
        .any((item) => purchaseIds.contains(item.linkedCardPurchaseId));
    final messenger = ScaffoldMessenger.of(context);
    final confirmed = await confirmCardRemoval(
      context,
      l10n.creditDeleteGroup,
      description: [
        group.name,
        l10n.creditGroupDeleteDescription,
        if (data.hasCreditCardHistory(group.id))
          l10n.creditGroupDeleteHistoryHint,
        if (hasSplitReceivables) l10n.creditGroupSplitReceivableHint,
        if (group.remaining > 0) l10n.creditGroupDeleteOutstandingHint,
      ].join('\n\n'),
    );
    if (!mounted || !confirmed || _deleting) return;
    setState(() => _deleting = true);
    try {
      final deleted = await ref
          .read(appStateProvider.notifier)
          .deleteCreditCardGroup(group);
      if (!mounted) return;
      if (deleted) {
        widget.onDeleted?.call();
      } else {
        messenger
            .showSnackBar(SnackBar(content: Text(l10n.creditHistoryChanged)));
      }
    } catch (_) {
      if (mounted) {
        messenger.showSnackBar(SnackBar(content: Text(l10n.creditSaveError)));
      }
    } finally {
      if (mounted) setState(() => _deleting = false);
    }
  }

  @override
  Widget build(BuildContext context) => IconButton(
        tooltip: AppLocalizations.of(context)!.creditGroupDeleteAction,
        icon: const Icon(Icons.delete_outline),
        onPressed: _deleting ? null : _delete,
      );
}

class _CardList extends StatelessWidget {
  const _CardList({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
            children: children,
          ),
        ),
      );
}

class _ValueRow extends StatelessWidget {
  const _ValueRow(this.label, this.value);
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            Expanded(child: Text(label)),
            const SizedBox(width: 12),
            Flexible(
                child: Text(value,
                    textAlign: TextAlign.end,
                    style: Theme.of(context).textTheme.titleSmall)),
          ],
        ),
      );
}

enum _PurchaseAction { payInstallment, edit, installments, assign, delete }

class _BillingMonthSelector extends StatelessWidget {
  const _BillingMonthSelector({required this.month, required this.onChanged});

  final DateTime month;
  final ValueChanged<DateTime> onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final currentMonth = billingMonth(DateTime.now());
    return Column(children: [
      Row(children: [
        IconButton(
          icon: const Icon(Icons.chevron_left),
          tooltip: l10n.creditPreviousMonth,
          onPressed: () => onChanged(DateTime(month.year, month.month - 1)),
        ),
        Expanded(
            child: Text(
                MaterialLocalizations.of(context).formatMonthYear(month),
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleSmall)),
        IconButton(
          icon: const Icon(Icons.chevron_right),
          tooltip: l10n.creditNextMonth,
          onPressed: () => onChanged(DateTime(month.year, month.month + 1)),
        ),
      ]),
      if (month != currentMonth)
        TextButton(
            onPressed: () => onChanged(currentMonth),
            child: Text(l10n.creditThisMonth)),
    ]);
  }
}

List<Widget> _statementPurchaseHistory(
  BuildContext context, {
  required DateTime month,
  required Debt card,
  required CardBilling billing,
  required Iterable<CardBillLine> lines,
  Map<String, String>? cardLabels,
}) {
  final l10n = AppLocalizations.of(context)!;
  final monthLabel = MaterialLocalizations.of(context).formatMonthYear(month);
  final purchases =
      lines.where((line) => line.purchase != null).toList().reversed;
  return [
    Text('${l10n.creditHistory} · $monthLabel',
        style: Theme.of(context).textTheme.titleLarge),
    if (purchases.isEmpty)
      Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Text(l10n.creditNoPurchases)),
    for (final line in purchases)
      _PurchaseTile(
        key: ValueKey((line.purchase!.id, line.index)),
        card: card,
        line: line,
        billing: billing,
        physicalLabel: cardLabels == null
            ? null
            : cardLabels[line.purchase!.physicalCardId] ??
                l10n.creditUnassigned,
      ),
  ];
}

class _PurchaseTile extends ConsumerWidget {
  const _PurchaseTile(
      {required this.card,
      required this.line,
      required this.billing,
      this.physicalLabel,
      super.key});
  final Debt card;
  final CardBillLine line;
  final CardBilling billing;
  final String? physicalLabel;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final dates = MaterialLocalizations.of(context);
    final purchase = line.purchase!;
    final installments = purchase.isInstallment;
    final isUnpaid = billing.isFullyUnpaid(purchase);
    final progress = installments ? billing.progressFor(purchase) : null;
    final installmentLabel = l10n.creditInstallmentNumber(
        purchase.installmentNumber(line.index), purchase.installmentTotal);
    final remaining =
        installments ? billing.unpaidInstallment(purchase, line.index) : 0.0;
    final canPayInstallment = installments && remaining > 0.000001;
    final canAssign = card.cardSettings!.cards.isNotEmpty;
    Future<void> edit() => showCardPurchase(context, card,
        original: purchase, canChangeAmountAndDate: isUnpaid);
    return Card(
      child: Column(children: [
        ListTile(
          onTap: edit,
          leading: Icon(installments
              ? Icons.calendar_month_outlined
              : Icons.shopping_bag_outlined),
          title: Text(purchase.merchant),
          subtitle: Text([
            [
              dates.formatCompactDate(purchase.date),
              if (!installments) formatVisibleMoney(ref, line.amount),
              if (physicalLabel != null) physicalLabel!,
              if (!installments && !isUnpaid) l10n.creditPartPaid,
            ].join(' · '),
            if (installments)
              [
                installmentLabel,
                formatVisibleMoney(ref, line.amount),
                if (!canPayInstallment) l10n.paidOff,
                if (canPayInstallment && remaining < line.amount - 0.000001)
                  '${l10n.creditInstallmentRemaining} ${formatVisibleMoney(ref, remaining)}',
              ].join(' · '),
            if (progress != null)
              l10n.creditInstallmentsPaid(
                  progress.paid, purchase.installmentTotal),
          ].join('\n')),
          trailing: PopupMenuButton<_PurchaseAction>(
            tooltip: l10n.creditPurchaseActions,
            itemBuilder: (_) => [
              if (canPayInstallment)
                PopupMenuItem(
                    value: _PurchaseAction.payInstallment,
                    child: Text(l10n.creditPayInstallment)),
              PopupMenuItem(
                  value: _PurchaseAction.edit,
                  child: Text(l10n.creditPurchaseEdit)),
              PopupMenuItem(
                  value: _PurchaseAction.installments,
                  child: Text(
                      installments ? l10n.creditEditPlan : l10n.creditConvert)),
              if (canAssign)
                PopupMenuItem(
                    value: _PurchaseAction.assign,
                    child: Text(l10n.creditAssignPhysical)),
              PopupMenuItem(
                  value: _PurchaseAction.delete, child: Text(l10n.deleteLabel)),
            ],
            onSelected: (action) async {
              switch (action) {
                case _PurchaseAction.payInstallment:
                  await showPayDebtDialog(context, ref, card,
                      initialAmount: remaining,
                      installment: (
                        target: (purchaseId: purchase.id, index: line.index),
                        label: '${purchase.merchant} · $installmentLabel',
                      ));
                case _PurchaseAction.edit:
                  await edit();
                case _PurchaseAction.installments:
                  await showCardInstallments(context, purchase,
                      hasPayments: !isUnpaid);
                case _PurchaseAction.assign:
                  await showAssignPurchaseCard(context, card, purchase);
                case _PurchaseAction.delete:
                  final relatedReceivable = ref
                          .read(appStateProvider)
                          .valueOrNull
                          ?.receivables
                          .any((item) =>
                              item.linkedCardPurchaseId == purchase.id) ??
                      false;
                  if (!await confirmCardRemoval(
                          context, l10n.creditDeletePurchase,
                          description: [
                            l10n.creditDeletePurchaseHint,
                            if (!isUnpaid) l10n.creditDeletePaidPurchaseHint,
                            if (relatedReceivable)
                              l10n.creditDeleteSplitPurchaseHint,
                          ].join('\n\n')) ||
                      !context.mounted) {
                    return;
                  }
                  final messenger = ScaffoldMessenger.of(context);
                  String? error;
                  try {
                    error = await ref
                        .read(appStateProvider.notifier)
                        .deleteCardPurchase(purchase);
                  } catch (_) {
                    error = l10n.creditSaveError;
                  }
                  if (error != null && messenger.mounted) {
                    messenger.showSnackBar(SnackBar(content: Text(error)));
                  }
              }
            },
          ),
        ),
        if (progress != null)
          Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: LinearProgressIndicator(
                value: progress.paid / purchase.installmentTotal,
              )),
      ]),
    );
  }
}

enum _PaymentAction { edit, delete }

class _CardPaymentTile extends ConsumerWidget {
  const _CardPaymentTile(
      {required this.payment,
      required this.accountName,
      this.purchase,
      super.key});

  final Transaction payment;
  final String accountName;
  final CardPurchase? purchase;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final dates = MaterialLocalizations.of(context);
    final target = payment.cardInstallment;
    final plan = purchase;
    Future<void> edit() => showCardPaymentEditor(context, payment);
    return ListTile(
      leading: const Icon(Icons.payments_outlined),
      title: Text(dates.formatCompactDate(payment.date)),
      subtitle: Text([
        '$accountName · ${formatVisibleMoney(ref, payment.amount)}',
        if (payment.statementMatchKeys.containsKey(payment.accountId))
          l10n.statementVerified,
        if (target != null && plan != null)
          '${plan.merchant} · ${l10n.creditInstallmentNumber(plan.installmentNumber(target.index), plan.installmentTotal)}',
      ].join('\n')),
      onTap: edit,
      trailing: PopupMenuButton<_PaymentAction>(
        tooltip: l10n.creditPaymentActions,
        itemBuilder: (_) => [
          PopupMenuItem(
              value: _PaymentAction.edit, child: Text(l10n.creditPaymentEdit)),
          PopupMenuItem(
              value: _PaymentAction.delete, child: Text(l10n.deleteLabel)),
        ],
        onSelected: (action) async {
          if (action == _PaymentAction.edit) {
            await edit();
          } else {
            await _delete(context, ref);
          }
        },
      ),
    );
  }

  Future<void> _delete(BuildContext context, WidgetRef ref) async {
    final l10n = AppLocalizations.of(context)!;
    if (!await confirmCardRemoval(context, l10n.creditPaymentDelete,
            description: l10n.creditPaymentDeleteHint) ||
        !context.mounted) {
      return;
    }
    final messenger = ScaffoldMessenger.of(context);
    final data = ref.read(appStateProvider).valueOrNull;
    if (data?.transactions.any((row) => identical(row, payment)) != true) {
      messenger
          .showSnackBar(SnackBar(content: Text(l10n.creditHistoryChanged)));
      return;
    }
    try {
      await ref.read(appStateProvider.notifier).deleteTransaction(payment.id);
    } catch (_) {
      if (messenger.mounted) {
        messenger.showSnackBar(SnackBar(content: Text(l10n.creditSaveError)));
      }
    }
  }
}
