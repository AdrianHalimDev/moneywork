import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:collection/collection.dart';

import '../../core/formatters.dart';
import '../../data/app_controller.dart';
import '../../data/display_preferences.dart';
import '../../l10n/app_localizations.dart';
import '../../models/investment.dart';
import '../../models/transaction.dart';

Future<void> showInvestmentMovementDetails(
    BuildContext context, Transaction tx) {
  final l10n = AppLocalizations.of(context)!;
  return showDialog<void>(
    context: context,
    builder: (context) => Consumer(builder: (context, ref, _) {
      final current = ref
          .watch(appStateProvider)
          .valueOrNull
          ?.transactions
          .firstWhereOrNull((item) => item.id == tx.id);
      final shown = current ?? tx;
      final movement = shown.investmentMovement ?? tx.investmentMovement!;
      return AlertDialog(
        title: Text(l10n.investmentMovementDetails),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(shown.note),
            Text(Fmt.date(shown.date)),
            if (movement.isEstimated) Text(l10n.depositAutoEstimateTag),
            const SizedBox(height: 12),
            if (movement.grossAmount != 0)
              Text(
                  '${movement.kind.isDeposit ? l10n.depositPrincipal : l10n.tradeGrossAmount} · '
                  '${formatVisibleMoney(ref, movement.grossAmount)}'),
            if (movement.fee > 0)
              Text(
                  '${l10n.tradeBrokerFee} · ${formatVisibleMoney(ref, movement.fee)}'),
            if (movement.realizedResult case final result?)
              Text(
                  '${movement.kind.isDeposit ? l10n.reportDepositResult : l10n.investmentRealizedResult} · '
                  '${formatVisibleMoney(ref, result, signed: true)}'),
            Text(
                '${shown.type.label(l10n)} · ${formatVisibleMoney(ref, shown.amount)}'),
          ],
        ),
        actions: [
          if (current != null &&
              movement.kind.isDeposit &&
              movement.isEstimated)
            TextButton(
              onPressed: () => showDialog<void>(
                  context: context,
                  builder: (_) => _CorrectDepositReceipt(transaction: current)),
              child: Text(l10n.depositCorrectReceipt),
            ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(MaterialLocalizations.of(context).closeButtonLabel),
          ),
        ],
      );
    }),
  );
}

class _CorrectDepositReceipt extends ConsumerStatefulWidget {
  const _CorrectDepositReceipt({required this.transaction});
  final Transaction transaction;

  @override
  ConsumerState<_CorrectDepositReceipt> createState() =>
      _CorrectDepositReceiptState();
}

class _CorrectDepositReceiptState
    extends ConsumerState<_CorrectDepositReceipt> {
  late final TextEditingController _amount = TextEditingController(
    text: Fmt.groupInput(widget.transaction.amount),
  );
  String? _error;
  bool _saving = false;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  Future<void> _save(AppLocalizations l10n) async {
    final amount = Fmt.tryParseInput(_amount.text);
    if (amount == null || !amount.isFinite || amount <= 0) {
      setState(() => _error = l10n.invalidNumber);
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    String? failure;
    try {
      failure = await ref
          .read(appStateProvider.notifier)
          .correctDepositReceipt(widget.transaction.id, amount);
    } on StateError catch (error) {
      failure = error.message;
    } catch (_) {
      failure = l10n.snackFailed;
    }
    if (!mounted) return;
    if (failure == null) {
      Navigator.pop(context);
    } else {
      setState(() {
        _saving = false;
        _error = failure;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return AlertDialog(
      title: Text(l10n.depositCorrectReceipt),
      content: TextField(
        controller: _amount,
        enabled: !_saving,
        keyboardType: TextInputType.number,
        inputFormatters: [ThousandsInputFormatter()],
        decoration: InputDecoration(
          labelText: l10n.depositActualPayout,
          prefixText: 'Rp ',
          errorText: _error,
        ),
      ),
      actions: [
        TextButton(
            onPressed: _saving ? null : () => Navigator.pop(context),
            child: Text(l10n.cancelButton)),
        FilledButton(
            onPressed: _saving ? null : () => _save(l10n),
            child: Text(l10n.saveButton)),
      ],
    );
  }
}

Future<void> showDepositPayoutDialog(
        BuildContext context, Investment deposit) =>
    showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      showDragHandle: true,
      constraints: const BoxConstraints(maxWidth: 520),
      builder: (_) => _DepositPayoutForm(deposit: deposit),
    );

class _DepositPayoutForm extends ConsumerStatefulWidget {
  const _DepositPayoutForm({required this.deposit});
  final Investment deposit;

  @override
  ConsumerState<_DepositPayoutForm> createState() => _DepositPayoutFormState();
}

class _DepositPayoutFormState extends ConsumerState<_DepositPayoutForm> {
  final _form = GlobalKey<FormState>();
  late DateTime _date;
  late TextEditingController _amount;
  String? _accountId;
  String? _transactionId;
  String? _error;
  bool _saving = false;
  bool _manualAmount = false;

  DepositTerms get _terms => widget.deposit.deposit!;

  @override
  void initState() {
    super.initState();
    final today = DateUtils.dateOnly(DateTime.now());
    final maturity = DateUtils.dateOnly(_terms.maturityDate);
    _date = maturity.isBefore(today) ? maturity : today;
    _amount = TextEditingController(text: Fmt.groupInput(_estimate));
  }

  double get _estimate =>
      widget.deposit.cost + _terms.interestDue(widget.deposit.cost, _date);

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final state = ref.watch(appStateProvider).valueOrNull;
    final accounts = state?.orderedAccounts ?? [];
    final accountId = accounts.any((item) => item.id == _accountId)
        ? _accountId
        : accounts.firstOrNull?.id;
    final amount = Fmt.tryParseInput(_amount.text);
    final candidates = accountId == null || amount == null
        ? <Transaction>[]
        : state!.transactions
            .where((tx) => AppController.matchesDepositPayout(
                tx, accountId, _date, amount))
            .toList();
    final match =
        candidates.any((tx) => tx.id == _transactionId) ? _transactionId : null;
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
            20, 4, 20, MediaQuery.viewInsetsOf(context).bottom + 20),
        child: Form(
          key: _form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(l10n.redeemDeposit,
                  style: Theme.of(context).textTheme.titleLarge),
              Text(widget.deposit.name),
              const SizedBox(height: 16),
              OutlinedButton.icon(
                onPressed: _saving ? null : _pickDate,
                icon: const Icon(Icons.event_outlined),
                label: Text('${l10n.depositPayoutDate} · ${Fmt.date(_date)}'),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                key: ValueKey(accountId),
                initialValue: accountId,
                isExpanded: true,
                decoration:
                    InputDecoration(labelText: l10n.depositPayoutAccount),
                items: [
                  for (final account in accounts)
                    DropdownMenuItem(
                        value: account.id,
                        child: Text(account.name,
                            overflow: TextOverflow.ellipsis)),
                ],
                onChanged: _saving
                    ? null
                    : (id) => setState(() {
                          _accountId = id;
                          _transactionId = null;
                        }),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _amount,
                enabled: !_saving,
                keyboardType: TextInputType.number,
                inputFormatters: [ThousandsInputFormatter()],
                decoration: InputDecoration(
                  labelText: l10n.depositActualPayout,
                  prefixText: 'Rp ',
                  helperText:
                      '${l10n.depositPayout} · ${formatVisibleMoney(ref, _estimate)}',
                ),
                onChanged: (_) => setState(() {
                  _manualAmount = true;
                  _transactionId = null;
                }),
                validator: (value) {
                  final number = Fmt.tryParseInput(value ?? '');
                  return number == null || !number.isFinite || number <= 0
                      ? l10n.invalidNumber
                      : null;
                },
              ),
              if (candidates.isNotEmpty) ...[
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  key: ValueKey((accountId, _date, amount, match)),
                  initialValue: match ?? '',
                  isExpanded: true,
                  decoration:
                      InputDecoration(labelText: l10n.depositLinkPayout),
                  items: [
                    DropdownMenuItem(
                        value: '', child: Text(l10n.depositCreatePayout)),
                    for (final tx in candidates)
                      DropdownMenuItem(
                        value: tx.id,
                        child: Text(
                          [
                            Fmt.date(tx.date),
                            if (tx.note.isNotEmpty) tx.note,
                            if (tx.category.isNotEmpty) tx.category
                          ].join(' · '),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: _saving
                      ? null
                      : (id) => setState(() => _transactionId = id),
                ),
              ],
              const SizedBox(height: 12),
              Text(match == null
                  ? l10n.depositNewPayoutHint
                  : l10n.depositLinkedPayoutHint),
              if (_error case final error?)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(error,
                      style: TextStyle(
                          color: Theme.of(context).colorScheme.error)),
                ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: accountId == null || _saving
                    ? null
                    : () => _save(accountId, match),
                child: Text(l10n.redeemDeposit),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _pickDate() async {
    final date = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateUtils.dateOnly(_terms.startDate),
      lastDate: DateUtils.dateOnly(DateTime.now()),
    );
    if (date == null || !mounted) return;
    setState(() {
      _date = date;
      _transactionId = null;
      if (!_manualAmount) _amount.text = Fmt.groupInput(_estimate);
    });
  }

  Future<void> _save(String accountId, String? match) async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    final l10n = AppLocalizations.of(context)!;
    final String? failure;
    try {
      failure = await ref.read(appStateProvider.notifier).redeemDeposit(
            investmentId: widget.deposit.id,
            accountId: accountId,
            date: _date,
            amount: Fmt.tryParseInput(_amount.text)!,
            existingTransactionId: match,
          );
    } on StateError catch (error) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = error.message;
        });
      }
      return;
    } catch (_) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = l10n.snackFailed;
        });
      }
      return;
    }
    if (!mounted) return;
    if (failure == null) {
      Navigator.pop(context);
    } else {
      setState(() {
        _saving = false;
        _error = failure;
      });
    }
  }
}
