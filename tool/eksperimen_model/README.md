# Eksperimen model on-device (29 Desember 2026)

Skrip ini menjawab catatan penguji tentang logit citra bukan flora, recall foto demo, dan kuantisasi. Hasil lengkapnya ada di `eksperimen_model_20261229.md`.

## Prasyarat

- Python 3.11 atau lebih baru, `torch`, `torchvision`, `timm`, `Pillow`.
- `exp6.py` (ekspor dan kuantisasi) butuh PyTorch 2.6, karena `torch.jit.trace` tidak ada di PyTorch 2.16.
- Kedua repo berdampingan di satu folder, misalnya `F:\Repo\borneo_flora_app` dan `F:\Repo\biodiversitas_borneo-refactor-apps`. Folder lain bisa diatur lewat `FLORA_WORKSPACE`.
- Checkpoint `MobileNetV4_FixedScale_0.2_TripletLoss.pth` (440 MB, tidak masuk git). Atur lokasinya lewat `FLORA_CKPT`.
- Foto demo di `blackbox_results/demo_foto`.

## Isi

| Skrip | Isi |
|---|---|
| `exp1.py` | Isi checkpoint dan perbandingan urutan kelas checkpoint, aplikasi, dan portal |
| `exp2.py` | Logit `.pth` asli dibanding `.ptl` (lite interpreter) pada 24 foto demo |
| `exp3.py` | Lonjakan aktivasi per blok pada citra sintetis |
| `exp4.py` | Logit FP32 dibanding FP64 |
| `exp5.py` | Squash dibanding center crop |
| `exp6.py` | Ekspor MobileNetV3 dan MobileNetV4: FP32, INT8 dinamis, INT8 statis |
| `exp7.py`, `exp8.py` | Ukuran dan kecocokan kelas teratas FP16 |

## Menjalankan

```bat
cd F:\Repo\borneo_flora_app\tool\eksperimen_model
set FLORA_CKPT=F:\Model\MobileNetV4_FixedScale_0.2_TripletLoss.pth
python exp2.py
```

Batas logit 50 pada `IdentificationConfig.maxInDistributionLogit` berasal dari tabel bagian 1 laporan: logit maksimum foto nyata paling besar 8,82, citra sintetis paling kecil 1,35e4.
