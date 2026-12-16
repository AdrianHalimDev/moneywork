import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/formatters.dart';
import '../../data/app_controller.dart';
import '../../l10n/app_localizations.dart';
import '../../models/credit_card.dart';
import '../../models/debt.dart';
import '../../models/transaction.dart';
import '../credit_card_artwork.dart';
import '../institution_logo.dart';
import 'credit_card_design_picker.dart';

Future<void> showCreditCardSettings(BuildContext context,
        {Debt? existing, CardIdentity? firstCard}) =>
    showDialog<void>(
        context: context,
        builder: (_) =>
            _CardSettingsDialog(existing: existing, firstCard: firstCard));

Future<void> showPhysicalCardEditor(BuildContext context,
    {Debt? group, PhysicalCreditCard? existing}) async {
  final firstCard = await showDialog<CardIdentity>(
    context: context,
    builder: (_) => _PhysicalCardDialog(group: group, existing: existing),
  );
  if (firstCard != null && context.mounted) {
    await showCreditCardSettings(context, firstCard: firstCard);
  }
}

Future<void> showAssignPurchaseCard(
        BuildContext context, Debt group, CardPurchase purchase) =>
    showDialog<void>(
        context: context,
        builder: (_) =>
            _AssignPurchaseDialog(group: group, purchase: purchase));

Future<DateTime?> showCardPurchase(BuildContext context, Debt card,
        {CardPurchase? original,
        PhysicalCreditCard? physicalCard,
        int? prefilledAmount,
        bool canChangeAmountAndDate = true}) =>
    showDialog<DateTime>(
        context: context,
        builder: (_) => _CardPurchaseDialog(
            card: card,
            original: original,
            physicalCard: physicalCard,
            prefilledAmount: prefilledAmount,
            canChangeAmountAndDate: canChangeAmountAndDate));

Future<void> showCardInstallments(BuildContext context, CardPurchase purchase,
        {required bool hasPayments}) =>
    showDialog<void>(
        context: context,
        builder: (_) =>
            _InstallmentDialog(purchase: purchase, hasPayments: hasPayments));

Future<void> showCardPaymentEditor(BuildContext context, Transaction payment) =>
    showDialog<void>(
      context: context,
      builder: (_) => _CardPaymentDialog(payment),
    );

Future<bool> confirmCardRemoval(BuildContext context, String title,
        {String? description}) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) {
        final labels = MaterialLocalizations.of(context);
        return AlertDialog(
          title: Text(title),
          scrollable: true,
          content: description == null ? null : Text(description),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text(labels.cancelButtonLabel)),
            FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: Text(labels.deleteButtonTooltip)),
          ],
        );
      },
    ) ??
    false;

abstract class _CardFormState<T extends ConsumerStatefulWidget>
    extends ConsumerState<T> {
  final form = GlobalKey<FormState>();
  String? _error;
  bool _busy = false;
  AppLocalizations get l10n => AppLocalizations.of(context)!;
  AppController get controller => ref.read(appStateProvider.notifier);

  Future<void> save(Future<String?> Function() action,
      {bool validate = true, Object? result}) async {
    if (_busy || (validate && !form.currentState!.validate())) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    String? error;
    try {
      error = await action();
    } catch (_) {
      if (!mounted) return;
      error = l10n.creditSaveError;
    }
    if (!mounted) return;
    if (error == null) {
      Navigator.of(context).pop(result);
    } else {
      setState(() {
        _busy = false;
        _error = error;
      });
    }
  }

  Widget dialog(
    String title,
    List<Widget> fields,
    VoidCallback submit, {
    Widget? extraAction,
  }) =>
      PopScope(
        canPop: !_busy,
        child: AlertDialog(
          title: Text(title),
          scrollable: true,
          content: SizedBox(
            width: 390,
            child: Form(
              key: form,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final field in fields)
                    Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: field),
                  if (_error != null)
                    Text(_error!,
                        style: TextStyle(
                            color: Theme.of(context).colorScheme.error)),
                ],
              ),
            ),
          ),
          actions: [
            if (extraAction != null) extraAction,
            TextButton(
                onPressed: _busy ? null : () => Navigator.pop(context),
                child:
                    Text(MaterialLocalizations.of(context).cancelButtonLabel)),
            FilledButton(
                onPressed: _busy ? null : submit, child: Text(l10n.saveButton)),
          ],
        ),
      );

  bool get enabled => !_busy;

  Widget moneyField(
    TextEditingController input,
    String label, {
    bool optional = false,
    ValueChanged<String>? onChanged,
  }) =>
      TextFormField(
        controller: input,
        enabled: enabled,
        onChanged: onChanged,
        keyboardType: TextInputType.number,
        inputFormatters: [
          TextInputFormatter.withFunction((oldValue, nextValue) =>
              nextValue.text.replaceAll(RegExp(r'\D'), '').length > 13
                  ? oldValue
                  : nextValue),
          ThousandsInputFormatter(),
        ],
        decoration: InputDecoration(labelText: label, prefixText: 'Rp '),
        validator: (value) {
          if (optional && (value ?? '').trim().isEmpty) return null;
          final parsed = Fmt.tryParseInput(value ?? '');
          if (parsed == null ||
              !parsed.isFinite ||
              parsed > 1000000000000 ||
              parsed != parsed.roundToDouble() ||
              parsed < (optional ? 0 : 1)) {
            return l10n.invalidNumber;
          }
          return null;
        },
      );

  Widget intField(
    TextEditingController input,
    String label,
    int min,
    int max, {
    bool optional = false,
    ValueChanged<String>? onChanged,
  }) =>
      TextFormField(
        controller: input,
        enabled: enabled,
        onChanged: onChanged,
        keyboardType: TextInputType.number,
        inputFormatters: [
          FilteringTextInputFormatter.digitsOnly,
          LengthLimitingTextInputFormatter(2)
        ],
        decoration: InputDecoration(labelText: label),
        validator: (value) {
          if (optional && (value ?? '').isEmpty) return null;
          final number = int.tryParse(value ?? '');
          return number != null && number >= min && number <= max
              ? null
              : l10n.invalidNumber;
        },
      );
}

class _PhysicalCardDialog extends ConsumerStatefulWidget {
  const _PhysicalCardDialog({this.group, this.existing});
  final Debt? group;
  final PhysicalCreditCard? existing;

  @override
  ConsumerState<_PhysicalCardDialog> createState() =>
      _PhysicalCardDialogState();
}

class _PhysicalCardDialogState extends _CardFormState<_PhysicalCardDialog> {
  static const _newGroup = 'new';
  late final _name =
      TextEditingController(text: widget.existing?.identity.name);
  late final _lastFour =
      TextEditingController(text: widget.existing?.identity.lastFour);
  late CardDesign _design =
      widget.existing?.identity.design ?? CardDesign.slate;
  String? _groupId;

  @override
  void dispose() {
    _name.dispose();
    _lastFour.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final groups = ref
            .watch(appStateProvider)
            .valueOrNull
            ?.debts
            .where((debt) => debt.cardSettings != null)
            .toList() ??
        const <Debt>[];
    final selected =
        _groupId == _newGroup || groups.any((item) => item.id == _groupId)
            ? _groupId
            : null;
    final groupId =
        widget.group?.id ?? selected ?? (groups.isEmpty ? _newGroup : null);
    final group = widget.group;
    final existing = widget.existing;
    return dialog(
      existing == null ? l10n.creditAdd : l10n.creditEditPhysical,
      [
        Align(
          alignment: Alignment.center,
          child: SizedBox(
            width: 210,
            child: CreditCardArtwork(
                design: _design, name: group?.name ?? _name.text),
          ),
        ),
        OutlinedButton.icon(
          key: const ValueKey('credit-card-design-picker'),
          icon: const Icon(Icons.style_outlined),
          label: Text('${l10n.creditCardDesign} · ${_design.label(l10n)}',
              textAlign: TextAlign.center),
          onPressed: !enabled
              ? null
              : () async {
                  final design = await showCardDesignPicker(context, _design);
                  if (design == null || !mounted) return;
                  final useProductName = _name.text.trim().isEmpty ||
                      (_design.asset != null &&
                          _name.text == _design.label(l10n));
                  setState(() {
                    _design = design;
                    if (useProductName) {
                      _name.text =
                          design.asset == null ? '' : design.label(l10n);
                    }
                  });
                },
        ),
        TextFormField(
          controller: _name,
          enabled: enabled,
          maxLength: 100,
          decoration:
              InputDecoration(labelText: l10n.creditName, counterText: ''),
          validator: (value) => value == null || value.trim().isEmpty
              ? l10n.validationRequired
              : null,
        ),
        TextFormField(
          controller: _lastFour,
          enabled: enabled,
          maxLength: 4,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          decoration:
              InputDecoration(labelText: l10n.creditLastFour, counterText: ''),
          validator: (value) =>
              value != null && value.isNotEmpty && value.length != 4
                  ? l10n.invalidNumber
                  : null,
        ),
        if (group == null) ...[
          DropdownButtonFormField<String>(
            initialValue: groupId,
            decoration: InputDecoration(labelText: l10n.creditGroup),
            isExpanded: true,
            items: [
              for (final item in groups)
                DropdownMenuItem(
                    value: item.id,
                    child: Text(item.name, overflow: TextOverflow.ellipsis)),
              DropdownMenuItem(
                  value: _newGroup, child: Text(l10n.creditNewGroup)),
            ],
            validator: (value) =>
                value == null ? l10n.validationRequired : null,
            onChanged:
                !enabled ? null : (value) => setState(() => _groupId = value),
          ),
          Text(l10n.creditGroupHint),
        ] else
          Text('${l10n.creditGroup} · ${group.name}'),
      ],
      () {
        final identity =
            (name: _name.text, design: _design, lastFour: _lastFour.text);
        if (groupId == _newGroup) {
          if (form.currentState!.validate()) Navigator.pop(context, identity);
          return;
        }
        save(() =>
            controller.savePhysicalCard(groupId!, identity, id: existing?.id));
      },
    );
  }
}

Widget _cardPicker({
  required AppLocalizations l10n,
  required List<PhysicalCreditCard> cards,
  required String? selected,
  required ValueChanged<String?>? onChanged,
  required bool requiredSelection,
}) =>
    DropdownButtonFormField<String>(
      initialValue: cards.any((card) => card.id == selected) ? selected : null,
      decoration: InputDecoration(labelText: l10n.creditChoosePhysical),
      isExpanded: true,
      items: [
        for (final card in cards)
          DropdownMenuItem(
              value: card.id,
              child: Text(card.label, overflow: TextOverflow.ellipsis)),
      ],
      validator: (value) =>
          requiredSelection && value == null ? l10n.validationRequired : null,
      onChanged: onChanged,
    );

class _AssignPurchaseDialog extends ConsumerStatefulWidget {
  const _AssignPurchaseDialog({required this.group, required this.purchase});
  final Debt group;
  final CardPurchase purchase;

  @override
  ConsumerState<_AssignPurchaseDialog> createState() =>
      _AssignPurchaseDialogState();
}

class _AssignPurchaseDialogState extends _CardFormState<_AssignPurchaseDialog> {
  late String? _selected = widget.purchase.physicalCardId;

  @override
  Widget build(BuildContext context) => dialog(
        l10n.creditAssignPhysical,
        [
          Text(widget.purchase.merchant),
          _cardPicker(
              l10n: l10n,
              cards: widget.group.cardSettings!.cards,
              selected: _selected,
              requiredSelection: true,
              onChanged: !enabled
                  ? null
                  : (value) => setState(() => _selected = value)),
        ],
        () => save(
            () => controller.assignPurchaseCard(widget.purchase, _selected!)),
      );
}

class _CardSettingsDialog extends ConsumerStatefulWidget {
  const _CardSettingsDialog({this.existing, this.firstCard});
  final Debt? existing;
  final CardIdentity? firstCard;

  @override
  ConsumerState<_CardSettingsDialog> createState() =>
      _CardSettingsDialogState();
}

class _CardSettingsDialogState extends _CardFormState<_CardSettingsDialog> {
  late final _name = TextEditingController(
      text: widget.existing?.name ??
          widget.firstCard?.design.product?.issuer ??
          '');
  late final _limit = TextEditingController(
      text: Fmt.groupInput(widget.existing?.cardSettings?.limit ?? 0));
  late final _closing = TextEditingController(
      text: (widget.existing?.cardSettings?.closingDay ?? 20).toString());
  late final _due = TextEditingController(
      text: (widget.existing?.cardSettings?.dueDay ??
              widget.existing?.dueDate?.day ??
              5)
          .toString());
  final _opening = TextEditingController();
  DateTime _openingMonth = DateUtils.dateOnly(DateTime.now());

  @override
  void dispose() {
    for (final input in [_name, _limit, _closing, _due, _opening]) {
      input.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => dialog(
        widget.existing == null ? l10n.creditNewGroup : l10n.creditGroupEdit,
        [
          if (widget.firstCard case final CardIdentity card) Text(card.name),
          if (widget.existing != null && widget.existing!.cardSettings == null)
            Text(l10n.creditSetupHint),
          TextFormField(
            controller: _name,
            enabled: enabled,
            maxLength: 100,
            decoration: InputDecoration(
                labelText: l10n.creditGroupName, counterText: ''),
            validator: (value) => value == null || value.trim().isEmpty
                ? l10n.validationRequired
                : null,
          ),
          moneyField(_limit, l10n.creditSharedLimit),
          intField(_closing, l10n.creditClosingDay, 1, 31),
          intField(_due, l10n.creditDueDay, 1, 31),
          Text(l10n.creditSettingsHint),
          if (widget.existing == null) ...[
            moneyField(_opening, l10n.creditOpening,
                optional: true, onChanged: (_) => setState(() {})),
            if ((Fmt.tryParseInput(_opening.text) ?? 0) > 0)
              _CardDateField(
                  label: l10n.creditOpeningMonth,
                  value: _openingMonth,
                  onChanged: enabled
                      ? (date) => setState(() => _openingMonth = date)
                      : null),
          ],
        ],
        () => save(() => controller.configureCreditCard(
              id: widget.existing?.id,
              name: _name.text,
              limit: Fmt.tryParseInput(_limit.text)!,
              closingDay: int.parse(_closing.text),
              dueDay: int.parse(_due.text),
              openingBalance: Fmt.tryParseInput(_opening.text) ?? 0,
              openingDueMonth: _openingMonth,
              firstCard: widget.firstCard,
            )),
      );
}

class _CardPurchaseDialog extends ConsumerStatefulWidget {
  const _CardPurchaseDialog(
      {required this.card,
      required this.canChangeAmountAndDate,
      this.original,
      this.physicalCard,
      this.prefilledAmount});
  final Debt card;
  final CardPurchase? original;
  final PhysicalCreditCard? physicalCard;
  final int? prefilledAmount;
  final bool canChangeAmountAndDate;

  @override
  ConsumerState<_CardPurchaseDialog> createState() =>
      _CardPurchaseDialogState();
}

class _CardPurchaseDialogState extends _CardFormState<_CardPurchaseDialog> {
  late final _merchant = TextEditingController(text: widget.original?.merchant);
  late final _category = TextEditingController(text: widget.original?.category);
  late final _amount = TextEditingController(
      text: Fmt.groupInput(
          widget.original?.principal ?? widget.prefilledAmount ?? 0));
  late DateTime _date =
      widget.original?.date ?? DateUtils.dateOnly(DateTime.now());
  late DateTime? _booked = widget.original?.postingDate;
  bool _installments = false;
  final _term = TextEditingController(text: '3');
  final _previouslyPaid = TextEditingController();
  final _fee = TextEditingController();
  final _installmentAmount = TextEditingController();
  DateTime? _startMonth;
  late String? _physicalId = widget.original?.physicalCardId ??
      widget.physicalCard?.id ??
      (widget.original == null && widget.card.cardSettings!.cards.length == 1
          ? widget.card.cardSettings!.cards.single.id
          : null);

  @override
  void dispose() {
    _merchant.dispose();
    _category.dispose();
    _amount.dispose();
    _term.dispose();
    _previouslyPaid.dispose();
    _fee.dispose();
    _installmentAmount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dates = MaterialLocalizations.of(context);
    final original = widget.original;
    final canChangeAmountAndDate = widget.canChangeAmountAndDate;
    final previouslyPaid =
        _installments ? int.tryParse(_previouslyPaid.text) ?? 0 : 0;
    final remainingMonths = (int.tryParse(_term.text) ?? 0) - previouslyPaid;
    final booked = _booked ?? _date;
    final regularBill =
        original != null && DateUtils.isSameDay(original.bookedOn, booked)
            ? original.regularBill
            : widget.card.cardSettings!.firstBillFor(booked);
    final choice = _startMonth;
    final startMonth = choice == null ||
            choice.isBefore(regularBill) ||
            monthsBetween(regularBill, choice) > 60
        ? regularBill
        : choice;
    final firstBill = original != null && original.isInstallment
        ? original.firstBill
        : _installments
            ? startMonth
            : regularBill;
    return dialog(
      original == null ? l10n.creditPurchase : l10n.creditPurchaseEdit,
      [
        if (widget.physicalCard case final PhysicalCreditCard physical)
          Text(physical.label)
        else if (widget.card.cardSettings!.cards.isNotEmpty)
          _cardPicker(
              l10n: l10n,
              cards: widget.card.cardSettings!.cards,
              selected: _physicalId,
              requiredSelection: original == null,
              onChanged: !enabled
                  ? null
                  : (value) => setState(() => _physicalId = value)),
        TextFormField(
          controller: _merchant,
          enabled: enabled,
          maxLength: 140,
          decoration:
              InputDecoration(labelText: l10n.creditMerchant, counterText: ''),
          validator: (value) => value == null || value.trim().isEmpty
              ? l10n.validationRequired
              : null,
        ),
        TextFormField(
          controller: _category,
          enabled: enabled,
          maxLength: 80,
          decoration: InputDecoration(
            labelText: l10n.reportCardCategoryOptional,
            hintText: l10n.creditCards,
            counterText: '',
          ),
        ),
        if (canChangeAmountAndDate)
          moneyField(
              _amount,
              previouslyPaid > 0 || (original?.paidBeforeTracking ?? 0) > 0
                  ? l10n.creditRemainingPlanAmount
                  : l10n.labelAmount)
        else ...[
          Text('${l10n.labelAmount} · ${Fmt.rupiah(original!.principal)}'),
          Text(l10n.creditPaidEditHint),
        ],
        _CardDateField(
          label: l10n.creditPurchaseDate,
          value: _date,
          onChanged: !enabled || !canChangeAmountAndDate
              ? null
              : (date) => setState(() {
                    _date = date;
                    if (_booked?.isBefore(DateUtils.dateOnly(date)) == true) {
                      _booked = null;
                    }
                  }),
        ),
        _CardDateField(
          label: l10n.creditPostingDate,
          value: booked,
          firstDate: DateUtils.dateOnly(_date),
          onChanged: !enabled || !canChangeAmountAndDate
              ? null
              : (date) => setState(() => _booked = date),
        ),
        if (original == null)
          Wrap(spacing: 8, runSpacing: 8, children: [
            ChoiceChip(
                label: Text(l10n.creditPayInFull),
                selected: !_installments,
                onSelected: enabled
                    ? (_) => setState(() => _installments = false)
                    : null),
            ChoiceChip(
                label: Text(l10n.creditInstallment),
                selected: _installments,
                onSelected: enabled
                    ? (_) => setState(() => _installments = true)
                    : null),
          ]),
        if (_installments) ...[
          intField(_term, l10n.creditPlanMonths, 2, 60,
              onChanged: (_) => setState(() {})),
          intField(_previouslyPaid, l10n.creditPreviouslyPaid, 0, 59,
              optional: true, onChanged: (_) => setState(() {})),
          moneyField(_fee, l10n.creditPlanFee, optional: true),
          if (remainingMonths > 1)
            moneyField(_installmentAmount, l10n.creditMonthlyAmount,
                optional: true),
          _billMonthPicker(context, regularBill, firstBill,
              enabled ? (date) => setState(() => _startMonth = date) : null),
        ] else
          Text('${l10n.creditFirstBill} · ${dates.formatMonthYear(firstBill)}'),
      ],
      () => save(
          () => controller.saveCardPurchase(
                cardId: widget.card.id,
                physicalCardId: _physicalId,
                original: original,
                merchant: _merchant.text,
                category: _category.text,
                amount: canChangeAmountAndDate
                    ? Fmt.tryParseInput(_amount.text)!.toInt()
                    : original!.principal,
                date: _date,
                postingDate: booked,
                plan: _installments
                    ? (
                        count: remainingMonths,
                        fee: (Fmt.tryParseInput(_fee.text) ?? 0).toInt(),
                        firstBill: firstBill,
                        paidBeforeTracking: previouslyPaid,
                        installmentAmount: remainingMonths > 1
                            ? Fmt.tryParseInput(_installmentAmount.text)
                                ?.toInt()
                            : null,
                      )
                    : null,
              ),
          result: firstBill),
    );
  }
}

class _CardPaymentDialog extends ConsumerStatefulWidget {
  const _CardPaymentDialog(this.payment);

  final Transaction payment;

  @override
  ConsumerState<_CardPaymentDialog> createState() => _CardPaymentDialogState();
}

class _CardPaymentDialogState extends _CardFormState<_CardPaymentDialog> {
  late final _amount =
      TextEditingController(text: Fmt.groupInput(widget.payment.amount));
  late DateTime _date = widget.payment.date;
  late String _accountId = widget.payment.accountId;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final payment = widget.payment;
    final accounts = ref.watch(appStateProvider).valueOrNull?.orderedAccounts;
    final accountId = accounts?.any((row) => row.id == _accountId) == true
        ? _accountId
        : null;
    return dialog(
      l10n.creditPaymentEdit,
      [
        TextFormField(
          controller: _amount,
          enabled: enabled,
          keyboardType: TextInputType.number,
          inputFormatters: [ThousandsInputFormatter()],
          decoration: InputDecoration(
              labelText: l10n.payAmountLabel, prefixText: 'Rp '),
          validator: (value) {
            final amount = Fmt.tryParseInput(value ?? '');
            return amount == null || !amount.isFinite || amount <= 0
                ? l10n.invalidNumber
                : null;
          },
        ),
        DropdownButtonFormField<String>(
          key: ValueKey(accountId),
          initialValue: accountId,
          isExpanded: true,
          decoration: InputDecoration(labelText: l10n.payFromLabel),
          items: [
            for (final account in accounts ?? const [])
              DropdownMenuItem(value: account.id, child: AccountLabel(account)),
          ],
          validator: (value) => value == null ? l10n.validationRequired : null,
          onChanged: !enabled || accounts?.isNotEmpty != true
              ? null
              : (value) => setState(() => _accountId = value!),
        ),
        _CardDateField(
          label: l10n.creditPaymentPostingDate,
          value: _date,
          onChanged: enabled ? (date) => setState(() => _date = date) : null,
        ),
      ],
      () => save(() async {
        final current = ref.read(appStateProvider).valueOrNull;
        if (current?.transactions.any((row) => identical(row, payment)) !=
            true) {
          return l10n.creditHistoryChanged;
        }
        return controller.updateTransaction(
          id: payment.id,
          type: payment.type,
          amount: Fmt.tryParseInput(_amount.text)!,
          accountId: _accountId,
          category: payment.category,
          note: payment.note,
          date: _date,
        );
      }),
    );
  }
}

class _CardDateField extends StatelessWidget {
  const _CardDateField({
    required this.label,
    required this.value,
    required this.onChanged,
    this.firstDate,
  });

  final String label;
  final DateTime value;
  final ValueChanged<DateTime>? onChanged;
  final DateTime? firstDate;

  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
        onPressed: onChanged == null
            ? null
            : () async {
                final first = firstDate ?? DateTime(1900);
                final today = DateUtils.dateOnly(DateTime.now());
                if (first.isAfter(today)) return;
                final day = DateUtils.dateOnly(value);
                final selected = await showDatePicker(
                  context: context,
                  initialDate: day.isBefore(first)
                      ? first
                      : day.isAfter(today)
                          ? today
                          : day,
                  firstDate: first,
                  lastDate: today,
                );
                if (selected != null && context.mounted) onChanged!(selected);
              },
        icon: const Icon(Icons.calendar_today_outlined),
        label: Text(
            '$label · ${MaterialLocalizations.of(context).formatCompactDate(value)}'),
      );
}

Widget _billMonthPicker(BuildContext context, DateTime first, DateTime selected,
    ValueChanged<DateTime>? onChanged) {
  final dates = MaterialLocalizations.of(context);
  return DropdownButtonFormField<DateTime>(
    key: ValueKey(selected),
    initialValue: selected,
    isExpanded: true,
    decoration: InputDecoration(
        labelText: AppLocalizations.of(context)!.creditFirstBill),
    items: [
      for (final month in {
        if (selected.isBefore(first) || monthsBetween(first, selected) > 60)
          selected,
        for (var step = 0; step <= 60; step++)
          DateTime(first.year, first.month + step),
      })
        DropdownMenuItem(
            value: month, child: Text(dates.formatMonthYear(month))),
    ],
    onChanged: onChanged == null
        ? null
        : (value) {
            if (value != null) onChanged(value);
          },
  );
}

class _InstallmentDialog extends ConsumerStatefulWidget {
  const _InstallmentDialog({required this.purchase, required this.hasPayments});
  final CardPurchase purchase;
  final bool hasPayments;

  @override
  ConsumerState<_InstallmentDialog> createState() => _InstallmentDialogState();
}

class _InstallmentDialogState extends _CardFormState<_InstallmentDialog> {
  late final _term = TextEditingController(
      text:
          (widget.purchase.isInstallment ? widget.purchase.installmentTotal : 3)
              .toString());
  late final _previouslyPaid = TextEditingController(
      text: widget.purchase.paidBeforeTracking == 0
          ? ''
          : widget.purchase.paidBeforeTracking.toString());
  late final _fee = TextEditingController(
      text: Fmt.groupInput(widget.purchase.fee.toDouble()));
  late final _installmentAmount = TextEditingController(
      text: Fmt.groupInput(widget.purchase.installmentAmount ?? 0));
  late DateTime _firstBill = widget.purchase.firstBill;

  @override
  void dispose() {
    _term.dispose();
    _previouslyPaid.dispose();
    _fee.dispose();
    _installmentAmount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final purchase = widget.purchase;
    final previouslyPaid = int.tryParse(_previouslyPaid.text) ?? 0;
    final months = (int.tryParse(_term.text) ?? 0) - previouslyPaid;
    final fee = (Fmt.tryParseInput(_fee.text) ?? 0).toInt();
    final installmentAmount =
        months > 1 ? Fmt.tryParseInput(_installmentAmount.text)?.toInt() : null;
    final isPlan = purchase.isInstallment;
    final preview = purchase.withInstallments(
        count: months,
        fee: fee,
        firstBill: _firstBill,
        paidBeforeTracking: previouslyPaid,
        installmentAmount: installmentAmount);
    return dialog(
      isPlan ? l10n.creditEditPlan : l10n.creditConvert,
      [
        Text(purchase.merchant, style: Theme.of(context).textTheme.titleMedium),
        Text(l10n.creditPlanHint),
        if (widget.hasPayments) Text(l10n.creditPaidPlanHint),
        intField(_term, l10n.creditPlanMonths, 2, 60,
            onChanged: (_) => setState(() {})),
        intField(_previouslyPaid, l10n.creditPreviouslyPaid, 0, 59,
            optional: true, onChanged: (_) => setState(() {})),
        moneyField(_fee, l10n.creditPlanFee,
            optional: true, onChanged: (_) => setState(() {})),
        if (months > 1)
          moneyField(_installmentAmount, l10n.creditMonthlyAmount,
              optional: true, onChanged: (_) => setState(() {})),
        _billMonthPicker(context, purchase.regularBill, _firstBill,
            enabled ? (date) => setState(() => _firstBill = date) : null),
        if (preview.isInstallment && preview.hasValidInstallments) ...[
          Text(
              '${l10n.creditPlanTotal} · ${Fmt.rupiah(preview.total.toDouble())}'),
          Text(
              '${l10n.creditInstallment} · ${Fmt.rupiah(preview.chargeAt(0).toDouble())}'
              '${preview.chargeAt(0) == preview.chargeAt(months - 1) ? '' : ' – ${Fmt.rupiah(preview.chargeAt(months - 1).toDouble())}'}'),
        ],
      ],
      () => save(() => controller.setCardInstallments(
            purchase,
            count: months,
            fee: fee,
            firstBill: _firstBill,
            installmentAmount: installmentAmount,
            paidBeforeTracking: previouslyPaid,
          )),
      extraAction: !isPlan
          ? null
          : TextButton(
              onPressed: !enabled
                  ? null
                  : () => save(
                        () => controller.setCardInstallments(purchase,
                            count: 1, fee: 0, firstBill: purchase.regularBill),
                        validate: false,
                      ),
              child: Text(l10n.creditResetPlan),
            ),
    );
  }
}
