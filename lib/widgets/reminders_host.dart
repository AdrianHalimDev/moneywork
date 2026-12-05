import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/app_controller.dart';
import '../l10n/app_localizations.dart';
import '../services/notification_service.dart';

class RemindersHost extends ConsumerStatefulWidget {
  const RemindersHost({required this.uid, required this.child, super.key});

  final String? uid;
  final Widget child;

  @override
  ConsumerState<RemindersHost> createState() => _RemindersHostState();
}

class _RemindersHostState extends ConsumerState<RemindersHost>
    with WidgetsBindingObserver {
  late final NotificationService _service;
  List<LocalReminder>? _lastPlan;
  bool? _enabled;

  @override
  void initState() {
    super.initState();
    _service = ref.read(notificationServiceProvider);
    if (!_service.supported) return;
    WidgetsBinding.instance.addObserver(this);
    if (widget.uid == null) _ignoreFailure(_service.stop(null));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && widget.uid != null) {
      setState(() => _lastPlan = null);
    }
  }

  @override
  void dispose() {
    if (_service.supported) {
      WidgetsBinding.instance.removeObserver(this);
      if (widget.uid != null) _ignoreFailure(_service.stop(widget.uid));
    }
    super.dispose();
  }

  void _ignoreFailure(Future<void> operation) {
    unawaited(operation.catchError((Object _) {
      // Platform scheduling failure must not affect access to account data.
    }));
  }

  @override
  Widget build(BuildContext context) {
    final uid = widget.uid;
    if (!_service.supported || uid == null) return widget.child;
    final preference = ref.watch(remindersEnabledProvider(uid)).valueOrNull;
    if (preference == null) return widget.child;
    final async = ref.watch(appStateProvider);
    if (preference && (async.isLoading || async.hasError || !async.hasValue)) {
      return widget.child;
    }
    final plan = preference
        ? localReminderPlan(async.requireValue, AppLocalizations.of(context)!)
        : const <LocalReminder>[];
    if (_enabled != preference || !listEquals(plan, _lastPlan)) {
      _enabled = preference;
      _lastPlan = plan;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && identical(plan, _lastPlan)) {
          _ignoreFailure(_service.sync(uid, preference, plan));
        }
      });
    }
    return widget.child;
  }
}
