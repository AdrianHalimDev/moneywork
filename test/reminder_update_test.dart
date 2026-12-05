import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moneywork/data/app_state.dart';
import 'package:moneywork/l10n/app_localizations.dart';
import 'package:moneywork/l10n/app_localizations_id.dart';
import 'package:moneywork/models/investment.dart';
import 'package:moneywork/models/wishlist_item.dart';
import 'package:moneywork/services/notification_service.dart';
import 'package:moneywork/services/reminders.dart';
import 'package:moneywork/services/update_service.dart';
import 'package:moneywork/services/web_update_service.dart';
import 'package:moneywork/widgets/update_checker.dart';

class _TestInstaller extends UpdateService {
  var downloads = 0;
  var installs = 0;

  @override
  Future<String> downloadApk(AppRelease release, {DownloadProgress? onProgress}) async {
    downloads++;
    return 'verified.apk';
  }

  @override
  Future<String?> installApk(String path) async {
    installs++;
    return null;
  }
}

void main() {
  test('changing and finishing a goal or deposit replaces reminder plans', () {
    final l10n = AppLocalizationsId();
    final now = DateTime(2026, 12, 5);
    final wish = WishlistItem(
      id: 'goal',
      name: 'Tujuan',
      price: 100,
      reminderDay: 5,
      createdAt: now,
    );
    final asset = Investment(
      id: 'deposit',
      name: 'Deposito',
      type: InvestmentType.deposit,
      quantity: 1,
      buyPrice: 1000000,
      currentPrice: 1000000,
      updatedAt: now,
      deposit: DepositTerms(
        startDate: DateTime(2026, 11, 5),
        maturityDate: now,
        annualRate: 5,
        taxRate: 20,
      ),
    );
    final initial = AppState(wishlist: [wish], investments: [asset]);
    final plan = localReminderPlan(initial, l10n);
    expect(plan.map((r) => r.key), ['daily', 'wish-goal', 'deposit-deposit']);
    final edited = localReminderPlan(
      initial.copyWith(wishlist: [wish.copyWith(reminderDay: 7)]),
      l10n,
    );
    expect(edited[1].key, 'wish-goal');
    expect(edited[1].monthlyDay, 7);
    final redeemed = asset.copyWith(
        deposit: asset.deposit!.withPayout(
      DepositPayout(transactionId: 'payout', date: now, amount: 1001000),
    ));
    final finished = initial.copyWith(
      wishlist: [wish.copyWith(purchased: true)],
      investments: [redeemed],
    );
    expect(localReminderPlan(finished, l10n).map((r) => r.key), ['daily']);
    List<Reminder> visible(List<Investment> assets) => Reminders.build(
          transactions: [],
          wishlist: [],
          investments: assets,
          now: now,
          l10n: l10n,
        );
    expect(visible([asset]).map((r) => r.id), contains('deposit-deposit'));
    expect(visible([redeemed]).map((r) => r.id),
        isNot(contains('deposit-deposit')));
  });

  test('web marker recognizes a new deploy with the same build number', () {
    const installed = WebBuild('2.10.0', 18, deployment: 'first');
    final deployed = WebBuild.fromJson({
      'version': '2.10.0',
      'build_number': '18',
      'deployment': 'next',
    })!;
    expect(deployed.supersedes(installed), isTrue);
    expect(installed.supersedes(installed), isFalse);
    expect(const WebBuild('2.11.0', 19).supersedes(installed), isTrue);
    expect(WebBuild.fromJson({'version': '2.10.0', 'build_number': 'bad'}),
        isNull);
  });

  test('release reads valid checksum and rejects malformed version metadata',
      () {
    final metadata = {
      'latestVersionCode': 19,
      'latestVersionName': '2.11.0',
      'apkUrl': 'https://example.com/moneywork.apk',
      'apkSha256': 'F' * 64,
    };
    expect(AppRelease.fromMap(metadata)!.apkSha256, 'f' * 64);
    expect(AppRelease.fromMap({...metadata, 'apkSha256': 'bad'}), isNull);
    expect(
        AppRelease.fromMap({...metadata, 'latestVersionCode': 19.5}), isNull);
  });

  testWidgets('APK can be offered to the installer again without downloading again',
      (tester) async {
    final installer = _TestInstaller();
    await tester.pumpWidget(ProviderScope(
      overrides: [updateServiceProvider.overrideWithValue(installer)],
      child: MaterialApp(
        locale: const Locale('id'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: Scaffold(body: Builder(builder: (context) {
          return TextButton(
            onPressed: () => showUpdateDialog(context, const AppRelease(
              versionCode: 19, versionName: '2.11.0',
              apkUrl: 'https://example.com/moneywork.apk',
            )),
            child: const Text('Buka'),
          );
        })),
      ),
    ));
    await tester.tap(find.text('Buka'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Perbarui'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pasang lagi'));
    await tester.pumpAndSettle();
    expect(installer.downloads, 1);
    expect(installer.installs, 2);
  });
}
