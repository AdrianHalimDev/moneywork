import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:moneywork/data/app_controller.dart';
import 'package:moneywork/data/app_state.dart';
import 'package:moneywork/firebase/account_deletion.dart';
import 'package:moneywork/firebase/auth.dart';
import 'package:moneywork/firebase/key_session.dart';
import 'package:moneywork/l10n/app_localizations.dart';
import 'package:moneywork/main.dart';
import 'package:moneywork/models/account.dart';
import 'package:moneywork/models/transaction.dart';
import 'package:moneywork/router.dart';
import 'package:moneywork/screens/bill_splitter_screen.dart';
import 'package:moneywork/screens/complete_account_screen.dart';
import 'package:moneywork/screens/delete_account_screen.dart';
import 'package:moneywork/screens/login_screen.dart';
import 'package:moneywork/screens/unlock_screen.dart';
import 'package:moneywork/services/app_quick_actions.dart';
import 'package:moneywork/services/update_service.dart';
import 'package:moneywork/widgets/update_checker.dart';
import 'package:quick_actions/quick_actions.dart';

import 'helpers.dart';

const _user = AppUser(uid: 'test', email: 'test@example.com');
final _userProvider = StateProvider<AppUser?>((_) => _user);
final _securityProvider = StateProvider((_) => SecurityStatus.ready);
final _pendingDeletionProvider = StateProvider<bool>((_) => false);

class _Plugin extends QuickActions {
  _Plugin({this.launchAction});
  final String? launchAction;
  late void Function(String) send;
  var initializations = 0;
  final registrations = <List<ShortcutItem>>[];

  @override
  Future<void> initialize(void Function(String) handler) async {
    initializations++;
    send = handler;
    await Future<void>.value();
    if (launchAction != null) send(launchAction!);
  }

  @override
  Future<void> setShortcutItems(List<ShortcutItem> items) async {
    registrations.add(items);
  }
}

class _NoUpdate extends UpdateService {
  @override
  Future<AppRelease?> checkForUpdate() async => null;
}

class _Storage extends InMemoryStorage {
  _Storage(super.state);
  var saves = 0;
  Completer<AppState>? loading;
  Object? error;

  @override
  Future<AppState> load() async {
    if (error != null) throw error!;
    return loading?.future ?? super.load();
  }

  @override
  Future<void> save(AppState state) async {
    saves++;
    await super.save(state);
  }
}

AppState _fixture() => AppState(
      locale: 'id',
      accounts: [
        Account(
            id: 'bank',
            name: 'Bank',
            type: AccountType.bank,
            balance: 50000,
            createdAt: DateTime(2026)),
        Account(
            id: 'cash',
            name: 'Tunai',
            type: AccountType.cash,
            balance: 10000,
            createdAt: DateTime(2026)),
      ],
      accountOrder: const ['cash', 'bank'],
    );

typedef _Session = ({
  ProviderContainer container,
  QuickActionInbox inbox,
  _Plugin plugin,
  GoRouter router,
  _Storage storage
});

void main() {
  setUpAll(() => initializeDateFormatting('id_ID', null));

  Future<_Session> mount(
    WidgetTester tester, {
    String? coldAction,
    String location = '/',
    AppUser? user = _user,
    SecurityStatus security = SecurityStatus.ready,
    _Storage? storage,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1000, 950);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final inbox = QuickActionInbox();
    final plugin = _Plugin(launchAction: coldAction);
    final backend = storage ?? _Storage(_fixture());
    final router = createAppRouter(
        navigatorKey: GlobalKey<NavigatorState>(),
        quickActions: inbox,
        initialLocation: location);
    final container = ProviderContainer(overrides: [
      quickActionInboxProvider.overrideWith((_) => inbox),
      appQuickActionsProvider
          .overrideWithValue(AppQuickActions(inbox, plugin: plugin)),
      storageProvider.overrideWithValue(backend),
      authStateProvider
          .overrideWith((ref) => Stream.value(ref.watch(_userProvider))),
      securityStatusProvider
          .overrideWith((ref) async => ref.watch(_securityProvider)),
      accountDeletionPendingProvider.overrideWith(
          (ref, _) => Stream.value(ref.watch(_pendingDeletionProvider))),
      accountDeletionActionProvider
          .overrideWith((ref, uid) => AccountDeletionAction(
                verifyPassword: (_) async => null,
                markPending: () async {},
                eraseData: () async {},
                deleteLogin: () async => null,
              )),
      updateServiceProvider.overrideWithValue(_NoUpdate()),
    ]);
    container.read(_userProvider.notifier).state = user;
    container.read(_securityProvider.notifier).state = security;
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      router.dispose();
      container.dispose();
    });
    await tester.pumpWidget(UncontrolledProviderScope(
        container: container, child: MoneyWorkApp(router: router)));
    await tester.pump(const Duration(milliseconds: 100));
    return (
      container: container,
      inbox: inbox,
      plugin: plugin,
      router: router,
      storage: backend
    );
  }

  ChoiceChip selectedType(WidgetTester tester) => tester
      .widgetList<ChoiceChip>(find.byType(ChoiceChip))
      .singleWhere((chip) => chip.selected);

  test('manifest links cover all four actions, stay in scope and retain icons',
      () {
    final manifest =
        jsonDecode(File('web/manifest.json').readAsStringSync()) as Map;
    final shortcuts = manifest['shortcuts'] as List;
    expect(shortcuts, hasLength(4));
    final seen = <AppQuickAction>{};
    final keep =
        File('android/app/src/main/res/raw/moneywork_shortcuts_keep.xml')
            .readAsStringSync();
    for (final entry in shortcuts) {
      for (final base in [
        'https://example.com/',
        'https://example.com/moneywork/'
      ]) {
        final uri = Uri.parse(base).resolve(entry['url'] as String);
        expect(uri.path, Uri.parse(base).path);
        final action = AppQuickAction.fromUri(Uri.parse(uri.fragment));
        expect(action, isNotNull);
        seen.add(action!);
        expect(keep, contains('@drawable/${action.icon}'));
        expect(
            File('android/app/src/main/res/drawable/${action.icon}.xml')
                .existsSync(),
            isTrue);
      }
      for (final icon in entry['icons'] as List) {
        expect(File('web/${icon['src']}').existsSync(), isTrue);
      }
    }
    expect(seen, AppQuickAction.values.toSet());
    for (final path in [
      '/quick-action/unknown',
      '/quick-action',
      '/akun/expense',
      '/quick-action/expense/extra'
    ]) {
      expect(AppQuickAction.fromUri(Uri.parse(path)), isNull);
    }
  });

  test(
      'native registration initializes once, handles cold/warm and locale changes',
      () async {
    final inbox = QuickActionInbox();
    addTearDown(inbox.dispose);
    final plugin = _Plugin(launchAction: 'income');
    final actions = AppQuickActions(inbox, plugin: plugin);
    await actions.register(lookupAppLocalizations(const Locale('id')));
    expect(inbox.pending, AppQuickAction.income);
    expect(plugin.registrations.single.map((s) => s.type),
        ['expense', 'income', 'scan', 'split-bill']);
    expect(
        plugin.registrations.single.first.localizedTitle, 'Catat pengeluaran');
    await actions.register(lookupAppLocalizations(const Locale('en')));
    expect(plugin.initializations, 1);
    expect(plugin.registrations.last.first.localizedTitle, 'Add expense');
    plugin.send('unknown');
    expect(inbox.pending, AppQuickAction.income);
    plugin.send('scan');
    expect(inbox.pending, AppQuickAction.scan);
    expect(inbox.begin(AppQuickAction.income), isFalse);
    expect(inbox.begin(AppQuickAction.scan), isTrue);
    plugin.send('scan');
    expect(inbox.pending, isNull);
    plugin.send('expense');
    expect(inbox.begin(AppQuickAction.expense), isFalse);
    inbox.finish();
    expect(inbox.begin(AppQuickAction.expense), isTrue);
    inbox.finish();
  });

  for (final type in [TxType.expense, TxType.income]) {
    testWidgets(
        'native cold ${type.name} opens correct type once without saving',
        (tester) async {
      final s = await mount(tester, coldAction: type.name);
      await tester.pumpAndSettle();
      final l10n = lookupAppLocalizations(const Locale('id'));
      expect((selectedType(tester).label as Text).data, type.label(l10n));
      expect(find.byKey(const ValueKey('transaction-amount')), findsOneWidget);
      expect(s.container.read(appStateProvider).requireValue.transactions,
          isEmpty);
      expect(s.storage.saves, 0);
      // The first account follows the user's custom account order.
      final source = tester.widget<DropdownButtonFormField<String>>(
          find.byType(DropdownButtonFormField<String>).first);
      expect(source.initialValue, 'cash');
      s.plugin.send(type.name);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('transaction-amount')), findsOneWidget);
      await s.container.read(appStateProvider.notifier).setThemeMode('dark');
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('transaction-amount')), findsOneWidget);
      expect(
          Theme.of(tester
                  .element(find.byKey(const ValueKey('transaction-amount'))))
              .brightness,
          Brightness.dark);
      s.router.routerDelegate.navigatorKey.currentState!.pop();
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('transaction-amount')), findsNothing);
      s.plugin.send(type.name);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('transaction-amount')), findsOneWidget);
    });
  }

  for (final action in AppQuickAction.values) {
    testWidgets('PWA ${action.id} routes to feature and cleans URL',
        (tester) async {
      final s = await mount(tester, location: '/quick-action/${action.id}');
      await tester.pumpAndSettle();
      expect(s.router.routerDelegate.currentConfiguration.uri.path, '/');
      switch (action) {
        case AppQuickAction.expense:
        case AppQuickAction.income:
          expect(
              find.byKey(const ValueKey('transaction-amount')), findsOneWidget);
          final type =
              action == AppQuickAction.income ? TxType.income : TxType.expense;
          expect((selectedType(tester).label as Text).data,
              type.label(lookupAppLocalizations(const Locale('id'))));
        case AppQuickAction.scan:
          expect(find.byIcon(Icons.camera_alt_outlined), findsOneWidget);
          expect(find.byIcon(Icons.photo_library_outlined), findsOneWidget);
        case AppQuickAction.splitBill:
          expect(find.byType(BillSplitterScreen), findsOneWidget);
      }
      expect(s.storage.saves, 0);
      s.router.routerDelegate.navigatorKey.currentState!.pop();
      await tester.pumpAndSettle();
      s.router.go('/');
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('transaction-amount')), findsNothing);
      expect(find.byType(BillSplitterScreen), findsNothing);
      expect(s.inbox.pending, isNull);
    });
  }

  testWidgets('PWA action waits through real login and encryption gates',
      (tester) async {
    final s = await mount(tester,
        location: '/quick-action/income',
        user: null,
        security: SecurityStatus.locked);
    await tester.pumpAndSettle();
    expect(find.byType(LoginScreen), findsOneWidget);
    expect(s.inbox.pending, AppQuickAction.income);
    expect(find.byKey(const ValueKey('transaction-amount')), findsNothing);
    s.container.read(_userProvider.notifier).state = const AppUser(
        uid: 'test', email: 'test@example.com', hasPassword: false);
    await tester.pumpAndSettle();
    expect(find.byType(CompleteAccountScreen), findsOneWidget);
    expect(s.inbox.pending, AppQuickAction.income);
    expect(find.byKey(const ValueKey('transaction-amount')), findsNothing);
    s.container.read(_userProvider.notifier).state = _user;
    await tester.pumpAndSettle();
    expect(find.byType(UnlockScreen), findsOneWidget);
    expect(s.inbox.pending, AppQuickAction.income);
    s.container.read(_securityProvider.notifier).state = SecurityStatus.ready;
    await tester.pumpAndSettle();
    expect(find.byType(UnlockScreen), findsNothing);
    expect((selectedType(tester).label as Text).data,
        TxType.income.label(lookupAppLocalizations(const Locale('id'))));
    expect(s.inbox.pending, isNull);
    expect(s.storage.saves, 0);
  });

  testWidgets('an interrupted account deletion takes priority over unlock',
      (tester) async {
    final s = await mount(tester, security: SecurityStatus.locked);
    await tester.pumpAndSettle();
    expect(find.byType(UnlockScreen), findsOneWidget);

    s.container.read(_pendingDeletionProvider.notifier).state = true;
    await tester.pumpAndSettle();
    expect(find.byType(UnlockScreen), findsNothing);
    expect(find.byType(PendingAccountDeletionScreen), findsOneWidget);
  });

  testWidgets('waits for initial load, then dispatches once', (tester) async {
    final storage = _Storage(_fixture())..loading = Completer<AppState>();
    final s = await mount(tester, coldAction: 'expense', storage: storage);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const ValueKey('transaction-amount')), findsNothing);
    expect(s.inbox.pending, AppQuickAction.expense);
    storage.loading!.complete(_fixture());
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('transaction-amount')), findsOneWidget);
    expect(storage.saves, 0);
  });

  testWidgets('failed data load keeps pending intent for retry',
      (tester) async {
    final storage = _Storage(_fixture())..error = StateError('offline');
    final s = await mount(tester, coldAction: 'income', storage: storage);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('transaction-amount')), findsNothing);
    expect(s.inbox.pending, AppQuickAction.income);
    storage.error = null;
    await s.container.refresh(appStateProvider.future);
    await tester.pumpAndSettle();
    expect((selectedType(tester).label as Text).data,
        TxType.income.label(lookupAppLocalizations(const Locale('id'))));
    expect(storage.saves, 0);
  });

  testWidgets('new action waits until active form closes', (tester) async {
    final s = await mount(tester, coldAction: 'expense');
    await tester.pumpAndSettle();
    s.plugin.send('split-bill');
    await tester.pumpAndSettle();
    expect(find.byType(BillSplitterScreen), findsNothing);
    expect(s.inbox.pending, AppQuickAction.splitBill);
    s.router.routerDelegate.navigatorKey.currentState!.pop();
    await tester.pumpAndSettle();
    expect(find.byType(BillSplitterScreen), findsOneWidget);
    expect(s.storage.saves, 0);
  });

  testWidgets('no accounts opens setup; cancelling does not reopen or save',
      (tester) async {
    final s = await mount(tester,
        coldAction: 'expense', storage: _Storage(const AppState(locale: 'id')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('account-editor-name')), findsOneWidget);
    expect(find.byKey(const ValueKey('transaction-amount')), findsNothing);
    s.router.routerDelegate.navigatorKey.currentState!.pop();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('account-editor-name')), findsNothing);
    expect(s.inbox.pending, isNull);
    expect(s.storage.saves, 0);
  });

  testWidgets('unknown shortcut URL returns home without opening forms',
      (tester) async {
    final s = await mount(tester, location: '/quick-action/unknown');
    await tester.pumpAndSettle();
    s.plugin.send('unknown');
    await tester.pumpAndSettle();
    expect(s.router.routerDelegate.currentConfiguration.uri.path, '/');
    expect(s.inbox.pending, isNull);
    expect(find.byKey(const ValueKey('transaction-amount')), findsNothing);
    expect(s.storage.saves, 0);
  });

  testWidgets('creating first account continues to income without auto-saving',
      (tester) async {
    final s = await mount(tester,
        coldAction: 'income', storage: _Storage(const AppState(locale: 'id')));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byKey(const ValueKey('account-editor-name')), 'Bank baru');
    await tester.tap(find.byKey(const ValueKey('account-editor-save')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('transaction-amount')), findsOneWidget);
    expect((selectedType(tester).label as Text).data,
        TxType.income.label(lookupAppLocalizations(const Locale('id'))));
    final state = s.container.read(appStateProvider).requireValue;
    expect(state.accounts.single.name, 'Bank baru');
    expect(state.transactions, isEmpty);
    expect(state.accounts.single.balance, 0);
    expect(s.storage.saves, 1); // Only the explicitly saved account.
  });
}
