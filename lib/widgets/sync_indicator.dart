import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../core/formatters.dart';
import '../data/app_controller.dart';
import '../data/display_preferences.dart';
import '../data/storage.dart';
import '../l10n/app_localizations.dart';

String syncStatusLabel(SyncStatus status, AppLocalizations l10n,
        {bool local = false}) =>
    switch (status.phase) {
      SyncPhase.loading => l10n.syncStatusLoading,
      SyncPhase.synced => local ? l10n.focusLocalMode : l10n.focusCloudSaved,
      SyncPhase.pending when status.message == 'cache' && !local =>
        l10n.syncOfflineCopy,
      SyncPhase.pending => status.savedOnDevice
          ? local
              ? l10n.focusLocalMode
              : l10n.focusDevicePending
          : l10n.syncStatusPending,
      SyncPhase.error => local
          ? l10n.syncStatusError
          : status.conflict
              ? l10n.focusConflict
              : status.savedOnDevice
                  ? l10n.focusDevicePending
                  : l10n.focusSyncFailed,
    };

String? _lastConfirmed(BuildContext context, SyncStatus status) {
  final time = status.lastServerSyncAt?.toLocal();
  if (time == null) return null;
  final format = MaterialLocalizations.of(context);
  final date = format.formatCompactDate(time);
  final hour = format.formatTimeOfDay(TimeOfDay.fromDateTime(time));
  return AppLocalizations.of(context)!.syncLastConfirmed('$date · $hour');
}

class SyncIndicator extends ConsumerWidget {
  const SyncIndicator({super.key, this.showLabel = false});
  final bool showLabel;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(syncStatusProvider);
    final l10n = AppLocalizations.of(context)!;
    final local = ref.watch(storageProvider) is LocalStorage;
    final label = syncStatusLabel(status, l10n, local: local);
    final icon = switch (status.phase) {
      SyncPhase.loading => Icons.cloud_sync_outlined,
      SyncPhase.synced =>
        local ? Icons.save_outlined : Icons.cloud_done_outlined,
      SyncPhase.pending => Icons.cloud_upload_outlined,
      SyncPhase.error => Icons.cloud_off_outlined,
    };
    final scheme = Theme.of(context).colorScheme;
    final lastSync = _lastConfirmed(context, status);
    return Tooltip(
        message: [label, if (lastSync != null) lastSync].join('\n'),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon,
                size: 18,
                color: status.phase == SyncPhase.error && !status.savedOnDevice
                    ? scheme.error
                    : scheme.primary),
            if (showLabel) ...[
              const SizedBox(width: 6),
              Flexible(
                  child: Text(label,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall))
            ],
          ],
        ));
  }
}

class SyncStatusBanner extends ConsumerWidget {
  const SyncStatusBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(syncStatusProvider);
    if (status.phase == SyncPhase.loading ||
        (status.phase == SyncPhase.synced && !status.hasRecovery)) {
      return const SizedBox.shrink();
    }
    final l10n = AppLocalizations.of(context)!;
    final scheme = Theme.of(context).colorScheme;
    final local = ref.watch(storageProvider) is LocalStorage;
    final lastSync = _lastConfirmed(context, status);
    if (status.phase == SyncPhase.synced) {
      return Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          icon: const Icon(Icons.history),
          onPressed: () => _openRecovery(context),
          label: Text(l10n.syncRecoveryAction),
        ),
      );
    }
    return Card(
        child: Padding(
      padding: const EdgeInsets.all(12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(
              status.phase == SyncPhase.error
                  ? Icons.cloud_off_outlined
                  : Icons.cloud_upload_outlined,
              size: 20,
              color: scheme.primary),
          const SizedBox(width: 10),
          Expanded(
              child: Text(syncStatusLabel(status, l10n, local: local),
                  style: Theme.of(context).textTheme.labelLarge)),
        ]),
        if (status.savedOnDevice && !local && status.message != 'cache')
          Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(l10n.focusSyncHint,
                  style: Theme.of(context).textTheme.bodySmall)),
        if (lastSync != null)
          Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(lastSync, style: Theme.of(context).textTheme.bodySmall)),
        Wrap(spacing: 8, children: [
          TextButton(
              onPressed: () async {
                try {
                  await ref.read(appStateProvider.notifier).retrySync();
                } catch (_) {/* The sync status retains the failure. */}
              },
              child: Text(l10n.syncRetry)),
          if (status.message != null && status.message != 'cache')
            TextButton(
                onPressed: () => showDialog<void>(
                    context: context,
                    builder: (dialogContext) => AlertDialog(
                          title: Text(l10n.detailsLabel),
                          content: SingleChildScrollView(
                            child: status.conflictRecords.isEmpty
                                ? SelectableText(status.message!)
                                : Column(
                                    mainAxisSize: MainAxisSize.min,
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      for (final change in status.conflictRecords)
                                        _DifferenceText(change: change),
                                    ],
                                  ),
                          ),
                          actions: [
                            TextButton(
                                onPressed: () => Navigator.pop(dialogContext),
                                child: Text(l10n.syncCancel))
                          ],
                        )),
                child: Text(l10n.detailsLabel)),
          if (status.phase == SyncPhase.error && !local)
            TextButton(
                onPressed: () => _loadCloud(context, ref, l10n),
                child: Text(l10n.syncLoadCloud)),
          if (status.hasRecovery)
            TextButton(
              onPressed: () => _openRecovery(context),
              child: Text(l10n.syncRecoveryAction),
            ),
        ]),
      ]),
    ));
  }

  void _openRecovery(BuildContext context) => showDialog<void>(
        context: context,
        builder: (_) => const _RecoveryDialog(),
      );

  Future<void> _loadCloud(
      BuildContext context, WidgetRef ref, AppLocalizations l10n) async {
    if (ref.read(storageProvider) is LocalStorage) return;
    final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
              title: Text(l10n.syncDiscardTitle),
              content: Text(l10n.syncDiscardBody),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(dialogContext, false),
                    child: Text(l10n.syncCancel)),
                FilledButton(
                    onPressed: () => Navigator.pop(dialogContext, true),
                    child: Text(l10n.syncContinue)),
              ],
            ));
    if (confirmed != true || !context.mounted) return;
    try {
      await ref.read(appStateProvider.notifier).discardPendingAndReload();
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(l10n.focusSyncFailed)));
      }
    }
  }
}

class _DifferenceText extends StatelessWidget {
  const _DifferenceText({required this.change});

  final SyncRecordDifference change;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final collection = switch (change.collection) {
      'accounts' => l10n.navAccounts,
      'investments' || 'depositTerms' => l10n.navInvestments,
      'wishlist' => l10n.tabWishlist,
      'debts' || 'cardSettings' || 'cardPurchases' => l10n.tabDebts,
      'receivables' => l10n.tabReceivables,
      'recurring' => l10n.tabMonthlyTx,
      _ => l10n.syncChangedRecord,
    };
    final local = change.localTitle ??
        (change.inLocal ? collection : l10n.syncMissingRecord);
    final cloud = change.serverTitle ??
        (change.inServer ? collection : l10n.syncMissingRecord);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(collection, style: Theme.of(context).textTheme.labelLarge),
          Text('${l10n.syncDeviceVersion} · $local'),
          Text('${l10n.syncCloudVersion} · $cloud'),
        ],
      ),
    );
  }
}

class _RecoveryDialog extends ConsumerStatefulWidget {
  const _RecoveryDialog();

  @override
  ConsumerState<_RecoveryDialog> createState() => _RecoveryDialogState();
}

class _RecoveryDialogState extends ConsumerState<_RecoveryDialog> {
  late Future<RecoveryPreview?> _preview;
  bool _restoring = false;
  String? _result;

  AppController get _controller => ref.read(appStateProvider.notifier);

  @override
  void initState() {
    super.initState();
    _preview = _controller.readRecoveryPreview();
  }

  Future<void> _restore(RecoveryEntry entry) async {
    final l10n = AppLocalizations.of(context)!;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.syncRestoreEntry),
        content: Text(l10n.syncRestoreConfirm),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(l10n.syncCancel)),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(l10n.syncRestoreEntry)),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    setState(() => _restoring = true);
    String? error;
    try {
      error = await _controller.restoreRecoveryTransaction(entry.transaction!.id);
    } catch (_) {
      error = l10n.focusSyncFailed;
    }
    if (!mounted) return;
    setState(() {
      _restoring = false;
      _result = error ?? l10n.syncRestoreDone;
      _preview = _controller.readRecoveryPreview();
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return AlertDialog(
      title: Text(l10n.syncRecoveryTitle),
      content: SizedBox(
        width: 460,
        child: FutureBuilder<RecoveryPreview?>(
          future: _preview,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Center(
                  heightFactor: 1, child: CircularProgressIndicator());
            }
            final data = snapshot.data;
            if (snapshot.hasError || data == null) {
              return Text(l10n.syncRecoveryUnavailable);
            }
            if (data.entries.isEmpty) return Text(l10n.syncRecoveryEmpty);
            return SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (data.capturedAt case final captured?)
                    Text(Fmt.date(captured.toLocal())),
                  if (_result case final result?)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Text(result),
                    ),
                  for (final entry in data.entries) ...[
                    _DifferenceText(change: entry.change),
                    if (entry.transaction case final tx?)
                      Text([
                        Fmt.date(tx.date),
                        if (entry.accountName case final name?) name,
                        formatVisibleMoney(ref, tx.amount),
                      ].join(' · ')),
                    if (entry.canRestore)
                      TextButton(
                        onPressed: _restoring ? null : () => _restore(entry),
                        child: Text(l10n.syncRestoreEntry),
                      ),
                    const Divider(),
                  ],
                  Text(l10n.syncRecoveryManual),
                ],
              ),
            );
          },
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(l10n.syncCancel)),
      ],
    );
  }
}

class FriendlyLoadError extends ConsumerWidget {
  const FriendlyLoadError({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    return Center(
        child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.cloud_off_outlined, size: 32),
                const SizedBox(height: 12),
                Text(l10n.focusLoadFailed, textAlign: TextAlign.center),
                const SizedBox(height: 12),
                FilledButton(
                    onPressed: () async {
                      try {
                        await ref
                            .read(appStateProvider.notifier)
                            .reloadFromStorage();
                      } catch (_) {/* Remain on the visible error state. */}
                    },
                    child: Text(l10n.syncRetry)),
              ],
            )));
  }
}
