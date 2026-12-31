# Eksperimen Model On-Device, 29 Desember 2026

Dijalankan di workspace cloud (CPU x86, PyTorch 2.16 untuk inferensi, PyTorch 2.6 untuk ekspor). Citra: 24 foto demo TM-03 (blackbox_results/demo_foto). Praproses sama dengan portal: Resize((224,224)), ToTensor, Normalize ImageNet.

## 1. Logit .pth asli vs .ptl (lite interpreter)

| Citra | Skor .pth | Kelas .pth | Skor .ptl | Logit maks | Selisih maks |
|---|---|---|---|---|---|
| 1_flora_generik/01_Aloe_vera.jpg | 0.5392 | Aloe vera (L.) Burm.f | 0.5392 | 4.909 | 0.0e+00 |
| 1_flora_generik/02_Aquilaria_beccariana.jpg | 0.9854 | Aquilaria beccariana Thymelaeaceae | 0.9854 | 8.414 | 0.0e+00 |
| 1_flora_generik/03_Cocos_nucifera.jpg | 0.2745 | Cocos nucifera L | 0.2745 | 3.612 | 0.0e+00 |
| 1_flora_generik/04_Eusideroxylon_zwageri.jpg | 0.2935 | Etlingera balikpapanensis Zingiberaceae | 0.2935 | 3.82 | 0.0e+00 |
| 1_flora_generik/05_Hibiscus_rosa_sinensis.jpg | 0.9424 | Hibiscus rosa-sinensis L | 0.9424 | 6.973 | 0.0e+00 |
| 1_flora_generik/06_Nepenthes_mirabilis.jpg | 0.6447 | Dipterocarpus confertus Dipterocarpaceae | 0.6447 | 5.015 | 0.0e+00 |
| 2_flora_endemik/01_Borassodendron_borneensis.jpg | 0.2575 | Durio dulcis Bombacaceae | 0.2575 | 3.576 | 0.0e+00 |
| 2_flora_endemik/02_Diospyros_borneensis.jpg | 0.6346 | Diospyros borneensis Hiern | 0.6346 | 4.995 | 0.0e+00 |
| 2_flora_endemik/03_Durio_dulcis.jpg | 0.9916 | Durio dulcis Bombacaceae | 0.9916 | 8.822 | 0.0e+00 |
| 2_flora_endemik/04_Etlingera_balikpapanensis.jpg | 0.9894 | Etlingera balikpapanensis Zingiberaceae | 0.9894 | 8.673 | 0.0e+00 |
| 2_flora_endemik/05_Shorea_beccariana.jpg | 0.9897 | Shorea beccariana Dipterocarpaceae | 0.9897 | 8.658 | 0.0e+00 |
| 3_flora_tidak_dikenal/01_Abelmoschus_moschatus.jpg | 0.6500 | Nepenthes mirabilis Druce | 0.6500 | 4.992 | 0.0e+00 |
| 3_flora_tidak_dikenal/02_Acanthus_ilicifolius.jpg | 0.2360 | Durio dulcis Bombacaceae | 0.2360 | 3.298 | 0.0e+00 |
| 3_flora_tidak_dikenal/03_Acorus_calamus.jpg | 0.1127 | Amorphophallus paeoniifolius (Dennst.) Nicolson | 0.1127 | 2.372 | 0.0e+00 |
| 3_flora_tidak_dikenal/04_Acrostichum_aureum.jpg | 0.2226 | Hopea pedicellata (Brandis) Symington | 0.2226 | 3.527 | 0.0e+00 |
| 3_flora_tidak_dikenal/05_Terminalia_catappa.jpg | 0.3798 | Hura crepitans L | 0.3798 | 3.947 | 0.0e+00 |
| 3_flora_tidak_dikenal/06_Zingiber_umbonata.jpg | 0.4832 | Costus woodsonii Maas | 0.4832 | 4.269 | 0.0e+00 |
| 4_bukan_flora/01_derau_warna.jpg | 0.0528 | Etlingera balikpapanensis Zingiberaceae | 0.0528 | 1.473 | 0.0e+00 |
| 4_bukan_flora/02_lingkaran_biru.jpg | 1.0000 | Dracaena trifasciata (Prain) Mabb | 1.0000 | 6.164e+05 | 0.0e+00 |
| 4_bukan_flora/03_gradasi.jpg | 1.0000 | Dracaena trifasciata (Prain) Mabb | 1.0000 | 1.372e+07 | 0.0e+00 |
| 4_bukan_flora/04_papan_catur.jpg | 1.0000 | Dracaena trifasciata (Prain) Mabb | 1.0000 | 1.557e+04 | 0.0e+00 |
| 4_bukan_flora/05_dokumen.jpg | 0.0568 | Etlingera balikpapanensis Zingiberaceae | 0.0568 | 1.502 | 0.0e+00 |
| 4_bukan_flora/06_abu_polos.jpg | 1.0000 | Dracaena trifasciata (Prain) Mabb | 1.0000 | 2.738e+07 | 0.0e+00 |
| 4_bukan_flora/07_garis_merah.jpg | 1.0000 | Dracaena trifasciata (Prain) Mabb | 1.0000 | 1.353e+04 | 0.0e+00 |

Selisih logit .pth dan .ptl = 0 pada 24 citra. Skor HP (TM-03 22/12 23:38) berbeda paling besar 0,0051 dari Python (Aloe vera), akibat dekoder JPEG.

## 2. Presisi FP32 vs FP64 dan norma fitur

| Citra | Logit maks FP32 | Logit maks FP64 | Norma fitur |
|---|---|---|---|
| abu_polos | 2,738e7 | 2,738e7 | 4,37e8 |
| gradasi | 1,372e7 | 1,372e7 | 2,13e8 |
| lingkaran_biru | 6,16e5 | 5,89e5 | 1,32e7 |
| papan_catur | 1,56e4 | 1,59e4 | 2,34e5 |
| garis_merah | 1,35e4 | 7,27e3 | 2,02e5 |
| Aloe_vera | 4,909 | 4,909 | 22,7 |

Kelas teratas FP32 dan FP64 sama pada kelima citra. Aktivasi mulai membesar pada blok 2.2 sampai 2.10 (tahap ketiga, setelah BatchNorm depthwise dan residual), lalu norma fitur sebelum classifier mencapai 1e5 sampai 1e8.

## 3. Pengaruh cara mengubah ukuran (squash vs center crop)

| Citra | Ukuran asli | Squash 224 | Center crop 224 |
|---|---|---|---|
| 01_Aloe_vera.jpg | 900x1600 | 0.5392 Aloe vera (L.) Burm.f | 0.7375 Aloe vera (L.) Burm.f |
| 02_Aquilaria_beccariana.jpg | 224x224 | 0.9854 Aquilaria beccariana Thymelaeaceae | 0.9854 Aquilaria beccariana Thymelaeaceae |
| 03_Cocos_nucifera.jpg | 900x1600 | 0.2745 Cocos nucifera L | 0.9085 Cocos nucifera L |
| 04_Eusideroxylon_zwageri.jpg | 1200x1600 | 0.2935 Etlingera balikpapanensis Zingiberaceae | 0.4638 Etlingera balikpapanensis Zingiberaceae |
| 05_Hibiscus_rosa_sinensis.jpg | 1200x1600 | 0.9424 Hibiscus rosa-sinensis L | 0.9155 Hibiscus rosa-sinensis L |
| 06_Nepenthes_mirabilis.jpg | 1200x1600 | 0.6447 Dipterocarpus confertus Dipterocarpaceae | 0.5540 Dipterocarpus confertus Dipterocarpaceae |
| 01_Borassodendron_borneensis.jpg | 1200x1600 | 0.2575 Durio dulcis Bombacaceae | 0.2966 Borassodendron borneensis J. Dransf |
| 02_Diospyros_borneensis.jpg | 224x224 | 0.6346 Diospyros borneensis Hiern | 0.6346 Diospyros borneensis Hiern |
| 03_Durio_dulcis.jpg | 224x224 | 0.9916 Durio dulcis Bombacaceae | 0.9916 Durio dulcis Bombacaceae |
| 04_Etlingera_balikpapanensis.jpg | 224x224 | 0.9894 Etlingera balikpapanensis Zingiberaceae | 0.9894 Etlingera balikpapanensis Zingiberaceae |
| 05_Shorea_beccariana.jpg | 224x224 | 0.9897 Shorea beccariana Dipterocarpaceae | 0.9897 Shorea beccariana Dipterocarpaceae |

## 4. Kuantisasi

| Model | Varian | Ukuran .ptl | Kelas teratas sama dengan FP32 (24 citra) | Selisih skor maks |
|---|---|---|---|---|
| MobileNetV3-Large (iterasi 1) | FP32 | 17,14 MB | 24/24 | 0 |
| MobileNetV3-Large | INT8 dinamis (Linear) | 13,77 MB | 24/24 | 0,0079 |
| MobileNetV3-Large | INT8 statis (FX, qnnpack, kalibrasi 17 foto flora) | 4,88 MB | 6/24 | 0,78 |
| MobileNetV4 Hybrid Large (iterasi 2) | FP32 | 147,23 MB | 24/24 | 0 |
| MobileNetV4 Hybrid Large | INT8 dinamis (Linear) | 148,31 MB | 24/24 | 0 |
| MobileNetV4 Hybrid Large | INT8 statis (FX, qnnpack) | 40,01 MB | 7/24 | 0,94 |
| MobileNetV4 Hybrid Large | FP16 (bobot disimpan setengah presisi) | 73,78 MB* | 19/24 | 0,004 |

*Ukuran state_dict FP16. Lima citra yang berbeda adalah lima citra bukan flora yang logitnya meledak, karena nilainya melampaui batas FP16 (65.504) dan menjadi inf.

## 5. Isi APK arm64-v8a (238,27 MB)

| Berkas | Ukuran asli | Ukuran terkompresi di APK |
|---|---|---|
| assets/model_flora.ptl | 148,33 MB | 137,02 MB |
| libpytorch_jni.so (org.pytorch:pytorch_android 2.1.0) | 76,09 MB | 76,09 MB |
| libflutter.so | 11,11 MB | 11,11 MB |
| libapp.so | 8,00 MB | 8,00 MB |
## Tindak lanjut di aplikasi

Aplikasi menolak hasil bila logit terbesar melewati 50 (`IdentificationConfig.maxInDistributionLogit`, dapat diubah lewat `--dart-define=FLORA_MAX_LOGIT=...`). Batas ini memisahkan kedua kelompok pada tabel bagian 1. Lima citra sintetis yang sebelumnya mendapat skor 1,0000 kini tampil sebagai "Tidak dapat diidentifikasi". Foto nyata tidak terpengaruh. Citra uji APP-11 (lingkaran biru 320x320 di latar oranye) menghasilkan logit maksimum sekitar 8,6e5 saat direproduksi di Python, jadi APP-11 kini harus tampil sebagai "Tidak dapat diidentifikasi".
