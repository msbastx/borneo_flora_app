# Pengujian Blackbox KalimantanBio Mobile

Ada dua rangkaian pengujian otomatis. Keduanya menghasilkan tabel **Kode, Use case, Skenario, Data uji, Hasil yang diharapkan, Hasil pengujian, Status** yang bisa langsung dipakai di bab pengujian.

| Rangkaian | Berkas | Yang diuji | Butuh |
| --- | --- | --- | --- |
| REST API | `tool/blackbox_api.py` | Endpoint server yang dipanggil aplikasi (30 skenario) | Python 3.9+, tanpa paket tambahan |
| Aplikasi | `integration_test/blackbox_test.dart` | Alur layar di HP, UC-01 sampai UC-08 (21 skenario) | HP Android lewat USB dan Flutter SDK |
| Rekap | `tool/blackbox_rekap.py` | Menggabungkan kedua hasil menjadi tabel laporan | Python 3.9+ |

Laporan yang dibuat pengujian ditandai supaya mudah dihapus. Tes API memakai `client_id` berawalan `bbt-`, sedangkan tes aplikasi memakai nama pelapor `[BBT] Blackbox Test`.

## 1. Pengujian REST API

```powershell
cd F:\Repo\borneo_flora_app
python tool/blackbox_api.py                       # server produksi https://kalimantanbio.com
python tool/blackbox_api.py --read-only           # hanya skenario baca, tanpa membuat laporan
python tool/blackbox_api.py --include-large       # tambah uji unggahan > 5 MB (lambat)
python tool/blackbox_api.py --base-url http://localhost:8001   # server Docker lokal
```

Hasil tersimpan di `blackbox_results/blackbox_api_<waktu>.md` dan `.csv`. File CSV bisa dibuka di Excel.

Pemetaan skenario:

| Use case | Kode skenario |
| --- | --- |
| UC-01 Identifikasi (metadata server) | API-02, API-04, API-05, API-06 |
| UC-03 Citra tidak dikenali | API-07 s.d. API-16, API-30 |
| UC-04 Temuan endemik dan flora generik | API-17 s.d. API-23 |
| UC-05 Detail spesies | API-03, API-25 |
| UC-06 Katalog | API-01, API-24 |
| UC-07 Peta sebaran | API-17 (titik belum tampil), API-26, API-27 |
| Panel Kebun Raya | API-28, API-29 |

API-02 sengaja dinyatakan **Gagal** bila belum ada satu pun `ai_key` 0–74 yang terdaftar di server. Kondisi itu membuat aplikasi tidak bisa memverifikasi hasil identifikasi. Perbaikannya adalah menjalankan `assign_model_ai_keys --apply`.

## 2. Pengujian aplikasi di HP

### Persiapan (sekali saja)

1. Ambil paket uji:
   ```powershell
   flutter pub get
   ```
2. Hapus aplikasi KalimantanBio Mobile versi release dari HP. Tes memakai build debug, dan build debug tidak bisa dipasang di atas build release yang ditandatangani key lain.
   ```powershell
   adb uninstall com.kalimantanbio.mobile
   ```
   Setelah build debug terpasang (jalankan tes sekali), berikan izin kamera lebih dulu. Layar identifikasi memakai kamera realtime asli, dan pop-up izin Android tidak bisa diketuk oleh tes:
   ```powershell
   adb shell pm grant com.kalimantanbio.mobile android.permission.CAMERA
   ```
3. Opsional, untuk menguji UC-01 dengan foto asli dan UC-04: siapkan dua foto.
   - `flora.jpg`: foto jelas salah satu dari 75 spesies model.
   - `endemik.jpg`: foto spesies endemik yang di server sudah memiliki `ai_key`, bertipe Endemic, dan `is_verified`.

   Jalankan tes sekali dulu supaya folder aplikasi terbentuk, lalu salin fotonya:
   ```powershell
   adb shell mkdir -p /sdcard/Android/data/com.kalimantanbio.mobile/files/blackbox
   adb push flora.jpg   /sdcard/Android/data/com.kalimantanbio.mobile/files/blackbox/flora.jpg
   adb push endemik.jpg /sdcard/Android/data/com.kalimantanbio.mobile/files/blackbox/endemik.jpg
   ```
   Tanpa foto ini, APP-16 dan APP-17 tercatat **Dilewati** beserta alasannya.

### Menjalankan

Simpan tabel hasil ke komputer (disarankan):

```powershell
flutter drive --driver=test_driver/integration_test.dart --target=integration_test/blackbox_test.dart -d <id-hp>
```

Atau jalankan tanpa menyimpan file, dengan tabel hanya tercetak di konsol:

```powershell
flutter test integration_test/blackbox_test.dart -d <id-hp>
```

`<id-hp>` bisa dilihat dengan `flutter devices`. Hasil `flutter drive` tersimpan di `blackbox_results/blackbox_app_<waktu>.md` dan `.csv`.

**Perhatian:**
- Tes menghapus data aplikasi di HP, yaitu riwayat, antrean, dan profil.
- Tes mengirim laporan sungguhan ke server yang aktif, secara default produksi.
- HP harus tersambung internet untuk APP-15, APP-20, dan APP-21.

### Apa yang diganti tes

Tes mengetuk layar seperti pengguna. Hanya tiga sumber data perangkat keras yang diganti:

| Asli | Pengganti dalam tes |
| --- | --- |
| Galeri | Berkas gambar yang disiapkan tes (gambar sintetis bukan flora, atau `flora.jpg` dan `endemik.jpg`), dipilih lewat tombol "Buka galeri". Kamera realtime tetap asli dan hanya dicek tampil. |
| GPS | Koordinat tetap −1,2719931; 116,875778 (Kota Balikpapan) |
| Status jaringan | Bisa dimatikan dan dinyalakan untuk menguji antrean offline. Permintaan HTTP tetap memakai internet asli. |

Model AI, SQLite, REST API, dan WebView berjalan asli.

### Daftar skenario

| Kode | Use case | Skenario |
| --- | --- | --- |
| APP-01 | UC-02 A1 | Panduan tampil otomatis saat aplikasi dibuka |
| APP-02 | UC-02 | Membaca panduan sampai langkah terakhir |
| APP-03 | UC-02 A2 | Mencentang "Jangan tampilkan panduan ini lagi", penanda tersimpan |
| APP-04 | Profil | Validasi email, lalu profil pelapor tersimpan |
| APP-05 | UC-02 | Membuka panduan dari tombol Panduan di beranda, pilihan tetap tercentang |
| APP-06 | UC-08 A1 | Riwayat kosong |
| APP-07 | UC-06 | Membuka katalog portal dari dashboard beranda |
| APP-08 | Profil | Membuka profil dari sapaan di dashboard |
| APP-09 | UC-01 | Model sudah dimuat sejak aplikasi dibuka, layar kamera siap (waktu tunggu dicatat) |
| APP-10 | UC-01 | Batal memilih gambar |
| APP-11 | UC-01 A3 | Gambar bukan flora tidak dinyatakan terverifikasi (waktu inferensi dicatat) |
| APP-12 | UC-03 A1 | Menolak mengirim citra |
| APP-13 | UC-03 A2 | Kirim saat offline, laporan masuk antrean |
| APP-14 | UC-03 A2 | Status "Menunggu dikirim" |
| APP-15 | UC-03 A3 | Terkirim otomatis saat jaringan kembali, status "Terkirim" |
| APP-16 | UC-01 | Identifikasi foto flora asli |
| APP-17 | UC-04 | Kirim temuan endemik |
| APP-18 | UC-08 | Daftar dan detail riwayat |
| APP-19 | UC-05 | Tab ILMIAH pada detail spesies |
| APP-20 | UC-06 | Katalog portal (WebView) |
| APP-21 | UC-07 | Peta sebaran (WebView) |

Bila sebuah skenario gagal, skenario berikutnya tetap berjalan, dan status setiap skenario ada di tabel. Tes Flutter itu sendiri tetap tercatat "lulus" selama rangkaian selesai dijalankan, karena `flutter drive` hanya menyimpan file hasil bila tes lulus. Bacalah kolom **Status** untuk hasil sebenarnya.

### Yang tetap diuji manual

Bagian berikut tidak bisa diotomatiskan tanpa mengubah aplikasi atau menguasai HP:
- UC-01 A1: izin kamera ditolak. Pastikan muncul pesan izin kamera beserta tombol "Coba lagi" dan "Buka pengaturan", dan tombol "Buka galeri" tetap bisa dipakai.
- UC-01 dengan kamera: tekan tombol bulat, foto langsung diidentifikasi, dan (bila diaktifkan di Profil) tersimpan di album KalimantanBio di galeri HP.
- UC-01 A2: format gambar rusak.
- UC-01 A5: model gagal dimuat.
- UC-06 A1, UC-07 A1, dan UC-07 A2: koneksi mati saat WebView dibuka. Matikan Wi-Fi dan data seluler, lalu pastikan muncul "Halaman portal belum dapat dimuat" dan tombol "Coba lagi".
- UC-07 langkah 4–7: penanda di peta, warna endemik dan non-endemik, geser dan perbesar, serta ringkasan spesies. Isi halaman WebView tidak bisa dibaca tes Flutter.

## 3. Menghapus data uji di server

```bash
docker compose -f docker-compose.production.yml run --rm django python /app/manage.py hapus_laporan_uji           # lihat dulu
docker compose -f docker-compose.production.yml run --rm django python /app/manage.py hapus_laporan_uji --apply   # hapus
```

Perintah ini menghapus laporan beserta fotonya, tinjauan kurator, penilaian Kebun Raya, dan titik peta buatan laporan itu. Laporan pengguna asli tidak tersentuh.

## 4. Rekap untuk laporan

Setelah tes API dan tes aplikasi selesai, jalankan:

```powershell
python tool/blackbox_rekap.py
```

Alat ini mengambil `blackbox_api_*.csv` dan `blackbox_app_*.csv` terbaru di `blackbox_results/`, lalu membuat:

- `rekap_blackbox_<waktu>.html`, yang otomatis terbuka di browser. Isinya:
  - ringkasan angka,
  - tabel rekap per rangkaian dan per use case,
  - grafik batang,
  - tabel detail per use case (No, Kode, Skenario, Data uji, Hasil yang diharapkan, Hasil pengujian, Kesimpulan).

  Setiap tabel punya tombol **Salin tabel** untuk ditempel langsung ke Word dengan garis tabel dan huruf Times New Roman 12 pt. Halaman juga bisa dicetak ke PDF (Ctrl+P).
- `rekap_blackbox_<waktu>.csv` dan `.md`, berisi rekap per use case.

Opsi:

```powershell
python tool/blackbox_rekap.py --kesimpulan sesuai   # "Sesuai/Tidak sesuai" (default "Valid/Tidak valid")
python tool/blackbox_rekap.py --nomor-tabel 12      # penomoran tabel dimulai dari Tabel 12
python tool/blackbox_rekap.py --api file_api.csv --app file_app.csv
```

Titik koma dalam teks hasil diganti koma, sesuai aturan penulisan laporan.

## 5. Catatan penyesuaian

- UC-02 A2 sudah tersedia. Panduan memiliki pilihan **"Jangan tampilkan panduan ini lagi saat aplikasi dibuka"**. Selama belum dicentang, panduan tampil otomatis setiap aplikasi dibuka. Saat panduan dibuka dari menu, pilihan mengikuti pengaturan terakhir dan bisa diubah.
- UC-04 A1: foto non-endemik tetap dikirim sebagai "Flora generik" dan menunggu tinjauan sebelum tampil di peta. Hasil yang diharapkan di API-21 mengikuti perilaku ini.
- UC-04: "pihak terkait" adalah admin Kebun Raya dan admin portal. Laporan muncul di antrean panel Kebun Raya dan admin portal.
