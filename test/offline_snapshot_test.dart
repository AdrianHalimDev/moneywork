import 'package:flutter_test/flutter_test.dart';
import 'package:moneywork/data/app_state.dart';
import 'package:moneywork/firebase/crypto_service.dart';
import 'package:moneywork/firebase/offline_snapshot.dart';
import 'package:moneywork/models/account.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('encrypted offline snapshot survives restart without plaintext',
      () async {
    final key = await CryptoService.instance.generateDek();
    final account = Account(
      id: 'account-1',
      name: 'Rahasia Bank',
      type: AccountType.bank,
      balance: 42000,
      createdAt: DateTime(2026, 1, 1),
    );
    final state = AppState(
        accounts: [account],
        investmentOrder: const ['gold', 'stock'],
        accountOrder: const ['account-1']);
    final store = OfflineSnapshotStore('user-1', keyProvider: () async => key);
    await store.save(OfflineSnapshot(
      state: state,
      baseline: {
        'accounts/account-1': {'name': 'Rahasia Bank'}
      },
      revisions: {'accounts/account-1': 7},
      pending: true,
      needsMigration: false,
    ));

    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('mw_offline_v1_user-1')!;
    expect(raw, isNot(contains('Rahasia Bank')));
    expect(raw, isNot(contains('42000')));
    final reopened =
        OfflineSnapshotStore('user-1', keyProvider: () async => key);
    final restored = await reopened.load();
    expect(restored!.state.accounts.single.name, 'Rahasia Bank');
    expect(restored.state.investmentOrder, ['gold', 'stock']);
    expect(restored.state.accountOrder, ['account-1']);
    expect(restored.pending, isTrue);
    expect(restored.revisions['accounts/account-1'], 7);
    expect(restored.baseline['accounts/account-1']!['name'], 'Rahasia Bank');
  });

  test('snapshot cannot be read with another key or user ID', () async {
    final key = await CryptoService.instance.generateDek();
    final otherKey = await CryptoService.instance.generateDek();
    final store = OfflineSnapshotStore('user-1', keyProvider: () async => key);
    await store.save(const OfflineSnapshot(
      state: AppState(),
      baseline: {},
      revisions: {},
      pending: false,
      needsMigration: true,
    ));
    final wrongKey =
        OfflineSnapshotStore('user-1', keyProvider: () async => otherKey);
    expect(wrongKey.load(), throwsFormatException);
    final otherUser =
        OfflineSnapshotStore('user-2', keyProvider: () async => key);
    expect(await otherUser.load(), isNull);
  });

  test('pending recovery stays encrypted and isolated after a cloud refresh',
      () async {
    final key = await CryptoService.instance.generateDek();
    final store = OfflineSnapshotStore('user-1', keyProvider: () async => key);
    final time = DateTime.utc(2026, 12, 5, 6);
    final account = Account(
      id: 'bank',
      name: 'Catatan pemulihan privat',
      type: AccountType.bank,
      balance: 25000,
      createdAt: time,
    );
    final pending = OfflineSnapshot(
      state: AppState(accounts: [account]),
      baseline: {},
      revisions: {},
      pending: true,
      needsMigration: false,
      capturedAt: time,
      lastServerSyncAt: time.subtract(const Duration(minutes: 3)),
    );
    final cloud = OfflineSnapshot(
      state: const AppState(),
      baseline: const {},
      revisions: const {},
      pending: false,
      needsMigration: false,
      lastServerSyncAt: time,
    );
    await store.save(pending);
    await store.saveRecovery((await store.load())!);
    await store.save(cloud);
    await expectLater(store.saveRecovery(cloud), throwsStateError);
    final reopened =
        OfflineSnapshotStore('user-1', keyProvider: () async => key);
    final recovery = (await reopened.loadRecovery())!;
    expect((await reopened.load())!.state.accounts, isEmpty);
    expect((await reopened.load())!.lastServerSyncAt, time);
    expect(recovery.state.accounts.single.name, account.name);
    expect(recovery.lastServerSyncAt, pending.lastServerSyncAt);
    expect(recovery.capturedAt, time);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('mw_recovery_v1_user-1'),
        isNot(contains(account.name)));
    final otherUser =
        OfflineSnapshotStore('user-2', keyProvider: () async => key);
    expect(await otherUser.loadRecovery(), isNull);
    final otherKey = await CryptoService.instance.generateDek();
    await expectLater(
      OfflineSnapshotStore('user-1', keyProvider: () async => otherKey)
          .loadRecovery(),
      throwsFormatException,
    );
  });
}
