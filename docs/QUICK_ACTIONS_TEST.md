# Uji Quick Actions

## Otomatis

```sh
flutter pub get
flutter analyze --no-pub
flutter test --no-pub
flutter build web --release --no-pub --no-wasm-dry-run
flutter build apk --release --no-pub
```

`test/quick_actions_test.dart` memakai penyimpanan memori dan plugin uji: tidak menulis data Firebase atau mengirim gambar ke OCR. Pengujian mencakup manifest/ikon, registrasi native, cold/warm start, login/unlock, data loading/error/retry, pembatalan, tema, jenis transaksi, urutan rekening, dan pencegahan form ganda. Tes Flutter tidak menggantikan pemeriksaan menu launcher di perangkat nyata.

## Android APK

1. Pasang APK terbaru di perangkat yang sudah memiliki MoneyWork. Buka sekali, lalu kembali ke layar utama.
2. Tekan lama ikon **APK MoneyWork**. Periksa empat menu dan ikonnya (launcher dapat membatasi menu yang terlihat).
3. Tutup aplikasi sepenuhnya, lalu buka masing-masing shortcut. Ulangi saat aplikasi masih berjalan di latar.
4. Pengeluaran/pemasukan: periksa jenis dan rekening pertama; tutup tanpa menyimpan. Saldo dan jumlah transaksi harus tetap sama.
5. Scan: periksa pilihan kamera dan galeri; pembatalan izin/pemilihan foto kembali dengan aman. Uji OCR menggunakan struk contoh, lalu periksa hasil sebelum menyimpan.
6. Split Bill: periksa halaman pembagian tagihan; jangan mencatat ke transaksi sebelum diperiksa.
7. Saat belum login atau data terkunci, buka shortcut. Form tujuan hanya terbuka setelah login/pembukaan data berhasil.
8. Buka kembali shortcut yang sama saat formnya masih terbuka: tidak boleh muncul form ganda. Shortcut berbeda menunggu form sebelumnya ditutup.
9. Ulangi dengan tema terang/gelap dan saat offline menggunakan data yang telah tersimpan. OCR tetap memerlukan internet.

## PWA / web lokal

Build web, kemudian jalankan `python scripts/serve-local.py`. Buka:

- Pengeluaran: `http://localhost:8080/#/quick-action/expense`
- Pemasukan: `http://localhost:8080/#/quick-action/income`
- Scan struk: `http://localhost:8080/#/quick-action/scan`
- Split Bill: `http://localhost:8080/#/quick-action/split-bill`

1. Periksa tujuan setiap URL, termasuk saat belum login. URL akan kembali ke beranda setelah shortcut diterima.
2. Tutup form, lalu refresh. Form tidak boleh terbuka lagi dengan sendirinya.
3. Periksa `manifest.json`: empat entri `shortcuts` dan ikon PNG tersedia. URL relatif juga mendukung deployment pada subdirektori.
4. Untuk menu ikon, pasang PWA melalui browser yang mendukung shortcuts. Periksa menu tekan lama pada Android atau klik kanan ikon aplikasi pada desktop.
5. Setelah deployment baru, beri waktu browser memperbarui manifest. Jika masih lama, pasang ulang PWA setelah seluruh perubahan offline tersinkron. Memuat ulang tab saja belum tentu memperbarui menu launcher.

Browser yang tidak mendukung manifest shortcuts tetap dapat memakai aplikasi dan tautan di atas melalui navigasi biasa.
