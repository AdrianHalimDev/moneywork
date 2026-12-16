import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:collection/collection.dart';

import '../data/app_state.dart';
import '../data/storage.dart';
import 'crypto_service.dart';
import 'key_manager.dart';
import 'offline_snapshot.dart';
import 'record_codec.dart';

/// Perubahan pada dokumen yang sama dari perangkat lain tidak boleh diam-diam
/// ditimpa. Pengguna dapat memuat ulang lalu mengulangi tindakan tersebut.
class SyncConflictException implements Exception {
  const SyncConflictException(this.message, {this.records = const []});
  final String message;
  final List<SyncRecordDifference> records;

  @override
  String toString() => message;
}

class OfflineDataUnavailableException implements Exception {
  const OfflineDataUnavailableException();

  @override
  String toString() =>
      'Belum ada salinan data di perangkat ini. Sambungkan internet dan buka aplikasi sekali untuk menyiapkan mode offline.';
}

/// Penyimpanan E2EE v2: satu dokumen per entitas, ditulis sebagai delta.
///
/// `users/{uid}/records/{encoded-key}` berisi ciphertext, nonce, MAC, dan
/// revisi. Satu simpan tidak menimpa seluruh riwayat. Perubahan bersamaan
/// pada akun atau kewajiban yang sama memakai transaksi Firestore dengan
/// pemeriksaan revisi; saat konflik, simpan gagal secara terlihat.
/// `users/{uid}/data/schema` menandai migrasi dari dokumen `data/state` v1.
class FirestoreStorage implements StorageBackend, DisplayOrderSync {
  FirestoreStorage(this.uid, {FirebaseFirestore? firestore})
      : _firestore = firestore ?? FirebaseFirestore.instance,
        _offline = OfflineSnapshotStore(uid,
            keyProvider: KeyManager.instance.requireDek);

  final String uid;
  final FirebaseFirestore _firestore;
  final OfflineSnapshotStore _offline;

  DocumentReference<Map<String, dynamic>> get _legacy =>
      _firestore.collection('users').doc(uid).collection('data').doc('state');
  DocumentReference<Map<String, dynamic>> get _schema =>
      _firestore.collection('users').doc(uid).collection('data').doc('schema');
  CollectionReference<Map<String, dynamic>> get _records =>
      _firestore.collection('users').doc(uid).collection('records');
  CollectionReference<Map<String, dynamic>> get _cardRecords =>
      _firestore.collection('users').doc(uid).collection('cardRecords');
  CollectionReference<Map<String, dynamic>> get _depositRecords =>
      _firestore.collection('users').doc(uid).collection('depositRecords');

  // Older clients enumerate and reconcile every document in /records.
  // Keep newer instrument details outside collections older clients reconcile.
  DocumentReference<Map<String, dynamic>> _record(String key) =>
      (RecordCodec.isCardRecord(key)
              ? _cardRecords
              : RecordCodec.isDepositRecord(key)
                  ? _depositRecords
                  : _records)
          .doc(Uri.encodeComponent(key));

  Future<List<QuerySnapshot<Map<String, dynamic>>>> _loadRecords(
          GetOptions options) =>
      Future.wait([
        _records.get(options),
        _cardRecords.get(options),
        _depositRecords.get(options)
      ]);

  Map<String, Map<String, dynamic>>? _baseline;
  final Map<String, int> _revisions = {};
  Map<String, dynamic>? _legacySource;
  bool _needsMigration = false;
  bool lastReadFromCache = false;
  bool hasPendingLocalChanges = false;
  bool hasRecovery = false;
  DateTime? lastServerSyncAt;
  AppState? _latestLocalState;
  Future<void> _cacheWriteTail = Future.value();

  @override
  Stream<DisplayOrderUpdate> watchDisplayOrders() async* {
    await for (final snapshot in _records.where('key', whereIn: [
      for (final kind in DisplayOrderKind.values) kind.recordKey
    ]).snapshots(includeMetadataChanges: true)) {
      // Cache yang belum dikonfirmasi bukan perubahan dari perangkat lain.
      if (_needsMigration ||
          snapshot.metadata.isFromCache ||
          snapshot.metadata.hasPendingWrites) {
        continue;
      }
      for (final document in snapshot.docs) {
        final data = document.data();
        final kind = DisplayOrderKind.values
            .firstWhere((kind) => kind.recordKey == data['key']);
        if (data['encrypted'] is! Map || data['revision'] is! num) {
          throw const FormatException('Record urutan tampilan tidak valid.');
        }
        final payload = await CryptoService.instance.decrypt(
          EncryptedPayload.fromJson(
              Map<String, dynamic>.from(data['encrypted'])),
          await KeyManager.instance.requireDek(),
        );
        final ids = payload['ids'];
        if (ids is! List || ids.any((id) => id is! String)) {
          throw const FormatException('Urutan tampilan tidak valid.');
        }
        yield DisplayOrderUpdate(List<String>.unmodifiable(ids.cast<String>()),
            (data['revision'] as num).toInt(),
            kind: kind);
      }
    }
  }

  @override
  bool acceptDisplayOrder(DisplayOrderUpdate update) {
    final key = update.kind.recordKey;
    if (_baseline == null || update.revision <= (_revisions[key] ?? 0)) {
      return false;
    }
    _baseline![key] = {'ids': update.ids};
    _revisions[key] = update.revision;
    return true;
  }

  @override
  Future<void> cacheSyncedState(AppState state) =>
      _storeOffline(state, pending: false);

  @override
  Future<AppState> load() async {
    if (!KeyManager.instance.isUnlocked) return const AppState();
    hasRecovery = await _offline.hasRecovery();
    final local = await _offline.load();
    // Perubahan yang belum dikirim selalu didahulukan. Memuat server lebih
    // dahulu akan menghilangkan pekerjaan offline saat aplikasi dibuka lagi.
    if (local?.pending == true) return _restoreOffline(local!);
    try {
      return await loadFromServer();
    } on FirebaseException catch (error) {
      if (error.code != 'unavailable' && error.code != 'deadline-exceeded') {
        rethrow;
      }
      if (local == null) throw const OfflineDataUnavailableException();
      return _restoreOffline(local);
    }
  }

  /// Saat pengguna sengaja mengganti perubahan lokal dengan versi cloud,
  /// jangan diam-diam memakai cache offline yang mungkin usang.
  Future<AppState> loadFromServer({bool checkpointPending = false}) async {
    if (hasPendingLocalChanges) {
      if (!checkpointPending) {
        throw StateError('Masih ada perubahan lokal yang belum tersinkron.');
      }
      await _cacheWriteTail;
      final snapshot = await _offline.load();
      if (snapshot == null || !snapshot.pending) {
        throw StateError('Salinan perubahan lokal belum dapat diverifikasi.');
      }
      await _offline.saveRecovery(snapshot);
      hasRecovery = true;
    }
    return acceptServerSnapshot(await readServerSnapshot());
  }

  Future<OfflineSnapshot?> loadRecovery() => _offline.loadRecovery();

  AppState _restoreOffline(OfflineSnapshot snapshot, {bool fromCache = true}) {
    _baseline = Map<String, Map<String, dynamic>>.from(snapshot.baseline);
    _revisions
      ..clear()
      ..addAll(snapshot.revisions);
    _legacySource = snapshot.legacySource;
    _needsMigration = snapshot.needsMigration;
    hasPendingLocalChanges = snapshot.pending;
    _latestLocalState = snapshot.pending ? snapshot.state : null;
    lastReadFromCache = fromCache;
    lastServerSyncAt = snapshot.lastServerSyncAt;
    return snapshot.state;
  }

  Future<void> _storeOffline(AppState state, {required bool pending}) async {
    final baseline = _baseline;
    if (baseline == null) throw StateError('Data belum dimuat.');
    final snapshot = OfflineSnapshot(
      state: state,
      baseline: Map<String, Map<String, dynamic>>.from(baseline),
      revisions: Map<String, int>.from(_revisions),
      pending: pending,
      needsMigration: _needsMigration,
      legacySource: _legacySource,
      lastServerSyncAt: lastServerSyncAt,
      capturedAt: DateTime.now().toUtc(),
    );
    await _writeSnapshot(snapshot);
    hasPendingLocalChanges = pending;
  }

  Future<void> _writeSnapshot(OfflineSnapshot snapshot) async {
    final write = _cacheWriteTail.catchError((Object _) {}).then(
          (_) => _offline.save(snapshot),
        );
    _cacheWriteTail = write;
    await write;
  }

  /// Tulis perubahan lokal terenkripsi sebelum UI menganggapnya berhasil.
  Future<void> stageLocalState(AppState state) async {
    if (_baseline == null) await load();
    _latestLocalState = state;
    await _storeOffline(state, pending: true);
  }

  /// Network reads do not mutate the baseline. Use the result only after
  /// checking that no new local work started in the meantime.
  Future<OfflineSnapshot> readServerSnapshot() async {
    const options = GetOptions(source: Source.server);
    final dek = await KeyManager.instance.requireDek();
    final schema = await _schema.get(options);
    if (schema.data()?['version'] == 2) {
      final snapshots = await _loadRecords(options);
      final records = <String, Map<String, dynamic>>{};
      final revisions = <String, int>{};
      for (final doc in snapshots.expand((snapshot) => snapshot.docs)) {
        final data = doc.data();
        final key = data['key'];
        final encrypted = data['encrypted'];
        if (key is! String || encrypted is! Map) {
          throw FormatException('Dokumen sinkronisasi tidak valid: ${doc.id}');
        }
        records[key] = await CryptoService.instance.decrypt(
          EncryptedPayload.fromJson(Map<String, dynamic>.from(encrypted)),
          dek,
        );
        revisions[key] = (data['revision'] as num?)?.toInt() ?? 0;
      }
      return OfflineSnapshot(
        state: RecordCodec.decode(records),
        baseline: records,
        revisions: revisions,
        pending: false,
        needsMigration: false,
        lastServerSyncAt: DateTime.now().toUtc(),
      );
    }

    final legacy = await _legacy.get(options);
    final data = legacy.data();
    AppState state;
    if (data == null || data.isEmpty) {
      state = const AppState();
    } else if (data['accounts'] != null) {
      // Format lama sebelum E2EE. Data ini hanya dibaca untuk migrasi.
      state = AppState.fromJson(data);
    } else {
      final encrypted = data['encrypted'];
      if (encrypted is! Map) {
        throw const FormatException('Dokumen data lama tidak valid.');
      }
      final json = await CryptoService.instance.decrypt(
        EncryptedPayload.fromJson(Map<String, dynamic>.from(encrypted)),
        dek,
      );
      state = AppState.fromJson(json);
    }
    return OfflineSnapshot(
      state: state,
      baseline: RecordCodec.encode(state),
      revisions: const {},
      pending: false,
      needsMigration: true,
      legacySource: data,
      lastServerSyncAt: DateTime.now().toUtc(),
    );
  }

  Future<AppState> acceptServerSnapshot(OfflineSnapshot snapshot) async {
    await _writeSnapshot(snapshot);
    return _restoreOffline(snapshot, fromCache: false);
  }

  Future<void> _migrate() async {
    if (!_needsMigration) return;
    final baseline = _baseline;
    if (baseline == null) throw StateError('Data belum dimuat.');
    final dek = await KeyManager.instance.requireDek();
    final entries = baseline.entries.toList();
    // Satu transaksi menulis paling banyak 100 record agar tetap di bawah
    // batas operasi dan ukuran transaksi Firestore.
    for (var start = 0; start < entries.length; start += 100) {
      final chunk = entries.skip(start).take(100).toList();
      final payloads = <String, Map<String, dynamic>>{};
      for (final entry in chunk) {
        payloads[entry.key] =
            (await CryptoService.instance.encrypt(entry.value, dek)).toJson();
      }
      await _firestore.runTransaction((transaction) async {
        final marker = await transaction.get(_schema);
        if (marker.data()?['version'] == 2) {
          throw const SyncConflictException(
            'Data sudah dimigrasikan perangkat lain. Muat ulang untuk menyinkronkan.',
          );
        }
        // Jika aplikasi versi lama menulis ulang state sewaktu migrasi,
        // hentikan proses. Retry membaca sumber baru dan menulis ulang semua
        // record yang mungkin tersisa dari percobaan migrasi sebelumnya.
        final source = await transaction.get(_legacy);
        if (!const DeepCollectionEquality()
            .equals(source.data(), _legacySource)) {
          throw const SyncConflictException(
            'Data lama berubah selama migrasi. Muat ulang sebelum menyimpan.',
          );
        }
        for (final entry in chunk) {
          transaction.set(_record(entry.key), {
            'key': entry.key,
            'encrypted': payloads[entry.key],
            'revision': 1,
          });
        }
      });
    }
    // Migrasi yang sempat terputus bisa menyisakan record dari versi legacy
    // sebelumnya. Hapus ID yang tidak ada lagi di snapshot legacy terbaru,
    // agar transaksi yang telah dihapus tidak muncul kembali.
    final existing =
        await _loadRecords(const GetOptions(source: Source.server));
    final stale = existing.expand((snapshot) => snapshot.docs).where((doc) {
      final key = doc.data()['key'];
      return key is! String || !baseline.containsKey(key);
    }).toList();
    for (var start = 0; start < stale.length; start += 100) {
      final chunk = stale.skip(start).take(100);
      await _firestore.runTransaction((transaction) async {
        final marker = await transaction.get(_schema);
        final source = await transaction.get(_legacy);
        if (marker.data()?['version'] == 2 ||
            !const DeepCollectionEquality()
                .equals(source.data(), _legacySource)) {
          throw const SyncConflictException(
            'Data berubah selama migrasi. Muat ulang sebelum menyimpan.',
          );
        }
        for (final doc in chunk) {
          transaction.delete(doc.reference);
        }
      });
    }
    await _firestore.runTransaction((transaction) async {
      final marker = await transaction.get(_schema);
      if (marker.data()?['version'] == 2) {
        throw const SyncConflictException(
          'Data sudah dimigrasikan perangkat lain. Muat ulang untuk menyinkronkan.',
        );
      }
      final source = await transaction.get(_legacy);
      if (!const DeepCollectionEquality()
          .equals(source.data(), _legacySource)) {
        throw const SyncConflictException(
          'Data lama berubah selama migrasi. Muat ulang sebelum menyimpan.',
        );
      }
      transaction.set(_schema, {'version': 2});
      transaction.delete(_legacy);
    });
    _needsMigration = false;
    _legacySource = null;
    _revisions.addEntries(baseline.keys.map((key) => MapEntry(key, 1)));
    await _storeOffline(_latestLocalState ?? RecordCodec.decode(baseline),
        pending: true);
  }

  @override
  Future<void> save(AppState state) async {
    if (!KeyManager.instance.isUnlocked) {
      throw StateError('Kunci data belum dibuka; tulis dibatalkan.');
    }
    if (_baseline == null) await load();
    _latestLocalState ??= state;
    await _storeOffline(_latestLocalState!, pending: true);
    await _migrate();

    final desired = RecordCodec.encode(state);
    final changes = RecordCodec.changedKeys(_baseline!, desired).toList();
    if (changes.isEmpty) {
      await _finishOfflineSave(state);
      return;
    }
    // Perubahan satu kewajiban atau penghapusan akun harus atomik dengan
    // transaksi terkait. Jangan pecah pembayaran menjadi beberapa commit.
    _validateAtomicChanges(changes);
    final dek = await KeyManager.instance.requireDek();
    for (var start = 0; start < changes.length; start += 90) {
      final chunk = changes.skip(start).take(90).toList();
      final operationKeys = _operationKeys(desired, chunk);
      final encrypted = <String, Map<String, dynamic>>{};
      for (final key in operationKeys) {
        final value = desired[key];
        if (value != null) {
          encrypted[key] =
              (await CryptoService.instance.encrypt(value, dek)).toJson();
        }
      }
      await _firestore.runTransaction((transaction) async {
        final schema = await transaction.get(_schema);
        if (schema.data()?['version'] != 2) {
          throw const SyncConflictException(
            'Versi data berubah. Muat ulang sebelum menyimpan.',
          );
        }
        final remote = <String, DocumentSnapshot<Map<String, dynamic>>>{};
        for (final key in operationKeys) {
          remote[key] = await transaction.get(_record(key));
        }
        final differences = <SyncRecordDifference>[];
        for (final key in operationKeys) {
          final expected = _revisions[key];
          final current = remote[key]!.data()?['revision'];
          if (expected == null ? remote[key]!.exists : current != expected) {
            final serverCiphertext = remote[key]!.data()?['encrypted'];
            final server = serverCiphertext is Map
                ? await CryptoService.instance.decrypt(
                    EncryptedPayload.fromJson(
                        Map<String, dynamic>.from(serverCiphertext)),
                    dek,
                  )
                : null;
            differences.add(SyncRecordDifference(
              key,
              local: desired[key] ?? _baseline![key],
              server: server,
            ));
          }
        }
        if (differences.isNotEmpty) {
          throw SyncConflictException(
            'Beberapa catatan berubah di perangkat lain.',
            records: differences,
          );
        }
        for (final key in operationKeys) {
          if (desired[key] == null) {
            transaction.delete(_record(key));
          } else {
            transaction.set(_record(key), {
              'key': key,
              'encrypted': encrypted[key],
              'revision': (_revisions[key] ?? 0) + 1,
            });
          }
        }
      });
      // Perbarui baseline per chunk: jika chunk berikut gagal, coba lagi tidak
      // mencoba menimpa chunk yang sudah diakui server.
      for (final key in operationKeys) {
        if (desired[key] == null) {
          _baseline!.remove(key);
          _revisions.remove(key);
        } else {
          _baseline![key] = desired[key]!;
          _revisions[key] = (_revisions[key] ?? 0) + 1;
        }
      }
      await _storeOffline(_latestLocalState ?? state, pending: true);
    }
    await _finishOfflineSave(state);
  }

  /// Tolak penghapusan grup sebelum salinan lokal diubah jika terlalu besar
  /// untuk disimpan secara atomik bersama transaksi terkait.
  void validateAtomicSave(AppState state) {
    final baseline = _baseline;
    if (baseline == null) throw StateError('Data belum dimuat.');
    final desired = RecordCodec.encode(state);
    final changes = RecordCodec.changedKeys(baseline, desired);
    _validateAtomicChanges(changes);
    _operationKeys(desired, changes);
  }

  void _validateAtomicChanges(Iterable<String> changes) {
    if (changes.length > 90 &&
        changes.any((key) =>
            key.startsWith('debts/') ||
            RecordCodec.isCardRecord(key) ||
            key.startsWith('receivables/') ||
            key.startsWith('investments/') ||
            RecordCodec.isDepositRecord(key) ||
            key.startsWith('wishlist/') ||
            key.startsWith('accounts/'))) {
      throw StateError(
          'Perubahan terlalu banyak untuk disimpan sekaligus dengan aman. '
          'Selesaikan sinkronisasi sebelum melanjutkan.');
    }
  }

  Set<String> _operationKeys(
      Map<String, Map<String, dynamic>> desired, Iterable<String> changes) {
    final operationKeys = <String>{
      ...changes,
      ...RecordCodec.affectedAccountKeys(_baseline!, desired, changes),
      ...RecordCodec.affectedCardKeys(_baseline!, desired, changes),
    };
    if (operationKeys.length > 100) {
      throw StateError('Terlalu banyak akun berubah dalam satu penyimpanan.');
    }
    return operationKeys;
  }

  Future<void> _finishOfflineSave(AppState saved) async {
    final latest = _latestLocalState;
    final isLatest = latest == null ||
        const DeepCollectionEquality().equals(latest.toJson(), saved.toJson());
    if (isLatest) lastServerSyncAt = DateTime.now().toUtc();
    await _storeOffline(isLatest ? saved : latest, pending: !isLatest);
    if (isLatest && identical(_latestLocalState, latest)) {
      _latestLocalState = null;
    }
  }

  @override
  Future<void> clear({bool eraseKeys = false}) async {
    await _cacheWriteTail;
    final snapshots =
        await _loadRecords(const GetOptions(source: Source.server));
    final documents = snapshots.expand((snapshot) => snapshot.docs).toList();
    for (var start = 0; start < documents.length; start += 400) {
      final batch = _firestore.batch();
      for (final doc in documents.skip(start).take(400)) {
        batch.delete(doc.reference);
      }
      await batch.commit();
    }
    final batch = _firestore.batch();
    batch.delete(_schema);
    batch.delete(_legacy);
    if (eraseKeys) batch.delete(_legacy.parent.doc('keys'));
    await batch.commit();
    _baseline = RecordCodec.encode(const AppState());
    _revisions.clear();
    _legacySource = null;
    _needsMigration = true;
    await _offline.clear();
    hasPendingLocalChanges = false;
    hasRecovery = false;
    lastServerSyncAt = null;
    _latestLocalState = null;
  }

  DocumentReference<Map<String, dynamic>> get _deletion =>
      _legacy.parent.doc('deletion');

  Stream<bool> watchAccountDeletion() =>
      _deletion.snapshots(includeMetadataChanges: true).map(
          (snapshot) => snapshot.exists && !snapshot.metadata.hasPendingWrites);

  /// Persist this before deleting records so an interrupted request can resume.
  Future<void> beginAccountDeletion() => _firestore.runTransaction((tx) async {
        if (!(await tx.get(_deletion)).exists) {
          tx.set(_deletion, {'startedAt': FieldValue.serverTimestamp()});
        }
      });
}
