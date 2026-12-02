# Pengujian Blackbox FlorNeo

Ada dua rangkaian pengujian otomatis. Keduanya menghasilkan tabel **Kode, Use case, Skenario, Data uji, Hasil yang diharapkan, Hasil pengujian, Status** yang bisa langsung dipakai di bab pengujian.

| Rangkaian | Berkas | Yang diuji | Butuh |
| --- | --- | --- | --- |
| REST API | `tool/blackbox_api.py` | Endpoint server yang dipanggil aplikasi (30 skenario) | Python 3.9+, tanpa paket tambahan |
| Aplikasi | `integration_test/blackbox_test.dart` | Alur layar di HP, UC-01 sampai UC-08 (20 skenario) | HP Android lewat USB dan Flutter SDK |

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
2. Hapus aplikasi FlorNeo versi release dari HP. Tes memakai build debug, dan build debug tidak bisa dipasang di atas build release yang ditandatangani key lain.
   ```powershell
   adb uninstall biodiversitas.florneo
   ```
3. Opsional, untuk menguji UC-01 dengan foto asli dan UC-04: siapkan dua foto.
   - `flora.jpg`: foto jelas salah satu dari 75 spesies model.
   - `endemik.jpg`: foto spesies endemik yang di server sudah memiliki `ai_key`, bertipe Endemic, dan `is_verified`.

   Jalankan tes sekali dulu supaya folder aplikasi terbentuk, lalu salin fotonya:
   ```powershell
   adb shell mkdir -p /sdcard/Android/data/biodiversitas.florneo/files/blackbox
   adb push flora.jpg   /sdcard/Android/data/biodiversitas.florneo/files/blackbox/flora.jpg
   adb push endemik.jpg /sdcard/Android/data/biodiversitas.florneo/files/blackbox/endemik.jpg
   ```
   Tanpa foto ini, APP-15 dan APP-16 tercatat **Dilewati** beserta alasannya.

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
- HP harus tersambung internet untuk APP-14, APP-19, dan APP-20.

### Apa yang diganti tes

Tes mengetuk layar seperti pengguna. Hanya tiga sumber data perangkat keras yang diganti:

| Asli | Pengganti dalam tes |
| --- | --- |
| Galeri/kamera | Berkas gambar yang disiapkan tes (gambar sintetis bukan flora, atau `flora.jpg` dan `endemik.jpg`) |
| GPS | Koordinat tetap −1,2719931; 116,875778 (Kota Balikpapan) |
| Status jaringan | Bisa dimatikan dan dinyalakan untuk menguji antrean offline. Permintaan HTTP tetap memakai internet asli. |

Model AI, SQLite, REST API, dan WebView berjalan asli.

### Daftar skenario

| Kode | Use case | Skenario |
| --- | --- | --- |
| APP-01 | UC-02 A1 | Panduan tampil otomatis saat pertama dibuka |
| APP-02 | UC-02 | Membaca panduan sampai selesai, penanda tersimpan |
| APP-03 | Profil | Validasi email, lalu profil pelapor tersimpan |
| APP-04 | UC-02 | Membuka panduan dari menu |
| APP-05 | UC-08 A1 | Riwayat kosong |
| APP-06 | UC-06 | Pencarian di indeks flora lokal |
| APP-07 | UC-05 A1 | Pencarian tanpa hasil |
| APP-08 | UC-01 | Model dimuat (waktu muat dicatat) |
| APP-09 | UC-01 | Batal memilih gambar |
| APP-10 | UC-01 A3 | Gambar bukan flora tidak dinyatakan terverifikasi (waktu inferensi dicatat) |
| APP-11 | UC-03 A1 | Menolak mengirim citra |
| APP-12 | UC-03 A2 | Kirim saat offline, laporan masuk antrean |
| APP-13 | UC-03 A2 | Status "Menunggu jaringan" |
| APP-14 | UC-03 A3 | Terkirim otomatis saat jaringan kembali |
| APP-15 | UC-01 | Identifikasi foto flora asli |
| APP-16 | UC-04 | Kirim temuan endemik |
| APP-17 | UC-08 | Daftar dan detail riwayat |
| APP-18 | UC-05 | Tab ILMIAH pada detail spesies |
| APP-19 | UC-06 | Katalog portal (WebView) |
| APP-20 | UC-07 | Peta sebaran (WebView) |

Bila sebuah skenario gagal, skenario berikutnya tetap berjalan, dan status setiap skenario ada di tabel. Tes Flutter itu sendiri tetap tercatat "lulus" selama rangkaian selesai dijalankan, karena `flutter drive` hanya menyimpan file hasil bila tes lulus. Bacalah kolom **Status** untuk hasil sebenarnya.

### Yang tetap diuji manual

Bagian berikut tidak bisa diotomatiskan tanpa mengubah aplikasi atau menguasai HP:
- UC-01 A1: izin kamera/penyimpanan ditolak.
- UC-01 A2: format gambar rusak.
- UC-01 A5: model gagal dimuat.
- UC-06 A1, UC-07 A1, dan UC-07 A2: koneksi mati saat WebView dibuka. Matikan Wi-Fi dan data seluler, lalu pastikan muncul "Gagal memuat halaman portal" dan tombol "Coba lagi".
- UC-07 langkah 4–7: penanda di peta, warna endemik dan non-endemik, geser dan perbesar, serta ringkasan spesies. Isi halaman WebView tidak bisa dibaca tes Flutter.

## 3. Menghapus data uji di server

```bash
docker compose -f docker-compose.production.yml run --rm django python /app/manage.py hapus_laporan_uji           # lihat dulu
docker compose -f docker-compose.production.yml run --rm django python /app/manage.py hapus_laporan_uji --apply   # hapus
```

Perintah ini menghapus laporan beserta fotonya, tinjauan kurator, penilaian Kebun Raya, dan titik peta buatan laporan itu. Laporan pengguna asli tidak tersentuh.

## 4. Perbedaan spesifikasi Bab 3 dengan aplikasi saat ini

Temuan ini muncul saat menyusun skenario. Hasil yang diharapkan di tes mengikuti perilaku aplikasi sekarang, jadi bagian Bab 3 berikut sebaiknya disesuaikan, atau aplikasinya yang diubah.

| Bagian Bab 3 | Spesifikasi | Aplikasi saat ini |
| --- | --- | --- |
| UC-01 prakondisi | Model telah dikuantisasi | `export_model.py` tidak melakukan kuantisasi. Bobot masih presisi penuh (±17,8 MB). |
| UC-01 langkah 7 dan 10 | Tiga nilai tertinggi, hasil teratas + dua alternatif | `topK = 4`, hasil teratas + tiga kandidat lain |
| UC-01 A4 | Spesies sensitif → UC-04 | Sesuai, tetapi hanya bila skor ≥ 99,3% dan metadata server terverifikasi |
| UC-02 A2 | Pengguna menandai panduan agar tidak tampil lagi | Tidak ada pilihan. Panduan otomatis hanya tampil sekali, dan penanda tersimpan sendiri. |
| UC-04 langkah 3 | Memicu pemberitahuan ke pihak terkait | Tidak ada notifikasi. Laporan muncul di antrean panel Kebun Raya dan admin portal. |
| UC-04 A1 | Non-endemik langsung disahkan lalu tampil di peta | Dikirim sebagai "Flora generik" untuk dataset dan tetap menunggu tinjauan. Tidak otomatis tampil di peta. |
| UC-05 | Detail spesies dari basis data lokal, lengkap dengan sumber referensi | Detail tampil di tab RINGKASAN, ILMIAH, dan KONSERVASI pada layar hasil. Indeks lokal tidak punya halaman detail, dan detail lengkap ada di katalog portal (WebView). |
| UC-06 | Katalog dari basis data lokal hasil sinkronisasi | Default WebView katalog portal. Indeks lokal dari aset hanya cadangan offline. |
| Teks panduan | "84 rekaman flora", "di atas 60% cukup dapat dipercaya" | Model mengenali 75 kelas. Ambang kandidat 45%, ambang penerimaan 99,3%. |
