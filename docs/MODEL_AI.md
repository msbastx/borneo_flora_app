# Model AI Identifikasi Flora

Dokumen ini menjelaskan model AI yang dibundel di aplikasi FlorNeo. Isinya mencakup kondisi model saat ini, keterbatasannya, cara data baru dikumpulkan, serta langkah memperbarui model ke versi berikutnya.

> **Status: masih dalam pengembangan.** Model sudah dapat dipakai untuk identifikasi di perangkat, tetapi hasilnya belum dianggap final. Setiap laporan yang berbasis hasil model tetap ditinjau Kebun Raya dan admin portal sebelum tampil di peta persebaran.

## 1. Ringkasan model saat ini

| Komponen | Nilai saat ini | Lokasi |
| --- | --- | --- |
| Versi model | `v2.1` | `IdentificationConfig.modelVersion` |
| Arsitektur | MobileNetV3-Large (torchvision), lapisan akhir diganti `Linear(…, 75)` | `assets/export_model.py` |
| Pembungkus skala | `FixedLogitScaleModel`, logit dikali `0.3` di dalam graph | `assets/export_model.py`, `identifier/services.py` (server) |
| Jumlah kelas | 75 spesies flora | `IdentificationConfig.classCount`, `assets/class_names.txt` |
| Ukuran input | 224 × 224 piksel, RGB | `IdentificationConfig.inputSize` |
| Normalisasi | Mean/std ImageNet bawaan `pytorch_lite` (0,485/0,456/0,406 dan 0,229/0,224/0,225) | `FloraClassifier` |
| Format aset | PyTorch Lite Interpreter (`.ptl`), hasil `torch.jit.trace` + `optimize_for_mobile` | `assets/model_flora.ptl` |
| Ukuran aset | ±17,8 MB | `assets/model_flora.ptl` |
| Checkpoint asal | `MobileNetv3_FixedScale_0.3.pth` (±17,4 MB) | repo server, `apps/identifier/` |
| Pustaka inferensi | `pytorch_lite` ^4.3.2 | `pubspec.yaml` |
| Aset terakhir diperbarui | 4 November 2026 (commit `16ba628`) | riwayat git `assets/` |

**Catatan kuantisasi.** Skrip `export_model.py` belum melakukan kuantisasi (misalnya int8). `optimize_for_mobile` hanya menggabungkan operasi dan menyiapkan graph untuk perangkat mobile. Ukuran aset (±17,8 MB) sebanding dengan checkpoint asal, sehingga bobot model masih dalam presisi penuh. Bila skripsi menyebut model "terkuantisasi", bagian itu perlu disesuaikan atau kuantisasi ditambahkan pada iterasi berikutnya (lihat bagian 6).

## 2. Alur inferensi di aplikasi

1. Pengguna mengambil atau memilih foto.
2. `FloraClassifier` memuat `model_flora.ptl` dan `class_names.txt`, lalu menjalankan inferensi **di perangkat**. Langkah ini tidak membutuhkan internet.
3. Keluaran model berupa 75 logit. Aplikasi menghitung softmax menjadi probabilitas, lalu mengurutkannya.
4. Hasil dibagi menjadi tiga tingkat:

| Probabilitas tertinggi (p) | Tampilan | Laporan yang tersedia |
| --- | --- | --- |
| p < 0,45 (`confidenceThreshold`) | "Tidak dapat diidentifikasi" | Laporan flora tidak dikenali (setelah konfirmasi) |
| 0,45 ≤ p < 0,99299 | Hasil kandidat | Laporan flora tidak dikenali, atau laporan berbasis spesies bila metadata server terverifikasi |
| p ≥ 0,99299 (`acceptanceThreshold`) dan metadata terverifikasi | Hasil terverifikasi | Temuan endemik (dengan koordinat) atau flora generik (dataset) |

5. Metadata spesies (nama, status endemik, IUCN) diambil dari server lewat `GET species/lookup/?ai_key=`. Skor model yang tinggi saja **tidak** cukup untuk menyatakan identifikasi final. `isVerified` hanya benar bila server mengembalikan spesies Plantae dengan `is_verified`.

Ambang `0,9929907321929932` sama dengan `best_threshold` di `apps/identifier/services.py` server. Ambang ini bisa diubah tanpa mengubah kode lewat `--dart-define=FLORA_ACCEPTANCE_THRESHOLD=...`.

## 3. Keterbatasan yang sudah diketahui

- **Kelas tertutup (closed-set).** Model hanya mengenal 75 kelas. Foto apa pun, termasuk makanan, benda, atau manusia, tetap dipetakan ke salah satu kelas itu. Skala logit 0,3 dan ambang penerimaan yang tinggi dipakai untuk menekan hasil keliru, tetapi belum menghilangkannya.
- **Ambang penerimaan sangat ketat.** Dengan ambang 0,99299, banyak foto flora yang sebenarnya benar hanya masuk tingkat "kandidat". Hal ini disengaja agar data di peta tetap terjaga, tetapi menurunkan jumlah hasil terverifikasi.
- **Pemetaan `ai_key` di server belum lengkap.** Laporan berbasis spesies hanya berjalan bila `Species.ai_key` di server terisi dan spesiesnya `is_verified`. Perintah `assign_model_ai_keys` membantu mengisi pemetaan ini.
- **Status endemik lokal belum lengkap.** Semua 75 entri di `assets/species_labels.json` masih bertipe `Native`. Status endemik yang dipakai aplikasi berasal dari server, bukan dari aset lokal.
- **Versi model ditulis manual.** `modelVersion` tidak dibaca dari berkas model, sehingga harus diperbarui setiap kali aset diganti.
- **Belum ada uji otomatis untuk inferensi.** Tes saat ini mencakup antrean laporan dan formatter, belum mencakup akurasi model atau waktu inferensi di perangkat.
- **R8 pada build release.** Kelas `org.pytorch.*` dan `com.facebook.jni.*` harus dipertahankan lewat `android/app/proguard-rules.pro`. Tanpa aturan itu, aplikasi release crash saat inferensi.

## 4. Pengumpulan data untuk iterasi berikutnya

Aplikasi sudah menyiapkan jalur pengumpulan data baru, tanpa menunggu model diperbarui.

| Jenis laporan | Kapan dikirim | Dipakai untuk |
| --- | --- | --- |
| Flora tidak dikenali (`UNKNOWN_IMAGE`) | Setelah pengguna menyetujui popup | Kandidat kelas baru, contoh negatif, dan foto yang salah diklasifikasi |
| Flora generik (`GENERIC_SIGHTING`) | Otomatis bila izin dataset aktif dan spesies terverifikasi non-endemik | Menambah contoh untuk kelas yang sudah ada |
| Temuan flora endemik (`ENDEMIC_FINDING`) | Setelah konfirmasi, wajib dengan koordinat | Data persebaran dan contoh kelas endemik |

Alur peninjauannya sebagai berikut:

1. Laporan otomatis diberikan ke Kebun Raya terdekat berdasarkan koordinat. Laporan tanpa koordinat masuk ke Kebun Raya Balikpapan sebagai default.
2. Staf Kebun Raya menilai laporan di panel `/kebun-raya/`. Penilaiannya mencakup diterima atau ditolak, usulan spesies, koreksi jenis laporan, dan saran masuk peta.
3. Admin portal menerapkan rekomendasi itu sebagai keputusan akhir.
4. Foto yang diizinkan pengguna (`allow_training`) diunduh dari admin portal lewat aksi **"Unduh foto untuk dataset (.zip)"**. Isi zip langsung tersusun per folder label:
   - `Nama_ilmiah/…` untuk laporan yang sudah memiliki spesies.
   - `unknown_ai<nomor>/…` untuk laporan yang belum memiliki spesies.

Setiap laporan menyimpan `model_version` dan `ai_key`. Dengan begitu, data lama tetap dapat dibedakan menurut versi model yang menghasilkannya.

## 5. Langkah memperbarui model

Ikuti urutan ini setiap kali model baru siap. Langkah 5 dan 6 wajib dilakukan bersama, karena nomor kelas di aplikasi dan di server harus sama.

1. **Latih dan evaluasi** model baru. Simpan checkpoint `.pth` beserta urutan kelasnya.
2. **Ekspor ke `.ptl`** dengan pembungkus skala:
   ```bash
   python assets/export_model.py --checkpoint path/ke/model.pth \
       --output assets/model_flora.ptl --num-classes 75 --scale 0.3
   ```
   Jangan mengekspor tanpa `FixedLogitScaleModel`. Tanpa skala, hampir semua gambar mendapat skor mendekati 1,0.
3. **Perbarui label** di `assets/class_names.txt`, satu nama per baris, dengan urutan **sama persis** dengan keluaran model.
4. **Perbarui `assets/species_labels.json`** dengan `ai_key` 0 sampai N−1 sesuai urutan baris `class_names.txt`.
5. **Perbarui `IdentificationConfig`**:
   - `classCount` sesuai jumlah kelas baru.
   - `modelVersion`, misalnya `v2.2` atau `v3.0`.
   - `acceptanceThreshold` dan `portalBestMatchThreshold` bila ambang hasil evaluasi berubah.
6. **Perbarui pemetaan di server.** `Species.ai_key` harus menunjuk nomor kelas yang baru. Salin `class_names.txt` baru ke repo server di `borneo_biodiversity_portal/apps/identifier/class_names.txt`, karena berkas itu dibaca perintah secara default. Lalu jalankan:
   ```bash
   docker compose run --rm django python manage.py assign_model_ai_keys           # uji coba
   docker compose run --rm django python manage.py assign_model_ai_keys --apply   # simpan
   ```
   Opsi `--file <path>` bisa dipakai bila berkas label berada di tempat lain di dalam container.
   Perintah ini hanya mengisi `ai_key` yang masih kosong. Bila urutan kelas berubah, `ai_key` lama yang tidak sesuai harus dikosongkan atau diperbaiki dulu oleh admin.
7. **Uji di perangkat**:
   - `flutter analyze` dan `flutter test`.
   - `flutter run --release` di HP fisik. Pastikan tidak ada crash saat inferensi.
   - Coba minimal satu foto per tingkat hasil (tidak dikenali, kandidat, terverifikasi), ditambah beberapa foto non-flora.
8. **Catat metrik** pada tabel di bagian 7, lalu tambahkan baris baru di riwayat versi (bagian 8).

**Kompatibilitas.** Aplikasi versi lama di HP pengguna tetap mengirim `ai_key` dari model lama. Kolom `model_version` pada setiap laporan membantu admin membedakannya. Hindari mengubah urutan kelas tanpa menaikkan versi model.

## 6. Rencana pengembangan

- Menambah kelas spesies dari laporan "flora tidak dikenali" yang sudah ditinjau Kebun Raya.
- Menambah kelas atau mekanisme penolakan untuk objek non-flora, misalnya kelas "bukan flora" atau deteksi *out-of-distribution*.
- Mencoba kuantisasi int8 (post-training quantization) untuk memperkecil aset dan mempercepat inferensi, lalu membandingkan akurasinya dengan model presisi penuh.
- Menyimpan versi model di metadata berkas agar `modelVersion` tidak perlu diubah manual.
- Menambah uji integrasi inferensi dengan beberapa gambar contoh yang hasilnya sudah diketahui.

## 7. Metrik yang dicatat (bahan bab pengujian)

Isi tabel ini setiap kali model atau ambang berubah.

| Metrik | Cara mengukur | v2.1 |
| --- | --- | --- |
| Akurasi top-1 pada data uji (sebelum ekspor) | Evaluasi checkpoint `.pth` | _belum dicatat_ |
| Akurasi top-1 setelah ekspor `.ptl` | Jalankan data uji yang sama lewat aset `.ptl` | _belum dicatat_ |
| Akurasi top-5 | Seperti di atas | _belum dicatat_ |
| Tingkat penolakan foto non-flora | Persentase foto non-flora dengan p < 0,99299 | _belum dicatat_ |
| Waktu inferensi rata-rata | Selisih waktu di log `FloraClassifier`, 20 foto, per perangkat | _belum dicatat_ |
| Ukuran APK release | `flutter build apk --release` (dan `--split-per-abi`) | _belum dicatat_ |
| Ukuran aset model | Ukuran `model_flora.ptl` | ±17,8 MB |

Catat juga perangkat uji (merek, tipe, versi Android, RAM), misalnya Infinix X6880.

## 8. Riwayat versi

| Versi | Tanggal aset | Perubahan utama |
| --- | --- | --- |
| v2.1 | 4 Nov 2026 | Ekspor ulang dengan `FixedLogitScaleModel` (skala 0,3) dan ambang penerimaan disamakan dengan portal (0,99299). |
