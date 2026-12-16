import 'dart:async';

import 'package:collection/collection.dart';

import 'package:cloud_firestore/cloud_firestore.dart' show FirebaseException;
import 'package:flutter/material.dart' show DateUtils, ThemeMode, Locale;
import 'package:moneywork/l10n/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../core/formatters.dart';
import '../firebase/auth.dart';
import '../firebase/firebase_config.dart';
import '../firebase/firestore_storage.dart';
import '../firebase/key_session.dart';
import '../firebase/offline_snapshot.dart';
import '../firebase/record_codec.dart';
import '../models/account.dart';
import '../models/credit_card.dart';
import '../models/debt.dart';
import '../models/investment.dart';
import '../models/investment_movement.dart';
import '../models/receivable.dart';
import '../models/recurring_transaction.dart';
import '../models/transaction.dart';
import '../models/wishlist_item.dart';
import '../services/price_service.dart';
import '../services/bank_statement_import_service.dart';
import 'app_state.dart';
import 'storage.dart';

const _uuid = Uuid();

/// Backend penyimpanan aktif, dipilih berdasarkan status login **dan**
/// status kunci E2EE:
///
/// - Firebase nonaktif  → selalu [LocalStorage] (data di perangkat).
/// - Firebase aktif + login → [FirestoreStorage] terisolasi per-UID,
///   sehingga tiap pengguna punya data sendiri yang tersinkron antar device.
/// - Firebase aktif + belum login → [LocalStorage] sementara (UI menahan
///   di layar login, jadi data ini tidak benar-benar terpakai).
///
/// Menonton [securityStatusProvider] memastikan: setelah kunci dibuka
/// (status `ready`), storage dibuat ulang & data terenkripsi dimuat ulang.
/// Saat belum `ready`, FirestoreStorage.load() mengembalikan state kosong
/// (aman) dan save() menolak menulis plaintext.
final storageProvider = Provider<StorageBackend>((ref) {
  if (!useFirebase) return LocalStorage();
  final user = ref.watch(authStateProvider).valueOrNull;
  if (user == null || user.isLocal) return LocalStorage();
  // Bangun ulang storage saat status keamanan berganti (mis. unlocked).
  ref.watch(securityStatusProvider);
  return FirestoreStorage(user.uid);
});

/// Layanan harga investasi. [stockProxyBase] menunjuk ke Cloudflare Worker
/// yang memproksi harga saham IDX dari Yahoo Finance; crypto langsung ke
/// CoinGecko tanpa proxy.
final priceServiceProvider = Provider<PriceService>(
  (ref) => PriceService(
    stockProxyBase: 'https://moneywork-quote.tompel-adrian-6ef.workers.dev',
  ),
);

/// Sumber kebenaran tunggal untuk seluruh data aplikasi.
final appStateProvider =
    AsyncNotifierProvider<AppController, AppState>(AppController.new);

enum SyncPhase { loading, synced, pending, error }

class SyncStatus {
  const SyncStatus(this.phase,
      {this.message,
      this.savedOnDevice = false,
      this.conflict = false,
      this.conflictRecords = const [],
      this.lastServerSyncAt,
      this.hasRecovery = false});

  final SyncPhase phase;
  final String? message;
  final bool savedOnDevice;
  final bool conflict;
  final List<SyncRecordDifference> conflictRecords;
  final DateTime? lastServerSyncAt;
  final bool hasRecovery;
}

typedef RecoveryEntry = ({
  SyncRecordDifference change,
  Transaction? transaction,
  String? accountName,
  bool canRestore,
});
typedef RecoveryPreview = ({
  DateTime? capturedAt,
  List<RecoveryEntry> entries,
});

final syncStatusProvider = StateProvider<SyncStatus>(
  (_) => const SyncStatus(SyncPhase.loading),
);

/// Preferensi tema aktif, diturunkan dari [AppState]. Dipakai di MaterialApp.
final themeModeProvider = Provider<ThemeMode>((ref) {
  final mode = ref.watch(appStateProvider).valueOrNull?.themeMode ?? 'system';
  return switch (mode) {
    'light' => ThemeMode.light,
    'dark' => ThemeMode.dark,
    _ => ThemeMode.system,
  };
});

/// Preferensi bahasa aktif, diturunkan dari [AppState]. Dipakai di MaterialApp.
final localeProvider = Provider<Locale?>((ref) {
  final loc = ref.watch(appStateProvider).valueOrNull?.locale ?? 'system';
  if (loc == 'id') return const Locale('id');
  if (loc == 'en') return const Locale('en');
  if (loc == 'zh') return const Locale('zh');
  return null; // Fallback to system locale
});

/// Controller yang memuat, memutasi, dan mempertahankan [AppState].
///
/// Setiap mutasi: (1) hitung state baru, (2) tulis ke storage,
/// (3) update state UI. Saldo akun dijaga konsisten dengan transaksi.
class AppController extends AsyncNotifier<AppState> {
  bool _disposed = false;
  int _session = 0;
  Timer? _retryTimer;
  StreamSubscription<DisplayOrderUpdate>? _orderSubscription;
  final _remoteOrders = <DisplayOrderKind, DisplayOrderUpdate>{};
  int _staging = 0;
  bool _stagingCardChange = false;
  bool _refreshing = false;
  bool _checkingServer = false;
  int? _depositProcessingSession;

  void _setSyncStatus(SyncStatus next) {
    if (_disposed) return;
    final storage = _storage;
    ref.read(syncStatusProvider.notifier).state = storage is FirestoreStorage
        ? SyncStatus(
            next.phase,
            message: next.message,
            savedOnDevice: next.savedOnDevice,
            conflict: next.conflict,
            conflictRecords: next.conflictRecords,
            lastServerSyncAt: storage.lastServerSyncAt,
            hasRecovery: storage.hasRecovery,
          )
        : next;
  }

  bool _inSession(int id) => !_disposed && _session == id;

  // Watch agar build ulang otomatis saat backend berganti (login/logout).
  StorageBackend get _storage => ref.read(storageProvider);

  @override
  Future<AppState> build() async {
    final session = ++_session;
    _disposed = false;
    _retryTimer?.cancel();
    _orderSubscription?.cancel();
    _remoteOrders.clear();
    _pendingSave = null;
    _saving = false;
    _saveTask = null;
    _refreshing = false;
    _pausingForAccountDeletion = false;
    _checkingServer = false;
    _staging = 0;
    _stagingCardChange = false;
    ref.onDispose(() {
      if (_session != session) return;
      _disposed = true;
      _retryTimer?.cancel();
      _orderSubscription?.cancel();
    });
    final storage = ref.watch(storageProvider);
    // A reload may already have listeners on syncStatusProvider. Defer this
    // cross-provider update until Riverpod has finished building this provider.
    await Future<void>.value();
    if (!_inSession(session)) return const AppState();
    _setSyncStatus(const SyncStatus(SyncPhase.loading));
    AppState loaded;
    try {
      loaded = await storage.load();
    } catch (error) {
      if (_inSession(session)) {
        _setSyncStatus(SyncStatus(SyncPhase.error, message: error.toString()));
        if (error is OfflineDataUnavailableException) _scheduleSyncRetry();
      }
      rethrow;
    }
    if (!_inSession(session)) return loaded;
    _setSyncStatus(storage is FirestoreStorage && storage.lastReadFromCache
        ? const SyncStatus(SyncPhase.pending,
            message: 'cache', savedOnDevice: true)
        : const SyncStatus(SyncPhase.synced, savedOnDevice: true));

    // Sort transactions by date descending immediately upon load
    // so even old data without _commit will be displayed correctly.
    final sortedTx = List<Transaction>.from(loaded.transactions)
      ..sort((a, b) => b.date.compareTo(a.date));
    final sorted = loaded.copyWith(transactions: sortedTx);
    if (storage is DisplayOrderSync) {
      _orderSubscription =
          (storage as DisplayOrderSync).watchDisplayOrders().listen((update) {
        if (!_inSession(session)) return;
        final queued = _remoteOrders[update.kind];
        if (queued == null || update.revision > queued.revision) {
          _remoteOrders[update.kind] = update;
        }
        _applyRemoteOrder();
      }, onError: (Object error) {
        if (_inSession(session) && !_saving && _pendingSave == null) {
          _setSyncStatus(
              SyncStatus(SyncPhase.error, message: error.toString()));
        }
      });
    }
    if (storage is FirestoreStorage && storage.hasPendingLocalChanges) {
      // Antrean offline terenkripsi dipulihkan dan dicoba lagi tanpa menunggu
      // tindakan pengguna. Firestore akan tetap menolak saat jaringan putus.
      Future<void>.delayed(Duration.zero, () {
        if (_inSession(session)) _enqueueSave(sorted);
      });
    } else if (storage is FirestoreStorage && storage.lastReadFromCache) {
      _scheduleSyncRetry();
    }
    return sorted;
  }

  Future<void> _commit(AppState next,
      {bool cardChange = false, bool linkedChange = false}) async {
    final session = _session;
    final atomic = cardChange || linkedChange;
    if (_pausingForAccountDeletion) {
      throw StateError('Penghapusan akun sedang berlangsung.');
    }
    if (_refreshing) {
      throw StateError('Data sedang dimuat ulang. Coba lagi setelah selesai.');
    }
    if (_stagingCardChange || (atomic && _staging > 0)) {
      throw StateError('Penyimpanan masih berlangsung. Coba lagi.');
    }
    _stagingCardChange = atomic;
    _staging++;
    try {
      // Pastikan daftar transaksi selalu terurut dari tanggal paling baru.
      final sortedTx = List<Transaction>.from(next.transactions)
        ..sort((a, b) => b.date.compareTo(a.date));
      final finalState = next.copyWith(transactions: sortedTx);

      // Pengeditan cloud disimpan terenkripsi di perangkat sebelum ditampilkan.
      // Bila browser/OS menolak penyimpanan, jangan mengaku perubahan berhasil.
      final storage = _storage;
      if (storage is FirestoreStorage) {
        if (linkedChange) storage.validateAtomicSave(finalState);
        await storage.stageLocalState(finalState);
      }
      if (!_inSession(session)) {
        throw StateError('Sesi akun berubah saat menyimpan.');
      }

      // Update state secara optimistic agar UI langsung responsif, lalu
      // persist di latar tanpa memblok pemanggil. Penting: backend Firestore
      // menyelesaikan Future tulisannya hanya setelah server mengakui, sehingga
      // jika kita meng-await save di sini, alur UI (mis. menutup dialog) akan
      // menggantung saat jaringan lambat. Save diserialkan lewat [_enqueueSave]
      // supaya state terbaru selalu menang dan tulisan tidak balapan.
      state = AsyncData(finalState);
      _enqueueSave(finalState);
    } finally {
      if (_inSession(session)) {
        _staging--;
        if (atomic) _stagingCardChange = false;
        _applyRemoteOrder();
      }
    }
  }

  void _applyRemoteOrder() {
    if (_disposed ||
        _saving ||
        _pendingSave != null ||
        _staging > 0 ||
        _refreshing) {
      return;
    }
    final current = state.valueOrNull;
    final storage = _storage;
    if (_remoteOrders.isEmpty ||
        current == null ||
        storage is! DisplayOrderSync) {
      return;
    }
    final updates = _remoteOrders.values.toList();
    _remoteOrders.clear();
    final orderSync = storage as DisplayOrderSync;
    // Baseline dan UI diganti tanpa await. Perubahan lokal yang sedang
    // diantrikan selalu diselesaikan dahulu, termasuk konflik pengurutan.
    var next = current;
    for (final update in updates) {
      if (!orderSync.acceptDisplayOrder(update)) continue;
      next = switch (update.kind) {
        DisplayOrderKind.investments =>
          next.copyWith(investmentOrder: update.ids),
        DisplayOrderKind.accounts => next.copyWith(accountOrder: update.ids),
      };
    }
    if (identical(next, current)) return;
    state = AsyncData(next);
    final session = _session;
    unawaited(orderSync.cacheSyncedState(next).catchError((Object error) {
      if (_inSession(session) && !_saving && _pendingSave == null) {
        _setSyncStatus(SyncStatus(SyncPhase.error, message: error.toString()));
      }
    }));
  }

  // Antrean simpan: hanya satu tulisan berjalan; commit yang datang saat
  // tulisan berlangsung akan menimpa target sehingga state final yang disimpan.
  AppState? _pendingSave;
  bool _saving = false;
  Future<void>? _saveTask;
  bool _pausingForAccountDeletion = false;

  bool get canReloadSafely =>
      !_disposed &&
      !_pausingForAccountDeletion &&
      !_saving &&
      !_refreshing &&
      _staging == 0 &&
      _pendingSave == null &&
      state.hasValue;

  static bool _isConnectionError(Object error) =>
      error is FirebaseException &&
      (error.code == 'unavailable' || error.code == 'deadline-exceeded');

  void _scheduleSyncRetry() {
    final session = _session;
    _retryTimer?.cancel();
    _retryTimer = Timer(const Duration(seconds: 30), () {
      if (_inSession(session)) unawaited(refreshAfterResume());
    });
  }

  void _enqueueSave(AppState next) {
    final session = _session;
    _retryTimer?.cancel();
    _pendingSave = next;
    final localStaged = _storage is FirestoreStorage &&
        (_storage as FirestoreStorage).hasPendingLocalChanges;
    _setSyncStatus(SyncStatus(SyncPhase.pending, savedOnDevice: localStaged));
    if (_saving) return;
    _saving = true;
    final storage = _storage;
    _saveTask = Future(() async {
      while (_inSession(session) && _pendingSave != null) {
        final toSave = _pendingSave!;
        _pendingSave = null;
        try {
          await storage.save(toSave);
          if (!_inSession(session)) return;
          if (_pendingSave == null) {
            _setSyncStatus(
                const SyncStatus(SyncPhase.synced, savedOnDevice: true));
          }
        } catch (error) {
          if (!_inSession(session)) return;
          // Simpan target terbaru untuk retry. Jangan tampilkan 'tersimpan'
          // ketika server menolak transaksi atau perangkat offline.
          _pendingSave ??= toSave;
          _setSyncStatus(SyncStatus(SyncPhase.error,
              message: error.toString(),
              savedOnDevice:
                  storage is FirestoreStorage && storage.hasPendingLocalChanges,
              conflict: error is SyncConflictException,
              conflictRecords:
                  error is SyncConflictException ? error.records : const []));
          if (_isConnectionError(error)) _scheduleSyncRetry();
          break;
        }
      }
      if (_inSession(session)) {
        _saving = false;
        _applyRemoteOrder();
      }
    });
  }

  AppState get _current => state.valueOrNull ?? const AppState();

  /// Ulangi tulisan yang belum diakui server tanpa membuang perubahan di UI.
  Future<void> retrySync() async {
    if (_pendingSave case final pending?) {
      _enqueueSave(pending);
    } else if (ref.read(syncStatusProvider).phase == SyncPhase.error ||
        ref.read(syncStatusProvider).message == 'cache') {
      await reloadFromStorage();
    }
  }

  /// Baca ulang setelah konflik. Perubahan lokal yang belum tersimpan harus
  /// diselesaikan lebih dulu agar tidak hilang diam-diam.
  Future<void> reloadFromStorage() => _reload();

  Future<void> _reload({bool checkpointPending = false}) async {
    if (_saving ||
        (!checkpointPending && _pendingSave != null) ||
        _staging > 0 ||
        _refreshing) {
      throw StateError(
          'Ada perubahan yang belum tersimpan. Coba sinkronkan dulu.');
    }
    final session = _session;
    final previous = ref.read(syncStatusProvider);
    _retryTimer?.cancel();
    _setSyncStatus(const SyncStatus(SyncPhase.loading));
    _refreshing = true;
    try {
      final storage = _storage;
      final loaded = storage is FirestoreStorage
          ? await storage.loadFromServer(checkpointPending: checkpointPending)
          : await storage.load();
      if (!_inSession(session)) return;
      _pendingSave = null;
      _showSyncedState(loaded);
    } catch (error) {
      if (_inSession(session)) {
        _setSyncStatus(SyncStatus(SyncPhase.error,
            message: error.toString(),
            savedOnDevice: previous.savedOnDevice,
            conflict: previous.conflict,
            conflictRecords: previous.conflictRecords));
        if (!previous.conflict && _isConnectionError(error)) {
          _scheduleSyncRetry();
        }
      }
      rethrow;
    } finally {
      if (_inSession(session)) {
        _refreshing = false;
        _applyRemoteOrder();
      }
    }
  }

  void _showSyncedState(AppState loaded) {
    final sorted = List<Transaction>.from(loaded.transactions)
      ..sort((a, b) => b.date.compareTo(a.date));
    state = AsyncData(loaded.copyWith(transactions: sorted));
    _setSyncStatus(const SyncStatus(SyncPhase.synced, savedOnDevice: true));
  }

  /// Refresh a clean device on resume. A slow network request can run while
  /// the user records data; only apply its result if the original state is current.
  Future<void> refreshAfterResume() async {
    final storage = _storage;
    if (storage is! FirestoreStorage ||
        _disposed ||
        _saving ||
        _staging > 0 ||
        _refreshing ||
        _checkingServer) {
      return;
    }
    final status = ref.read(syncStatusProvider);
    if (status.conflict || status.phase == SyncPhase.loading) return;
    if (_pendingSave case final pending?) {
      _enqueueSave(pending);
      return;
    }
    final session = _session;
    final current = state;
    _checkingServer = true;
    try {
      final snapshot = await storage.readServerSnapshot();
      if (!_inSession(session) ||
          !identical(state, current) ||
          _saving ||
          _pendingSave != null ||
          _staging > 0 ||
          _refreshing ||
          storage.hasPendingLocalChanges) {
        return;
      }
      _refreshing = true;
      try {
        final loaded = await storage.acceptServerSnapshot(snapshot);
        if (_inSession(session)) _showSyncedState(loaded);
      } finally {
        if (_inSession(session)) {
          _refreshing = false;
          _applyRemoteOrder();
        }
      }
    } catch (error) {
      if (!_inSession(session) ||
          !identical(state, current) ||
          _pendingSave != null ||
          _saving) {
        return;
      }
      if (_isConnectionError(error)) {
        if (state.hasValue) {
          _setSyncStatus(const SyncStatus(SyncPhase.pending,
              message: 'cache', savedOnDevice: true));
        }
        _scheduleSyncRetry();
      } else {
        _setSyncStatus(SyncStatus(SyncPhase.error,
            message: error.toString(), savedOnDevice: state.hasValue));
      }
    } finally {
      if (_inSession(session)) _checkingServer = false;
    }
  }

  /// Switch only after the encrypted checkpoint containing the pending data
  /// has been verified. A failed cloud read leaves the local queue untouched.
  Future<void> discardPendingAndReload() => _reload(checkpointPending: true);

  Future<RecoveryPreview?> readRecoveryPreview() async {
    final storage = _storage;
    if (storage is! FirestoreStorage) return null;
    final session = _session;
    final checkpoint = await storage.loadRecovery();
    if (checkpoint == null || !_inSession(session)) return null;
    final local = RecordCodec.encode(checkpoint.state);
    final current = _current;
    final cloud = RecordCodec.encode(current);
    final transactions = {
      for (final tx in checkpoint.state.transactions)
        'transactions/${tx.id}': tx,
    };
    final names = {
      for (final account in checkpoint.state.accounts) account.id: account.name,
    };
    final entries = <RecoveryEntry>[];
    for (final key in RecordCodec.changedKeys(checkpoint.baseline, local)) {
      final tx = transactions[key];
      entries.add((
        change:
            SyncRecordDifference(key, local: local[key], server: cloud[key]),
        transaction: tx,
        accountName: tx == null ? null : names[tx.accountId],
        canRestore: tx != null && _canRestoreTransaction(checkpoint, tx),
      ));
    }
    return (capturedAt: checkpoint.capturedAt, entries: entries);
  }

  Future<String?> restoreRecoveryTransaction(String id) async {
    final storage = _storage;
    if (storage is! FirestoreStorage) {
      return 'Salinan pemulihan belum tersedia.';
    }
    final session = _session;
    final checkpoint = await storage.loadRecovery();
    final tx =
        checkpoint?.state.transactions.where((tx) => tx.id == id).firstOrNull;
    if (!_inSession(session) ||
        checkpoint == null ||
        tx == null ||
        !_canRestoreTransaction(checkpoint, tx)) {
      return 'Periksa catatan di versi cloud sebelum mencatat ulang.';
    }
    return addTransaction(
      type: tx.type,
      amount: tx.amount,
      accountId: tx.accountId,
      toAccountId: tx.toAccountId,
      category: tx.category,
      note: tx.note,
      date: tx.date,
      recoveryId: tx.id,
    );
  }

  bool _canRestoreTransaction(OfflineSnapshot checkpoint, Transaction tx) {
    // Recorded balances and linked mutations belong to their original domain
    // flows. Only a fresh, unambiguous cash entry can be reapplied directly.
    if (checkpoint.baseline.containsKey('transactions/${tx.id}') ||
        tx.linkedDebtId != null ||
        tx.isCardPayment ||
        tx.linkedReceivableId != null ||
        tx.linkedTransferId != null ||
        tx.linkedWishId != null ||
        tx.recurringId != null ||
        tx.statementImportKey != null ||
        tx.statementMatchKeys.isNotEmpty ||
        tx.investmentMovement != null ||
        !tx.balanceApplied ||
        !tx.amount.isFinite ||
        tx.amount <= 0 ||
        checkpoint.state.transactions
            .any((item) => item.linkedTransferId == tx.id)) {
      return false;
    }
    final accounts = _current.activeAccounts;
    final source = accounts.where((a) => a.id == tx.accountId).firstOrNull;
    if (source == null ||
        (tx.type != TxType.income && source.balance < tx.amount) ||
        (tx.type == TxType.transfer &&
            (tx.toAccountId == tx.accountId ||
                !accounts.any((a) => a.id == tx.toAccountId)))) {
      return false;
    }
    return !_current.transactions.any((other) =>
        other.id == tx.id ||
        (other.accountId == tx.accountId &&
            other.toAccountId == tx.toAccountId &&
            other.type == tx.type &&
            (other.amount - tx.amount).abs() < 0.005 &&
            DateUtils.isSameDay(other.date, tx.date)));
  }

  /// Ubah preferensi tema ('system' | 'light' | 'dark'), tersimpan & sinkron.
  Future<void> setThemeMode(String mode) async {
    await _commit(_current.copyWith(themeMode: mode));
  }

  Future<void> setInvestmentOrder(List<String> ids) async {
    final current = _current;
    final existing =
        current.orderedInvestments.map((asset) => asset.id).toSet();
    if (ids.length != existing.length ||
        ids.toSet().length != ids.length ||
        !existing.containsAll(ids)) {
      throw StateError('Daftar aset berubah. Buka kembali pengaturan urutan.');
    }
    if (const ListEquality<String>().equals(current.investmentOrder, ids)) {
      return;
    }
    await _commit(current.copyWith(investmentOrder: List.unmodifiable(ids)));
  }

  Future<void> setAccountOrder(List<String> ids) async {
    final current = _current;
    final existing =
        current.activeAccounts.map((account) => account.id).toSet();
    if (ids.length != existing.length ||
        ids.toSet().length != ids.length ||
        !existing.containsAll(ids)) {
      throw StateError(
          'Daftar rekening berubah. Buka kembali pengaturan urutan.');
    }
    var nextActive = 0;
    final order = [
      for (final account in current.orderedAllAccounts)
        account.archived ? account.id : ids[nextActive++],
    ];
    if (const ListEquality<String>().equals(current.accountOrder, order)) {
      return;
    }
    await _commit(current.copyWith(accountOrder: List.unmodifiable(order)));
  }

  /// Ubah preferensi bahasa ('system' | 'id' | 'en' | 'zh'), tersimpan & sinkron.
  Future<void> setLocale(String locale) async {
    await _commit(_current.copyWith(locale: locale));
  }

  /// Atur jam pengingat harian (0–23) dan menit (0–59), tersimpan & sinkron.
  Future<void> setReminderTime(int hour, int minute) async {
    await _commit(_current.copyWith(
      reminderHour: hour.clamp(0, 23),
      reminderMinute: minute.clamp(0, 59),
    ));
  }

  Future<void> whilePausingForAccountDeletion(
      Future<void> Function() deleteAccount) async {
    if (_pausingForAccountDeletion || _staging > 0 || _refreshing) {
      throw StateError('Tunggu perubahan yang sedang disimpan.');
    }
    final session = _session;
    _pausingForAccountDeletion = true;
    try {
      if (_saveTask case final task?) await task;
      if (!_inSession(session)) throw StateError('Sesi akun berubah.');
      await deleteAccount();
    } finally {
      if (_inSession(session)) _pausingForAccountDeletion = false;
    }
  }

  Future<void> clearAllData() => whilePausingForAccountDeletion(() async {
        _pendingSave = null;
        await _storage.clear();
        state = const AsyncData(AppState());
        _setSyncStatus(const SyncStatus(SyncPhase.synced, savedOnDevice: true));
      });

  // ---------------------------------------------------------------------------
  // Akun
  // ---------------------------------------------------------------------------

  Future<void> addAccount({
    required String name,
    required AccountType type,
    double initialBalance = 0,
    String accountNumber = '',
    String? institutionId,
  }) async {
    final account = Account(
      id: _uuid.v4(),
      name: name,
      type: type,
      balance: initialBalance,
      accountNumber: accountNumber,
      institutionId: institutionId,
      createdAt: DateTime.now(),
    );
    await _commit(_current.copyWith(
      accounts: [..._current.accounts, account],
    ));
  }

  Future<void> updateAccount(Account account) async {
    final current = _current;
    final existing = current.accounts.firstWhere((a) => a.id == account.id);
    if (existing.archived) {
      throw StateError('Aktifkan kembali rekening sebelum mengubahnya.');
    }
    final accounts = current.accounts
        .map((a) => a.id == account.id ? account.copyWith(archived: false) : a)
        .toList();
    await _commit(current.copyWith(accounts: accounts));
  }

  /// Arsipkan rekening kosong dan jeda template terkait dalam satu perubahan.
  Future<void> setAccountArchived(String id, bool archived) async {
    final current = _current;
    final account = current.accounts.firstWhere((a) => a.id == id);
    if (account.archived == archived) return;
    if (archived && !account.hasZeroBalance) {
      throw StateError('Saldo rekening harus Rp0 sebelum diarsipkan.');
    }
    final pauseIds = archived
        ? current.activeRecurringForAccount(id).map((r) => r.id).toSet()
        : <String>{};
    final next = current.copyWith(
      accounts: [
        for (final a in current.accounts)
          a.id == id
              ? a.copyWith(archived: archived, balance: archived ? 0 : null)
              : a,
      ],
      recurring: [
        for (final r in current.recurring)
          pauseIds.contains(r.id) ? r.copyWith(enabled: false) : r,
      ],
    );
    final storage = _storage;
    if (storage is FirestoreStorage) storage.validateAtomicSave(next);
    await _commit(next, cardChange: true);
  }

  /// Hapus permanen hanya rekening kosong yang belum dipakai.
  Future<void> deleteAccount(String id) async {
    final current = _current;
    final account = current.accounts.firstWhere((a) => a.id == id);
    if (!current.canDeleteAccount(account)) {
      throw StateError('Rekening masih memiliki saldo atau data terkait.');
    }
    await _commit(
      current.copyWith(
          accounts: current.accounts.where((a) => a.id != id).toList()),
      cardChange: true,
    );
  }

  // ---------------------------------------------------------------------------
  // Transaksi (menjaga saldo akun tetap konsisten)
  // ---------------------------------------------------------------------------

  /// Terapkan dampak transaksi ke saldo akun. [reverse] untuk membatalkan.
  List<Account> _applyTx(
    List<Account> accounts,
    Transaction tx, {
    bool reverse = false,
  }) {
    if (!tx.balanceApplied) return accounts;
    final factor = reverse ? -1 : 1;
    return accounts.map((a) {
      var balance = a.balance;
      if (a.id == tx.accountId) {
        balance += tx.signedAmount * factor;
      }
      // Transfer menambah saldo akun tujuan.
      if (tx.type == TxType.transfer && a.id == tx.toAccountId) {
        balance += tx.amount * factor;
      }
      return a.copyWith(balance: balance);
    }).toList();
  }

  /// Catat transaksi baru.
  ///
  /// Mengembalikan `null` jika berhasil, atau pesan error bila saldo akun
  /// tidak cukup untuk pengeluaran/transfer (saldo tidak boleh minus).
  ///
  /// [adminFee] hanya berlaku untuk transfer: biaya admin dicatat sebagai
  /// pengeluaran terpisah (kategori "Biaya Admin") dari akun sumber dan tertaut
  /// ke transfernya. Contoh: top up GoPay 50rb dengan admin 1rb → BCA keluar
  /// 51rb total (50rb pindah + 1rb admin), GoPay terima 50rb. Memisahkan admin
  /// dari transfer membuatnya tetap tertracking di laporan per kategori.
  Future<String?> addTransaction({
    required TxType type,
    required double amount,
    required String accountId,
    String? toAccountId,
    String category = '',
    String note = '',
    double adminFee = 0,
    DateTime? date,
    String? recoveryId,
  }) async {
    if (recoveryId != null &&
        _current.transactions.any((tx) => tx.id == recoveryId)) {
      return 'Transaksi ini sudah ada.';
    }
    final fee = type == TxType.transfer && adminFee > 0 ? adminFee : 0.0;
    final source =
        _current.activeAccounts.firstWhereOrNull((a) => a.id == accountId);
    if (source == null) {
      return 'Rekening sumber tidak aktif atau tidak ditemukan.';
    }
    if (type == TxType.transfer &&
        (toAccountId == accountId ||
            !_current.activeAccounts.any((a) => a.id == toAccountId))) {
      return 'Pilih rekening tujuan yang aktif dan berbeda dari rekening sumber.';
    }

    // Validasi saldo untuk pengeluaran & transfer (transfer termasuk admin).
    if (type != TxType.income) {
      if (amount + fee > source.balance) {
        return 'Saldo ${source.name} tidak cukup. '
            'Tersedia ${Fmt.rupiah(source.balance)}.';
      }
    }

    final when = date ?? DateTime.now();
    final tx = Transaction(
      id: recoveryId ?? _uuid.v4(),
      type: type,
      amount: amount,
      accountId: accountId,
      toAccountId: toAccountId,
      category: category,
      note: note,
      date: when,
    );

    final newTxns = <Transaction>[tx];
    if (fee > 0) {
      // Biaya admin: pengeluaran terpisah dari akun sumber, tertaut ke transfer.
      newTxns.add(Transaction(
        id: _uuid.v4(),
        type: TxType.expense,
        amount: fee,
        accountId: accountId,
        category: 'Biaya Admin',
        note: note.isEmpty ? 'Admin transfer' : 'Admin: $note',
        linkedTransferId: tx.id,
        date: when,
      ));
    }

    var accounts = _current.accounts;
    for (final t in newTxns) {
      accounts = _applyTx(accounts, t);
    }
    final allTxns = [...newTxns, ..._current.transactions]
      ..sort((a, b) => b.date.compareTo(a.date));

    await _commit(
      _current.copyWith(transactions: allTxns, accounts: accounts),
      linkedChange: recoveryId != null,
    );
    return null;
  }

  /// Simpan pilihan review PDF. Pencocokan hanya menandai riwayat yang ada.
  Future<StatementImportResult> importStatementTransactions(
      StatementImportApproval approval) async {
    final current = _current;
    final account = current.activeAccounts
        .firstWhereOrNull((a) => a.id == approval.accountId);
    if (account == null) {
      return const StatementImportResult(
          error: 'Pilih rekening tujuan yang aktif.');
    }
    final rowCount = approval.rows.length + approval.matches.length;
    if (rowCount < 1 || rowCount > BankStatementImportService.maxTransactions) {
      return const StatementImportResult(
          error: 'Pilih 1 sampai 500 baris untuk diimpor atau dicocokkan.');
    }
    final newTransactions = <Transaction>[];
    final matchedTransactions = <String, Transaction>{};
    final existing = {for (final tx in current.transactions) tx.id: tx};
    final seenImports = <String>{
      for (final tx in current.transactions)
        if (tx.statementKeyFor(account.id) case final key?) key,
    };
    var netCents = 0;
    var skipped = 0;
    final selections = <({StatementTransactionDraft row, Transaction? match})>[
      for (final match in approval.matches)
        (row: match.draft, match: match.transaction),
      for (final row in approval.rows) (row: row, match: null),
    ];
    for (final (:row, :match) in selections) {
      final key = row.importKey;
      if (row.type == TxType.transfer ||
          row.amount <= 0 ||
          row.note.trim().isEmpty ||
          (key != null && !RegExp(r'^[a-f0-9]{64}$').hasMatch(key))) {
        return const StatementImportResult(
            error: 'Ada mutasi yang tidak valid. Tinjau PDF kembali.');
      }
      final validAmount = BankStatementImportService.parseMoney(row.amount);
      if (validAmount == null || validAmount == 0) {
        return const StatementImportResult(
            error:
                'Nominal mutasi tidak valid. Gunakan paling banyak dua angka desimal.');
      }
      final transactionId =
          key == null ? _uuid.v4() : 'statement_${account.id}_$key';
      if (key != null &&
          (!seenImports.add(key) || existing.containsKey(transactionId))) {
        skipped++;
        continue;
      }
      if (match != null) {
        final live = existing[match.id];
        if (key == null ||
            live == null ||
            matchedTransactions.containsKey(live.id) ||
            !BankStatementImportService.canMatch(row, live, account.id) ||
            !const DeepCollectionEquality()
                .equals(live.toJson(), match.toJson())) {
          return const StatementImportResult(
              error:
                  'Pencocokan sudah berubah atau dipilih dua kali. Buka kembali tinjauan mutasi.');
        }
        matchedTransactions[live.id] = live.copyWith(
          statementMatchKeys:
              Map.unmodifiable({...live.statementMatchKeys, account.id: key}),
        );
        continue;
      }
      final cents = (validAmount * 100).round();
      netCents += row.type == TxType.income ? cents : -cents;
      if (netCents.abs() > 9007199254740991) {
        return const StatementImportResult(
            error:
                'Total nominal mutasi terlalu besar untuk dihitung dengan aman.');
      }
      newTransactions.add(Transaction(
        id: transactionId,
        type: row.type,
        amount: validAmount,
        accountId: account.id,
        category: row.category.trim().isEmpty
            ? 'Mutasi Rekening'
            : row.category.trim(),
        note: row.note.trim(),
        balanceApplied: approval.applyToBalance,
        statementImportKey: row.importKey,
        date: row.date,
      ));
    }
    final difference = netCents / 100;
    if (approval.applyToBalance &&
        newTransactions.isNotEmpty &&
        account.balance + difference < 0) {
      return const StatementImportResult(
          error:
              'Saldo akan menjadi negatif setelah impor. Periksa mutasi dan saldo awal.');
    }
    if (newTransactions.isEmpty && matchedTransactions.isEmpty) {
      return StatementImportResult(skippedCount: skipped);
    }
    var accounts = current.accounts;
    if (approval.applyToBalance && newTransactions.isNotEmpty) {
      accounts = accounts
          .map((a) => a.id == account.id
              ? a.copyWith(balance: a.balance + difference)
              : a)
          .toList();
    }
    await _commit(
        current.copyWith(
          accounts: accounts,
          transactions: [
            ...newTransactions,
            for (final tx in current.transactions)
              matchedTransactions[tx.id] ?? tx,
          ],
        ),
        cardChange: matchedTransactions.isNotEmpty);
    return StatementImportResult(
        importedCount: newTransactions.length,
        matchedCount: matchedTransactions.length,
        skippedCount: skipped);
  }

  /// Perbarui transaksi.
  Future<String?> updateTransaction({
    required String id,
    required TxType type,
    required double amount,
    required String accountId,
    String? toAccountId,
    String category = '',
    String note = '',
    double adminFee = 0,
    DateTime? date,
  }) async {
    final oldTx = _current.transactions.firstWhere((t) => t.id == id);
    if (oldTx.investmentMovement != null) {
      return 'Gunakan riwayat investasi untuk mengoreksi transaksi ini.';
    }
    if (_current.usesArchivedAccount(oldTx)) {
      return 'Aktifkan kembali rekening terkait sebelum mengubah transaksi.';
    }
    if (!_current.activeAccounts.any((a) => a.id == accountId)) {
      return 'Rekening sumber tidak aktif atau tidak ditemukan.';
    }
    if (type == TxType.transfer &&
        (toAccountId == accountId ||
            !_current.activeAccounts.any((a) => a.id == toAccountId))) {
      return 'Pilih rekening tujuan yang aktif dan berbeda dari rekening sumber.';
    }
    final linkedCard = _current.debts
        .where((debt) =>
            debt.id == oldTx.linkedDebtId && debt.cardSettings != null)
        .firstOrNull;
    if (linkedCard != null &&
        (type != TxType.expense ||
            !amount.isFinite ||
            amount <= 0 ||
            (amount > oldTx.amount &&
                amount > linkedCard.remaining + oldTx.amount) ||
            (date != null && !_isPostedCardDate(date)))) {
      return 'Jumlah atau tanggal pembayaran kartu tidak valid.';
    }
    if (oldTx.linkedWishId != null &&
        (type != TxType.expense || amount != oldTx.amount)) {
      return 'Untuk mengoreksi nominal setoran, hapus setoran lalu catat ulang dari Wishlist.';
    }
    if (oldTx.recurringId != null &&
        date != null &&
        !RecurringTransaction.isSameMonth(oldTx.date, date)) {
      return 'Pilih tanggal dalam bulan pencatatan transaksi rutin ini.';
    }
    final target = oldTx.cardInstallment;
    if (linkedCard != null && target != null) {
      final purchase = _targetInstallment(linkedCard.id, target);
      final otherPayments = _current
          .paymentsFor(linkedCard.id)
          .where((tx) => tx.id != id && tx.cardInstallment == target)
          .fold(0.0, (sum, tx) => sum + tx.amount);
      if (purchase == null ||
          amount + otherPayments > purchase.chargeAt(target.index) + 0.000001 ||
          DateUtils.dateOnly(date ?? oldTx.date)
              .isBefore(DateUtils.dateOnly(purchase.bookedOn))) {
        return 'Jumlah atau tanggal pembayaran cicilan tidak valid.';
      }
    }

    // --- 1. Revert old transaction ---
    final removeIds = <String>{id};
    for (final t in _current.transactions) {
      if (t.linkedTransferId == id) removeIds.add(t.id);
    }
    final toRemove =
        _current.transactions.where((t) => removeIds.contains(t.id)).toList();

    var debts = _current.debts;
    if (oldTx.linkedDebtId != null) {
      debts = debts
          .map((d) => d.id == oldTx.linkedDebtId
              ? d.copyWith(remaining: d.remaining + oldTx.amount)
              : d)
          .toList();
    }
    var receivables = _current.receivables;
    if (oldTx.linkedReceivableId != null) {
      receivables = receivables
          .map((r) => r.id == oldTx.linkedReceivableId
              ? r.copyWith(remaining: r.remaining + oldTx.amount)
              : r)
          .toList();
    }

    var accounts = _current.accounts;
    for (final t in toRemove) {
      accounts = _applyTx(accounts, t, reverse: true);
    }

    // --- 2. Apply new transaction ---
    final fee = type == TxType.transfer && adminFee > 0 ? adminFee : 0.0;
    if (oldTx.balanceApplied && type != TxType.income) {
      final source = accounts.firstWhere((a) => a.id == accountId);
      if (amount + fee > source.balance) {
        return 'Saldo ${source.name} tidak cukup. Tersedia ${Fmt.rupiah(source.balance)}.';
      }
    }

    final when = date ?? oldTx.date;
    final newTx = Transaction(
      id: id,
      type: type,
      amount: amount,
      accountId: accountId,
      toAccountId: toAccountId,
      category: category,
      note: note,
      date: when,
      linkedDebtId: oldTx.linkedDebtId,
      cardInstallment: oldTx.cardInstallment,
      isCardPayment: oldTx.isCardPayment,
      linkedReceivableId: oldTx.linkedReceivableId,
      linkedTransferId: oldTx.linkedTransferId,
      linkedWishId: oldTx.linkedWishId,
      recurringId: oldTx.recurringId,
      balanceApplied: oldTx.balanceApplied,
      statementImportKey: oldTx.statementImportKey,
      statementMatchKeys: oldTx.statementMatchKeys,
    );

    final newTxns = <Transaction>[newTx];
    if (fee > 0) {
      newTxns.add(Transaction(
        id: _uuid.v4(),
        type: TxType.expense,
        amount: fee,
        accountId: accountId,
        category: 'Biaya Admin',
        note: note.isEmpty ? 'Admin transfer' : 'Admin: $note',
        linkedTransferId: newTx.id,
        balanceApplied: oldTx.balanceApplied,
        date: when,
      ));
    }

    if (newTx.linkedDebtId != null) {
      debts = debts
          .map((d) => d.id == newTx.linkedDebtId
              ? d.copyWith(remaining: d.remaining - newTx.amount)
              : d)
          .toList();
    }
    if (newTx.linkedReceivableId != null) {
      receivables = receivables
          .map((r) => r.id == newTx.linkedReceivableId
              ? r.copyWith(remaining: r.remaining - newTx.amount)
              : r)
          .toList();
    }

    for (final t in newTxns) {
      accounts = _applyTx(accounts, t);
    }

    final remainingTxns =
        _current.transactions.where((t) => !removeIds.contains(t.id)).toList();
    final allTxns = [...newTxns, ...remainingTxns]
      ..sort((a, b) => b.date.compareTo(a.date));

    await _commit(
        _current.copyWith(
          transactions: allTxns,
          accounts: accounts,
          debts: debts,
          receivables: receivables,
        ),
        cardChange: linkedCard != null);
    return null;
  }

  /// An old savings row can reduce wishlist progress only after the user
  /// explicitly identifies its destination.
  List<WishlistItem> legacyWishlistMatches(Transaction tx) {
    final note = tx.note.trim().toLowerCase();
    if (tx.linkedWishId != null ||
        tx.recurringId != null ||
        tx.isCardPayment ||
        tx.investmentMovement != null ||
        tx.type != TxType.expense ||
        !tx.balanceApplied ||
        tx.category.trim().toLowerCase() != 'nabung' ||
        tx.linkedDebtId != null ||
        tx.linkedReceivableId != null ||
        tx.linkedTransferId != null ||
        note.isEmpty ||
        !tx.amount.isFinite ||
        tx.amount <= 0) {
      return const [];
    }
    return _current.wishlist
        .where((wish) =>
            wish.name.trim().toLowerCase() == note &&
            wish.savedAmount >= tx.amount &&
            !tx.date.isBefore(wish.createdAt))
        .toList();
  }

  /// Hapus transaksi dan kembalikan dampaknya ke saldo akun.
  /// Jika transaksi adalah pembayaran utang / penerimaan piutang,
  /// sisa utang / piutang dipulihkan. Jika transaksi adalah transfer yang
  /// punya biaya admin, transaksi admin tertaut ikut terhapus (cascade).
  Future<void> deleteTransaction(String id, {String? legacyWishId}) async {
    final tx = _current.transactions.firstWhere((t) => t.id == id);
    if (_current.usesArchivedAccount(tx)) {
      throw StateError(
          'Aktifkan kembali rekening terkait sebelum menghapus transaksi.');
    }
    if (tx.investmentMovement case final movement?) {
      if (movement.kind == InvestmentMovementKind.depositInterest) {
        throw StateError('Koreksi bunga dari rincian transaksi deposito.');
      }
      if (movement.kind == InvestmentMovementKind.depositPayout) {
        throw StateError(
            'Batalkan pencairan dari detail deposito terlebih dahulu.');
      }
      await _undoStockTrade(tx, movement);
      return;
    }
    final linkedToCard = _current.debts
        .any((debt) => debt.id == tx.linkedDebtId && debt.cardSettings != null);

    // Kumpulkan transaksi yang akan dihapus: transaksi ini + biaya admin
    // tertaut (jika transfer). Biaya admin tak bisa berdiri sendiri.
    final removeIds = <String>{id};
    for (final t in _current.transactions) {
      if (t.linkedTransferId == id) removeIds.add(t.id);
    }
    final toRemove =
        _current.transactions.where((t) => removeIds.contains(t.id)).toList();
    final transactions =
        _current.transactions.where((t) => !removeIds.contains(t.id)).toList();

    // Pulihkan sisa utang bila ini transaksi pembayaran utang.
    var debts = _current.debts;
    if (tx.linkedDebtId != null) {
      debts = debts
          .map((d) => d.id == tx.linkedDebtId
              ? d.copyWith(remaining: d.remaining + tx.amount)
              : d)
          .toList();
    }

    // Pulihkan sisa piutang bila ini transaksi penerimaan piutang.
    var receivables = _current.receivables;
    if (tx.linkedReceivableId != null) {
      receivables = receivables
          .map((r) => r.id == tx.linkedReceivableId
              ? r.copyWith(remaining: r.remaining + tx.amount)
              : r)
          .toList();
    }

    var accounts = _current.accounts;
    for (final t in toRemove) {
      accounts = _applyTx(accounts, t, reverse: true);
    }

    if (legacyWishId != null &&
        !legacyWishlistMatches(tx).any((wish) => wish.id == legacyWishId)) {
      throw StateError('Tautan setoran lama sudah berubah. Periksa lagi.');
    }
    final wishId = tx.linkedWishId ?? legacyWishId;
    final wishlist = [
      for (final wish in _current.wishlist)
        if (wish.id == wishId)
          _reverseWishContribution(wish, tx.amount)
        else
          wish,
    ];

    await _commit(
        _current.copyWith(
          transactions: transactions,
          accounts: accounts,
          debts: debts,
          receivables: receivables,
          wishlist: wishlist,
        ),
        cardChange: linkedToCard,
        linkedChange: wishId != null || tx.recurringId != null);
  }

  // ---------------------------------------------------------------------------
  // Investasi
  // ---------------------------------------------------------------------------

  Future<void> addInvestment({
    required String name,
    required InvestmentType type,
    required double quantity,
    required double buyPrice,
    required double currentPrice,
    String ticker = '',
    DepositTerms? deposit,
  }) async {
    _validateDeposit(type, quantity, buyPrice, deposit);
    final inv = Investment(
      id: _uuid.v4(),
      name: name,
      type: type,
      quantity: quantity,
      buyPrice: buyPrice,
      currentPrice: currentPrice,
      ticker: ticker,
      deposit: deposit,
      updatedAt: DateTime.now(),
    );
    await _commit(_current.copyWith(
      investments: [..._current.investments, inv],
    ));
  }

  Future<void> updateInvestment(Investment investment) async {
    final previous = _current.investments
        .firstWhereOrNull((item) => item.id == investment.id);
    if (previous?.isRedeemed == true) {
      throw StateError('Deposito ini sudah dicairkan.');
    }
    final previousDeposit = previous?.deposit;
    if (previousDeposit != null &&
        previousDeposit.events.isNotEmpty &&
        (investment.deposit == null ||
            investment.buyPrice != previous!.buyPrice ||
            investment.deposit!.startDate != previousDeposit.startDate ||
            investment.deposit!.maturityDate != previousDeposit.maturityDate ||
            !const DeepCollectionEquality().equals(
              investment.deposit!.events
                  .map((event) => event.toJson())
                  .toList(),
              previousDeposit.events.map((event) => event.toJson()).toList(),
            ))) {
      throw StateError(
          'Jadwal deposito sudah berjalan. Buka ulang detail untuk melanjutkan.');
    }
    if (previous != null &&
        _hasInvestmentHistory(investment.id) &&
        (previous.type != investment.type ||
            previous.quantity != investment.quantity ||
            previous.buyPrice != investment.buyPrice)) {
      throw StateError(
          'Gunakan transaksi saham untuk mengubah jumlah atau modal.');
    }
    _validateDeposit(investment.type, investment.quantity, investment.buyPrice,
        investment.deposit);
    final investments = _current.investments
        .map((i) => i.id == investment.id ? investment : i)
        .toList();
    await _commit(_current.copyWith(investments: investments));
  }

  void _validateDeposit(InvestmentType type, double quantity, double principal,
      DepositTerms? terms) {
    if (type == InvestmentType.deposit &&
        (terms?.isValid != true ||
            quantity != 1 ||
            !principal.isFinite ||
            principal <= 0)) {
      throw ArgumentError('Periksa pokok, bunga, pajak, dan tanggal deposito.');
    }
    if (terms != null &&
        (terms.renewalMode == DepositRenewalMode.nonAro ||
            terms.renewalMode == DepositRenewalMode.aro) &&
        !_current.activeAccounts
            .any((account) => account.id == terms.payoutAccountId)) {
      throw ArgumentError('Pilih rekening aktif untuk menerima dana deposito.');
    }
  }

  /// Perbarui harga sekarang sebuah investasi dari sumber online.
  /// Mengembalikan `null` jika berhasil, atau pesan error bila gagal.
  Future<String?> refreshPrice(
      String investmentId, AppLocalizations l10n) async {
    final match = _current.investments.where((i) => i.id == investmentId);
    if (match.isEmpty) return 'Investasi tidak ditemukan.';
    final inv = match.first;

    final service = ref.read(priceServiceProvider);
    final result = await service.fetch(inv, l10n);
    if (!result.ok) return result.error;

    await updateInvestment(inv.copyWith(
      currentPrice: result.price,
      updatedAt: DateTime.now(),
    ));
    return null;
  }

  /// Perbarui harga semua investasi yang mendukung harga otomatis sekaligus.
  ///
  /// Mengambil harga secara paralel lalu menyimpan dalam satu commit agar
  /// efisien (hanya satu tulisan storage). Mengembalikan ringkasan jumlah yang
  /// berhasil diperbarui, gagal, dan total yang dicoba.
  Future<({int updated, int failed, int total})> refreshAllPrices(
      AppLocalizations l10n) async {
    final service = ref.read(priceServiceProvider);
    final targets = _current.investments
        .where(
            (i) => i.ticker.trim().isNotEmpty && service.supportsAuto(i.type))
        .toList();
    if (targets.isEmpty) return (updated: 0, failed: 0, total: 0);

    final results = await Future.wait(
      targets
          .map((i) async => (id: i.id, result: await service.fetch(i, l10n))),
    );

    final priceById = <String, double>{};
    var failed = 0;
    for (final r in results) {
      if (r.result.ok) {
        priceById[r.id] = r.result.price;
      } else {
        failed++;
      }
    }

    if (priceById.isNotEmpty) {
      final now = DateTime.now();
      final investments = _current.investments
          .map((i) => priceById.containsKey(i.id)
              ? i.copyWith(currentPrice: priceById[i.id]!, updatedAt: now)
              : i)
          .toList();
      await _commit(_current.copyWith(investments: investments));
    }

    return (updated: priceById.length, failed: failed, total: targets.length);
  }

  Future<void> deleteInvestment(String id) async {
    final item = _current.investments.firstWhereOrNull((item) => item.id == id);
    if (_hasInvestmentHistory(id) ||
        (item?.deposit?.events.isNotEmpty ?? false)) {
      throw StateError('Investasi memiliki riwayat transaksi yang tertaut.');
    }
    final investments = _current.investments.where((i) => i.id != id).toList();
    await _commit(_current.copyWith(investments: investments));
  }

  bool _hasInvestmentHistory(String id) => _current.transactions
      .any((tx) => tx.investmentMovement?.investmentId == id);

  /// Record each due period once, using its scheduled date and a stable ID.
  Future<int> processDueDeposits({DateTime? now}) async {
    final session = _session;
    if (_depositProcessingSession == session ||
        !_inSession(session) ||
        _refreshing ||
        _staging > 0 ||
        state is! AsyncData<AppState> ||
        state.isLoading ||
        ref.read(syncStatusProvider).phase == SyncPhase.loading ||
        ref.read(syncStatusProvider).conflict) {
      return 0;
    }
    final jakarta = DateTime.now().toUtc().add(const Duration(hours: 7));
    final today = DateUtils.dateOnly(now ?? jakarta);
    _depositProcessingSession = session;
    var processed = 0;
    try {
      final ids = _current.investments.map((item) => item.id).toList();
      for (final id in ids) {
        while (_inSession(session)) {
          final current = _current;
          final item =
              current.investments.firstWhereOrNull((asset) => asset.id == id);
          final terms = item?.deposit;
          final due = terms?.nextEventDate;
          if (item == null ||
              !item.cost.isFinite ||
              item.cost <= 0 ||
              terms == null ||
              !terms.isValid ||
              due == null ||
              due.isAfter(today) ||
              _refreshing ||
              ref.read(syncStatusProvider).conflict) {
            break;
          }
          final updated = _recordDepositEvent(current, item, terms, due);
          if (updated == null) break;
          await _commit(updated, linkedChange: true);
          processed++;
        }
      }
      return processed;
    } finally {
      if (_depositProcessingSession == session) {
        _depositProcessingSession = null;
      }
    }
  }

  AppState? _recordDepositEvent(
      AppState current, Investment item, DepositTerms terms, DateTime due) {
    final mode = terms.renewalMode!;
    final paidOut = mode == DepositRenewalMode.nonAro;
    final compounds = mode == DepositRenewalMode.aroPlus;
    final accountId = terms.payoutAccountId;
    if (!compounds &&
        !current.activeAccounts.any((account) => account.id == accountId)) {
      return null;
    }
    final interest = terms.interestDue(item.cost, due);
    final receipt = paidOut ? item.cost + interest : interest;
    if (!receipt.isFinite || interest < 0) return null;
    final atMaturity = DateUtils.isSameDay(due, terms.maturityDate);
    final id = _uuid.v5(Namespace.url.value,
        'moneywork:deposit:${item.id}:${due.year}-${due.month}-${due.day}');
    if (current.transactions.any((tx) => tx.id == id)) return null;

    Transaction? tx;
    Transaction? matched;
    if (!compounds && receipt > 0) {
      final candidates = current.transactions
          .where((candidate) =>
              matchesDepositPayout(candidate, accountId!, due, receipt) &&
              _describesDepositReceipt(candidate, item.name))
          .take(2)
          .toList();
      if (candidates.length > 1) return null;
      matched = candidates.firstOrNull;
      final movement = InvestmentMovement(
        kind: paidOut
            ? InvestmentMovementKind.depositPayout
            : InvestmentMovementKind.depositInterest,
        investmentId: item.id,
        grossAmount: paidOut ? item.cost : 0,
        realizedResult: interest,
        isEstimated: matched == null,
        matchedExisting: matched != null,
      );
      tx = matched?.copyWith(investmentMovement: movement) ??
          Transaction(
            id: id,
            type: TxType.income,
            accountId: accountId!,
            amount: receipt,
            category: paidOut ? 'Pencairan Deposito' : 'Bunga Deposito',
            note: item.name,
            date: due,
            investmentMovement: movement,
          );
    }

    final principal = compounds ? item.cost + interest : item.cost;
    final DepositTerms nextTerms;
    if (paidOut) {
      nextTerms = terms.withPayout(DepositPayout(
          transactionId: tx!.id,
          date: due,
          amount: receipt,
          isEstimated: matched == null));
    } else {
      final event = DepositEvent(
        date: due,
        kind: atMaturity ? DepositEventKind.renewal : DepositEventKind.interest,
        interest: interest,
        principalBefore: item.cost,
        principalAfter: principal,
        transactionId: tx?.id,
        isEstimated: matched == null,
      );
      nextTerms = terms.copyWith(
        events: List.unmodifiable([...terms.events, event]),
        startDate: atMaturity ? due : null,
        maturityDate: atMaturity ? terms.followingMaturity() : null,
        renewalDay: terms.anchorDay,
      );
    }
    final next = item.copyWith(
      buyPrice: principal,
      currentPrice: principal + nextTerms.interestDue(principal, due),
      deposit: nextTerms,
      updatedAt: due,
    );
    return current.copyWith(
      investments: [
        for (final asset in current.investments)
          asset.id == item.id ? next : asset
      ],
      accounts: tx != null && matched == null
          ? _applyTx(current.accounts, tx)
          : current.accounts,
      transactions: tx == null
          ? current.transactions
          : [
              tx,
              ...current.transactions
                  .where((existing) => existing.id != tx!.id),
            ],
    );
  }

  static bool _describesDepositReceipt(Transaction transaction, String name) {
    final note = transaction.note.trim().toLowerCase();
    return note == name.trim().toLowerCase() ||
        '$note ${transaction.category.toLowerCase()}'.contains('deposit');
  }

  void _requireInvestmentReversalBalance(Transaction tx) {
    final account = _current.activeAccounts
        .firstWhereOrNull((item) => item.id == tx.accountId);
    if (account == null) {
      throw StateError('Aktifkan rekening terlebih dahulu.');
    }
    if (tx.balanceApplied &&
        tx.type == TxType.income &&
        (account.balance - tx.amount) < -0.000001) {
      throw StateError(
          'Saldo rekening tidak cukup untuk membatalkan transaksi.');
    }
  }

  Future<void> _undoStockTrade(
      Transaction tx, InvestmentMovement movement) async {
    final current = _current;
    final id = movement.investmentId;
    final latest = current.transactions.firstWhereOrNull(
        (item) => item.investmentMovement?.investmentId == id);
    final position =
        current.investments.firstWhereOrNull((item) => item.id == id);
    if (latest?.id != tx.id ||
        (position?.quantity ?? 0) != movement.remainingShares ||
        (position != null && position.buyPrice != movement.remainingUnitCost)) {
      throw StateError(
          'Batalkan transaksi saham terbaru untuk posisi ini terlebih dahulu.');
    }
    _requireInvestmentReversalBalance(tx);
    final previous = movement.previousPosition;
    final restored = previous != null &&
            position != null &&
            position.updatedAt.isAfter(tx.date)
        ? position.copyWith(
            quantity: previous.quantity, buyPrice: previous.buyPrice)
        : previous;
    final investments = [
      for (final item in current.investments)
        if (item.id != id) item else if (restored != null) restored,
      if (position == null && restored != null) restored,
    ];
    await _commit(
        current.copyWith(
          investments: investments,
          accounts: _applyTx(current.accounts, tx, reverse: true),
          transactions:
              current.transactions.where((item) => item.id != tx.id).toList(),
        ),
        linkedChange: true);
  }

  /// Finalize a deposit using the net amount actually received from the bank.
  /// An existing transaction may be linked when it already records the payout.
  /// Early withdrawals without interest must equal the current term's principal.
  Future<String?> redeemDeposit({
    required String investmentId,
    required String accountId,
    required DateTime date,
    required double amount,
    bool includeEarlyInterest = true,
    String? existingTransactionId,
  }) async {
    final current = _current;
    final investment =
        current.investments.firstWhereOrNull((item) => item.id == investmentId);
    final terms = investment?.deposit;
    if (investment == null || terms == null || investment.isRedeemed) {
      return 'Deposito sudah dicairkan atau tidak ditemukan.';
    }
    final day = DateUtils.dateOnly(date);
    if (day.isBefore(DateUtils.dateOnly(terms.startDate)) ||
        day.isAfter(DateUtils.dateOnly(DateTime.now())) ||
        !amount.isFinite ||
        amount <= 0) {
      return 'Periksa tanggal dan jumlah pencairan.';
    }
    if (terms.isBeforeMaturity(day) &&
        !includeEarlyInterest &&
        amount != investment.cost) {
      return 'Nominal pencairan tanpa bunga harus sama dengan pokok pada '
          'penempatan terakhir. Buka kembali pencairan untuk memuat pokok terbaru.';
    }
    final existing = current.transactions
        .firstWhereOrNull((tx) => tx.id == existingTransactionId);
    if (existingTransactionId != null &&
        (existing == null ||
            !matchesDepositPayout(existing, accountId, day, amount))) {
      return 'Transaksi pencairan sudah berubah. Pilih kembali dari riwayat.';
    }
    if (!current.activeAccounts.any((account) => account.id == accountId)) {
      return 'Rekening tujuan tidak aktif atau tidak ditemukan.';
    }
    final movement = InvestmentMovement(
      kind: InvestmentMovementKind.depositPayout,
      investmentId: investmentId,
      grossAmount: investment.cost,
      realizedResult: amount - investment.cost,
      matchedExisting: existing != null,
    );
    final tx = existing?.copyWith(investmentMovement: movement) ??
        Transaction(
          id: _uuid.v4(),
          type: TxType.income,
          amount: amount,
          accountId: accountId,
          category: 'Pencairan Deposito',
          note: investment.name,
          date: day,
          investmentMovement: movement,
        );
    final redeemed = investment.copyWith(
      deposit: terms.withPayout(
          DepositPayout(transactionId: tx.id, date: day, amount: amount)),
      updatedAt: DateTime.now(),
    );
    await _commit(
        current.copyWith(
          investments: [
            for (final item in current.investments)
              item.id == investmentId ? redeemed : item,
          ],
          accounts: existing == null
              ? _applyTx(current.accounts, tx)
              : current.accounts,
          transactions: [
            tx,
            ...current.transactions.where((item) => item.id != tx.id)
          ],
        ),
        linkedChange: true);
    return null;
  }

  static bool matchesDepositPayout(
          Transaction tx, String accountId, DateTime date, double amount) =>
      tx.type == TxType.income &&
      tx.accountId == accountId &&
      tx.amount == amount &&
      DateUtils.isSameDay(tx.date, date) &&
      tx.investmentMovement == null &&
      tx.linkedDebtId == null &&
      tx.linkedReceivableId == null &&
      tx.linkedWishId == null &&
      !tx.isCardPayment &&
      tx.recurringId == null;

  /// Reconcile the estimated payment with the amount in the bank statement.
  Future<String?> correctDepositReceipt(String txId, double amount) async {
    final current = _current;
    final tx = current.transactions.firstWhereOrNull((item) => item.id == txId);
    final movement = tx?.investmentMovement;
    if (tx == null ||
        movement == null ||
        !movement.kind.isDeposit ||
        !movement.isEstimated) {
      return 'Penerimaan deposito ini sudah dikoreksi atau tidak ditemukan.';
    }
    if (!amount.isFinite || amount <= 0) {
      return 'Periksa nominal dana yang diterima.';
    }
    final asset = current.investments
        .firstWhereOrNull((item) => item.id == movement.investmentId);
    final terms = asset?.deposit;
    if (asset == null || terms == null) return 'Deposito tidak ditemukan.';
    final account = current.activeAccounts
        .firstWhereOrNull((item) => item.id == tx.accountId);
    if (account == null) {
      return 'Aktifkan kembali rekening tujuan terlebih dahulu.';
    }
    if (tx.balanceApplied &&
        account.balance + (amount - tx.amount) < -0.000001) {
      return 'Saldo rekening tidak cukup untuk mengoreksi penerimaan.';
    }
    final payout = terms.payout;
    final inDepositHistory =
        movement.kind == InvestmentMovementKind.depositPayout
            ? payout?.transactionId == tx.id
            : terms.events.any((event) => event.transactionId == tx.id);
    if (!inDepositHistory) {
      return 'Riwayat penerimaan deposito sudah berubah.';
    }
    final result = amount - movement.grossAmount;
    final updated = tx.copyWith(
      amount: amount,
      investmentMovement: InvestmentMovement(
        kind: movement.kind,
        investmentId: movement.investmentId,
        grossAmount: movement.grossAmount,
        realizedResult: result,
        matchedExisting: movement.matchedExisting,
      ),
    );
    final nextTerms = payout?.transactionId == tx.id
        ? terms.withPayout(payout!.copyWith(amount: amount, isEstimated: false))
        : terms.copyWith(
            events: List.unmodifiable([
            for (final event in terms.events)
              event.transactionId == tx.id
                  ? event.copyWith(interest: result, isEstimated: false)
                  : event,
          ]));
    final accounts =
        _applyTx(_applyTx(current.accounts, tx, reverse: true), updated);
    await _commit(
        current.copyWith(
          accounts: accounts,
          investments: [
            for (final item in current.investments)
              item.id == asset.id ? item.copyWith(deposit: nextTerms) : item
          ],
          transactions: [
            for (final item in current.transactions)
              item.id == tx.id ? updated : item
          ],
        ),
        linkedChange: true);
    return null;
  }

  Future<void> undoDepositPayout(String id) async {
    final investment =
        _current.investments.firstWhereOrNull((item) => item.id == id);
    final tx = _current.transactions.firstWhereOrNull(
        (item) => item.id == investment?.deposit?.payout?.transactionId);
    if (tx == null ||
        investment == null ||
        tx.investmentMovement?.investmentId != investment.id ||
        tx.investmentMovement?.kind != InvestmentMovementKind.depositPayout) {
      throw StateError('Riwayat pencairan deposito tidak ditemukan.');
    }
    final current = _current;
    final matched = tx.investmentMovement!.matchedExisting;
    if (!matched) _requireInvestmentReversalBalance(tx);
    final terms = investment.deposit!;
    // A manually undone Non-ARO payout must not immediately post again.
    final nextTerms = terms.copyWith(
        clearPayout: true,
        clearRenewalMode: terms.renewalMode == DepositRenewalMode.nonAro);
    await _commit(
        current.copyWith(
          investments: [
            for (final item in current.investments)
              if (item.id == id) item.copyWith(deposit: nextTerms) else item,
          ],
          accounts: matched
              ? current.accounts
              : _applyTx(current.accounts, tx, reverse: true),
          transactions: [
            for (final item in current.transactions)
              if (item.id != tx.id)
                item
              else if (matched)
                item.copyWith(clearInvestmentMovement: true),
          ],
        ),
        linkedChange: true);
  }

  /// Beli saham dari RDN: kas RDN berkurang, lot bertambah, harga beli
  /// rata-rata dihitung ulang (weighted average). Jika [investmentId] null,
  /// membuat posisi saham baru.
  ///
  /// [lots] dalam lot (1 lot = 100 lembar). [pricePerShare] harga per lembar.
  /// Mengembalikan `null` bila berhasil, atau pesan error.
  Future<String?> buyStock({
    String? investmentId,
    String? name,
    String ticker = '',
    required String rdnAccountId,
    required double lots,
    required double pricePerShare,
    double brokerFee = 0,
  }) async {
    if (!lots.isFinite ||
        !pricePerShare.isFinite ||
        lots <= 0 ||
        pricePerShare <= 0) {
      return 'Jumlah lot dan harga harus lebih dari nol.';
    }
    final shares = lots * sharesPerLot;
    final gross = shares * pricePerShare;
    final cost = gross + brokerFee;
    if (!cost.isFinite || !brokerFee.isFinite || brokerFee < 0) {
      return 'Biaya broker tidak valid.';
    }

    final accMatch = _current.activeAccounts
        .where((a) => a.id == rdnAccountId && a.type == AccountType.rdn);
    if (accMatch.isEmpty) return 'Rekening RDN tidak ditemukan.';
    final account = accMatch.first;
    if (cost > account.balance) {
      return 'Saldo ${account.name} tidak cukup '
          '(butuh ${Fmt.rupiah(cost)}, tersedia ${Fmt.rupiah(account.balance)}).';
    }

    final now = DateTime.now();
    final previous = _current.investments.firstWhereOrNull(
        (item) => item.id == investmentId && item.type == InvestmentType.stock);
    if (investmentId != null && previous == null) {
      return 'Saham tidak ditemukan.';
    }
    final quantity = (previous?.quantity ?? 0) + shares;
    final average = ((previous?.cost ?? 0) + cost) / quantity;
    final tradeName = (name ?? '').trim();
    final tradeTicker = ticker.trim();
    final position = previous?.copyWith(
          quantity: quantity,
          buyPrice: average,
          currentPrice: pricePerShare,
          updatedAt: now,
        ) ??
        Investment(
          id: _uuid.v4(),
          name: tradeName.isNotEmpty
              ? tradeName
              : (tradeTicker.isNotEmpty ? tradeTicker : 'Saham'),
          type: InvestmentType.stock,
          quantity: quantity,
          buyPrice: average,
          currentPrice: pricePerShare,
          ticker: tradeTicker,
          updatedAt: now,
        );
    final investments = [
      for (final item in _current.investments)
        item.id == position.id ? position : item,
      if (previous == null) position,
    ];

    final tx = Transaction(
      id: _uuid.v4(),
      type: TxType.expense,
      amount: cost,
      accountId: rdnAccountId,
      category: 'Beli Saham',
      note:
          '${position.name} ${Fmt.number(lots)} lot @ ${Fmt.rupiah(pricePerShare)}',
      date: now,
      investmentMovement: InvestmentMovement(
        kind: InvestmentMovementKind.stockBuy,
        investmentId: position.id,
        grossAmount: gross,
        fee: brokerFee,
        previousPosition: previous,
        remainingShares: quantity,
        remainingUnitCost: average,
      ),
    );

    await _commit(
        _current.copyWith(
          investments: investments,
          transactions: [tx, ..._current.transactions],
          accounts: _applyTx(_current.accounts, tx),
        ),
        linkedChange: true);
    return null;
  }

  /// Jual saham ke RDN: lot berkurang, uang masuk ke RDN. Jika seluruh lot
  /// terjual, posisi saham dihapus. Harga beli rata-rata tidak berubah saat jual.
  ///
  /// Mengembalikan `null` bila berhasil, atau pesan error.
  Future<String?> sellStock({
    required String investmentId,
    required String rdnAccountId,
    required double lots,
    required double pricePerShare,
    double brokerFee = 0,
  }) async {
    if (!lots.isFinite ||
        !pricePerShare.isFinite ||
        lots <= 0 ||
        pricePerShare <= 0) {
      return 'Jumlah lot dan harga harus lebih dari nol.';
    }
    final invMatch = _current.investments
        .where((i) => i.id == investmentId && i.type == InvestmentType.stock);
    if (invMatch.isEmpty) return 'Saham tidak ditemukan.';
    final inv = invMatch.first;

    final accMatch = _current.activeAccounts
        .where((a) => a.id == rdnAccountId && a.type == AccountType.rdn);
    if (accMatch.isEmpty) return 'Rekening RDN tidak ditemukan.';

    final shares = lots * sharesPerLot;
    if (shares > inv.quantity) {
      return 'Lot melebihi kepemilikan (${Fmt.number(inv.lots)} lot).';
    }
    final gross = shares * pricePerShare;
    final proceeds = gross - brokerFee;
    if (!proceeds.isFinite ||
        !brokerFee.isFinite ||
        brokerFee < 0 ||
        proceeds <= 0) {
      return 'Biaya broker harus lebih kecil dari nilai jual.';
    }
    final remainingQty = inv.quantity - shares;

    final investments = remainingQty <= 0
        ? _current.investments.where((i) => i.id != investmentId).toList()
        : _current.investments
            .map((i) => i.id == investmentId
                ? i.copyWith(
                    quantity: remainingQty,
                    currentPrice: pricePerShare,
                    updatedAt: DateTime.now())
                : i)
            .toList();

    final tx = Transaction(
      id: _uuid.v4(),
      type: TxType.income,
      amount: proceeds,
      accountId: rdnAccountId,
      category: 'Jual Saham',
      note:
          '${inv.name} ${Fmt.number(lots)} lot @ ${Fmt.rupiah(pricePerShare)}',
      date: DateTime.now(),
      investmentMovement: InvestmentMovement(
        kind: InvestmentMovementKind.stockSell,
        investmentId: inv.id,
        grossAmount: gross,
        fee: brokerFee,
        realizedResult: proceeds - shares * inv.buyPrice,
        previousPosition: inv,
        remainingShares: remainingQty,
        remainingUnitCost: inv.buyPrice,
      ),
    );

    await _commit(
        _current.copyWith(
          investments: investments,
          transactions: [tx, ..._current.transactions],
          accounts: _applyTx(_current.accounts, tx),
        ),
        linkedChange: true);
    return null;
  }

  // ---------------------------------------------------------------------------
  // Utang
  // ---------------------------------------------------------------------------

  Future<void> addDebt({
    required String name,
    required DebtType type,
    required double remaining,
    double monthlyPayment = 0,
    DateTime? dueDate,
  }) async {
    final debt = Debt(
      id: _uuid.v4(),
      name: name,
      type: type,
      remaining: remaining,
      monthlyPayment: monthlyPayment,
      dueDate: dueDate,
      createdAt: DateTime.now(),
    );
    await _commit(_current.copyWith(debts: [..._current.debts, debt]));
  }

  Future<void> updateDebt(Debt debt) async {
    if (_managedCard(debt.id) != null) {
      throw StateError('Ubah kartu melalui tab Kartu Kredit.');
    }
    final debts =
        _current.debts.map((d) => d.id == debt.id ? debt : d).toList();
    await _commit(_current.copyWith(debts: debts));
  }

  Future<void> deleteDebt(String id) async {
    final cardChange = _managedCard(id) != null;
    if (cardChange && _current.hasCreditCardHistory(id)) {
      throw StateError('Kartu masih memiliki riwayat transaksi.');
    }
    final debts = _current.debts.where((d) => d.id != id).toList();
    await _commit(_current.copyWith(debts: debts), cardChange: cardChange);
  }

  Future<bool> deleteCreditCardGroup(Debt confirmedGroup) async {
    final id = confirmedGroup.id;
    if (!identical(_managedCard(id), confirmedGroup)) return false;

    final current = _current;
    final purchaseIds = current.purchasesFor(id).map((item) => item.id).toSet();
    final next = current.copyWith(
      debts: current.debts.where((debt) => debt.id != id).toList(),
      cardPurchases: current.cardPurchases
          .where((purchase) => purchase.cardId != id)
          .toList(),
      receivables: [
        for (final receivable in current.receivables)
          if (purchaseIds.contains(receivable.linkedCardPurchaseId))
            receivable.copyWith(clearLinkedCardPurchase: true)
          else
            receivable,
      ],
      transactions: [
        for (final transaction in current.transactions)
          if (transaction.linkedDebtId == id)
            transaction.copyWith(clearLinkedDebtId: true, isCardPayment: true)
          else
            transaction,
      ],
    );
    final storage = _storage;
    if (storage is FirestoreStorage) storage.validateAtomicSave(next);
    await _commit(next, cardChange: true);
    return true;
  }

  /// Bayar utang dari sebuah rekening.
  ///
  /// Dalam satu langkah: saldo rekening berkurang, sisa utang berkurang, dan
  /// transaksi pengeluaran tercatat (tertaut ke utang lewat [Transaction.linkedDebtId]).
  /// Mengembalikan `null` bila berhasil, atau pesan error.
  Future<String?> payDebt({
    required String debtId,
    required String accountId,
    required double amount,
    DateTime? date,
    CardInstallmentTarget? installment,
  }) async {
    if (!amount.isFinite || amount <= 0) {
      return 'Masukkan jumlah pembayaran yang valid.';
    }

    final debtMatch = _current.debts.where((d) => d.id == debtId);
    if (debtMatch.isEmpty) return 'Utang tidak ditemukan.';
    final debt = debtMatch.first;
    final booked = date ?? DateTime.now();
    if (debt.cardSettings != null && date != null && !_isPostedCardDate(date)) {
      return 'Tanggal pembayaran belum terjadi.';
    }

    final accMatch = _current.activeAccounts.where((a) => a.id == accountId);
    if (accMatch.isEmpty) return 'Rekening tidak ditemukan.';
    final account = accMatch.first;

    if (amount > debt.remaining) {
      return 'Jumlah melebihi sisa utang (${Fmt.rupiah(debt.remaining)}).';
    }
    if (installment != null) {
      final settings = debt.cardSettings;
      final purchase = _targetInstallment(debtId, installment);
      if (settings == null ||
          purchase == null ||
          DateUtils.dateOnly(booked)
              .isBefore(DateUtils.dateOnly(purchase.bookedOn))) {
        return 'Cicilan tidak ditemukan atau tanggal pembayaran tidak valid.';
      }
      final billing = CardBilling(
          settings, _current.purchasesFor(debtId), debt.remaining,
          payments: _current.paymentsFor(debtId));
      final remaining = billing.unpaidInstallment(purchase, installment.index);
      if (amount > remaining + 0.000001) {
        return 'Jumlah melebihi sisa cicilan ini (${Fmt.rupiah(remaining)}).';
      }
    }
    if (amount > account.balance) {
      return 'Saldo ${account.name} tidak cukup. '
          'Tersedia ${Fmt.rupiah(account.balance)}.';
    }

    final tx = Transaction(
      id: _uuid.v4(),
      type: TxType.expense,
      amount: amount,
      accountId: accountId,
      category: 'Bayar Utang',
      note: debt.name,
      linkedDebtId: debtId,
      cardInstallment: installment,
      isCardPayment: debt.cardSettings != null,
      date: booked,
    );

    final debts = _current.debts
        .map((d) =>
            d.id == debtId ? d.copyWith(remaining: d.remaining - amount) : d)
        .toList();

    await _commit(
        _current.copyWith(
          transactions: [tx, ..._current.transactions],
          accounts: _applyTx(_current.accounts, tx),
          debts: debts,
        ),
        cardChange: debt.cardSettings != null);
    return null;
  }

  Debt? _managedCard(String id) => _current.debts
      .where((debt) => debt.id == id && debt.cardSettings != null)
      .firstOrNull;

  CardPurchase? _targetInstallment(
          String cardId, CardInstallmentTarget target) =>
      _current.purchasesFor(cardId).firstWhereOrNull((purchase) =>
          purchase.id == target.purchaseId &&
          purchase.isInstallment &&
          target.index >= 0 &&
          target.index < purchase.installments);

  bool _isPostedCardDate(DateTime date) {
    final now = DateTime.now();
    return date.year >= 1900 &&
        date.isBefore(DateTime(now.year, now.month, now.day + 1));
  }

  Future<String?> configureCreditCard({
    String? id,
    required String name,
    required double limit,
    required int closingDay,
    required int dueDay,
    double openingBalance = 0,
    DateTime? openingDueMonth,
    CardIdentity? firstCard,
  }) async {
    final existing = _current.debts.where((debt) => debt.id == id).firstOrNull;
    if (id != null && existing?.type != DebtType.creditCard) {
      return 'Kartu kredit tidak ditemukan.';
    }
    if (name.trim().isEmpty ||
        name.trim().length > 100 ||
        !limit.isFinite ||
        limit <= 0 ||
        closingDay < 1 ||
        closingDay > 31 ||
        dueDay < 1 ||
        dueDay > 31 ||
        !openingBalance.isFinite ||
        openingBalance < 0) {
      return 'Periksa limit, saldo awal, dan jadwal kartu.';
    }
    final previous = existing?.cardSettings;
    if (firstCard != null &&
        (existing != null || !_validCardIdentity(firstCard))) {
      return 'Periksa nama dan empat digit terakhir kartu.';
    }
    final balance = existing?.remaining ?? openingBalance;
    final now = DateTime.now();
    final card = (existing ??
            Debt(
              id: _uuid.v4(),
              name: name.trim(),
              type: DebtType.creditCard,
              remaining: balance,
              createdAt: now,
            ))
        .copyWith(
      name: name.trim(),
      monthlyPayment: 0,
      clearDueDate: true,
      cardSettings: CreditCardSettings(
        limit: limit,
        closingDay: closingDay,
        dueDay: dueDay,
        openingBalance: previous?.openingBalance ?? balance,
        openingMonth: previous?.openingMonth ??
            billingMonth(existing?.dueDate ?? openingDueMonth ?? now),
        cards: firstCard == null
            ? previous?.cards ?? const []
            : List.unmodifiable(
                [PhysicalCreditCard(_uuid.v4(), _trimCardIdentity(firstCard))]),
      ),
    );
    await _saveCard(card);
    return null;
  }

  Future<String?> saveCardPurchase({
    required String cardId,
    String? physicalCardId,
    CardPurchase? original,
    required String merchant,
    String? category,
    required int amount,
    required DateTime date,
    DateTime? postingDate,
    CardInstallmentPlan? plan,
  }) async {
    final card = _managedCard(cardId);
    if (card == null) return 'Kartu kredit tidak ditemukan.';
    final cards = card.cardSettings!.cards;
    final purchaseCategory = (category ?? original?.category ?? '').trim();
    if (purchaseCategory.length > 80) return 'Kategori terlalu panjang.';
    final assignedId = physicalCardId ?? original?.physicalCardId;
    if ((assignedId != null && !cards.any((item) => item.id == assignedId)) ||
        (assignedId == null && original == null && cards.isNotEmpty)) {
      return 'Pilih kartu dari grup limit ini.';
    }
    final booked =
        DateUtils.dateOnly(postingDate ?? original?.postingDate ?? date);
    if (merchant.trim().isEmpty ||
        merchant.trim().length > 140 ||
        amount < 1 ||
        amount > 1000000000000 ||
        !_isPostedCardDate(date) ||
        !_isPostedCardDate(booked) ||
        booked.isBefore(DateUtils.dateOnly(date))) {
      return 'Periksa nama, nominal, dan tanggal transaksi.';
    }
    final sameBooking =
        original != null && DateUtils.isSameDay(original.bookedOn, booked);
    if (original != null) {
      if (plan != null) return 'Ubah jadwal melalui menu atur cicilan.';
      final error = _canChangePurchase(card, original,
          checkPayment: original.principal != amount ||
              original.date != date ||
              !sameBooking);
      if (error != null) return error;
      if (amount < original.principal &&
          amount < _splitReceivablesTotal(original.id)) {
        return 'Nominal kartu tidak boleh kurang dari bagian teman pada Split Bill.';
      }
    }
    final regularBill = sameBooking
        ? original.regularBill
        : card.cardSettings!.firstBillFor(booked);
    final installments = plan?.count ?? original?.installments ?? 1;
    final paidBeforeTracking =
        plan?.paidBeforeTracking ?? original?.paidBeforeTracking ?? 0;
    final fee = plan?.fee ?? original?.fee ?? 0;
    final isInstallment = installments + paidBeforeTracking > 1;
    final firstBill = isInstallment
        ? billingMonth(plan?.firstBill ?? original!.firstBill)
        : regularBill;
    final purchase = CardPurchase(
      id: original?.id ?? _uuid.v4(),
      cardId: card.id,
      merchant: merchant.trim(),
      category: purchaseCategory,
      principal: amount,
      date: date,
      postingDate: DateUtils.isSameDay(booked, date) ? null : booked,
      physicalCardId: assignedId,
      firstBill: firstBill,
      regularBill: regularBill,
      installments: installments,
      paidBeforeTracking: paidBeforeTracking,
      fee: fee,
      installmentAmount: plan?.installmentAmount ?? original?.installmentAmount,
    );
    if (!purchase.hasValidInstallments ||
        (plan != null && !isInstallment) ||
        (isInstallment &&
            !sameBooking &&
            (firstBill.isBefore(regularBill) ||
                monthsBetween(regularBill, firstBill) > 60))) {
      return 'Periksa tenor, nominal, biaya, dan bulan cicilan pertama.';
    }
    await _replacePurchase(card, original, purchase);
    return null;
  }

  bool _validCardIdentity(CardIdentity identity) =>
      identity.name.trim().isNotEmpty &&
      identity.name.trim().length <= 100 &&
      (identity.lastFour.isEmpty ||
          RegExp(r'^[0-9]{4}$').hasMatch(identity.lastFour));

  CardIdentity _trimCardIdentity(CardIdentity identity) => (
        name: identity.name.trim(),
        design: identity.design,
        lastFour: identity.lastFour
      );

  Future<String?> savePhysicalCard(String groupId, CardIdentity identity,
      {String? id}) async {
    final group = _managedCard(groupId);
    if (group == null) return 'Grup limit tidak ditemukan.';
    if (!_validCardIdentity(identity)) {
      return 'Periksa nama dan empat digit terakhir kartu.';
    }
    final settings = group.cardSettings!;
    final index = id == null
        ? settings.cards.length
        : settings.cards.indexWhere((card) => card.id == id);
    if (index < 0) return 'Kartu tidak ditemukan.';
    final cards = [...settings.cards];
    final card =
        PhysicalCreditCard(id ?? _uuid.v4(), _trimCardIdentity(identity));
    if (id == null) {
      cards.add(card);
    } else {
      cards[index] = card;
    }
    await _saveCard(group.copyWith(cardSettings: settings.withCards(cards)));
    return null;
  }

  Future<String?> removePhysicalCard(String groupId, String id) async {
    final group = _managedCard(groupId);
    if (group == null) return 'Grup limit tidak ditemukan.';
    final settings = group.cardSettings!;
    if (_current
        .purchasesFor(groupId)
        .any((purchase) => purchase.physicalCardId == id)) {
      return 'Pindahkan transaksi ke kartu lain dalam grup ini sebelum menghapus kartu.';
    }
    await _saveCard(group.copyWith(
        cardSettings: settings.withCards(
            settings.cards.where((card) => card.id != id).toList())));
    return null;
  }

  Future<String?> assignPurchaseCard(
      CardPurchase purchase, String physicalCardId) async {
    final group = _managedCard(purchase.cardId);
    if (group == null ||
        !group.cardSettings!.cards.any((card) => card.id == physicalCardId)) {
      return 'Pilih kartu dari grup limit ini.';
    }
    final current = _current
        .purchasesFor(group.id)
        .where((row) => row.id == purchase.id)
        .firstOrNull;
    if (!identical(current, purchase)) {
      return 'Transaksi sudah berubah. Buka kembali.';
    }
    await _replacePurchase(
        group, purchase, purchase.withPhysicalCard(physicalCardId));
    return null;
  }

  Future<String?> setCardInstallments(
    CardPurchase purchase, {
    required int count,
    required int fee,
    required DateTime firstBill,
    int? installmentAmount,
    int paidBeforeTracking = 0,
  }) async {
    final card = _managedCard(purchase.cardId);
    if (card == null) return 'Kartu kredit tidak ditemukan.';
    final error = _canChangePurchase(card, purchase, checkPayment: false);
    if (error != null) return error;
    final bill = billingMonth(firstBill);
    final regularBill = purchase.regularBill;
    final updated = purchase.withInstallments(
      count: count,
      fee: fee,
      firstBill: count == 1 && paidBeforeTracking == 0 ? regularBill : bill,
      installmentAmount: installmentAmount,
      paidBeforeTracking: paidBeforeTracking,
    );
    if (!updated.hasValidInstallments ||
        (updated.isInstallment &&
            bill != purchase.firstBill &&
            (bill.isBefore(regularBill) ||
                monthsBetween(regularBill, bill) > 60))) {
      return 'Periksa tenor, nominal, biaya, dan bulan cicilan pertama.';
    }
    await _replacePurchase(card, purchase, updated,
        transactions: _retargetCardPayments(purchase, updated));
    return null;
  }

  Future<String?> deleteCardPurchase(CardPurchase purchase) async {
    final card = _managedCard(purchase.cardId);
    if (card == null) return 'Kartu kredit tidak ditemukan.';
    final error = _canChangePurchase(card, purchase, checkPayment: false);
    if (error != null) return error;
    final current = _current;
    final related = current.receivables
        .where((item) => item.linkedCardPurchaseId == purchase.id)
        .map((item) => item.id)
        .toSet();
    if (current.transactions
        .any((tx) => related.contains(tx.linkedReceivableId))) {
      return 'Batalkan penerimaan piutang Split Bill sebelum menghapus belanja kartu ini.';
    }
    await _replacePurchase(card, purchase, null,
        transactions: _retargetCardPayments(purchase, null),
        receivables: related.isEmpty
            ? null
            : current.receivables
                .where((item) => !related.contains(item.id))
                .toList());
    return null;
  }

  List<Transaction>? _retargetCardPayments(
      CardPurchase purchase, CardPurchase? updated) {
    final paymentsByIndex = <int, List<Transaction>>{};
    for (final payment in _current.paymentsFor(purchase.cardId)) {
      final target = payment.cardInstallment;
      if (target == null || target.purchaseId != purchase.id) continue;
      (paymentsByIndex[target.index] ??= []).add(payment);
    }

    final replacements = <String, Transaction>{};
    for (final MapEntry(key: index, value: payments)
        in paymentsByIndex.entries) {
      // Preserve the installment number shown on the statement when possible.
      final newIndex = purchase.installmentNumber(index) -
          (updated?.paidBeforeTracking ?? 0) -
          1;
      final paid = payments.fold(0.0, (sum, payment) => sum + payment.amount);
      if (updated == null ||
          !updated.isInstallment ||
          newIndex < 0 ||
          newIndex >= updated.installments ||
          paid > updated.chargeAt(newIndex) + 0.000001) {
        for (final payment in payments) {
          replacements[payment.id] =
              payment.copyWith(clearCardInstallment: true);
        }
      } else if (index != newIndex) {
        for (final payment in payments) {
          replacements[payment.id] = payment.copyWith(
              cardInstallment: (purchaseId: purchase.id, index: newIndex));
        }
      }
    }
    if (replacements.isEmpty) return null;
    return [
      for (final transaction in _current.transactions)
        replacements[transaction.id] ?? transaction,
    ];
  }

  double _splitReceivablesTotal(String purchaseId) {
    final current = _current;
    final linked = current.receivables
        .where((item) => item.linkedCardPurchaseId == purchaseId)
        .toList();
    if (linked.isEmpty) return 0;
    final ids = linked.map((item) => item.id).toSet();
    final received = current.transactions
        .where((tx) => ids.contains(tx.linkedReceivableId))
        .fold<double>(0, (sum, tx) => sum + tx.amount);
    return received +
        linked.fold<double>(0, (sum, item) => sum + item.remaining);
  }

  String? _canChangePurchase(Debt card, CardPurchase purchase,
      {bool checkPayment = true}) {
    final purchases = _current.purchasesFor(card.id);
    final current = purchases.where((row) => row.id == purchase.id).firstOrNull;
    if (!identical(current, purchase)) {
      return 'Transaksi sudah berubah. Tutup dan buka kembali.';
    }
    if (checkPayment) {
      final billing = CardBilling(card.cardSettings!, purchases, card.remaining,
          payments: _current.paymentsFor(card.id));
      if (!billing.isFullyUnpaid(purchase)) {
        return 'Transaksi sudah dibayar sebagian atau penuh.';
      }
    }
    return null;
  }

  Future<void> _replacePurchase(
      Debt card, CardPurchase? old, CardPurchase? next,
      {List<Receivable>? receivables, List<Transaction>? transactions}) {
    return _saveCard(
      card.copyWith(
          remaining: card.remaining + ((next?.total ?? 0) - (old?.total ?? 0))),
      purchases: [
        for (final row in _current.cardPurchases)
          if (row.id != old?.id) row,
        if (next != null) next,
      ],
      receivables: receivables,
      transactions: transactions,
    );
  }

  Future<void> _saveCard(Debt card,
          {List<CardPurchase>? purchases,
          List<Receivable>? receivables,
          List<Transaction>? transactions}) =>
      _commit(
          _current.copyWith(
            debts: [
              for (final debt in _current.debts)
                if (debt.id == card.id) card else debt,
              if (!_current.debts.any((debt) => debt.id == card.id)) card,
            ],
            cardPurchases: purchases,
            receivables: receivables,
            transactions: transactions,
          ),
          cardChange: true,
          linkedChange: receivables != null || transactions != null);

  // ---------------------------------------------------------------------------
  // Piutang (uang yang dipinjam orang lain ke kita)
  // ---------------------------------------------------------------------------

  /// Tambah piutang. Jika [fundingAccountId] diisi, uang dianggap keluar dari
  /// rekening tersebut sekarang (mencatat pengeluaran "Talangan") — berguna
  /// saat kita menalangi pembayaran orang lain. Net worth tetap karena kas
  /// turun sementara piutang naik.
  ///
  /// Mengembalikan `null` bila berhasil, atau pesan error bila saldo kurang.
  Future<String?> addReceivable({
    required String personName,
    required double remaining,
    String note = '',
    DateTime? dueDate,
    String? fundingAccountId,
  }) async {
    final r = Receivable(
      id: _uuid.v4(),
      personName: personName,
      remaining: remaining,
      note: note,
      dueDate: dueDate,
      createdAt: DateTime.now(),
    );

    // Tanpa pendanaan: cukup catat piutang.
    if (fundingAccountId == null) {
      await _commit(
          _current.copyWith(receivables: [..._current.receivables, r]));
      return null;
    }

    final accMatch =
        _current.activeAccounts.where((a) => a.id == fundingAccountId);
    if (accMatch.isEmpty) return 'Rekening sumber tidak ditemukan.';
    final account = accMatch.first;
    if (remaining > account.balance) {
      return 'Saldo ${account.name} tidak cukup untuk menalangi '
          '(tersedia ${Fmt.rupiah(account.balance)}).';
    }

    final tx = Transaction(
      id: _uuid.v4(),
      type: TxType.expense,
      amount: remaining,
      accountId: fundingAccountId,
      category: 'Talangan',
      note: 'Piutang $personName',
      date: DateTime.now(),
    );

    await _commit(_current.copyWith(
      receivables: [..._current.receivables, r],
      transactions: [tx, ..._current.transactions],
      accounts: _applyTx(_current.accounts, tx),
    ));
    return null;
  }

  Future<void> updateReceivable(Receivable receivable) async {
    final receivables = _current.receivables
        .map((r) => r.id == receivable.id ? receivable : r)
        .toList();
    await _commit(_current.copyWith(receivables: receivables));
  }

  Future<void> deleteReceivable(String id) async {
    final receivables = _current.receivables.where((r) => r.id != id).toList();
    await _commit(_current.copyWith(receivables: receivables));
  }

  /// Terima pembayaran piutang ke sebuah rekening.
  ///
  /// Dalam satu langkah: saldo rekening bertambah (income), sisa piutang
  /// berkurang, dan transaksi tercatat (tertaut lewat [Transaction.linkedReceivableId]).
  /// Mengembalikan `null` bila berhasil, atau pesan error.
  Future<String?> collectReceivable({
    required String receivableId,
    required String accountId,
    required double amount,
    DateTime? date,
  }) async {
    if (amount <= 0) return 'Masukkan jumlah penerimaan yang valid.';

    final match = _current.receivables.where((r) => r.id == receivableId);
    if (match.isEmpty) return 'Piutang tidak ditemukan.';
    final receivable = match.first;

    final accMatch = _current.activeAccounts.where((a) => a.id == accountId);
    if (accMatch.isEmpty) return 'Rekening tidak ditemukan.';

    if (amount > receivable.remaining) {
      return 'Jumlah melebihi sisa piutang (${Fmt.rupiah(receivable.remaining)}).';
    }

    final tx = Transaction(
      id: _uuid.v4(),
      type: TxType.income,
      amount: amount,
      accountId: accountId,
      category: 'Terima Piutang',
      note: receivable.personName,
      linkedReceivableId: receivableId,
      date: date ?? DateTime.now(),
    );

    final receivables = _current.receivables
        .map((r) => r.id == receivableId
            ? r.copyWith(remaining: r.remaining - amount)
            : r)
        .toList();

    await _commit(_current.copyWith(
      transactions: [tx, ..._current.transactions],
      accounts: _applyTx(_current.accounts, tx),
      receivables: receivables,
    ));
    return null;
  }

  /// Terima pembayaran gabungan dari satu orang (dikelompokkan by nama).
  ///
  /// Jumlah [amount] dialokasikan FIFO: melunasi pinjaman paling lama dulu,
  /// lalu mengalir ke pinjaman berikutnya. Tiap pinjaman yang tersentuh dicatat
  /// sebagai transaksi income tersendiri (tertaut lewat [Transaction.linkedReceivableId])
  /// agar penghapusan transaksi tetap memulihkan sisa piutang dengan benar.
  /// Mengembalikan `null` bila berhasil, atau pesan error.
  Future<String?> collectFromPerson({
    required String nameKey,
    required String accountId,
    required double amount,
    DateTime? date,
  }) async {
    if (amount <= 0) return 'Masukkan jumlah penerimaan yang valid.';

    final accMatch = _current.activeAccounts.where((a) => a.id == accountId);
    if (accMatch.isEmpty) return 'Rekening tidak ditemukan.';

    // Pinjaman orang ini yang masih berjalan, terurut paling lama dulu (FIFO).
    final open = _current.receivables
        .where((r) =>
            Receivable.nameKey(r.personName) == nameKey && r.remaining > 0)
        .toList()
      ..sort((a, b) => a.createdAt.compareTo(b.createdAt));

    if (open.isEmpty) return 'Tidak ada piutang berjalan untuk orang ini.';

    final outstanding = open.fold<double>(0, (s, r) => s + r.remaining);
    if (amount > outstanding) {
      return 'Jumlah melebihi total sisa piutang (${Fmt.rupiah(outstanding)}).';
    }

    final when = date ?? DateTime.now();
    final personName = open.last.personName;

    // Alokasikan FIFO ke tiap pinjaman.
    final paid = <String, double>{}; // receivableId -> jumlah dibayar
    final newTxns = <Transaction>[];
    var left = amount;
    for (final r in open) {
      if (left <= 0) break;
      final take = left < r.remaining ? left : r.remaining;
      paid[r.id] = take;
      left -= take;
      newTxns.add(Transaction(
        id: _uuid.v4(),
        type: TxType.income,
        amount: take,
        accountId: accountId,
        category: 'Terima Piutang',
        note: personName,
        linkedReceivableId: r.id,
        date: when,
      ));
    }

    final receivables = _current.receivables
        .map((r) => paid.containsKey(r.id)
            ? r.copyWith(remaining: r.remaining - paid[r.id]!)
            : r)
        .toList();

    var accounts = _current.accounts;
    for (final tx in newTxns) {
      accounts = _applyTx(accounts, tx);
    }

    await _commit(_current.copyWith(
      transactions: [...newTxns, ..._current.transactions],
      accounts: accounts,
      receivables: receivables,
    ));
    return null;
  }

  /// Catat semua bagian teman dalam satu penyimpanan, tanpa mendebit rekening.
  Future<String?> saveSplitBillReceivables({
    required List<({String name, double amount})> shares,
    String notePrefix = 'Split bill',
  }) async {
    if (shares.isEmpty ||
        shares.any((share) =>
            share.name.trim().isEmpty ||
            !share.amount.isFinite ||
            share.amount <= 0)) {
      return 'Periksa nama dan nominal bagian teman.';
    }
    final when = DateTime.now();
    final note = '$notePrefix ${Fmt.date(when)}';
    await _commit(
        _current.copyWith(receivables: [
          ..._current.receivables,
          for (final share in shares)
            Receivable(
              id: _uuid.v4(),
              personName: share.name.trim(),
              remaining: share.amount,
              note: note,
              createdAt: when,
            ),
        ]),
        linkedChange: true);
    return null;
  }

  /// Catat talangan dan pengeluaran bagian sendiri dari rekening yang sama.
  Future<String?> splitBillPayment({
    required String fundingAccountId,
    required List<({String name, double amount})> shares,
    double ownerShare = 0,
    DateTime? date,
  }) async {
    final accMatch = _current.activeAccounts
        .where((a) => a.id == fundingAccountId && a.type != AccountType.rdn);
    if (accMatch.isEmpty) {
      return 'Pilih rekening aktif selain RDN untuk Split Bill.';
    }
    final account = accMatch.first;

    final friendsTotal = shares.fold<double>(0, (s, e) => s + e.amount);
    final total = friendsTotal + ownerShare;
    if (total <= 0) return 'Tidak ada tagihan untuk dibayar.';
    if (total > account.balance) {
      return 'Saldo ${account.name} tidak cukup '
          '(butuh ${Fmt.rupiah(total)}, tersedia ${Fmt.rupiah(account.balance)}).';
    }

    final when = date ?? DateTime.now();
    final dateLabel = Fmt.date(when);
    final newReceivables = <Receivable>[];
    final newTxns = <Transaction>[];

    // Bagian tiap teman: piutang + pengeluaran talangan.
    for (final s in shares) {
      if (s.amount <= 0) continue;
      newReceivables.add(Receivable(
        id: _uuid.v4(),
        personName: s.name,
        remaining: s.amount,
        note: 'Split bill $dateLabel',
        createdAt: when,
      ));
      newTxns.add(Transaction(
        id: _uuid.v4(),
        type: TxType.expense,
        amount: s.amount,
        accountId: fundingAccountId,
        category: 'Talangan',
        note: 'Split bill ${s.name}',
        date: when,
      ));
    }

    // Bagian kita sendiri: pengeluaran biasa.
    if (ownerShare > 0) {
      newTxns.add(Transaction(
        id: _uuid.v4(),
        type: TxType.expense,
        amount: ownerShare,
        accountId: fundingAccountId,
        category: 'Split Bill',
        note: 'Bagian saya',
        date: when,
      ));
    }

    // Terapkan seluruh transaksi ke saldo rekening.
    var accounts = _current.accounts;
    for (final tx in newTxns) {
      accounts = _applyTx(accounts, tx);
    }

    await _commit(
        _current.copyWith(
          accounts: accounts,
          transactions: [...newTxns, ..._current.transactions],
          receivables: [..._current.receivables, ...newReceivables],
        ),
        linkedChange: true);
    return null;
  }

  /// Create a card purchase and the friends' claims in the same save.
  Future<String?> splitBillCardPayment({
    required String cardId,
    String? physicalCardId,
    required int amount,
    required List<({String name, double amount})> shares,
    double ownerShare = 0,
    DateTime? date,
  }) async {
    final card = _managedCard(cardId);
    if (card == null) return 'Kartu kredit tidak ditemukan.';
    final settings = card.cardSettings!;
    if (physicalCardId == null
        ? settings.cards.isNotEmpty
        : !settings.cards.any((item) => item.id == physicalCardId)) {
      return 'Pilih kartu dari grup limit ini.';
    }
    final when = date ?? DateTime.now();
    if (!_isPostedCardDate(when) ||
        amount < 1 ||
        amount > 1000000000000 ||
        !ownerShare.isFinite ||
        ownerShare < 0 ||
        shares.isEmpty ||
        shares.any((share) =>
            share.name.trim().isEmpty ||
            !share.amount.isFinite ||
            share.amount <= 0)) {
      return 'Periksa nama, nominal, dan tanggal tagihan.';
    }
    final friendsTotal =
        shares.fold<double>(0, (total, share) => total + share.amount);
    if ((amount - ownerShare - friendsTotal).abs() > 0.000001) {
      return 'Bagian sendiri dan bagian teman harus sama dengan total tagihan.';
    }
    final purchase = CardPurchase(
      id: _uuid.v4(),
      cardId: card.id,
      physicalCardId: physicalCardId,
      merchant: 'Split Bill',
      category: 'Split Bill',
      principal: amount,
      date: when,
      firstBill: settings.firstBillFor(when),
    );
    final note = 'Split bill ${Fmt.date(when)}';
    await _replacePurchase(card, null, purchase, receivables: [
      ..._current.receivables,
      for (final share in shares)
        Receivable(
          id: _uuid.v4(),
          personName: share.name.trim(),
          remaining: share.amount,
          note: note,
          createdAt: when,
          linkedCardPurchaseId: purchase.id,
        ),
    ]);
    return null;
  }

  Future<void> addWish({
    required String name,
    required double price,
    String url = '',
    WishPriority priority = WishPriority.medium,
    DateTime? targetDate,
    double monthlySaving = 0,
    int durationMonths = 0,
    int reminderDay = 0,
    String? savingAccountId,
  }) async {
    final wish = WishlistItem(
      id: _uuid.v4(),
      name: name,
      price: price,
      url: url,
      priority: priority,
      targetDate: targetDate,
      monthlySaving: monthlySaving,
      durationMonths: durationMonths,
      reminderDay: reminderDay,
      savingAccountId: savingAccountId,
      createdAt: DateTime.now(),
    );
    await _commit(_current.copyWith(wishlist: [..._current.wishlist, wish]));
  }

  Future<void> updateWish(WishlistItem wish) async {
    final current =
        _current.wishlist.where((item) => item.id == wish.id).firstOrNull;
    if (current == null) return;
    final stillFunded =
        current.purchasedAutomatically && current.savedAmount >= wish.price;
    final updated = wish.copyWith(
      savedAmount: current.savedAmount,
      purchased:
          current.purchasedAutomatically ? stillFunded : current.purchased,
      purchasedAutomatically: stillFunded,
    );
    final wishlist =
        _current.wishlist.map((w) => w.id == wish.id ? updated : w).toList();
    await _commit(_current.copyWith(wishlist: wishlist), linkedChange: true);
  }

  Future<void> deleteWish(String id) async {
    final wishlist = _current.wishlist.where((w) => w.id != id).toList();
    await _commit(_current.copyWith(wishlist: wishlist), linkedChange: true);
  }

  Future<void> toggleWishPurchased(String id) async {
    final wishlist = _current.wishlist
        .map((w) => w.id == id
            ? w.copyWith(purchased: !w.purchased, purchasedAutomatically: false)
            : w)
        .toList();
    await _commit(_current.copyWith(wishlist: wishlist), linkedChange: true);
  }

  /// Catat setoran tabungan untuk sebuah wishlist.
  ///
  /// Bila [accountId] diisi, saldo rekening tersebut benar-benar berkurang dan
  /// tercatat sebagai pengeluaran kategori "Nabung" — uang disisihkan dari
  /// rekening. Setoran dibatasi agar tidak melebihi sisa target. Saat
  /// [savedAmount] mencapai harga, wishlist otomatis ditandai sudah dibeli.
  ///
  /// Mengembalikan `null` bila berhasil, atau pesan error bila saldo kurang
  /// atau data tidak ditemukan.
  Future<String?> contributeToWish(
    String id,
    double amount, {
    String? accountId,
  }) async {
    if (!amount.isFinite || amount <= 0) return 'Masukkan jumlah yang valid.';

    final wishMatch = _current.wishlist.where((w) => w.id == id);
    if (wishMatch.isEmpty) return 'Wishlist tidak ditemukan.';
    final wish = wishMatch.first;

    // Jangan menabung melebihi sisa target — cukup sampai lunas.
    final contribution =
        amount > wish.remainingToSave ? wish.remainingToSave : amount;
    if (contribution <= 0) return 'Target tabungan sudah terpenuhi.';

    final newSaved = wish.savedAmount + contribution;
    final reachedTarget = newSaved >= wish.price;
    final updatedWish = wish.copyWith(
      savedAmount: newSaved,
      // Tandai selesai otomatis begitu target tercapai.
      purchased: reachedTarget ? true : null,
      purchasedAutomatically: reachedTarget && !wish.purchased ? true : null,
    );
    final wishlist =
        _current.wishlist.map((w) => w.id == id ? updatedWish : w).toList();

    // Tanpa rekening sumber: hanya catat progres tabungan.
    if (accountId == null) {
      await _commit(_current.copyWith(wishlist: wishlist), linkedChange: true);
      return null;
    }

    final account = _current.accounts
        .where((a) => a.id == accountId && !a.archived)
        .firstOrNull;
    if (account == null) return 'Pilih rekening sumber yang masih aktif.';
    if (contribution > account.balance) {
      return 'Saldo ${account.name} tidak cukup. '
          'Tersedia ${Fmt.rupiah(account.balance)}.';
    }

    final tx = Transaction(
      id: _uuid.v4(),
      type: TxType.expense,
      amount: contribution,
      accountId: accountId,
      category: 'Nabung',
      note: wish.name,
      linkedWishId: wish.id,
      date: DateTime.now(),
    );

    await _commit(
      _current.copyWith(
        wishlist: wishlist,
        transactions: [tx, ..._current.transactions],
        accounts: _applyTx(_current.accounts, tx),
      ),
      linkedChange: true,
    );
    return null;
  }

  WishlistItem _reverseWishContribution(WishlistItem wish, double amount) {
    final savedAmount = (wish.savedAmount - amount).clamp(0, double.infinity);
    final undoCompletion =
        wish.purchasedAutomatically && savedAmount < wish.price;
    return wish.copyWith(
      savedAmount: savedAmount.toDouble(),
      purchased: undoCompletion ? false : null,
      purchasedAutomatically: undoCompletion ? false : null,
    );
  }

  // ---------------------------------------------------------------------------
  // Transaksi bulanan berulang (monthly expenses)
  // ---------------------------------------------------------------------------

  Future<void> addRecurring({
    required String label,
    required TxType type,
    required double amount,
    required String accountId,
    String? toAccountId,
    String category = '',
    int? dueDay,
  }) async {
    final r = RecurringTransaction(
      id: _uuid.v4(),
      label: label,
      type: type,
      amount: amount,
      accountId: accountId,
      toAccountId: toAccountId,
      category: category,
      dueDay: dueDay,
      createdAt: DateTime.now(),
    );
    await _commit(_current.copyWith(recurring: [..._current.recurring, r]));
  }

  Future<void> updateRecurring(RecurringTransaction recurring) async {
    final list = _current.recurring
        .map((r) => r.id == recurring.id ? recurring : r)
        .toList();
    await _commit(_current.copyWith(recurring: list));
  }

  Future<void> deleteRecurring(String id) async {
    final list = _current.recurring.where((r) => r.id != id).toList();
    await _commit(_current.copyWith(recurring: list));
  }

  Future<void> toggleRecurringEnabled(String id) async {
    final list = _current.recurring
        .map((r) => r.id == id ? r.copyWith(enabled: !r.enabled) : r)
        .toList();
    await _commit(_current.copyWith(recurring: list));
  }

  /// Post one occurrence per enabled template for the selected month.
  /// Existing legacy candidates require explicit review.
  Future<({int created, int skipped, int alreadyRecorded, int needsReview})>
      runAllRecurring({
    DateTime? date,
  }) async {
    final when = date ?? DateTime.now();
    final current = _current;
    var accounts = current.accounts;
    final newTxns = <Transaction>[];
    var skipped = 0;
    var alreadyRecorded = 0;
    var needsReview = 0;

    for (final r in current.recurring) {
      if (!r.enabled) continue;
      if (r.recordedIn(current.transactions, when) != null) {
        alreadyRecorded++;
        continue;
      }
      if (current.transactions
          .any((tx) => r.matchesUnlinkedTransaction(tx, when))) {
        needsReview++;
        continue;
      }
      if (_recurringValidation(r, accounts) != null) {
        skipped++;
        continue;
      }

      final tx = _recurringTransaction(r, when);
      accounts = _applyTx(accounts, tx);
      newTxns.add(tx);
    }

    if (newTxns.isNotEmpty) {
      await _commit(
        current.copyWith(
          transactions: [...newTxns, ...current.transactions],
          accounts: accounts,
        ),
        linkedChange: true,
      );
    }
    return (
      created: newTxns.length,
      skipped: skipped,
      alreadyRecorded: alreadyRecorded,
      needsReview: needsReview,
    );
  }

  /// An explicit posting after reviewing a legacy match, or an additional
  /// occurrence when the normal monthly transaction already exists.
  Future<String?> recordRecurring(
    String id, {
    required bool additional,
    DateTime? date,
  }) async {
    final when = date ?? DateTime.now();
    final current = _current;
    final template = current.recurring.where((r) => r.id == id).firstOrNull;
    if (template == null || !template.enabled) {
      return 'Aktifkan template transaksi rutin terlebih dahulu.';
    }
    final recorded = template.recordedIn(current.transactions, when) != null;
    if (recorded != additional) {
      return 'Status pencatatan sudah berubah. Periksa kembali template ini.';
    }
    final error = _recurringValidation(template, current.accounts);
    if (error != null) return error;
    final tx = _recurringTransaction(template, when, additional: additional);
    await _commit(
      current.copyWith(
        transactions: [tx, ...current.transactions],
        accounts: _applyTx(current.accounts, tx),
      ),
      linkedChange: true,
    );
    return null;
  }

  Future<String?> matchRecurringTransaction(
    String id,
    String transactionId, {
    DateTime? month,
  }) async {
    final current = _current;
    final when = month ?? DateTime.now();
    final template = current.recurring.where((r) => r.id == id).firstOrNull;
    final tx =
        current.transactions.where((tx) => tx.id == transactionId).firstOrNull;
    if (template == null ||
        tx == null ||
        template.recordedIn(current.transactions, when) != null ||
        !template.matchesUnlinkedTransaction(tx, when)) {
      return 'Transaksi rutin atau kandidat sudah berubah. Periksa kembali.';
    }
    await _commit(
      current.copyWith(transactions: [
        for (final item in current.transactions)
          if (item.id == tx.id) tx.copyWith(recurringId: id) else item,
      ]),
      linkedChange: true,
    );
    return null;
  }

  String? _recurringValidation(
      RecurringTransaction template, List<Account> accounts) {
    final activeIds = {
      for (final account in accounts)
        if (!account.archived) account.id
    };
    if (!template.hasActiveAccounts(activeIds)) {
      return 'Pilih rekening aktif pada template ini.';
    }
    if (!template.amount.isFinite || template.amount <= 0) {
      return 'Masukkan jumlah transaksi rutin yang valid.';
    }
    final source = accounts.firstWhere((a) => a.id == template.accountId);
    if (template.type != TxType.income && source.balance < template.amount) {
      return 'Saldo ${source.name} tidak cukup.';
    }
    return null;
  }

  Transaction _recurringTransaction(
    RecurringTransaction template,
    DateTime when, {
    bool additional = false,
  }) =>
      Transaction(
        // The normal occurrence shares a document ID across devices.
        id: additional ? _uuid.v4() : template.occurrenceId(when),
        type: template.type,
        amount: template.amount,
        accountId: template.accountId,
        toAccountId: template.toAccountId,
        category: template.category,
        note: template.label,
        recurringId: template.id,
        date: when,
      );
}
