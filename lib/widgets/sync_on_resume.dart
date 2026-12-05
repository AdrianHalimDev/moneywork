import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/app_controller.dart';

class SyncOnResume extends ConsumerStatefulWidget {
  const SyncOnResume({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<SyncOnResume> createState() => _SyncOnResumeState();
}

class _SyncOnResumeState extends ConsumerState<SyncOnResume> {
  late final AppLifecycleListener _lifecycle;
  Timer? _midnight;
  bool _scheduled = false;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onResume: () => unawaited(_refreshAndRecord()),
    );
    _scheduleDepositCheck();
  }

  Future<void> _refreshAndRecord() async {
    await ref.read(appStateProvider.notifier).refreshAfterResume();
    if (mounted) _scheduleDepositCheck();
  }

  void _scheduleDepositCheck() {
    if (_scheduled) return;
    _scheduled = true;
    unawaited(Future<void>.microtask(() async {
      _scheduled = false;
      if (!mounted) return;
      try {
        await ref.read(appStateProvider.notifier).processDueDeposits();
      } catch (_) {
        // Leave the due period outstanding if storage cannot commit it.
        // A state change, sync, or resume will try again.
      }
      if (!mounted) return;
      _midnight?.cancel();
      final state = ref.read(appStateProvider).valueOrNull;
      if (state == null ||
          !state.investments.any((i) => i.deposit?.nextEventDate != null)) {
        return;
      }
      final now = DateTime.now().toUtc();
      const jakartaOffset = Duration(hours: 7);
      final jakarta = now.add(jakartaOffset);
      final nextDay =
          DateTime.utc(jakarta.year, jakarta.month, jakarta.day + 1);
      _midnight = Timer(nextDay.subtract(jakartaOffset).difference(now),
          _scheduleDepositCheck);
    }));
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _midnight?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(appStateProvider, (previous, next) {
      if (next.hasValue) _scheduleDepositCheck();
    });
    ref.listen(syncStatusProvider, (previous, next) {
      if (next.phase == SyncPhase.synced) _scheduleDepositCheck();
    });
    return widget.child;
  }
}
