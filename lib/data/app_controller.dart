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
import '../models/account.dart';
import '../models/credit_card.dart';
import '../models/debt.dart';
import '../models/investment.dart';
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
      {this.message, this.savedOnDevice = false, this.conflict = false});

  final SyncPhase phase;
  final String? message;
  final bool savedOnDevice;
  final bool conflict;
}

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
  Timer? _retryTimer;
  StreamSubscription<DisplayOrderUpdate>? _orderSubscription;
  final _remoteOrders = <DisplayOrderKind, DisplayOrderUpdate>{};
  int _staging = 0;
  bool _stagingCardChange = false;
  bool _refreshing = false;

  void _setSyncStatus(SyncStatus next) {
    if (!_disposed) ref.read(syncStatusProvider.notifier).state = next;
  }

  // Watch agar build ulang otomatis saat backend berganti (login/logout).
  StorageBackend get _storage => ref.read(storageProvider);

  @override
  Future<AppState> build() async {
    _disposed = false;
    _orderSubscription?.cancel();
    _remoteOrders.clear();
    ref.onDispose(() {
      _disposed = true;
      _retryTimer?.cancel();
      _orderSubscription?.cancel();
    });
    final storage = ref.watch(storageProvider);
    // A reload may already have listeners on syncStatusProvider. Defer this
    // cross-provider update until Riverpod has finished building this provider.
    await Future<void>.value();
    if (_disposed) return const AppState();
    _setSyncStatus(const SyncStatus(SyncPhase.loading));
    AppState loaded;
    try {
      loaded = await storage.load();
    } catch (error) {
      _setSyncStatus(SyncStatus(SyncPhase.error, message: error.toString()));
      rethrow;
    }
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
        if (_disposed || !identical(_storage, storage)) return;
        final queued = _remoteOrders[update.kind];
        if (queued == null || update.revision > queued.revision) {
          _remoteOrders[update.kind] = update;
        }
        _applyRemoteOrder();
      }, onError: (Object error) {
        if (!_disposed && !_saving && _pendingSave == null) {
          _setSyncStatus(
              SyncStatus(SyncPhase.error, message: error.toString()));
        }
      });
    }
    if (storage is FirestoreStorage && storage.hasPendingLocalChanges) {
      // Antrean offline terenkripsi dipulihkan dan dicoba lagi tanpa menunggu
      // tindakan pengguna. Firestore akan tetap menolak saat jaringan putus.
      Future<void>.delayed(Duration.zero, () {
        if (!_disposed) _enqueueSave(sorted);
      });
    }
    return sorted;
  }

  Future<void> _commit(AppState next, {bool cardChange = false}) async {
    if (_refreshing) {
      throw StateError('Data sedang dimuat ulang. Coba lagi setelah selesai.');
    }
    if (_stagingCardChange || (cardChange && _staging > 0)) {
      throw StateError('Penyimpanan masih berlangsung. Coba lagi.');
    }
    _stagingCardChange = cardChange;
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
        await storage.stageLocalState(finalState);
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
      _staging--;
      if (cardChange) _stagingCardChange = false;
      _applyRemoteOrder();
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
    unawaited(orderSync.cacheSyncedState(next).catchError((Object error) {
      if (!_disposed && !_saving && _pendingSave == null) {
        _setSyncStatus(SyncStatus(SyncPhase.error, message: error.toString()));
      }
    }));
  }

  // Antrean simpan: hanya satu tulisan berjalan; commit yang datang saat
  // tulisan berlangsung akan menimpa target sehingga state final yang disimpan.
  AppState? _pendingSave;
  bool _saving = false;
  Future<void>? _saveTask;

  void _enqueueSave(AppState next) {
    _retryTimer?.cancel();
    _pendingSave = next;
    final localStaged = _storage is FirestoreStorage &&
        (_storage as FirestoreStorage).hasPendingLocalChanges;
    _setSyncStatus(SyncStatus(SyncPhase.pending, savedOnDevice: localStaged));
    if (_saving) return;
    _saving = true;
    final storage = _storage;
    _saveTask = Future(() async {
      while (_pendingSave != null) {
        final toSave = _pendingSave!;
        _pendingSave = null;
        try {
          await storage.save(toSave);
          if (_pendingSave == null) {
            _setSyncStatus(
                const SyncStatus(SyncPhase.synced, savedOnDevice: true));
          }
        } catch (error) {
          // Simpan target terbaru untuk retry. Jangan tampilkan 'tersimpan'
          // ketika server menolak transaksi atau perangkat offline.
          _pendingSave ??= toSave;
          _setSyncStatus(SyncStatus(SyncPhase.error,
              message: error.toString(),
              savedOnDevice:
                  storage is FirestoreStorage && storage.hasPendingLocalChanges,
              conflict: error is SyncConflictException));
          if (error is FirebaseException &&
              (error.code == 'unavailable' ||
                  error.code == 'deadline-exceeded')) {
            _retryTimer = Timer(const Duration(seconds: 30), () {
              if (!_disposed && _pendingSave != null) retrySync();
            });
          }
          break;
        }
      }
      _saving = false;
      _applyRemoteOrder();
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
  Future<void> reloadFromStorage() async {
    if (_saving || _pendingSave != null || _staging > 0 || _refreshing) {
      throw StateError(
          'Ada perubahan yang belum tersimpan. Coba sinkronkan dulu.');
    }
    _setSyncStatus(const SyncStatus(SyncPhase.loading));
    _refreshing = true;
    try {
      final storage = _storage;
      final loaded = storage is FirestoreStorage
          ? await storage.loadFromServer()
          : await storage.load();
      final sorted = List<Transaction>.from(loaded.transactions)
        ..sort((a, b) => b.date.compareTo(a.date));
      state = AsyncData(loaded.copyWith(transactions: sorted));
      _setSyncStatus(const SyncStatus(SyncPhase.synced, savedOnDevice: true));
    } catch (error) {
      _setSyncStatus(SyncStatus(SyncPhase.error, message: error.toString()));
      rethrow;
    } finally {
      _refreshing = false;
      _applyRemoteOrder();
    }
  }

  /// Dipanggil hanya setelah pengguna memilih versi cloud saat konflik.
  Future<void> discardPendingAndReload() async {
    if (_saving) {
      throw StateError('Penyimpanan masih berjalan. Tunggu sebentar.');
    }
    final previous = _pendingSave;
    _pendingSave = null;
    try {
      await reloadFromStorage();
    } catch (_) {
      _pendingSave = previous;
      rethrow;
    }
  }

  /// Ubah preferensi tema ('system' | 'light' | 'dark'), tersimpan & sinkron.
  Future<void> setThemeMode(String mode) async {
    await _commit(_current.copyWith(themeMode: mode));
  }

  Future<void> setInvestmentOrder(List<String> ids) async {
    final current = _current;
    final existing = current.investments.map((asset) => asset.id).toSet();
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
    final existing = current.accounts.map((account) => account.id).toSet();
    if (ids.length != existing.length ||
        ids.toSet().length != ids.length ||
        !existing.containsAll(ids)) {
      throw StateError(
          'Daftar rekening berubah. Buka kembali pengaturan urutan.');
    }
    if (const ListEquality<String>().equals(current.accountOrder, ids)) {
      return;
    }
    await _commit(current.copyWith(accountOrder: List.unmodifiable(ids)));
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

  /// Hapus seluruh data pengguna dari penyimpanan dan reset state.
  /// Dipakai saat menghapus akun.
  Future<void> clearAllData() async {
    // Tunggu tulisan yang sudah berjalan agar tidak menulis ulang data
    // sesudah seluruh dokumen dihapus.
    if (_saveTask case final task?) await task;
    _pendingSave = null;
    await _storage.clear();
    state = const AsyncData(AppState());
    _setSyncStatus(const SyncStatus(SyncPhase.synced, savedOnDevice: true));
  }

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
    final accounts =
        _current.accounts.map((a) => a.id == account.id ? account : a).toList();
    await _commit(_current.copyWith(accounts: accounts));
  }

  /// Hapus akun beserta transaksi yang terkait dengannya.
  Future<void> deleteAccount(String id) async {
    final cardPaymentTotals = <String, double>{};
    final managedIds = _current.debts
        .where((debt) => debt.cardSettings != null)
        .map((debt) => debt.id)
        .toSet();
    for (final tx in _current.transactions) {
      final cardId = tx.linkedDebtId;
      if (cardId != null && managedIds.contains(cardId) && tx.accountId == id) {
        cardPaymentTotals.update(cardId, (total) => total + tx.amount,
            ifAbsent: () => tx.amount);
      }
    }
    final accounts = _current.accounts.where((a) => a.id != id).toList();
    final transactions = _current.transactions
        .where((t) => t.accountId != id && t.toAccountId != id)
        .toList();
    await _commit(
        _current.copyWith(
          accounts: accounts,
          transactions: transactions,
          debts: [
            for (final debt in _current.debts)
              if (cardPaymentTotals.containsKey(debt.id))
                debt.copyWith(
                    remaining: debt.remaining + cardPaymentTotals[debt.id]!)
              else
                debt,
          ],
        ),
        cardChange: cardPaymentTotals.isNotEmpty);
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
  }) async {
    final fee = type == TxType.transfer && adminFee > 0 ? adminFee : 0.0;

    // Validasi saldo untuk pengeluaran & transfer (transfer termasuk admin).
    if (type != TxType.income) {
      final source = _current.accounts.firstWhere((a) => a.id == accountId);
      if (amount + fee > source.balance) {
        return 'Saldo ${source.name} tidak cukup. '
            'Tersedia ${Fmt.rupiah(source.balance)}.';
      }
    }

    final when = date ?? DateTime.now();
    final tx = Transaction(
      id: _uuid.v4(),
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

    await _commit(_current.copyWith(
      transactions: allTxns,
      accounts: accounts,
    ));
    return null;
  }

  /// Tambahkan hasil review PDF dalam satu commit. Mutasi lama secara default
  /// hanya menambah riwayat karena sudah tercermin pada saldo akun hari ini.
  Future<StatementImportResult> importStatementTransactions(
      StatementImportApproval approval) async {
    final matches = _current.accounts.where((a) => a.id == approval.accountId);
    if (matches.isEmpty) {
      return const StatementImportResult(error: 'Akun tujuan tidak ditemukan.');
    }
    if (approval.rows.isEmpty || approval.rows.length > 500) {
      return const StatementImportResult(
          error: 'Pilih 1 sampai 500 transaksi untuk diimpor.');
    }
    final account = matches.first;
    final newTransactions = <Transaction>[];
    final seenImports = <String>{
      for (final tx in _current.transactions)
        if (tx.accountId == account.id && tx.statementImportKey != null)
          tx.statementImportKey!,
    };
    final seenTransactionIds = _current.transactions.map((tx) => tx.id).toSet();
    var netCents = 0;
    var skipped = 0;
    for (final row in approval.rows) {
      if (row.type == TxType.transfer ||
          !row.amount.isFinite ||
          row.amount <= 0 ||
          row.note.trim().isEmpty ||
          (row.importKey != null &&
              !RegExp(r'^[a-f0-9]{64}$').hasMatch(row.importKey!))) {
        return const StatementImportResult(
            error: 'Ada mutasi yang tidak valid. Tinjau PDF kembali.');
      }
      final cents = row.amount * 100;
      if (!cents.isFinite ||
          cents > 9007199254740991 ||
          (cents - cents.round()).abs() > 0.00001) {
        return const StatementImportResult(
            error:
                'Nominal mutasi tidak valid. Gunakan paling banyak dua angka desimal.');
      }
      final transactionId = row.importKey == null
          ? _uuid.v4()
          : 'statement_${account.id}_${row.importKey}';
      if (row.importKey != null &&
          (!seenImports.add(row.importKey!) ||
              !seenTransactionIds.add(transactionId))) {
        skipped++;
        continue;
      }
      netCents += row.type == TxType.income ? cents.round() : -cents.round();
      if (netCents.abs() > 9007199254740991) {
        return const StatementImportResult(
            error:
                'Total nominal mutasi terlalu besar untuk dihitung dengan aman.');
      }
      newTransactions.add(Transaction(
        id: transactionId,
        type: row.type,
        amount: row.amount,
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
    if (approval.applyToBalance && account.balance + difference < 0) {
      return const StatementImportResult(
          error:
              'Saldo akan menjadi negatif setelah impor. Periksa mutasi dan saldo awal.');
    }
    if (newTransactions.isEmpty) {
      return StatementImportResult(skippedCount: skipped);
    }
    var accounts = _current.accounts;
    if (approval.applyToBalance) {
      accounts = accounts
          .map((a) => a.id == account.id
              ? a.copyWith(balance: a.balance + difference)
              : a)
          .toList();
    }
    await _commit(_current.copyWith(
      accounts: accounts,
      transactions: [...newTransactions, ..._current.transactions],
    ));
    return StatementImportResult(
        importedCount: newTransactions.length, skippedCount: skipped);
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
    final linkedCard = _current.debts
        .where((debt) =>
            debt.id == oldTx.linkedDebtId && debt.cardSettings != null)
        .firstOrNull;
    if (linkedCard != null &&
        (type != TxType.expense ||
            !amount.isFinite ||
            amount <= 0 ||
            amount > linkedCard.remaining + oldTx.amount ||
            (date != null && !_isPostedCardDate(date)))) {
      return 'Jumlah atau tanggal pembayaran kartu tidak valid.';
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
    if (type != TxType.income) {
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
      linkedReceivableId: oldTx.linkedReceivableId,
      balanceApplied: oldTx.balanceApplied,
      statementImportKey: oldTx.statementImportKey,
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

  /// Hapus transaksi dan kembalikan dampaknya ke saldo akun.
  /// Jika transaksi adalah pembayaran utang / penerimaan piutang,
  /// sisa utang / piutang dipulihkan. Jika transaksi adalah transfer yang
  /// punya biaya admin, transaksi admin tertaut ikut terhapus (cascade).
  Future<void> deleteTransaction(String id) async {
    final tx = _current.transactions.firstWhere((t) => t.id == id);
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

    await _commit(
        _current.copyWith(
          transactions: transactions,
          accounts: accounts,
          debts: debts,
          receivables: receivables,
        ),
        cardChange: linkedToCard);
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
    final investments = _current.investments.where((i) => i.id != id).toList();
    await _commit(_current.copyWith(investments: investments));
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
  }) async {
    if (lots <= 0 || pricePerShare <= 0) {
      return 'Jumlah lot dan harga harus lebih dari nol.';
    }
    final shares = lots * sharesPerLot;
    final cost = shares * pricePerShare;

    final accMatch = _current.accounts.where((a) => a.id == rdnAccountId);
    if (accMatch.isEmpty) return 'Rekening RDN tidak ditemukan.';
    final account = accMatch.first;
    if (cost > account.balance) {
      return 'Saldo ${account.name} tidak cukup '
          '(butuh ${Fmt.rupiah(cost)}, tersedia ${Fmt.rupiah(account.balance)}).';
    }

    var investments = _current.investments;
    String stockName;
    if (investmentId != null) {
      final invMatch = investments.where((i) => i.id == investmentId);
      if (invMatch.isEmpty) return 'Saham tidak ditemukan.';
      final inv = invMatch.first;
      final newQty = inv.quantity + shares;
      // Harga beli rata-rata tertimbang.
      final avgBuy =
          (inv.quantity * inv.buyPrice + shares * pricePerShare) / newQty;
      investments = investments
          .map((i) => i.id == investmentId
              ? i.copyWith(
                  quantity: newQty,
                  buyPrice: avgBuy,
                  currentPrice: pricePerShare,
                  updatedAt: DateTime.now())
              : i)
          .toList();
      stockName = inv.name;
    } else {
      stockName = (name ?? '').trim().isEmpty
          ? (ticker.trim().isEmpty ? 'Saham' : ticker.trim())
          : name!.trim();
      investments = [
        ...investments,
        Investment(
          id: _uuid.v4(),
          name: stockName,
          type: InvestmentType.stock,
          quantity: shares,
          buyPrice: pricePerShare,
          currentPrice: pricePerShare,
          ticker: ticker.trim(),
          updatedAt: DateTime.now(),
        ),
      ];
    }

    final tx = Transaction(
      id: _uuid.v4(),
      type: TxType.expense,
      amount: cost,
      accountId: rdnAccountId,
      category: 'Beli Saham',
      note: '$stockName ${Fmt.number(lots)} lot @ ${Fmt.rupiah(pricePerShare)}',
      date: DateTime.now(),
    );

    await _commit(_current.copyWith(
      investments: investments,
      transactions: [tx, ..._current.transactions],
      accounts: _applyTx(_current.accounts, tx),
    ));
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
  }) async {
    if (lots <= 0 || pricePerShare <= 0) {
      return 'Jumlah lot dan harga harus lebih dari nol.';
    }
    final invMatch = _current.investments.where((i) => i.id == investmentId);
    if (invMatch.isEmpty) return 'Saham tidak ditemukan.';
    final inv = invMatch.first;

    final accMatch = _current.accounts.where((a) => a.id == rdnAccountId);
    if (accMatch.isEmpty) return 'Rekening RDN tidak ditemukan.';

    final shares = lots * sharesPerLot;
    if (shares > inv.quantity) {
      return 'Lot melebihi kepemilikan (${Fmt.number(inv.lots)} lot).';
    }
    final proceeds = shares * pricePerShare;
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
    );

    await _commit(_current.copyWith(
      investments: investments,
      transactions: [tx, ..._current.transactions],
      accounts: _applyTx(_current.accounts, tx),
    ));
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
    final next = current.copyWith(
      debts: current.debts.where((debt) => debt.id != id).toList(),
      cardPurchases: current.cardPurchases
          .where((purchase) => purchase.cardId != id)
          .toList(),
      transactions: [
        for (final transaction in current.transactions)
          if (transaction.linkedDebtId == id)
            transaction.copyWith(clearLinkedDebtId: true)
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

    final accMatch = _current.accounts.where((a) => a.id == accountId);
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
    required int amount,
    required DateTime date,
    DateTime? postingDate,
    CardInstallmentPlan? plan,
  }) async {
    final card = _managedCard(cardId);
    if (card == null) return 'Kartu kredit tidak ditemukan.';
    final cards = card.cardSettings!.cards;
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
    final error = _canChangePurchase(card, purchase);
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
    await _replacePurchase(card, purchase, updated);
    return null;
  }

  Future<String?> deleteCardPurchase(CardPurchase purchase) async {
    final card = _managedCard(purchase.cardId);
    if (card == null) return 'Kartu kredit tidak ditemukan.';
    final error = _canChangePurchase(card, purchase);
    if (error != null) return error;
    await _replacePurchase(card, purchase, null);
    return null;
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
      Debt card, CardPurchase? old, CardPurchase? next) {
    return _saveCard(
      card.copyWith(
          remaining: card.remaining + ((next?.total ?? 0) - (old?.total ?? 0))),
      purchases: [
        for (final row in _current.cardPurchases)
          if (row.id != old?.id) row,
        if (next != null) next,
      ],
    );
  }

  Future<void> _saveCard(Debt card, {List<CardPurchase>? purchases}) => _commit(
      _current.copyWith(
        debts: [
          for (final debt in _current.debts)
            if (debt.id == card.id) card else debt,
          if (!_current.debts.any((debt) => debt.id == card.id)) card,
        ],
        cardPurchases: purchases,
      ),
      cardChange: true);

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

    final accMatch = _current.accounts.where((a) => a.id == fundingAccountId);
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

    final accMatch = _current.accounts.where((a) => a.id == accountId);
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

    final accMatch = _current.accounts.where((a) => a.id == accountId);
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

  /// rekening. Bagian tiap teman ([shares]) dicatat sebagai piutang dengan
  /// uang keluar (talangan), dan bagian kita sendiri ([ownerShare]) dicatat
  /// sebagai pengeluaran biasa. Semua dilakukan atomik.
  ///
  /// Net worth tetap untuk porsi teman (kas turun, piutang naik) dan berkurang
  /// untuk porsi kita (pengeluaran nyata). Mengembalikan `null` bila berhasil,
  /// atau pesan error.
  Future<String?> splitBillPayment({
    required String fundingAccountId,
    required List<({String name, double amount})> shares,
    double ownerShare = 0,
    DateTime? date,
  }) async {
    final accMatch = _current.accounts.where((a) => a.id == fundingAccountId);
    if (accMatch.isEmpty) return 'Rekening sumber tidak ditemukan.';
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

    await _commit(_current.copyWith(
      accounts: accounts,
      transactions: [...newTxns, ..._current.transactions],
      receivables: [..._current.receivables, ...newReceivables],
    ));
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
    final wishlist =
        _current.wishlist.map((w) => w.id == wish.id ? wish : w).toList();
    await _commit(_current.copyWith(wishlist: wishlist));
  }

  Future<void> deleteWish(String id) async {
    final wishlist = _current.wishlist.where((w) => w.id != id).toList();
    await _commit(_current.copyWith(wishlist: wishlist));
  }

  Future<void> toggleWishPurchased(String id) async {
    final wishlist = _current.wishlist
        .map((w) => w.id == id ? w.copyWith(purchased: !w.purchased) : w)
        .toList();
    await _commit(_current.copyWith(wishlist: wishlist));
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
    if (amount <= 0) return 'Masukkan jumlah yang valid.';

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
    );
    final wishlist =
        _current.wishlist.map((w) => w.id == id ? updatedWish : w).toList();

    // Tanpa rekening sumber: hanya catat progres tabungan.
    if (accountId == null) {
      await _commit(_current.copyWith(wishlist: wishlist));
      return null;
    }

    final accMatch = _current.accounts.where((a) => a.id == accountId);
    if (accMatch.isEmpty) return 'Rekening sumber tidak ditemukan.';
    final account = accMatch.first;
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
      date: DateTime.now(),
    );

    await _commit(_current.copyWith(
      wishlist: wishlist,
      transactions: [tx, ..._current.transactions],
      accounts: _applyTx(_current.accounts, tx),
    ));
    return null;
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

  /// Jalankan semua template berulang yang aktif menjadi transaksi nyata
  /// bertanggal [date] (default hari ini), dalam satu langkah.
  ///
  /// Mengembalikan jumlah transaksi yang dibuat. Template yang saldonya tidak
  /// cukup untuk pengeluaran/transfer dilewati (dihitung di [skipped]).
  Future<({int created, int skipped})> runAllRecurring({
    DateTime? date,
  }) async {
    final when = date ?? DateTime.now();
    var accounts = _current.accounts;
    final newTxns = <Transaction>[];
    var skipped = 0;

    for (final r in _current.recurring) {
      if (!r.enabled) continue;

      // Validasi saldo untuk pengeluaran & transfer.
      if (r.type != TxType.income) {
        final srcMatch = accounts.where((a) => a.id == r.accountId);
        if (srcMatch.isEmpty || r.amount > srcMatch.first.balance) {
          skipped++;
          continue;
        }
      }

      final tx = Transaction(
        id: _uuid.v4(),
        type: r.type,
        amount: r.amount,
        accountId: r.accountId,
        toAccountId: r.toAccountId,
        category: r.category,
        note: r.label,
        date: when,
      );
      accounts = _applyTx(accounts, tx);
      newTxns.add(tx);
    }

    if (newTxns.isNotEmpty) {
      await _commit(_current.copyWith(
        transactions: [...newTxns, ..._current.transactions],
        accounts: accounts,
      ));
    }
    return (created: newTxns.length, skipped: skipped);
  }
}
