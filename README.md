# KalimantanBio Mobile (kalimantanbio_mobile)

Aplikasi Android untuk identifikasi flora Kalimantan secara on-device, bagian klien dari portal kalimantanbio.com.

## Isi repositori

| Folder | Isi |
|---|---|
| `lib/` | Kode aplikasi Flutter |
| `assets/` | Model `model_flora.ptl`, label kelas, logo, dan ilustrasi panduan |
| `test/`, `integration_test/` | Unit test, widget test, dan tes black box di ponsel |
| `tool/` | Skrip uji di ponsel, pemasangan APK rilis, dan eksperimen model (`tool/eksperimen_model/`) |
| `blackbox_results/` | Hasil tes black box, TM-03, dan unit test |
| `backend_drf/` | Salinan kode REST API Django REST Framework dari repositori portal (lihat `backend_drf/README.md`) |
| `postman/` | Koleksi Postman untuk REST API |

## Menjalankan

```bash
flutter pub get
flutter run --dart-define=BIO_SERVER_BASE_URL=http://10.0.2.2:8001   # emulator + server lokal
flutter test
flutter build apk --split-per-abi
```

Tanpa `BIO_SERVER_BASE_URL`, aplikasi memakai server produksi `http://kalimantanbio.com`.
