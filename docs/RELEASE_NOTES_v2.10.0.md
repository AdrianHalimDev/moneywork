# MoneyWork v2.10.0 — Quick Actions

Versi **2.10.0**, build **18**. Perubahan sejak v2.9.0.

## Akses cepat dari ikon aplikasi

Tekan lama ikon MoneyWork untuk membuka:

1. **Catat pengeluaran** — form baru dengan jenis Pengeluaran terpilih.
2. **Catat pemasukan** — form baru dengan jenis Pemasukan terpilih.
3. **Scan struk** — pilihan kamera/galeri, kemudian alur OCR dan pemeriksaan hasil.
4. **Split Bill** — halaman pembagian tagihan.

Tersedia pada APK Android dan PWA yang sudah dipasang melalui browser pendukung.
Pada PWA desktop, menu biasanya diakses dengan klik kanan ikon aplikasi.

## Perilaku

- Shortcut menunggu proses login, pelengkapan akun, pembukaan enkripsi, dan pemuatan data selesai.
- Kegagalan memuat data mempertahankan pilihan shortcut selama sesi, sehingga dapat dilanjutkan setelah pemuatan berhasil.
- Pengeluaran/pemasukan memakai urutan rekening yang sudah diatur pengguna. Jika belum ada rekening, form tambah rekening dibuka terlebih dahulu.
- Membuka shortcut tidak menyimpan transaksi. Pembatalan form tidak mengubah saldo.
- Panggilan ulang untuk shortcut yang sedang terbuka tidak menggandakan form. Pilihan berbeda menunggu form shortcut sebelumnya ditutup.
- URL shortcut PWA dibersihkan setelah diterima untuk menghindari pembukaan ulang akibat refresh.
- Tema Terang, Gelap, dan Ikuti sistem tetap berlaku.
- Memperbaiki pembaruan status sinkronisasi saat mencoba ulang pemuatan data, agar tidak mengubah provider lain selama inisialisasi Riverpod.
- Label Android mengikuti bahasa aplikasi; label manifest PWA memakai bahasa Indonesia.

## Pemasangan dan pengujian

- APK: pasang pembaruan lalu buka MoneyWork sekali untuk mendaftarkan shortcut Android.
- Android 7.1 atau lebih baru dan launcher yang mendukung App Shortcuts diperlukan. Jumlah/urutan shortcut yang ditampilkan mengikuti launcher.
- PWA: deploy ulang isi `build/web`, buka website, lalu pasang sebagai aplikasi melalui browser yang mendukung shortcut. Browser dapat memerlukan waktu untuk memperbarui manifest; pemasangan ulang PWA mungkin diperlukan jika menu lama tetap tampil. Jangan hapus data browser saat masih ada perubahan offline yang belum tersinkron.
- APK native dan PWA memiliki ikon/menu masing-masing. Memperbarui website tidak memperbarui APK.
- Worker OCR dan secret key tidak perlu diubah untuk fitur ini. Scan tetap memerlukan koneksi ke layanan OCR.
- Resolusi dependensi saat ini memerlukan Flutter 3.44 / Dart 3.12 atau lebih baru; konfigurasi build Cloudflare dengan Flutter 3.44.9 tetap sesuai.

Panduan pengujian ada di [QUICK_ACTIONS_TEST.md](QUICK_ACTIONS_TEST.md).
Teks pembaruan aplikasi tersedia di [UPDATE_TEXT_v2.10.0.txt](UPDATE_TEXT_v2.10.0.txt).

Build lokal tidak otomatis mengunggah APK, memublikasikan website, atau memperbarui metadata OTA di Firestore.

## Verifikasi otomatis

- `flutter analyze --no-pub`: tidak ada masalah.
- `flutter test --no-pub`: **182 tes lulus**, termasuk **15 tes quick action**.
- Build web JavaScript release berhasil, versi **2.10.0**, build **18**; tersedia di `build/web`.
- Tautan shortcut pemasukan diperiksa pada hasil web lokal: jenis **Masuk** sudah terpilih dan URL shortcut kembali ke beranda, tanpa menyimpan transaksi.
- Refresh beranda sesudah menerima shortcut tidak membuka ulang formulir.
- Build APK release berhasil: `build/releases/MoneyWork-v2.10.0-build18.apk` (72.193.266 byte).
- SHA-256 APK: `215bd0c5c8160fafe96184b10f1bfb67f07fa4f47404ecd242ac9c628c5f5680`.
- Metadata APK terverifikasi: `versionName=2.10.0`, `versionCode=18`. Signature valid dengan sertifikat release yang sama seperti versi sebelumnya; empat resource ikon shortcut tetap ada dalam APK hasil optimasi.
- Warning metadata SDK XML 3/4 masih muncul dari instalasi Android SDK lokal; build tetap berhasil.
- Pengujian launcher Android/PWA secara langsung tetap diperlukan pada perangkat/browser tujuan; tidak ada perangkat Android terhubung pada saat pengembangan.
