import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../data/app_controller.dart';
import '../l10n/app_localizations.dart';
import '../models/transaction.dart';
import '../screens/accounts_screen.dart';
import '../screens/bill_splitter_screen.dart';
import '../services/app_quick_actions.dart';
import 'finance_actions.dart';

/// Always mounted, including on the login screen, to catch native cold starts.
class QuickActionRegistration extends ConsumerStatefulWidget {
  const QuickActionRegistration(
      {required this.router, required this.child, super.key});
  final GoRouter router;
  final Widget child;

  @override
  ConsumerState<QuickActionRegistration> createState() =>
      _QuickActionRegistrationState();
}

class _QuickActionRegistrationState
    extends ConsumerState<QuickActionRegistration> {
  AppQuickActions? _actions;
  Locale? _locale;

  @override
  void initState() {
    super.initState();
    widget.router.routeInformationProvider.addListener(_captureRoute);
    _captureRoute();
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      _actions = ref.read(appQuickActionsProvider);
    }
  }

  void _captureRoute() {
    final uri = widget.router.routeInformationProvider.value.uri;
    if (uri.pathSegments.firstOrNull != 'quick-action') return;
    // MaterialApp's auth builder can temporarily unmount Router itself.
    // Listen outside that gate so a PWA launch survives login and unlock too.
    scheduleMicrotask(() {
      if (!mounted || widget.router.routeInformationProvider.value.uri != uri) {
        return;
      }
      final action = AppQuickAction.fromUri(uri);
      if (action != null) ref.read(quickActionInboxProvider).request(action);
      // The router redirect cleans the URL when it can mount. A redirect
      // replaces history, whereas go('/') here could leave a replayable URL
      // behind the login screen in the browser's Back history.
    });
  }

  @override
  void didUpdateWidget(covariant QuickActionRegistration oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.router != widget.router) {
      oldWidget.router.routeInformationProvider.removeListener(_captureRoute);
      widget.router.routeInformationProvider.addListener(_captureRoute);
      _captureRoute();
    }
  }

  @override
  void dispose() {
    widget.router.routeInformationProvider.removeListener(_captureRoute);
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final locale = Localizations.localeOf(context);
    if (_locale == locale) return;
    _locale = locale;
    unawaited(
        _actions?.register(AppLocalizations.of(context)!) ?? Future.value());
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Mount ONLY inside the existing authentication and encryption gates.
/// This widget never creates a second navigation/authentication path.
class QuickActionHost extends ConsumerStatefulWidget {
  const QuickActionHost(
      {required this.navigatorKey, required this.child, super.key});
  final GlobalKey<NavigatorState> navigatorKey;
  final Widget child;

  @override
  ConsumerState<QuickActionHost> createState() => _QuickActionHostState();
}

class _QuickActionHostState extends ConsumerState<QuickActionHost> {
  bool _scheduled = false;
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    final inbox = ref.watch(quickActionInboxProvider);
    final pending = inbox.pending;
    if (pending != null && !_busy && !_scheduled) {
      final state = ref.watch(appStateProvider);
      // Do not use stale data retained by AsyncLoading/AsyncError on a reload.
      if (!state.isLoading && !state.hasError && state.hasValue) {
        _scheduled = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _scheduled = false;
          if (mounted) unawaited(_dispatch());
        });
      }
    }
    return widget.child;
  }

  Future<void> _dispatch() async {
    if (_busy || !mounted) return;
    final inbox = ref.read(quickActionInboxProvider);
    final action = inbox.pending;
    final async = ref.read(appStateProvider);
    final context = widget.navigatorKey.currentState?.overlay?.context;
    if (action == null ||
        context == null ||
        async.isLoading ||
        async.hasError ||
        !async.hasValue) {
      return;
    }
    if (!inbox.begin(action)) return;
    _busy = true;
    try {
      var state = async.requireValue;
      switch (action) {
        case AppQuickAction.expense:
        case AppQuickAction.income:
          if (state.orderedAccounts.isEmpty) {
            await showAccountDialog(context, ref);
            if (!mounted || !context.mounted) return;
            final loaded = ref.read(appStateProvider);
            if (loaded.isLoading || loaded.hasError || !loaded.hasValue) return;
            state = loaded.requireValue;
            // Cancelling account creation also cancels this shortcut.
            if (state.orderedAccounts.isEmpty) return;
          }
          if (!mounted || !context.mounted) return;
          await showTransactionDialog(context, ref, state,
              initialType: action == AppQuickAction.income
                  ? TxType.income
                  : TxType.expense);
        case AppQuickAction.scan:
          await showReceiptScanOptions(context);
        case AppQuickAction.splitBill:
          await Navigator.of(context, rootNavigator: true).push<void>(
            MaterialPageRoute(builder: (_) => const BillSplitterScreen()),
          );
      }
    } finally {
      _busy = false;
      inbox.finish();
      if (mounted) setState(() {});
    }
  }
}
