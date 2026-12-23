# Hasil Pengujian Blackbox Aplikasi di Ponsel Android 14

- Perangkat: OPPO A77s (CPH2473), Android 14 (API 34)
- Waktu: 23/12/2026 08:31 WITA
- Ringkasan: 20 berhasil, 1 gagal, 0 dilewati.
- Sumber: tabel hasil yang dicetak tes di run_hp_oppo_log_20261223.txt. Berkas blackbox_app tidak terbentuk otomatis karena tes ditandai gagal oleh galat tata letak (RenderFlex overflow 11 piksel) setelah semua skenario selesai.

| Kode | Use case | Skenario | Hasil yang diharapkan | Hasil pengujian | Status |
|---|---|---|---|---|---|
| APP-01 | UC-02 A1 | Panduan tampil otomatis saat aplikasi pertama kali dibuka | Layar panduan "Kenali flora Kalimantan dari satu foto" tampil | Layar panduan langkah pertama tampil. | Berhasil |
| APP-02 | UC-02 | Membaca panduan sampai langkah terakhir | Panduan menampilkan cara mengambil citra (fokus, cahaya, latar), cara membaca hasil, dan cara berkontribusi | Tiga langkah panduan tampil berurutan. | Berhasil |
| APP-03 | UC-02 A2 | Menandai panduan agar tidak tampil otomatis lagi | Panduan tertutup dan penanda tersimpan di pengaturan aplikasi | Panduan tertutup, penanda tersimpan sehingga panduan tidak tampil otomatis pada pembukaan berikutnya. | Berhasil |
| APP-04 | Profil | Mengisi profil pelapor dengan email salah lalu benar | Muncul pesan "Format email tidak valid.", lalu profil tersimpan setelah diperbaiki | Validasi email tampil. Profil tersimpan dan dialog tertutup. | Berhasil |
| APP-05 | UC-02 | Membuka panduan lagi dari beranda | Panduan terbuka dari beranda, pilihan "jangan tampilkan lagi" tetap tercentang, dan bisa ditutup kembali ke beranda | Panduan terbuka dengan pilihan tetap tercentang, lalu kembali ke beranda. | Berhasil |
| APP-06 | UC-08 A1 | Membuka riwayat saat belum ada identifikasi | Muncul pesan "Belum ada riwayat" | Pesan "Belum ada riwayat" tampil. | Berhasil |
| APP-07 | UC-06 | Membuka katalog portal dari dashboard beranda | Tab INDEKS terbuka dan memuat katalog spesies portal | Katalog portal terbuka dari dashboard. | Berhasil |
| APP-08 | Profil | Membuka profil dari sapaan di dashboard | Layar Profil menampilkan nama pelapor yang tersimpan | Profil tampil dengan nama "[BBT] Blackbox Test". | Berhasil |
| APP-09 | UC-01 | Model dimuat saat aplikasi dibuka, layar kamera siap dipakai | Model .ptl sudah dimuat tanpa internet dan kamera realtime tampil | Model siap dalam 1.5 detik. | Berhasil |
| APP-10 | UC-01 | Membatalkan pemilihan gambar di galeri | Aplikasi tetap di layar pengambilan citra tanpa hasil | Tetap di layar pengambilan citra. | Berhasil |
| APP-11 | UC-01 A3 | Identifikasi gambar yang bukan flora | Hasil tidak dinyatakan sebagai spesies terverifikasi, melainkan tidak dikenal atau kandidat dengan peringatan | Tampil sebagai "Kandidat (belum terverifikasi)" dalam 6.7 detik. | Berhasil |
| APP-12 | UC-03 A1 | Menolak mengirim citra tidak dikenali | Pop-up tertutup, muncul "Laporan dibatalkan. Foto tidak dikirim." | Pop-up berisi penjelasan tampil, lalu laporan dibatalkan. | Berhasil |
| APP-13 | UC-03 A2 | Mengirim citra tidak dikenali saat tidak ada jaringan | Laporan disimpan di antrean lokal dengan pesan tidak ada jaringan | Pesan "Tidak ada jaringan ... disimpan di antrean" tampil. | Berhasil |
| APP-14 | UC-03 A2 | Memeriksa antrean laporan saat offline | Laporan flora tidak dikenali berstatus "Menunggu dikirim" | Laporan tampil dengan status "Menunggu dikirim". | Berhasil |
| APP-15 | UC-03 A3 | Antrean terkirim otomatis saat jaringan kembali | Status laporan berubah menjadi "Terkirim" tanpa tindakan pengguna | Laporan terkirim ke server dalam 2.1 detik. | Berhasil |
| APP-16 | UC-01 | Identifikasi foto flora yang dikenal model | Aplikasi menampilkan kandidat teratas, persentase keyakinan, dan kandidat lain | Tampil sebagai "Kandidat (belum terverifikasi)" dalam 5.9 detik. | Berhasil |
| APP-17 | UC-04 | Mengirim temuan spesies endemik | Pop-up endemik tampil, lalu laporan masuk antrean dan terkirim tanpa langsung tampil di peta | Foto endemik tampil sebagai "Kandidat (belum terverifikasi)", bukan hasil terverifikasi. Periksa ai_key dan is_verified di server. | Gagal |
| APP-18 | UC-08 | Melihat riwayat identifikasi | Daftar riwayat berisi hasil sebelumnya dan detailnya menampilkan tingkat keyakinan | 3 riwayat tampil. Detail riwayat menampilkan tingkat keyakinan. | Berhasil |
| APP-19 | UC-05 | Melihat detail spesies dari hasil identifikasi | Tab ILMIAH menampilkan klasifikasi ilmiah dan nama ilmiah spesies | Tab ILMIAH menampilkan nama ilmiah. | Berhasil |
| APP-20 | UC-06 | Membuka katalog spesies portal (WebView) | Halaman katalog portal dimuat tanpa pesan galat | Halaman "Katalog Spesies Portal" dimuat tanpa pesan galat dalam 12 detik pengamatan. | Berhasil |
| APP-21 | UC-07 | Membuka peta sebaran spesies (WebView) | Halaman peta portal dimuat tanpa pesan galat | Halaman "Peta Sebaran Spesies Kalimantan" dimuat tanpa pesan galat dalam 12 detik pengamatan. | Berhasil |
