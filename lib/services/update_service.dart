import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cryptography/dart.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:open_filex/open_filex.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';

/// Informasi rilis terbaru yang dipublikasikan ke Firestore.
///
/// Disimpan di dokumen `meta/app_version`:
/// ```
/// {
///   "latestVersionCode": 5,            // bandingkan dengan build number (+N)
///   "latestVersionName": "1.1.3",      // untuk ditampilkan ke pengguna
///   "apkUrl": "https://.../app.apk",   // URL unduh langsung APK
///   "apkSha256": "…",                 // opsional, SHA-256 APK dalam 64 digit heksadesimal
///   "releaseNotes": "Perbaikan ...",   // opsional
///   "mandatory": false                 // true = update wajib, dialog tak bisa ditutup
/// }
/// ```
@immutable
class AppRelease {
  const AppRelease({
    required this.versionCode,
    required this.versionName,
    required this.apkUrl,
    this.apkSha256,
    this.releaseNotes = '',
    this.mandatory = false,
  });

  final int versionCode;
  final String versionName;
  final String apkUrl;
  final String? apkSha256;
  final String releaseNotes;
  final bool mandatory;

  static AppRelease? fromMap(Map<String, dynamic>? data) {
    if (data == null) return null;
    final rawCode = data['latestVersionCode'];
    final code =
        rawCode is num && rawCode.isFinite && rawCode == rawCode.round()
            ? rawCode.toInt()
            : null;
    final url = data['apkUrl'];
    final uri = url is String ? Uri.tryParse(url.trim()) : null;
    if (code == null ||
        code < 1 ||
        uri == null ||
        uri.scheme != 'https' ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty) {
      return null;
    }
    final digest = data['apkSha256'];
    if (digest != null &&
        (digest is! String || !RegExp(r'^[a-fA-F0-9]{64}$').hasMatch(digest))) {
      return null;
    }
    return AppRelease(
      versionCode: code,
      versionName: switch (data['latestVersionName']) {
        String name => name.trim(),
        _ => '',
      },
      apkUrl: uri.toString(),
      apkSha256: (digest as String?)?.toLowerCase(),
      releaseNotes: switch (data['releaseNotes']) {
        String notes => notes,
        _ => '',
      },
      mandatory: data['mandatory'] == true,
    );
  }
}

/// Status unduhan untuk menampilkan progres ke pengguna.
typedef DownloadProgress = void Function(double fraction);

/// Hasil pengecekan update manual (tombol di Profil). Membedakan "sudah
/// terbaru" dari "gagal memeriksa" agar UI bisa memberi umpan balik yang tepat.
enum UpdateStatus { available, upToDate, unsupported, failed }

class UpdateCheckResult {
  const UpdateCheckResult(this.status, [this.release]);
  final UpdateStatus status;
  final AppRelease? release;
}

class InvalidApkException implements Exception {
  const InvalidApkException();
}

/// Layanan update OTA self-hosted: membandingkan versi terpasang dengan
/// dokumen rilis di Firestore, mengunduh APK, lalu membuka installer Android.
///
/// Aman dipanggil di platform mana pun: di luar Android semua operasi menjadi
/// no-op karena pemasangan APK hanya relevan di Android.
class UpdateService {
  /// Hanya Android yang mendukung pemasangan APK dari aplikasi.
  bool get supported => !kIsWeb && Platform.isAndroid;
  static const _apkInspector = MethodChannel('moneywork/update');

  /// Build number aplikasi yang sedang berjalan (bagian `+N` dari versi).
  Future<int> currentVersionCode() async {
    final info = await PackageInfo.fromPlatform();
    return int.tryParse(info.buildNumber) ?? 0;
  }

  /// Periksa apakah ada rilis lebih baru. Mengembalikan [AppRelease] bila
  /// versinya lebih tinggi dari yang terpasang, atau `null` bila sudah terbaru,
  /// platform tak didukung, atau dokumen rilis tidak ada/tidak valid.
  Future<AppRelease?> checkForUpdate() async {
    if (!supported) return null;
    try {
      final snap = await FirebaseFirestore.instance
          .collection('meta')
          .doc('app_version')
          .get();
      final release = AppRelease.fromMap(snap.data());
      if (release == null) return null;
      final current = await currentVersionCode();
      return release.versionCode > current ? release : null;
    } catch (_) {
      // Gagal jaringan / izin: jangan ganggu pengguna, anggap tak ada update.
      return null;
    }
  }

  /// Versi interaktif untuk tombol "Cek pembaruan": tidak menelan error dan
  /// membedakan "sudah terbaru" dari "gagal memeriksa" sehingga UI bisa memberi
  /// umpan balik yang sesuai. Tidak menghormati preferensi "lewati versi" —
  /// pengguna yang menekan tombol ini memang ingin memperbarui sekarang.
  Future<UpdateCheckResult> checkForUpdateInteractive() async {
    if (!supported) return const UpdateCheckResult(UpdateStatus.unsupported);
    try {
      final snap = await FirebaseFirestore.instance
          .collection('meta')
          .doc('app_version')
          .get();
      final release = AppRelease.fromMap(snap.data());
      if (!snap.exists) return const UpdateCheckResult(UpdateStatus.upToDate);
      if (release == null) return const UpdateCheckResult(UpdateStatus.failed);
      final current = await currentVersionCode();
      return release.versionCode > current
          ? UpdateCheckResult(UpdateStatus.available, release)
          : const UpdateCheckResult(UpdateStatus.upToDate);
    } catch (_) {
      return const UpdateCheckResult(UpdateStatus.failed);
    }
  }

  /// Unduh APK ke direktori sementara dan kembalikan path file-nya.
  /// Memanggil [onProgress] dengan fraksi 0..1 selama mengunduh.
  Future<String> downloadApk(
    AppRelease release, {
    DownloadProgress? onProgress,
  }) async {
    final client = http.Client();
    Directory? downloadDir;
    try {
      final req = http.Request('GET', Uri.parse(release.apkUrl));
      final res = await client.send(req).timeout(const Duration(seconds: 20));
      if (res.statusCode != 200) {
        throw Exception('Gagal mengunduh (HTTP ${res.statusCode}).');
      }

      final dir = await getTemporaryDirectory();
      final file =
          File('${dir.path}/moneywork-update-${release.versionCode}.apk');
      // Keep a partial or unverified file separate from the installer path.
      downloadDir = await dir.createTemp('moneywork-download-');
      final partial = File('${downloadDir.path}/payload.apk');
      final digest =
          release.apkSha256 == null ? null : const DartSha256().newHashSink();
      final sink = partial.openWrite();
      final total = res.contentLength ?? 0;
      var received = 0;

      try {
        await for (final chunk
            in res.stream.timeout(const Duration(seconds: 30))) {
          sink.add(chunk);
          digest?.add(chunk);
          received += chunk.length;
          if (total > 0) onProgress?.call((received / total).clamp(0, 1));
        }
        await sink.flush();
      } finally {
        await sink.close();
      }
      if (received == 0 || (total != 0 && received != total)) {
        throw const InvalidApkException();
      }
      if (digest != null) {
        digest.close();
        final hash = await digest.hash();
        final actual = hash.bytes
            .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
            .join();
        if (actual != release.apkSha256) throw const InvalidApkException();
      }
      await _validateApk(partial.path, release);
      if (await file.exists()) await file.delete();
      await partial.rename(file.path);
      return file.path;
    } finally {
      client.close();
      if (downloadDir != null) {
        try {
          final partial = File('${downloadDir.path}/payload.apk');
          if (await partial.exists()) await partial.delete();
          await downloadDir.delete();
        } on FileSystemException {
          // Cache cleanup should not obscure the download or verification result.
        }
      }
    }
  }

  Future<void> _validateApk(String path, AppRelease release) async {
    final info = await PackageInfo.fromPlatform();
    final archive = await _apkInspector.invokeMapMethod<String, Object?>(
      'readApk',
      {'path': path},
    );
    if (archive == null ||
        archive['packageName'] != info.packageName ||
        archive['versionCode'] != release.versionCode ||
        (release.versionName.isNotEmpty &&
            archive['versionName'] !=
                release.versionName.replaceFirst(RegExp(r'^v(?=\d)'), ''))) {
      throw const InvalidApkException();
    }
  }

  /// Buka installer sistem untuk APK pada [path]. Pengguna menyelesaikan
  /// pemasangan lewat dialog Android (perlu izin "pasang aplikasi tak dikenal").
  Future<String?> installApk(String path) async {
    final result = await OpenFilex.open(
      path,
      type: 'application/vnd.android.package-archive',
    );
    if (result.type == ResultType.done) return null;
    return result.message;
  }
}
