import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/app_state.dart';
import '../data/display_preferences.dart';
import '../l10n/app_localizations.dart';
import '../models/account.dart';
import '../models/credit_card.dart';
import '../models/debt.dart';

class ExpenseFundingSource {
  const ExpenseFundingSource.account(Account this.account)
      : group = null,
        physicalCard = null;

  const ExpenseFundingSource.creditCard(Debt this.group, this.physicalCard)
      : account = null;

  final Account? account;
  final Debt? group;
  final PhysicalCreditCard? physicalCard;
}

List<ExpenseFundingSource> expenseFundingSources(AppState state) => [
      for (final account in state.orderedAccounts)
        if (account.type != AccountType.rdn)
          ExpenseFundingSource.account(account),
      for (final group in state.debts)
        if (group.cardSettings case final settings?)
          if (settings.cards.isEmpty)
            ExpenseFundingSource.creditCard(group, null)
          else
            for (final card in settings.cards)
              ExpenseFundingSource.creditCard(group, card),
    ];

class ExpenseFundingPicker extends ConsumerWidget {
  const ExpenseFundingPicker({
    super.key,
    required this.sources,
    required this.value,
    required this.onChanged,
    this.allowNone = false,
  });

  final List<ExpenseFundingSource> sources;
  final ExpenseFundingSource? value;
  final ValueChanged<ExpenseFundingSource?>? onChanged;
  final bool allowNone;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    return DropdownButtonFormField<ExpenseFundingSource>(
      isExpanded: true,
      initialValue: value,
      decoration: InputDecoration(labelText: l10n.expenseFundingSource),
      hint: allowNone ? Text(l10n.doNotDeductBalance) : null,
      items: [
        if (allowNone) DropdownMenuItem(child: Text(l10n.doNotDeductBalance)),
        for (final source in sources)
          DropdownMenuItem(
            value: source,
            child: Text(_label(ref, l10n, source),
                maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: onChanged,
    );
  }

  String _label(
      WidgetRef ref, AppLocalizations l10n, ExpenseFundingSource source) {
    if (source.account case final account?) {
      return '${account.name} · ${formatVisibleMoney(ref, account.balance)}';
    }
    final group = source.group!;
    final card = source.physicalCard;
    return [
      l10n.creditCards,
      card?.label ?? group.name,
      if (card != null && card.identity.name != group.name) group.name,
    ].join(' · ');
  }
}
