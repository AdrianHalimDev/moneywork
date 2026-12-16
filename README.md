# MoneyWork

<img src="assets/icon/appicon.png" alt="Ikon MoneyWork" width="80">

MoneyWork adalah aplikasi pencatatan keuangan pribadi untuk **Android** dan **web**. Gunakan untuk melihat saldo yang tersedia, melacak pengeluaran, menyiapkan uang untuk tagihan, dan memantau nilai aset dalam satu tempat.

Kamu bisa mencatat uang tunai, rekening bank, e-wallet, RDN, dan kartu kredit. Catatan harian itu menjadi dasar untuk laporan bulanan, estimasi tagihan kartu kredit, dan proyeksi arus kas 30 hari.

[Buka MoneyWork di web](https://moneywork.pages.dev/) · [GitHub Releases](https://github.com/AdrianHalimDev/moneywork/releases)

**Versi Android 2.11.2 · Build 21**

## Mulai menggunakan MoneyWork

1. Masuk dengan email atau Google, lalu aktifkan enkripsi dan simpan kunci pemulihan.
2. Tambahkan rekening di menu **Rekening**. Masukkan saldo awal sesuai jumlah uang yang tersedia saat mulai mencatat.
3. Catat pemasukan, pengeluaran, atau transfer dari tombol **Catat Transaksi**. Gunakan **Alat keuangan** untuk memindai struk, mengimpor mutasi PDF, atau menghitung patungan.
4. Buka **Beranda** untuk melihat ringkasan saldo dan arus kas. Gunakan **Tagihan** untuk utang, piutang, dan kartu kredit, serta **Aset** untuk investasi dan deposito.

## Fitur

### Rekening dan transaksi

- Kelola uang tunai, bank, e-wallet, dan **RDN** atau rekening dana nasabah. Buka detail rekening untuk melihat saldo dan riwayatnya.
- Catat kategori, nominal, dan keterangan transaksi. Transfer memindahkan saldo antar rekening, sementara biaya admin tercatat sebagai pengeluaran tersendiri.
- Edit kategori atau keterangan dari riwayat transaksi. Kamu juga bisa menghapus catatan setelah konfirmasi. Menghapus transfer mengoreksi saldo di kedua rekening dan ikut menghapus biaya admin yang tertaut.
- Arsipkan rekening bersaldo nol dengan riwayat tetap tersimpan. Aktifkan kembali rekening untuk mengoreksi transaksinya.

### Scan struk dan impor mutasi PDF

- **Scan struk** membaca item, kuantitas, harga, pajak, biaya layanan, diskon, dan biaya tambahan dari foto. Periksa dan koreksi hasilnya sebelum mencatat pengeluaran dari rekening, mencatat belanja kartu, atau lanjut ke Split Bill.
- **Impor PDF** membantu membaca mutasi rekening bank dan e-wallet dalam Rupiah. Layar tinjauan menampilkan debit, kredit, kemungkinan duplikat, dan selisih saldo jika datanya tersedia. Kamu bisa memilih catatan baru atau mencocokkan baris PDF dengan transaksi yang sudah ada.
- Secara bawaan, hasil impor PDF masuk sebagai riwayat tanpa mengubah saldo. Catatan jenis ini tetap bisa diedit atau dihapus tanpa mengubah saldo rekening.

### Split Bill, utang, dan piutang

- **Split Bill** membagi item berdasarkan kuantitas per orang. Item bersama bisa dibagi rata, diskon bisa dibagi rata atau proporsional, dan pajak serta biaya layanan bisa dimasukkan dalam persen atau Rupiah.
- Simpan semua bagian teman sebagai piutang dalam satu langkah. Jika tagihan Rp300.000 dibayar dengan kartu kredit dan bagian teman Rp200.000, MoneyWork mencatat belanja kartu Rp300.000 dan piutang Rp200.000.
- Catat utang dan piutang beserta jatuh temponya. Pembayaran utang mengurangi saldo rekening pilihan dan sisa kewajiban. Penerimaan piutang menambah saldo rekening tujuan. Saat menerima pembayaran gabungan dari satu orang, piutang tertua dilunasi lebih dahulu.

### Kartu kredit dan cicilan

- Kelompokkan beberapa kartu dengan limit gabungan. Lihat estimasi tagihan, tanggal cetak, jatuh tempo, dan sisa limit, lalu periksa belanja berdasarkan kartu yang dipakai.
- Catat belanja biasa atau buat cicilan dengan tenor, biaya, nominal per cicilan, dan bulan tagihan pertama. Pantau jadwal dan progres pembayaran, termasuk pembayaran yang diarahkan ke cicilan tertentu.
- Koreksi jadwal cicilan setelah pembayaran sebagian, atau hapus catatan belanja yang keliru dengan konfirmasi. Pembayaran tetap tersimpan di grup kartu. Kelebihannya dapat dipakai untuk tagihan berikutnya.

### Investasi dan deposito

- Pantau saham, reksadana, kripto, emas, deposito, dan aset lain. Lihat nilai pasar dan untung atau rugi. Instrumen yang didukung bisa memakai pembaruan harga, sedangkan aset lain bisa dinilai secara manual.
- Catat pembelian dan penjualan saham dalam lot dari RDN, termasuk biaya broker. MoneyWork menyesuaikan jumlah saham, saldo RDN, dan pencatatan hasil penjualan.
- Catat pokok, bunga, pajak, dan jatuh tempo deposito. Gunakan mode manual atau pilih **Non-ARO**, **ARO**, atau **ARO+** sesuai ketentuan bank. Pencatatan otomatis memakai estimasi saat aplikasi aktif, dan hasilnya bisa disesuaikan dengan transaksi bank.
- Saat mencatat pencairan lebih awal, pilih apakah bunga dibayarkan. Pencairan juga bisa ditautkan ke transaksi rekening yang sudah tercatat.

### Perencanaan dan laporan

- Buat template untuk transaksi rutin seperti langganan atau sewa, lalu catat satu per satu atau sekaligus. Periksa status pencatatan bulan berjalan dan cocokkan dengan transaksi yang sudah ada.
- Gunakan **Proyeksi Arus Kas 30 Hari** untuk memperkirakan saldo berdasarkan transaksi rutin dan kewajiban yang dijadwalkan. Proyeksi tidak mencatat transaksi atau mengubah saldo.
- Buat **Wishlist** dengan target tabungan dan pantau kemajuannya lewat setoran bertahap. Di Android, aktifkan pengingat harian untuk mencatat transaksi dan pengingat tabungan.
- Lihat laporan bulanan dari sisi **arus kas** atau **pengeluaran**, termasuk rincian per kategori. Ekspor laporan bulanan sebagai PDF atau Excel, atau ekspor seluruh data ke Excel.

### Tampilan dan akses cepat

- Tampilan **Tenang Fokus** menampilkan ringkasan di Beranda dan menyediakan navigasi bawah di HP serta panel samping di desktop. Pilih tema terang, gelap, atau mengikuti perangkat. Bahasa Indonesia, Inggris, dan Mandarin tersedia.
- Sembunyikan nominal saat perlu berbagi layar. Atur urutan rekening dan aset sesuai kebutuhan. Urutan tersinkron antarperangkat, dan urutan rekening juga dipakai pada pilihan rekening saat mencatat transaksi.
- Buka pencatatan pengeluaran, pemasukan, Scan Struk, dan Split Bill lewat pintasan ikon Android atau PWA pada browser yang mendukungnya.

## Akun, privasi, dan sinkronisasi

- Data keuangan disimpan dengan enkripsi ujung ke ujung dan tersinkron melalui Firebase Firestore untuk akun yang sama. Akun Google membuat kata sandi MoneyWork yang juga dipakai untuk melindungi kunci enkripsi.
- Setelah data akun dimuat saat online, salinan terenkripsi di perangkat dapat dibuka saat offline. Catatan baru masuk antrean sinkronisasi sampai koneksi kembali. Lihat status simpan di Beranda atau Rekening untuk mengetahui apakah perubahan sudah diterima cloud.
- Scan struk dan impor PDF memerlukan koneksi. Berkas yang dipilih untuk diproses dikirim ke layanan OCR melalui Cloudflare Worker. Tinjau hasil pembacaan sebelum menyimpannya. PDF mutasi tidak disimpan di Firestore. [Panduan Worker OCR](backend/moneywork-ocr/README.md)
- Penghapusan akun melalui Profil meminta verifikasi ulang kata sandi. Jika proses terputus, penghapusan dapat dilanjutkan saat masuk kembali.

## Pengembangan dan rilis

MoneyWork menggunakan **Flutter** dan **Dart** untuk Android dan web, **Firebase Authentication** dan **Firestore** untuk login serta sinkronisasi, dan **Cloudflare** untuk hosting web dan Worker.

### Menjalankan proyek secara lokal

Siapkan Flutter SDK, Android SDK untuk build Android, dan proyek Firebase yang mengaktifkan Authentication serta Firestore. Jalankan `flutterfire configure` untuk proyek Firebase milikmu dan gunakan [aturan Firestore di repositori](firestore.rules). [Panduan konfigurasi Firebase](docs/FIREBASE_SETUP.md)

```bash
flutter pub get
flutter run -d chrome
flutter test
flutter analyze
```

Untuk Android, pilih perangkat atau emulator dengan `flutter run -d <device-id>`, atau buat APK release dengan `flutter build apk --release`.

### Rilis Android dan pembaruan OTA

- Versi dan nomor build berasal dari `pubspec.yaml`. APK release ada di `build/app/outputs/flutter-apk/app-release.apk`. Nama aset GitHub Releases untuk versi ini adalah `MoneyWork-v2.11.2-build21.apk`.
- Gunakan keystore release yang sama saat membuat pembaruan. Sertakan aturan Firestore baru pada rilis 2.11.2 supaya penulisan data dari perangkat lain berhenti selama akun sedang dihapus.
- Setelah APK dipublikasikan, isi `meta/app_version` dengan `latestVersionName` **2.11.2**, `latestVersionCode` **21**, tautan APK di `apkUrl`, dan teks pembaruan di `releaseNotes`. [Panduan rilis Android dan OTA](docs/RELEASING.md)

### Deploy website

Untuk build lokal, jalankan `flutter build web --release` dan deploy isi `build/web` ke proyek Cloudflare Pages.

Untuk deploy otomatis dari GitHub, hubungkan branch produksi ke Pages dan gunakan pengaturan ini.

| Pengaturan | Nilai |
| --- | --- |
| Framework preset | `None` |
| Build command | `bash scripts/cloudflare-build.sh` |
| Build output directory | `build/web` |
| Root directory | Root repositori |

Masukkan isi Base64 dari `lib/firebase_options.dart` ke variabel build `FIREBASE_OPTIONS_DART_BASE64` di lingkungan Pages yang digunakan. [Script build Cloudflare Pages](scripts/cloudflare-build.sh)

Simpan konfigurasi Firebase, keystore, dan `android/key.properties` di luar Git. Rahasia Worker seperti `GEMINI_API_KEY` disimpan sebagai secret di lingkungan deploy Worker.

---

Hak Cipta © 2026 AdrianHalimDev. All rights reserved.
