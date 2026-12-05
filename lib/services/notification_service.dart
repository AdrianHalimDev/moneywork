import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../core/formatters.dart';
import '../data/app_state.dart';
import '../l10n/app_localizations.dart';

typedef LocalReminder = ({
  String key,
  String title,
  String message,
  int hour,
  int minute,
  int? monthlyDay,
  DateTime? date,
});

final notificationServiceProvider =
    Provider<NotificationService>((_) => NotificationService.instance);

final remindersEnabledProvider =
    AsyncNotifierProvider.family<ReminderPreference, bool, String>(
        ReminderPreference.new);

class ReminderPreference extends FamilyAsyncNotifier<bool, String> {
  @override
  Future<bool> build(String uid) =>
      ref.watch(notificationServiceProvider).remindersEnabled(uid);

  Future<void> setEnabled(bool enabled) async {
    await ref
        .read(notificationServiceProvider)
        .setRemindersEnabled(arg, enabled);
    state = AsyncData(enabled);
  }
}

/// Converts current account data to reminders, without reading platform state.
List<LocalReminder> localReminderPlan(AppState state, AppLocalizations l10n) =>
    [
      (
        key: 'daily',
        title: l10n.notifDailyTitle,
        message: l10n.notifDailyBody,
        hour: state.reminderHour,
        minute: state.reminderMinute,
        monthlyDay: null,
        date: null,
      ),
      for (final wish in state.wishlist)
        if (!wish.purchased &&
            wish.remainingToSave > 0 &&
            wish.reminderDay >= 1 &&
            wish.reminderDay <= 28)
          (
            key: 'wish-${wish.id}',
            title: l10n.notifSaveTitle,
            message: wish.monthlySaving > 0
                ? l10n.notifSaveAmount(
                    Fmt.rupiah(wish.monthlySaving), wish.name)
                : l10n.notifSaveGeneral(wish.name),
            hour: 9,
            minute: 0,
            monthlyDay: wish.reminderDay,
            date: null,
          ),
      for (final investment in state.investments)
        if (investment.deposit case final deposit? when !investment.isRedeemed)
          (
            key: 'deposit-${investment.id}',
            title: l10n.depositReminderTitle,
            message: l10n.depositReminderBody(investment.name),
            hour: 9,
            minute: 0,
            monthlyDay: null,
            date: deposit.maturityDate,
          ),
    ];

/// Android notifications are local to this device and to the active account.
class NotificationService {
  NotificationService._();
  static final NotificationService instance = NotificationService._();

  final _plugin = FlutterLocalNotificationsPlugin();
  Future<void>? _initialization;
  Future<void> _queued = Future.value();
  String? _activeUid;

  bool get supported => !kIsWeb && Platform.isAndroid;

  Future<void> init() =>
      supported ? _initialization ??= _initialize() : Future.value();

  Future<void> _initialize() async {
    tzdata.initializeTimeZones();
    tz.setLocalLocation(tz.getLocation('Asia/Jakarta'));
    await _plugin.initialize(const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher')));
  }

  AndroidFlutterLocalNotificationsPlugin? get _android =>
      _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();

  Future<bool> requestPermissions() async {
    await init();
    if (!supported) return false;
    return await _android?.requestNotificationsPermission() ?? false;
  }

  String _key(String uid) => 'notification_opt_in_v1_$uid';

  Future<bool> remindersEnabled(String uid) async =>
      supported &&
      ((await SharedPreferences.getInstance()).getBool(_key(uid)) ?? false);

  Future<void> setRemindersEnabled(String uid, bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    if (!await prefs.setBool(_key(uid), enabled)) {
      throw StateError('Could not store notification preference');
    }
    if (!enabled) await stop(uid);
  }

  Future<void> _enqueue(Future<void> Function() command) {
    final next = _queued.then((_) => command());
    // Allow later changes (including logout) even if one schedule failed.
    _queued = next.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    return next;
  }

  Future<void> stop(String? uid) {
    if (!supported) return Future.value();
    return _enqueue(() async {
      if (uid != null && _activeUid != null && _activeUid != uid) return;
      await init();
      await _plugin.cancelAll();
      _activeUid = null;
    });
  }

  Future<void> sync(String uid, bool enabled, List<LocalReminder> plan) {
    if (!supported) return Future.value();
    return _enqueue(() async {
      await init();
      if (_activeUid != uid) {
        await _plugin.cancelAll();
        _activeUid = uid;
      }
      final granted = await _android?.areNotificationsEnabled() ?? false;
      if (!enabled || !granted) {
        await _plugin.cancelAll();
        return;
      }
      final exact = await _android?.canScheduleExactNotifications() ?? false;
      final mode = exact
          ? AndroidScheduleMode.exactAllowWhileIdle
          : AndroidScheduleMode.inexactAllowWhileIdle;
      final now = tz.TZDateTime.now(tz.local);
      final ids = <int>{};
      final reminders = [...plan]..sort((a, b) => a.key.compareTo(b.key));
      for (final spec in reminders) {
        final next = _next(spec, now);
        if (next == null) continue;
        var id = _notificationId(spec.key);
        while (!ids.add(id)) {
          id++;
        }
        await _plugin.zonedSchedule(
          id,
          spec.title,
          spec.message,
          next,
          const NotificationDetails(
              android: AndroidNotificationDetails(
            'moneywork_reminders',
            'Pengingat MoneyWork',
            channelDescription: 'Pengingat transaksi, tabungan, dan deposito',
            importance: Importance.high,
            priority: Priority.high,
            visibility: NotificationVisibility.private,
          )),
          androidScheduleMode: mode,
          uiLocalNotificationDateInterpretation:
              UILocalNotificationDateInterpretation.absoluteTime,
          matchDateTimeComponents: spec.date != null
              ? null
              : spec.monthlyDay == null
                  ? DateTimeComponents.time
                  : DateTimeComponents.dayOfMonthAndTime,
        );
      }
      for (final request in await _plugin.pendingNotificationRequests()) {
        if (!ids.contains(request.id)) await _plugin.cancel(request.id);
      }
    });
  }

  static int _notificationId(String key) {
    if (key == 'daily') return 1000;
    var hash = 17;
    for (final value in key.codeUnits) {
      hash = (31 * hash + value) & 0x3fffffff;
    }
    return 10000 + hash;
  }

  static tz.TZDateTime? _next(LocalReminder spec, tz.TZDateTime now) {
    if (spec.date case final date?) {
      final at = tz.TZDateTime(
          tz.local, date.year, date.month, date.day, spec.hour, spec.minute);
      return at.isAfter(now) ? at : null;
    }
    final monthly = spec.monthlyDay != null;
    final day = spec.monthlyDay ?? now.day;
    final first = tz.TZDateTime(
        tz.local, now.year, now.month, day, spec.hour, spec.minute);
    if (first.isAfter(now)) return first;
    return tz.TZDateTime(tz.local, now.year, now.month + (monthly ? 1 : 0),
        day + (monthly ? 0 : 1), spec.hour, spec.minute);
  }
}
