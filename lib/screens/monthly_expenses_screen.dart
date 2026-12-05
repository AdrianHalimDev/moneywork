import 'package:flutter/material.dart';
import 'package:moneywork/l10n/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/formatters.dart';
import '../core/theme.dart';
import '../data/app_controller.dart';
import '../data/app_state.dart';
import '../data/display_preferences.dart';
import '../models/recurring_transaction.dart';
import '../models/transaction.dart';
import '../widgets/common.dart';
import '../widgets/display_controls.dart';

/// Layar Monthly Expenses: kelola template transaksi rutin bulanan dan
/// jalankan semuanya sekali klik (mis. saat gajian).
class MonthlyExpensesScreen extends ConsumerWidget {
  const MonthlyExpensesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(appStateProvider);
    return Scaffold(
      appBar: AppBar(
        title: Text(AppLocalizations.of(context)!.tabMonthlyTx),
        actions: [
          const AmountVisibilityButton(),
          async.maybeWhen(
            data: (state) => state.orderedAccounts.isEmpty
                ? const SizedBox.shrink()
                : IconButton(
                    icon: const Icon(Icons.add),
                    tooltip: AppLocalizations.of(context)!.tooltipAddTemplate,
                    onPressed: () => showRecurringDialog(context, ref, state),
                  ),
            orElse: () => const SizedBox.shrink(),
          ),
        ],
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

class _Body extends ConsumerWidget {
  const _Body({required this.state});
  final AppState state;

  String _accountName(String id) {
    final m = state.accounts.where((a) => a.id == id);
    return m.isEmpty ? '-' : m.first.name;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (state.orderedAccounts.isEmpty && state.recurring.isEmpty) {
      return EmptyState(
        icon: Icons.event_repeat_outlined,
        title: AppLocalizations.of(context)!.emptyAccountTitle,
        subtitle: AppLocalizations.of(context)!.emptyAccountSubtitle,
      );
    }
    if (state.recurring.isEmpty) {
      return EmptyState(
        icon: Icons.event_repeat_outlined,
        title: AppLocalizations.of(context)!.emptyMonthlyTitle,
        subtitle: AppLocalizations.of(context)!.emptyMonthlySubtitle,
      );
    }

    final now = DateTime.now();
    final activeIds = {for (final a in state.orderedAccounts) a.id};
    final recorded = {
      for (final r in state.recurring)
        if (r.recordedIn(state.transactions, now) != null) r.id,
    };
    final candidates = {
      for (final r in state.recurring)
        if (!recorded.contains(r.id))
          r.id: state.transactions
              .where((tx) => r.matchesUnlinkedTransaction(tx, now))
              .toList(),
    };
    final pending = state.recurring.where((r) =>
        r.enabled &&
        r.hasActiveAccounts(activeIds) &&
        !recorded.contains(r.id) &&
        (candidates[r.id]?.isEmpty ?? true));
    final totalExpense = pending
        .where((r) => r.type == TxType.expense)
        .fold<double>(0, (s, r) => s + r.amount);
    final totalIncome = pending
        .where((r) => r.type == TxType.income)
        .fold<double>(0, (s, r) => s + r.amount);

    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.only(bottom: 180),
            children: [
              for (final r in state.recurring)
                _RecurringTile(
                  recurring: r,
                  accountName: _accountName(r.accountId),
                  recorded: recorded.contains(r.id),
                  candidates: candidates[r.id] ?? const [],
                  hasActiveAccounts: r.hasActiveAccounts(activeIds),
                  period: now,
                  toAccountName: r.toAccountId == null
                      ? null
                      : _accountName(r.toAccountId!),
                ),
            ],
          ),
        ),
        _RunBar(
          pendingCount: pending.length,
          totalIncome: totalIncome,
          totalExpense: totalExpense,
        ),
      ],
    );
  }
}

class _RecurringTile extends ConsumerWidget {
  const _RecurringTile({
    required this.recurring,
    required this.accountName,
    required this.recorded,
    required this.candidates,
    required this.hasActiveAccounts,
    required this.period,
    this.toAccountName,
  });
  final RecurringTransaction recurring;
  final String accountName;
  final String? toAccountName;
  final bool recorded;
  final List<Transaction> candidates;
  final bool hasActiveAccounts;
  final DateTime period;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final (icon, color) = switch (recurring.type) {
      TxType.income => (Icons.south_west, AppTheme.income),
      TxType.expense => (Icons.north_east, AppTheme.expense),
      TxType.transfer => (Icons.swap_horiz, AppTheme.investment),
    };
    final sub = recurring.type == TxType.transfer
        ? '$accountName → ${toAccountName ?? '-'}'
        : [
            if (recurring.category.isNotEmpty) recurring.category,
            accountName,
          ].join(' · ');
    final dueDay = recurring.dueDay;
    final scheduleText = dueDay == null
        ? _dueDayText(context, 'noDay')
        : '${_dueDayText(context, 'dayPrefix')} $dueDay';
    final status = recorded
        ? l10n.recurringRecordedThisMonth
        : candidates.isNotEmpty
            ? l10n.recurringNeedsReview
            : l10n.recurringPendingThisMonth;

    return ListTile(
      leading: IconBadge(icon: icon, color: color),
      title: Text(recurring.label),
      subtitle: Text([
        '$sub · $scheduleText',
        status,
        if (!hasActiveAccounts) l10n.recurringRequiresActiveAccount,
      ].join('\n')),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(formatVisibleMoney(ref, recurring.amount),
              style: TextStyle(
                  color: color,
                  fontWeight: FontWeight.w600,
                  decoration:
                      recurring.enabled ? null : TextDecoration.lineThrough)),
          Switch(
            value: recurring.enabled,
            onChanged: !hasActiveAccounts
                ? null
                : (_) => ref
                    .read(appStateProvider.notifier)
                    .toggleRecurringEnabled(recurring.id),
          ),
          if (hasActiveAccounts &&
              recurring.enabled &&
              (recorded || candidates.isNotEmpty))
            PopupMenuButton<_RecurringAction>(
              onSelected: (action) => _handleAction(context, ref, action),
              itemBuilder: (_) => [
                if (recorded)
                  PopupMenuItem(
                    value: _RecurringAction.additional,
                    child: Text(l10n.recurringRecordAdditional),
                  )
                else ...[
                  PopupMenuItem(
                    value: _RecurringAction.match,
                    child: Text(l10n.recurringMatchTransaction),
                  ),
                  PopupMenuItem(
                    value: _RecurringAction.recordNew,
                    child: Text(l10n.recurringRecordNew),
                  ),
                ],
              ],
            ),
        ],
      ),
      onTap: () {
        final state = ref.read(appStateProvider).valueOrNull;
        if (state != null) {
          showRecurringDialog(context, ref, state, existing: recurring);
        }
      },
    );
  }

  Future<void> _handleAction(
    BuildContext context,
    WidgetRef ref,
    _RecurringAction action,
  ) async {
    final l10n = AppLocalizations.of(context)!;
    final messenger = ScaffoldMessenger.of(context);
    final ctrl = ref.read(appStateProvider.notifier);
    final isMatch = action == _RecurringAction.match;
    final additional = action == _RecurringAction.additional;
    try {
      final String? error;
      if (isMatch) {
        final selected = await showDialog<Transaction>(
          context: context,
          builder: (context) => SimpleDialog(
            title: Text(l10n.recurringMatchTransaction),
            children: [
              for (final tx in candidates)
                SimpleDialogOption(
                  onPressed: () => Navigator.pop(context, tx),
                  child: Text(
                      '${Fmt.date(tx.date)} · ${formatVisibleMoney(ref, tx.amount)} · ${tx.note}'),
                ),
              SimpleDialogOption(
                onPressed: () => Navigator.pop(context),
                child: Text(l10n.cancelButton),
              ),
            ],
          ),
        );
        if (selected == null || !context.mounted) return;
        error = await ctrl.matchRecurringTransaction(
          recurring.id,
          selected.id,
          month: period,
        );
      } else {
        final title = additional
            ? l10n.recurringRecordAdditional
            : l10n.recurringRecordNew;
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text(title),
            content: Text(l10n.confirmRunContent('1')),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text(l10n.cancelButton),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: Text(title),
              ),
            ],
          ),
        );
        if (confirmed != true || !context.mounted) return;
        error = await ctrl.recordRecurring(
          recurring.id,
          additional: additional,
          date: DateTime.now(),
        );
      }
      if (messenger.mounted) {
        messenger.showSnackBar(SnackBar(
          content: Text(error ??
              (isMatch ? l10n.recurringMatched : l10n.runSuccessAll('1'))),
        ));
      }
    } catch (error) {
      if (messenger.mounted) {
        messenger.showSnackBar(
            SnackBar(content: Text('${l10n.snackFailed} $error')));
      }
    }
  }
}

enum _RecurringAction { additional, match, recordNew }

/// Bilah bawah berisi ringkasan & tombol jalankan semua.
class _RunBar extends ConsumerWidget {
  const _RunBar({
    required this.pendingCount,
    required this.totalIncome,
    required this.totalExpense,
  });
  final int pendingCount;
  final double totalIncome;
  final double totalExpense;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.06),
            blurRadius: 8,
            offset: const Offset(0, -2),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              if (totalIncome > 0)
                Text(
                    AppLocalizations.of(context)!.runBarIncome(
                        formatVisibleMoney(ref, totalIncome, compact: true)),
                    style: const TextStyle(color: AppTheme.income)),
              Text(
                  AppLocalizations.of(context)!.runBarExpense(
                      formatVisibleMoney(ref, totalExpense, compact: true)),
                  style: const TextStyle(color: AppTheme.expense)),
            ],
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: pendingCount == 0
                  ? null
                  : () => _confirmRun(context, ref, pendingCount),
              icon: const Icon(Icons.playlist_add_check),
              label: Text(AppLocalizations.of(context)!
                  .runAllBtn(pendingCount.toString())),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmRun(
      BuildContext context, WidgetRef ref, int count) async {
    final l10n = AppLocalizations.of(context)!;
    final messenger = ScaffoldMessenger.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.confirmRunTitle),
        content: Text(l10n.confirmRunContent(count.toString())),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(l10n.cancelButton)),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(l10n.confirmRunOk)),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;

    try {
      final result =
          await ref.read(appStateProvider.notifier).runAllRecurring();
      if (!messenger.mounted) return;
      final messages = [
        if (result.skipped > 0)
          l10n.runSuccessWithSkip(
              result.created.toString(), result.skipped.toString())
        else if (result.created > 0)
          l10n.runSuccessAll(result.created.toString()),
        if (result.alreadyRecorded > 0) l10n.recurringRecordedSkipped,
        if (result.needsReview > 0) l10n.recurringNeedsReview,
      ];
      if (messages.isNotEmpty) {
        messenger.showSnackBar(SnackBar(content: Text(messages.join(' '))));
      }
    } catch (error) {
      if (messenger.mounted) {
        messenger.showSnackBar(
            SnackBar(content: Text('${l10n.snackFailed} $error')));
      }
    }
  }
}

// ============================================================================
// Dialog: tambah/edit template
// ============================================================================

Future<void> showRecurringDialog(
  BuildContext context,
  WidgetRef ref,
  AppState state, {
  RecurringTransaction? existing,
}) async {
  final labelCtrl = TextEditingController(text: existing?.label ?? '');
  final amountCtrl = TextEditingController(
      text: existing != null ? Fmt.groupInput(existing.amount) : '');
  final categoryCtrl = TextEditingController(text: existing?.category ?? '');
  final dueDayCtrl =
      TextEditingController(text: existing?.dueDay?.toString() ?? '');
  var type = existing?.type ?? TxType.expense;
  final accounts = state.orderedAccounts;
  final activeIds = {for (final account in accounts) account.id};
  var accountId = existing == null
      ? accounts.firstOrNull?.id
      : activeIds.contains(existing.accountId)
          ? existing.accountId
          : null;
  String? toAccountId = existing == null
      ? accounts.elementAtOrNull(1)?.id
      : activeIds.contains(existing.toAccountId)
          ? existing.toAccountId
          : null;
  final isEdit = existing != null;
  final formKey = GlobalKey<FormState>();

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) {
      final l10n = AppLocalizations.of(context)!;
      return StatefulBuilder(
        builder: (context, setState) => Padding(
          padding: EdgeInsets.only(
            left: 20,
            right: 20,
            top: 8,
            bottom: MediaQuery.viewInsetsOf(context).bottom + 20,
          ),
          child: SingleChildScrollView(
            child: Form(
              key: formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(isEdit ? l10n.editTemplate : l10n.addTemplate,
                      style: Theme.of(context).textTheme.titleLarge),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: labelCtrl,
                    autofocus: !isEdit,
                    decoration: InputDecoration(
                        labelText: l10n.itemNameLabel,
                        hintText: l10n.templateNameHint),
                    validator: (v) =>
                        (v == null || v.trim().isEmpty) ? 'Wajib diisi' : null,
                  ),
                  const SizedBox(height: 12),
                  SegmentedButton<TxType>(
                    segments: [
                      ButtonSegment(
                          value: TxType.expense,
                          label: Text(l10n.segmentExpense)),
                      ButtonSegment(
                          value: TxType.income,
                          label: Text(l10n.segmentIncome)),
                      ButtonSegment(
                          value: TxType.transfer,
                          label: Text(l10n.segmentTransfer)),
                    ],
                    selected: {type},
                    onSelectionChanged: (s) => setState(() => type = s.first),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: amountCtrl,
                    keyboardType: TextInputType.number,
                    inputFormatters: [ThousandsInputFormatter()],
                    decoration: InputDecoration(
                        labelText: l10n.amountLabel, prefixText: 'Rp '),
                    validator: (v) {
                      final n = Fmt.tryParseInput(v ?? '');
                      if (n == null || n <= 0) return l10n.invalidNumber;
                      return null;
                    },
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: dueDayCtrl,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: _dueDayText(context, 'label'),
                      helperText: _dueDayText(context, 'helper'),
                    ),
                    validator: (value) {
                      if (value == null || value.trim().isEmpty) return null;
                      final day = int.tryParse(value.trim());
                      return day != null && day >= 1 && day <= 31
                          ? null
                          : _dueDayText(context, 'invalid');
                    },
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: accountId,
                    decoration: InputDecoration(
                        labelText: type == TxType.transfer
                            ? l10n.fromAccountLabel
                            : l10n.accountLabel),
                    items: [
                      for (final a in accounts)
                        DropdownMenuItem(value: a.id, child: Text(a.name)),
                    ],
                    onChanged: (v) => setState(() => accountId = v),
                    validator: (v) =>
                        v == null ? l10n.errorSelectAccount : null,
                  ),
                  if (type == TxType.transfer) ...[
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      initialValue: toAccountId,
                      decoration:
                          InputDecoration(labelText: l10n.toAccountLabel),
                      items: [
                        for (final a in accounts)
                          DropdownMenuItem(value: a.id, child: Text(a.name)),
                      ],
                      onChanged: (v) => setState(() => toAccountId = v),
                      validator: (v) {
                        if (type != TxType.transfer) return null;
                        if (v == null) return l10n.errorSelectAccount;
                        if (v == accountId) return l10n.errorSameAccount;
                        return null;
                      },
                    ),
                  ] else ...[
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: categoryCtrl,
                      decoration: InputDecoration(
                          labelText: l10n.categoryLabel,
                          hintText: l10n.templateCategoryHint),
                    ),
                  ],
                  const SizedBox(height: 20),
                  Row(
                    children: [
                      if (isEdit)
                        TextButton.icon(
                          onPressed: () async {
                            Navigator.pop(context);
                            await ref
                                .read(appStateProvider.notifier)
                                .deleteRecurring(existing.id);
                          },
                          icon: const Icon(Icons.delete_outline,
                              color: AppTheme.expense),
                          label: Text(l10n.deleteLabel,
                              style: const TextStyle(color: AppTheme.expense)),
                        ),
                      const Spacer(),
                      FilledButton(
                        onPressed: accounts.isEmpty
                            ? null
                            : () {
                                final sourceId = accountId;
                                if (!formKey.currentState!.validate() ||
                                    sourceId == null) {
                                  return;
                                }
                                final amount =
                                    Fmt.tryParseInput(amountCtrl.text)!;
                                final dueDay =
                                    int.tryParse(dueDayCtrl.text.trim());
                                final ctrl =
                                    ref.read(appStateProvider.notifier);
                                final isTransfer = type == TxType.transfer;
                                if (isEdit) {
                                  ctrl.updateRecurring(existing.copyWith(
                                    label: labelCtrl.text.trim(),
                                    type: type,
                                    amount: amount,
                                    accountId: sourceId,
                                    toAccountId:
                                        isTransfer ? toAccountId : null,
                                    clearToAccountId: !isTransfer,
                                    category: isTransfer
                                        ? ''
                                        : categoryCtrl.text.trim(),
                                    dueDay: dueDay,
                                    clearDueDay: dueDay == null,
                                  ));
                                } else {
                                  ctrl.addRecurring(
                                    label: labelCtrl.text.trim(),
                                    type: type,
                                    amount: amount,
                                    accountId: sourceId,
                                    toAccountId:
                                        isTransfer ? toAccountId : null,
                                    category: isTransfer
                                        ? ''
                                        : categoryCtrl.text.trim(),
                                    dueDay: dueDay,
                                  );
                                }
                                Navigator.pop(context);
                              },
                        child: Text(isEdit ? l10n.saveButton : l10n.addButton),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
  labelCtrl.dispose();
  amountCtrl.dispose();
  categoryCtrl.dispose();
  dueDayCtrl.dispose();
}

String _dueDayText(BuildContext context, String key) {
  final language = Localizations.localeOf(context).languageCode;
  final labels = switch (language) {
    'en' => {
        'label': 'Monthly day (optional)',
        'helper': 'For the 30-day forecast only. Run all remains manual.',
        'invalid': 'Enter a day from 1 to 31.',
        'dayPrefix': 'Day',
        'noDay': 'No forecast day',
      },
    'zh' => {
        'label': '每月日期（可选）',
        'helper': '仅用于 30 天预测；批量执行仍需手动操作。',
        'invalid': '请输入 1 至 31 的日期。',
        'dayPrefix': '每月',
        'noDay': '未设置预测日期',
      },
    _ => {
        'label': 'Tanggal bulanan (opsional)',
        'helper': 'Hanya untuk proyeksi 30 hari. Jalankan semua tetap manual.',
        'invalid': 'Isi tanggal 1 sampai 31.',
        'dayPrefix': 'Tiap tanggal',
        'noDay': 'Belum dijadwalkan untuk proyeksi',
      },
  };
  return labels[key]!;
}
