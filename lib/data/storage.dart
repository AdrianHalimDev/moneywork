import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'app_state.dart';

/// Kontrak penyimpanan data. UI & controller bergantung pada abstraksi ini,
/// bukan pada implementasi konkret — sehingga implementasi lokal sekarang
/// bisa ditukar dengan Firestore (Fase 5) tanpa mengubah UI.
abstract class StorageBackend {
  Future<AppState> load();
  Future<void> save(AppState state);

  /// Hapus seluruh data tersimpan (untuk hapus akun / reset).
  Future<void> clear();
}

/// User-visible descriptions of conflicting records. Keys are kept for
/// matching and are never shown in the interface.
class SyncRecordDifference {
  SyncRecordDifference(
    this.key, {
    required Map<String, dynamic>? local,
    required Map<String, dynamic>? server,
  })  : localTitle = _title(local),
        serverTitle = _title(server),
        inLocal = local != null,
        inServer = server != null;

  final String key;
  final String? localTitle;
  final String? serverTitle;
  final bool inLocal;
  final bool inServer;

  String get collection => key.split('/').first;

  static String? _title(Map<String, dynamic>? record) {
    if (record == null) return null;
    for (final field in [
      'name',
      'personName',
      'label',
      'merchant',
      'note',
      'category'
    ]) {
      final value = record[field];
      if (value is String && value.trim().isNotEmpty) return value;
    }
    return null;
  }
}

/// Satu preferensi memakai record/revisi sendiri agar pengurutan tidak
/// mengubah saldo atau berkonflik dengan pembaruan harga dan tema.
enum DisplayOrderKind {
  investments('settings/investment-order'),
  accounts('settings/account-order');

  const DisplayOrderKind(this.recordKey);
  final String recordKey;
}

class DisplayOrderUpdate {
  const DisplayOrderUpdate(this.ids, this.revision,
      {this.kind = DisplayOrderKind.investments});
  final List<String> ids;
  final int revision;
  final DisplayOrderKind kind;
}

abstract interface class DisplayOrderSync {
  Stream<DisplayOrderUpdate> watchDisplayOrders();
  bool acceptDisplayOrder(DisplayOrderUpdate update);
  Future<void> cacheSyncedState(AppState state);
}

/// Implementasi lokal: menyimpan seluruh state sebagai satu blob JSON
/// di SharedPreferences. Cukup untuk data pribadi berukuran wajar dan
/// jalan di web maupun mobile tanpa setup tambahan.
class LocalStorage implements StorageBackend {
  LocalStorage({this.key = 'moneywork_state_v1'});

  final String key;

  @override
  Future<AppState> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(key);
    if (raw == null || raw.isEmpty) return const AppState();
    try {
      final json = jsonDecode(raw) as Map<String, dynamic>;
      return AppState.fromJson(json);
    } catch (error) {
      throw FormatException(
        'Data lokal tidak dapat dibaca. Data asli tetap disimpan; pulihkan dari cadangan sebelum menghapus aplikasi.',
        error,
      );
    }
  }

  @override
  Future<void> save(AppState state) async {
    final prefs = await SharedPreferences.getInstance();
    final saved = await prefs.setString(key, jsonEncode(state.toJson()));
    if (!saved) throw StateError('Perubahan gagal disimpan di perangkat.');
  }

  @override
  Future<void> clear() async {
    final prefs = await SharedPreferences.getInstance();
    final removed = await prefs.remove(key);
    if (!removed) throw StateError('Data lokal gagal dihapus.');
  }
}
