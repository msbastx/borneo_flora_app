# Kode backend Django REST Framework (salinan untuk lampiran tugas akhir)

Folder ini berisi salinan kode REST API yang dibuat untuk KalimantanBio Mobile. Kode aslinya
berada di repositori portal Biodiversitas Borneo, karena API berjalan di dalam portal tersebut.

| Keterangan | Nilai |
|---|---|
| Repositori asal | https://github.com/gusti-alfarisy/biodiversitas_borneo |
| Branch | `feat/mobile-api` |
| Commit | `9b145bb97441e79b69e216a75169a8d00955b00c` (6 Desember 2026) |
| Framework | Django 5.2 + Django REST Framework, drf-spectacular |

Salinan ini hanya untuk dibaca dan dinilai. Untuk menjalankan API, gunakan repositori portal
(`docker compose up -d` dengan `COMPOSE_FILE=docker-compose.local.yml`), karena app di bawah ini
bergantung pada model, pengaturan, dan basis data portal.

## Isi

| Path | Fungsi |
|---|---|
| `borneo_biodiversity_portal/apps/api/` | REST API v1: `species/` dan `species/lookup/?ai_key=`, data peta (`map/...`), laporan `unknown-images/` dan `findings/`, model `MobileReport`, batas berkas 5 MB (HTTP 413), penanda koordinat dibulatkan, dan tes API |
| `borneo_biodiversity_portal/apps/mobile_review/` | Peninjauan laporan mobile oleh admin, data pelapor, endpoint `reports/findings/` dan `reports/sightings/`, perintah `assign_model_ai_keys` dan `hapus_laporan_uji` |
| `borneo_biodiversity_portal/apps/kebun_raya/` | Panel staf Kebun Raya untuk meninjau temuan endemik sebelum titiknya tampil di peta |
| `rest_framework_settings_excerpt.py` | Potongan `config/settings/base.py`: autentikasi kosong (AR-07), `AllowAny`, `AnonRateThrottle` 300/menit, paginasi, OpenAPI |
| `urls_excerpt.py` | Potongan `config/urls.py`: API dipasang di `/api/v1/` dan `/api/v1/reports/` |

## Endpoint yang dipakai aplikasi

Base URL: `<server>/api/v1/` (lihat `lib/core/config/server_config.dart`).

- `GET species/lookup/?ai_key=<0-74>`: metadata spesies untuk hasil identifikasi.
- `POST unknown-images/`: laporan citra yang tidak dikenali (multipart).
- `POST findings/`: laporan temuan spesies endemik (multipart).

Tes API ada di `apps/api/tests/test_api.py`, `apps/mobile_review/tests/` dan `apps/kebun_raya/tests/`.
Jalankan dari repositori portal: `docker compose exec django pytest`.
