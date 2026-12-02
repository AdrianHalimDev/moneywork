import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:quick_actions/quick_actions.dart';

import '../l10n/app_localizations.dart';

enum AppQuickAction {
  expense,
  income,
  scan,
  splitBill;

  String get id => switch (this) {
        splitBill => 'split-bill',
        _ => name,
      };

  String get icon => 'quick_${name.toLowerCase()}';

  String label(AppLocalizations l10n) => switch (this) {
        expense => l10n.quickActionExpense,
        income => l10n.quickActionIncome,
        scan => l10n.scanReceiptAction,
        splitBill => 'Split Bill',
      };

  static AppQuickAction? parse(String? value) {
    for (final action in values) {
      if (action.id == value) return action;
    }
    return null;
  }

  static AppQuickAction? fromUri(Uri uri) {
    final segments = uri.pathSegments;
    if (segments.length != 2 || segments.first != 'quick-action') return null;
    return parse(segments.last);
  }
}

/// In memory only: an intent can wait through login/unlock and a failed load.
/// The latest selection wins while waiting. Repeated callbacks for the same
/// open form never create duplicate modals or save a transaction.
class QuickActionInbox extends ChangeNotifier {
  AppQuickAction? _pending;
  AppQuickAction? _active;

  AppQuickAction? get pending => _pending;

  void request(AppQuickAction action) {
    if (_active == action || _pending == action) return;
    _pending = action;
    notifyListeners();
  }

  bool begin(AppQuickAction action) {
    if (_active != null || _pending != action) return false;
    _pending = null;
    _active = action;
    // The caller is already dispatching; avoid notifying during a widget build.
    return true;
  }

  void finish() {
    _active = null;
    notifyListeners();
  }
}

// The router may receive the PWA URL before ProviderScope has mounted.
final appQuickActionInbox = QuickActionInbox();
final quickActionInboxProvider = ChangeNotifierProvider<QuickActionInbox>(
  (_) => appQuickActionInbox,
);
final appQuickActionsProvider = Provider<AppQuickActions>(
  (ref) => AppQuickActions(ref.read(quickActionInboxProvider)),
);

class AppQuickActions {
  AppQuickActions(this.inbox, {QuickActions plugin = const QuickActions()})
      : _plugin = plugin;

  final QuickActionInbox inbox;
  final QuickActions _plugin;
  Future<void>? _initialization;
  Future<void> _registration = Future.value();

  Future<void> initialize() => _initialization ??= _plugin.initialize((id) {
        final action = AppQuickAction.parse(id);
        if (action != null) inbox.request(action);
      });

  Future<void> register(AppLocalizations l10n) {
    // Serialize locale changes so the last language selection wins.
    _registration = _registration.then((_) async {
      await initialize();
      await _plugin.setShortcutItems([
        for (final action in AppQuickAction.values)
          ShortcutItem(
            type: action.id,
            localizedTitle: action.label(l10n),
            icon: action.icon,
          ),
      ]);
    }).catchError((Object error, StackTrace stack) {
      debugPrint('Quick actions could not be registered: $error');
    });
    return _registration;
  }
}
